import Foundation
import Observation
import QuartzCore

/// Pad Machine: 16 Pads, live spielen und in ein Pattern mit 16 Steps einspielen.
/// Klang kommt über Taktwerk (dieselben Quellen und Synth-Stimmen), der Takt läuft eigenständig.
@Observable @MainActor
final class PadMachine {
    struct Pad: Codable, Equatable {
        var name: String
        var src: String      // wie bei eigenen Reihen: "sample|gruppe|name" oder "synth|id"
        var level: Double    // 0 … 100, 80 = 0 dB
        var mute: Bool
    }
    private struct Doc: Codable { var bpm: Int; var swing: Double; var metronome: Bool; var pads: [Pad]; var steps: [[Double]]; var mode: String? }

    static let COUNT = 16
    /// Was die Pads beim ersten Start oder beim Füllen aus einem Kit bekommen
    static let LAYOUT: [(group: String, name: String)] = [
        ("kick", "Kick"), ("snare", "Snare"), ("clap", "Clap"), ("hat", "Hat"),
        ("open", "Open Hat"), ("perc", "Perc 1"), ("perc", "Perc 2"), ("cymbal", "Becken"),
        ("bass", "Bass 1"), ("bass", "Bass 2"), ("chords", "Akkord 1"), ("chords", "Akkord 2"),
        ("keys", "Keys"), ("pads", "Fläche"), ("vocals", "Vocal"), ("fx", "FX"),
    ]

    unowned let tw: Taktwerk
    var pads: [Pad]
    var steps: [[Double]]
    var bpm = 96
    var swing = 0.0
    var metronome = false
    /// 16 Steps (1 Takt), 32 Steps über 2 Takte oder 32 Steps in 32teln
    private(set) var mode: StepMode = .s16
    var stepCount: Int { mode.count }
    var recording = false
    var playing = false
    var selected = 0
    /// Step, der gerade zu hören ist (-1 = steht)
    var head = -1
    /// Leuchten pro Pad: jedes Pad beobachtet nur sein eigenes, damit nicht alle 16 neu gezeichnet werden
    let lights = (0..<16).map { _ in PadLight() }

    /// Noch nie selbst belegt: beim Laden der Library automatisch aus dem Kit füllen
    private var fresh = true
    private var timer: Timer? = nil
    private var nextTime = 0.0
    private var step = 0
    private var stepTimes: [(time: Double, step: Int)] = []
    private var litUntil = [Double](repeating: 0, count: COUNT)
    private var taps: [Double] = []
    private var core: AudioCore { .shared }

    init(_ tw: Taktwerk) {
        self.tw = tw
        pads = Self.LAYOUT.map { Pad(name: $0.name, src: "synth|" + (SYNTH_FOR_GROUP[$0.group] ?? "perc"), level: 80, mute: false) }
        steps = Array(repeating: Array(repeating: 0, count: 16), count: Self.COUNT)
        load()
    }

    // MARK: Pads

    /// Alle Pads neu belegen: Drums aus dem Kit, Sounds passend dazu
    func fill(kit: String, keep: Bool = true) {
        var used = Set<String>()
        pads = Self.LAYOUT.enumerated().map { i, l in
            let old = pads[i]
            guard let lib = tw.library, kit != "synth" else {
                return Pad(name: l.name, src: "synth|" + (SYNTH_FOR_GROUP[l.group] ?? "perc"), level: old.level, mute: false)
            }
            let all = lib.entries(l.group)
            let mine = all.filter { $0.song == kit }
            let pool = mine.isEmpty ? all : mine
            guard !pool.isEmpty else {
                return Pad(name: l.name, src: "synth|" + (SYNTH_FOR_GROUP[l.group] ?? "perc"), level: old.level, mute: false)
            }
            // gleiche Gruppe zweimal (Perc 1 und 2): nicht denselben Sound nehmen
            let e = pool.first { !used.contains(l.group + "|" + $0.name) } ?? pool[0]
            used.insert(l.group + "|" + e.name)
            let src = "sample|\(l.group)|\(e.name)"
            return Pad(name: Self.label(src), src: src, level: old.level, mute: false)
        }
        if keep { touched() }
    }

    /// Taktwerk meldet: Library ist (neu) geladen
    func libraryReady() {
        if fresh && tw.library != nil { fill(kit: tw.kit, keep: false) }
    }

    func setSound(_ i: Int, _ src: String) {
        let old = pads[i]
        pads[i].src = src
        // Standardname durch den Sound ersetzen, eigene Namen bleiben
        if Self.LAYOUT.contains(where: { $0.name == old.name }) || old.name == Self.label(old.src) { pads[i].name = Self.label(src) }
        touched()
        hit(i)
    }
    static func label(_ src: String) -> String { String(prettify(Taktwerk.soundLabel(src)).prefix(14)) }
    func rename(_ i: Int, _ name: String) { pads[i].name = String(name.prefix(14)); touched() }
    func setLevel(_ i: Int, _ v: Double) { pads[i].level = clamp(v, 0, 100); touched() }
    func toggleMute(_ i: Int) { pads[i].mute.toggle(); touched() }

    // MARK: Spielen

    /// Pad angeschlagen: sofort spielen, bei laufender Aufnahme auf den nächsten Step setzen
    func hit(_ i: Int, velocity: Double = 0.9) {
        // Klang zuerst, dann erst Zustand, der neu gezeichnet wird
        if !playing { core.start() }
        play(i, core.currentTime, velocity)
        if selected != i { selected = i }
        guard playing && recording, let s = nearestStep(), steps[i][s] != velocity else { return }
        steps[i][s] = velocity
        touched()
    }

