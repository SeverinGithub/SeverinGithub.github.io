import Foundation
import Observation

/// Sampler: ein Sound, über 25 Tasten in der Tonhöhe gespielt.
/// Die mittlere Taste (C4) spielt den Sound in Originalhöhe, jede Taste daneben einen Halbton höher oder tiefer.
@Observable @MainActor
final class Sampler {
    static let KEYS = 25
    /// Taste in Originalhöhe
    static let ROOT = 12
    static let NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    unowned let tw: Taktwerk

    /// Geladener Sound: "sample|gruppe|name" aus den Quellen oder "file|dateiname" aus der Dateien-App
    private(set) var src = ""
    private(set) var name = "Kein Sound"
    private(set) var detail = "Sound aus den Quellen wählen oder eine Audiodatei laden."
    private(set) var data: SampleData? = nil
    private(set) var from = 0
    private(set) var count = 0
    /// Spitzenwerte für die Wellenform-Anzeige
    private(set) var peaks: [Float] = []

    var transpose = 0.0 { didSet { save() } }   // Halbtöne −24 … +24
    var fine = 0.0 { didSet { save() } }        // Cent −100 … +100
    var octave = 0 { didSet { save() } }        // Tastatur verschieben −2 … +2
    var hold = true { didSet { save() } }       // Halten: klingt, solange die Taste gedrückt ist
    var attack = 0.0 { didSet { save() } }      // ms 0 … 1000
    var release = 250.0 { didSet { save() } }   // ms 10 … 3000
    var level = 80.0 { didSet { save() } }      // 0 … 100, 80 = 0 dB
    var send = 25.0 { didSet { save() } }       // Hall 0 … 100
    var bendRange = 2 { didSet { save() } }     // Halbtöne des Pitch-Rads
    /// Pitch-Rad −1 … +1, springt beim Loslassen zurück
    var wheel = 0.0 { didSet { bend.value = pow(2, wheel * Double(bendRange) / 12) } }
    /// Gedrückte Tasten (für die Anzeige)
    var down = Set<Int>()
    var loading = false

    private let bend = PitchBend()
    private var restoring = false

    init(_ tw: Taktwerk) {
        self.tw = tw
        restore()
    }

    // MARK: Sound laden

    /// Sound aus den Quellen
    func load(src: String, audition: Bool = true) {
        if apply(src) && audition { play(Self.ROOT) }
    }

    @discardableResult
    private func apply(_ src: String) -> Bool {
        let p = src.split(separator: "|", maxSplits: 2).map(String.init)
        guard p.count == 3, p[0] == "sample", let e = tw.library?.find(p[1], p[2]) else { return false }
        set(src: src, name: prettify(e.name), detail: [GROUP_LABEL[e.group] ?? e.group, prettify(e.songName), e.key].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
            data: e.data, from: e.start, count: e.count)
        return true
    }

    /// Audiodatei aus der Dateien-App: wird in die App kopiert, damit sie nach dem Neustart noch da ist
    func load(file url: URL) async {
        loading = true
        defer { loading = false }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let dir = Self.dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(url.lastPathComponent)
        do {
            if dest.path != url.path {
                // alte Dateien weg, es gibt immer nur einen Sound
                for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
                try FileManager.default.copyItem(at: url, to: dest)
            }
            guard try await openFile(dest) else { return tw.say("In der Datei ist kein hörbarer Ton.") }
            play(Self.ROOT)
        } catch {
            tw.say("Datei ließ sich nicht laden: " + error.localizedDescription)
        }
    }

    private func openFile(_ url: URL) async throws -> Bool {
        let r = try await Task.detached(priority: .userInitiated) { () throws -> (floats: [Float], sr: Double)? in
            let d = try AudioDecode.read(url)
            guard let f = Self.prepare(d.channels, sr: d.sr) else { return nil }
            return (f, d.sr)
        }.value
        guard let r else { return false }
        let sd = SampleData(floats: r.floats, sr: r.sr)
        let secs = Double(r.floats.count) / r.sr
        set(src: "file|" + url.lastPathComponent, name: url.deletingPathExtension().lastPathComponent,
            detail: String(format: "Eigene Datei · %.1f s", secs), data: sd, from: 0, count: r.floats.count)
        return true
    }

    /// Mono, Stille vorne weg, höchstens 20 s, normalisiert
    nonisolated private static func prepare(_ chans: [[Float]], sr: Double) -> [Float]? {
        guard let n0 = chans.first?.count, n0 > 0 else { return nil }
        var mono = [Float](repeating: 0, count: n0)
        let k = Float(chans.count)
        for c in chans { for i in 0..<n0 { mono[i] += c[i] / k } }
        let peak = mono.reduce(Float(0)) { max($0, abs($1)) }
        if peak < 1e-5 { return nil }
        var s = 0
        while s < n0 && abs(mono[s]) < peak * 0.01 { s += 1 }
        s = max(0, s - Int(sr * 0.002))
        let n = min(n0 - s, Int(sr * 20))
        let g = 0.89 / peak
        return (0..<n).map { mono[s + $0] * g }
    }

