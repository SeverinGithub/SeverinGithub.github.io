import Foundation
import Observation

/// MIDI Machine: das iPad als MIDI-Controller für Logic Pro und andere Programme.
/// 16 Pads (Drum-Noten C1 bis D#2) oder 25 Tasten, dazu Pitch-Bend, Modulation, Sustain und vier Regler.
/// Alles geht sofort raus, ohne Vorlauf.
@Observable @MainActor
final class MidiMachine {
    enum Layout: String { case pads, keys }

    /// Pads von unten links nach oben rechts: Noten 36 … 51 wie im Drum Machine Designer und General MIDI
    static let PAD_NOTES = Array(36...51)
    static let PAD_NAMES = ["Kick", "Side Stick", "Snare", "Clap", "Snare 2", "Tom tief", "Hat zu", "Tom tief 2",
                            "Hat Pedal", "Tom mittel", "Hat offen", "Tom mittel 2", "Tom hoch", "Crash", "Tom hoch 2", "Ride"]
    /// Klang am iPad für jedes Pad
    private static let PAD_GROUPS = ["kick", "snare", "snare", "clap", "snare", "perc", "hat", "perc",
                                     "hat", "perc", "open", "perc", "perc", "cymbal", "perc", "cymbal"]
    /// Die vier Regler: Name und Controller-Nummer
    static let KNOBS: [(name: String, cc: Int)] = [("Cutoff", 74), ("Resonanz", 71), ("Attack", 73), ("Release", 72)]
    static let KEYS = 25
    static let NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    unowned let tw: Taktwerk
    let link = MidiLink.shared
    /// Letzte gesendete Nachricht – eigenes Objekt, damit ein Anschlag nicht den ganzen Bildschirm neu zeichnet
    let monitor = MidiMonitor()

    var layout: Layout = .pads { didSet { save() } }
    /// Kanal 0 … 15 (angezeigt 1 … 16)
    var channel = 0 { didSet { save() } }
    /// Jedes Pad auf eigenem Kanal (Pad 1 → Kanal 1 …), für eine Spur pro Instrument in Logic
    var padChannels = false { didSet { save() } }
    /// Tastatur verschieben: −3 … +3 Oktaven, 0 = C2 bis C4 (Logic-Zählung, 60 = C3)
    var octave = 0 { didSet { save() } }
    /// Anschlagstärke nach Tippstelle, sonst fest
    var dynamic = true { didSet { save() } }
    var velocity = 100.0 { didSet { save() } }
    /// Auch am iPad hören: Pads mit dem Kit, Tasten mit dem Sound aus dem Sampler
    var local = false { didSet { save() } }

    var knobs: [Double] = [64, 0, 0, 64]
    var mod = 0.0
    var bend = 0.0
    var sustain = false

    /// Gehaltene Noten pro Taste/Pad: (Kanal, Note), damit Note-Off immer zur Note-On passt
    @ObservationIgnored private var held: [Int: (ch: Int, note: Int)] = [:]
    @ObservationIgnored private var localSrc: [String] = []
    @ObservationIgnored private var localKit = ""
    @ObservationIgnored private var restoring = false

    init(_ tw: Taktwerk) {
        self.tw = tw
        restore()
    }

    // MARK: Noten

    var keyBase: Int { 48 + 12 * octave }

    static func noteName(_ n: Int) -> String { NAMES[n % 12] + "\(n / 12 - 2)" }

    func padChannel(_ i: Int) -> Int { padChannels ? i : channel }

    /// Pad i (0 … 15) gedrückt, `pos` 0 … 1 = wie weit oben getippt (oben lauter)
    func padDown(_ i: Int, pos: Double) {
        let v = vel(pos), ch = padChannel(i), n = Self.PAD_NOTES[i]
        release(id: i)
        link.noteOn(ch, n, v)
        held[i] = (ch, n)
        if local { playPad(i, v) }
        monitor.show("Note an  \(Self.noteName(n))  ·  Vel \(v)  ·  Kanal \(ch + 1)")
    }

    func padUp(_ i: Int) { release(id: i) }

    /// Taste k (0 … 24) gedrückt, `pos` 0 … 1 = wie weit unten getippt (unten lauter)
    func keyDown(_ k: Int, pos: Double) {
        let id = 100 + k, v = vel(pos), n = clamp(keyBase + k, 0, 127)
        release(id: id)
        link.noteOn(channel, n, v)
        held[id] = (channel, n)
        if local { tw.sampler.playNote(n, velocity: Double(v) / 127) }
        monitor.show("Note an  \(Self.noteName(n))  ·  Vel \(v)  ·  Kanal \(channel + 1)")
    }

    func keyUp(_ k: Int) { release(id: 100 + k) }