    private func play(_ i: Int, _ t: Double, _ v: Double) {
        let p = pads[i]
        let g = p.level / 80
        tw.playSource(p.src, t, v * g * g)
    }

    /// Der Step, dessen Zeit dem Gehörten am nächsten liegt
    private func nearestStep() -> Int? {
        let now = core.hearTime
        return stepTimes.min { abs($0.time - now) < abs($1.time - now) }?.step
    }

    func toggleStep(_ i: Int, _ s: Int) {
        steps[i][s] = steps[i][s] > 0 ? 0 : 0.85
        touched()
    }
    func clearPad(_ i: Int) { steps[i] = zeros(stepCount); touched() }
    func clearAll() { steps = Array(repeating: zeros(stepCount), count: Self.COUNT); touched() }

    /// Step-Modus wechseln: das Pattern wird umgerechnet (16 → 2 Takte wiederholt den Takt, 16 → 32tel legt jeden Schlag auf den geraden Platz)
    func setMode(_ m: StepMode) {
        guard m != mode else { return }
        steps = steps.map { resample($0, from: mode, to: m) }
        mode = m
        step %= m.count
        stepTimes = []
        touched()
    }
    var isEmpty: Bool { !steps.contains { $0.contains { $0 > 0 } } }

    func setBpm(_ v: Int) { bpm = clamp(v, 60, 190); touched() }
    func setSwing(_ v: Double) { swing = clamp(v, 0, 100); touched() }
    func toggleMetronome() { metronome.toggle(); touched() }

    func tap() {
        let now = CACurrentMediaTime()
        if let last = taps.last, now - last > 2 { taps.removeAll() }
        taps.append(now)
        if taps.count > 6 { taps.removeFirst() }
        guard taps.count >= 2 else { return }
        let iv = zip(taps.dropFirst(), taps).map { $0 - $1 }
        setBpm(Int((60 / (iv.reduce(0, +) / Double(iv.count))).rounded()))
    }

    // MARK: Sequencer

    func toggle() { playing ? stop() : start() }

    func toggleRecord() {
        recording.toggle()
        if recording && !playing { start() }
    }

    func start() {
        if tw.playing { tw.stop() }
        core.start(); tw.applyFX()
        playing = true; step = 0; stepTimes = []
        nextTime = core.currentTime + 0.06
        let t = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    func stop() {
        guard playing else { return }
        playing = false; recording = false
        timer?.invalidate(); timer = nil
        head = -1; stepTimes = []
        for l in lights where l.on { l.on = false }
        core.stopAll()
    }

    private var stepDur: Double { 60 / Double(bpm) * mode.beats }

    private func tick() {
        let ahead = 0.15
        while nextTime < core.currentTime + ahead {
            let sd = stepDur
            // Swing auf den 16teln, auch bei 32teln
            let pos16 = mode == .fine ? step / 2 : step
            let t0 = nextTime + (pos16 % 2 == 1 ? swing / 100 * 0.33 * sd * Double(mode.perBeat) / 4 : 0)
            let tt = max(core.currentTime, t0)
            for i in 0..<Self.COUNT where steps[i][step] > 0 && !pads[i].mute {
                play(i, tt, steps[i][step])
            }
            if metronome && step % mode.perBeat == 0 { tw.playSource("synth|rim", tt, step % (mode.perBeat * 4) == 0 ? 0.55 : 0.3) }
            stepTimes.append((t0, step))
            if stepTimes.count > 24 { stepTimes.removeFirst() }
            nextTime += sd
            step = (step + 1) % stepCount
        }
        // Anzeige: was gerade aus dem Lautsprecher kommt
        let now = core.hearTime
        if let cur = stepTimes.last(where: { $0.time <= now }), cur.step != head {
            head = cur.step
            for i in 0..<Self.COUNT where steps[i][cur.step] > 0 && !pads[i].mute { litUntil[i] = now + 0.11 }
        }
        for i in 0..<Self.COUNT {
            let on = litUntil[i] > now
            if lights[i].on != on { lights[i].on = on }
        }
    }

    // MARK: Speicher

    private var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("padmachine.json")
    }

    private func touched() { fresh = false; save() }

    /// Gespeichert wird erst eine halbe Sekunde nach der letzten Änderung und nicht auf dem Hauptthread,
    /// damit Aufnehmen und Regler nicht ruckeln
    private var saveTask: Task<Void, Never>? = nil
    private func save() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Sofort speichern (beim Wechsel in den Hintergrund)
    func flush() {
        saveTask?.cancel(); saveTask = nil
        guard let data = try? JSONEncoder().encode(Doc(bpm: bpm, swing: swing, metronome: metronome, pads: pads, steps: steps, mode: mode.rawValue)) else { return }
        let url = url
        Task.detached(priority: .utility) { try? data.write(to: url, options: .atomic) }
    }

    private func load() {
        guard let data = try? Data(contentsOf: url), let d = try? JSONDecoder().decode(Doc.self, from: data),
              d.pads.count == Self.COUNT, d.steps.count == Self.COUNT else { return }
        let m = d.mode.flatMap(StepMode.init(rawValue:)) ?? .s16
        guard d.steps.allSatisfy({ $0.count == m.count }) else { return }
        mode = m
        bpm = clamp(d.bpm, 60, 190); swing = clamp(d.swing, 0, 100); metronome = d.metronome
        pads = d.pads; steps = d.steps
        fresh = false
    }
}

/// Leuchten eines einzelnen Pads
@Observable @MainActor
final class PadLight { var on = false }