    private func set(src: String, name: String, detail: String, data: SampleData, from: Int, count: Int) {
        self.src = src; self.name = name; self.detail = detail
        self.data = data; self.from = from; self.count = count
        // 160 Spitzenwerte für die Wellenform
        let bins = 160, per = max(1, count / bins)
        peaks = data.samples.withUnsafeBufferPointer { p in
            (0..<bins).map { b in
                let a = from + b * per, e = min(from + count, a + per)
                var m: Int16 = 0
                if a < e { for i in a..<e { m = max(m, p[i] == .min ? .max : abs(p[i])) } }
                return Float(m) / 32767
            }
        }
        save()
    }

    /// Taktwerk meldet: Library geladen – gespeicherten Quellen-Sound wieder holen
    func libraryReady() {
        if data == nil, src.hasPrefix("sample|") { apply(src) }
    }

    // MARK: Spielen

    /// Halbtöne einer Taste gegenüber der Originalhöhe, mit Oktave und Transponieren
    func semis(_ key: Int) -> Double { Double(key - Self.ROOT + 12 * octave) + transpose + fine / 100 }

    func noteName(_ key: Int) -> String { Self.NAMES[key % 12] + "\(3 + octave + key / 12)" }

    func play(_ key: Int) {
        guard data != nil else { return tw.say("Erst einen Sound laden.") }
        voice(semis(key), group: 1000 + key) // jede Taste würgt nur sich selbst
    }

    /// Für die MIDI Machine: MIDI-Note spielen, C3 (60) in Originalhöhe. Ohne Sound passiert nichts.
    func playNote(_ note: Int, velocity: Double) {
        guard data != nil else { return }
        voice(Double(note - 60) + transpose + fine / 100, group: 2000 + note, velocity: velocity)
    }

    func releaseNote(_ note: Int) {
        if hold { AudioCore.shared.choke(2000 + note, at: AudioCore.shared.currentTime, tau: release / 1000 / 3) }
    }

    private func voice(_ semis: Double, group: Int, velocity: Double = 1) {
        guard let data else { return }
        let core = AudioCore.shared
        core.start()
        let g = level / 80
        let v = SampleVoice(data, from: from, count: count, gain: Float(0.9 * g * g * velocity), group: group)
        v.rate = pow(2, semis / 12)
        v.bend = bend
        v.attack = attack / 1000
        v.send = Float(send / 100)
        core.schedule(v, at: core.currentTime, chokes: group, tau: 0.01)
    }

    /// Klang zuerst, dann die Anzeige
    func press(_ key: Int) { play(key); down.insert(key) }

    func lift(_ key: Int) {
        if hold { AudioCore.shared.choke(1000 + key, at: AudioCore.shared.currentTime, tau: release / 1000 / 3) }
        down.remove(key)
    }

    // MARK: Speicher

    private static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Sampler", isDirectory: true)
    }

    /// Erst eine halbe Sekunde nach der letzten Änderung speichern, nicht bei jedem Drehen am Knopf
    private var saveTask: Task<Void, Never>? = nil
    private func save() {
        guard !restoring else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func flush() {
        saveTask?.cancel(); saveTask = nil
        let d = UserDefaults.standard
        d.set(["src": src, "transpose": transpose, "fine": fine, "octave": octave, "hold": hold, "attack": attack,
               "release": release, "level": level, "send": send, "bend": bendRange] as [String: Any], forKey: "sampler")
    }

    private func restore() {
        guard let m = UserDefaults.standard.dictionary(forKey: "sampler") else { return }
        restoring = true
        defer { restoring = false }
        transpose = m["transpose"] as? Double ?? 0; fine = m["fine"] as? Double ?? 0
        octave = m["octave"] as? Int ?? 0; hold = m["hold"] as? Bool ?? true
        attack = m["attack"] as? Double ?? 0; release = m["release"] as? Double ?? 250
        level = m["level"] as? Double ?? 80; send = m["send"] as? Double ?? 25
        bendRange = m["bend"] as? Int ?? 2
        src = m["src"] as? String ?? ""
        if src.hasPrefix("file|") {
            let url = Self.dir.appendingPathComponent(String(src.dropFirst(5)))
            Task { if (try? await openFile(url)) != true { src = "" } }
        }
    }
}