    private func release(id: Int) {
        guard let h = held.removeValue(forKey: id) else { return }
        link.noteOff(h.ch, h.note)
        if local && id >= 100 { tw.sampler.releaseNote(h.note) }
    }

    /// Alles loslassen (beim Verlassen des Bildschirms oder Wechsel in den Hintergrund)
    func releaseAll() {
        for id in Array(held.keys) { release(id: id) }
        if sustain { setSustain(false) }
        if bend != 0 { setBend(0) }
    }

    func panic() {
        held.removeAll()
        sustain = false
        link.panic()
        monitor.show("Alle Noten aus")
    }

    private func vel(_ pos: Double) -> Int {
        dynamic ? clamp(Int((30 + clamp(pos, 0, 1) * 97).rounded()), 1, 127) : Int(velocity.rounded())
    }

    // MARK: Regler

    func setKnob(_ i: Int, _ v: Double) {
        let old = Int(knobs[i].rounded()), new = Int(clamp(v, 0, 127).rounded())
        knobs[i] = clamp(v, 0, 127)
        guard new != old else { return }
        link.cc(channel, Self.KNOBS[i].cc, new)
        monitor.show("CC \(Self.KNOBS[i].cc) \(Self.KNOBS[i].name)  ·  \(new)  ·  Kanal \(channel + 1)")
    }

    func setMod(_ v: Double) {
        let old = Int((mod * 127).rounded()), new = Int((clamp(v, 0, 1) * 127).rounded())
        mod = clamp(v, 0, 1)
        guard new != old else { return }
        link.cc(channel, 1, new)
        monitor.show("CC 1 Modulation  ·  \(new)  ·  Kanal \(channel + 1)")
    }

    func setBend(_ v: Double) {
        let old = Int((bend * 8191).rounded()), new = Int((clamp(v, -1, 1) * 8191).rounded())
        bend = clamp(v, -1, 1)
        guard new != old else { return }
        link.bend(channel, bend)
        monitor.show(String(format: "Pitch-Bend  %+d  ·  Kanal %d", new, channel + 1))
    }

    func setSustain(_ on: Bool) {
        sustain = on
        link.cc(channel, 64, on ? 127 : 0)
        monitor.show("Sustain \(on ? "an" : "aus")  ·  Kanal \(channel + 1)")
    }

    // MARK: Klang am iPad

    private func playPad(_ i: Int, _ v: Int) {
        if localSrc.isEmpty || localKit != tw.kit { buildLocal() }
        tw.playSource(localSrc[i], AudioCore.shared.currentTime, Double(v) / 127)
    }

    /// Pro Pad ein Sound aus dem aktuellen Kit, sonst der passende Synth-Klang
    private func buildLocal() {
        localKit = tw.kit
        var used = Set<String>()
        localSrc = Self.PAD_GROUPS.map { g in
            guard let lib = tw.library, tw.kit != "synth" else { return "synth|" + (SYNTH_FOR_GROUP[g] ?? "perc") }
            let all = lib.entries(g), mine = all.filter { $0.song == tw.kit }
            let pool = mine.isEmpty ? all : mine
            guard let e = pool.first(where: { !used.contains(g + "|" + $0.name) }) ?? pool.first else {
                return "synth|" + (SYNTH_FOR_GROUP[g] ?? "perc")
            }
            used.insert(g + "|" + e.name)
            return "sample|\(g)|\(e.name)"
        }
    }

    /// Library neu geladen: Klänge fürs iPad neu wählen
    func libraryReady() { localSrc = [] }

    // MARK: Speicher

    private func save() {
        guard !restoring else { return }
        UserDefaults.standard.set(["layout": layout.rawValue, "channel": channel, "padChannels": padChannels, "octave": octave,
                                   "dynamic": dynamic, "velocity": velocity, "local": local] as [String: Any], forKey: "midi")
    }

    private func restore() {
        guard let m = UserDefaults.standard.dictionary(forKey: "midi") else { return }
        restoring = true
        defer { restoring = false }
        layout = Layout(rawValue: m["layout"] as? String ?? "") ?? .pads
        channel = clamp(m["channel"] as? Int ?? 0, 0, 15)
        padChannels = m["padChannels"] as? Bool ?? false
        octave = clamp(m["octave"] as? Int ?? 0, -3, 3)
        dynamic = m["dynamic"] as? Bool ?? true
        velocity = m["velocity"] as? Double ?? 100
        local = m["local"] as? Bool ?? false
    }
}

/// Anzeige der zuletzt gesendeten MIDI-Nachricht
@Observable @MainActor
final class MidiMonitor {
    var last = "Noch nichts gesendet"
    var count = 0
    func show(_ s: String) { last = s; count &+= 1 }
}
