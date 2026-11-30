import CoreAudioKit
import SwiftUI

/// MIDI Machine: links Pitch- und Mod-Rad, in der Mitte Pads oder Tasten, rechts Kanal, Anschlag und Regler
struct MidiMachineView: View {
    @Environment(Taktwerk.self) private var tw
    @Environment(\.scenePhase) private var phase
    @State private var connecting = false

    var body: some View {
        let mm = tw.midi!
        VStack(spacing: 0) {
            MidiTopBar(mm: mm, connecting: $connecting).frame(height: 72)
            Divider().overlay(Color.line)
            HStack(spacing: 16) {
                HStack(spacing: 10) {
                    Wheel(label: "PITCH", value: mm.bend, bipolar: true) { mm.setBend($0) }
                    Wheel(label: "MOD", value: mm.mod, bipolar: false) { mm.setMod($0) }
                }
                .frame(width: 130)
                Group {
                    if mm.layout == .pads { MidiPads(mm: mm) } else { MidiKeysArea(mm: mm) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                MidiSettings(mm: mm).frame(width: 300)
            }
            .padding(18)
        }
        .background(Color.body.ignoresSafeArea())
        .instrumentScreen(tw)
        .onAppear { MidiLink.shared.setup() }
        .onDisappear { mm.releaseAll() }
        .onChange(of: phase) { _, p in if p != .active { mm.releaseAll() } }
        .sheet(isPresented: $connecting) { ConnectSheet() }
    }
}

// MARK: - Kopfzeile

private struct MidiTopBar: View {
    @Environment(Taktwerk.self) private var tw
    let mm: MidiMachine
    @Binding var connecting: Bool

    var body: some View {
        HStack(spacing: 14) {
            Button { tw.screen = .home } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.muted)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("MIDI").foregroundStyle(Color.ink)
                        Text("MACHINE").foregroundStyle(Color.pFill)
                    }
                    .font(.display(13)).tracking(0.6)
                }
                .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zum Home-Bildschirm")
            Picker("Spielfläche", selection: Binding(get: { mm.layout }, set: { mm.layout = $0 })) {
                Text("Pads").tag(MidiMachine.Layout.pads)
                Text("Tasten").tag(MidiMachine.Layout.keys)
            }
            .pickerStyle(.segmented).frame(width: 200)
            LinkStatus(mm: mm)
            Button { connecting = true } label: { Label("Verbinden", systemImage: "cable.connector") }
                .buttonStyle(PanelButtonStyle(kind: MidiLink.shared.hasReceiver ? .normal : .primary))
            Button { mm.panic() } label: { Label("Alle Noten aus", systemImage: "exclamationmark.octagon") }
                .buttonStyle(PanelButtonStyle(kind: .danger))
        }
        .padding(.horizontal, 18)
    }
}

/// Wohin gerade gesendet wird und was zuletzt rausging
private struct LinkStatus: View {
    let mm: MidiMachine
    var body: some View {
        let link = MidiLink.shared
        let to = link.connected.map { $0 + " (WLAN)" } + link.others
        HStack(spacing: 10) {
            Circle().fill(to.isEmpty ? Color.dim : Color.pV).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(to.isEmpty ? "Kein Empfänger verbunden" : "Sendet an " + to.joined(separator: ", "))
                    .font(.ui(12)).foregroundStyle(to.isEmpty ? Color.muted : Color.ink).lineLimit(1)
                MonitorLine(monitor: mm.monitor)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.lcdBg))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.line))
    }
}

private struct MonitorLine: View {
    let monitor: MidiMonitor
    var body: some View {
        Text(monitor.last).font(.mono(11)).foregroundStyle(Color.amber).lineLimit(1)
    }
}

// MARK: - Pads

private struct MidiPads: View {
    let mm: MidiMachine
    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height), gap: CGFloat = 10
            let cell = (side - gap * 3) / 4
            VStack(spacing: gap) {
                ForEach(0..<4, id: \.self) { r in
                    HStack(spacing: gap) {
                        ForEach(0..<4, id: \.self) { c in
                            // unten links Pad 1, oben rechts Pad 16
                            MidiPad(mm: mm, index: (3 - r) * 4 + c, height: cell).frame(width: cell, height: cell)
                        }
                    }
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct MidiPad: View {
    static let ROW_HEX: [UInt32] = [0xff7a59, 0xffb547, 0x4fd1a5, 0xc58cff]
    let mm: MidiMachine
    let index: Int
    let height: CGFloat
    @State private var down = false

    var body: some View {
        let hex = Self.ROW_HEX[index / 4]
        let note = MidiMachine.PAD_NOTES[index]
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14).fill(down ? mix(hex, 0x1e222b, 0.75) : mix(hex, 0x1e222b, 0.1))
            RoundedRectangle(cornerRadius: 14).stroke(Color(hex: 0x303744))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("\(index + 1)").font(.mono(10, .semibold))
                    Spacer()
                    Text(MidiMachine.noteName(note)).font(.mono(10, .semibold))
                }
                .foregroundStyle(down ? Color.dark : Color(hex: hex))
                Spacer(minLength: 0)
                Text(MidiMachine.PAD_NAMES[index]).font(.ui(13)).foregroundStyle(down ? Color.dark : Color.ink).lineLimit(1).minimumScaleFactor(0.7)
                if mm.padChannels {
                    Text("Kanal \(index + 1)").font(.mono(9)).foregroundStyle(down ? Color.dark : Color.muted)
                }
            }
            .padding(10)
        }
        .scaleEffect(down ? 0.97 : 1)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard !down else { return }
                    down = true
                    mm.padDown(index, pos: 1 - Double(v.startLocation.y / max(1, height)))
                }
                .onEnded { _ in down = false; mm.padUp(index) }
        )
        .animation(.easeOut(duration: 0.06), value: down)
        .accessibilityElement()
        .accessibilityLabel("Pad \(index + 1): \(MidiMachine.PAD_NAMES[index]), \(MidiMachine.noteName(note))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { mm.padDown(index, pos: 0.8); mm.padUp(index) }
    }
}

// MARK: - Tasten

private struct MidiKeysArea: View {
    let mm: MidiMachine
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Button { mm.octave = max(-3, mm.octave - 1) } label: { Image(systemName: "minus") }
                    .buttonStyle(PanelButtonStyle(height: 40)).disabled(mm.octave <= -3).accessibilityLabel("Oktave tiefer")
                VStack(spacing: 2) {
                    Text("Oktave " + (mm.octave == 0 ? "0" : String(format: "%+d", mm.octave))).font(.mono(13, .semibold)).foregroundStyle(Color.ink)
                    Text(MidiMachine.noteName(mm.keyBase) + " bis " + MidiMachine.noteName(min(127, mm.keyBase + 24)))
                        .font(.mono(11)).foregroundStyle(Color.muted)
                }
                .frame(width: 150)
                Button { mm.octave = min(3, mm.octave + 1) } label: { Image(systemName: "plus") }
                    .buttonStyle(PanelButtonStyle(height: 40)).disabled(mm.octave >= 3).accessibilityLabel("Oktave höher")
                Spacer(minLength: 0)
                SustainButton(mm: mm).frame(width: 150)
            }
            MidiKeyboard(mm: mm)
        }
    }
}

private struct MidiKeyboard: View {
    let mm: MidiMachine
    private static func black(_ k: Int) -> Bool { [1, 3, 6, 8, 10].contains(k % 12) }
    private static let whites = (0..<MidiMachine.KEYS).filter { !black($0) }

    var body: some View {
        GeometryReader { g in
            let ww = g.size.width / CGFloat(Self.whites.count)
            let bw = ww * 0.62, bh = g.size.height * 0.6
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(Self.whites, id: \.self) { k in
                        MidiKey(mm: mm, key: k, black: false, height: g.size.height).frame(width: ww, height: g.size.height)
                    }
                }
                ForEach(0..<MidiMachine.KEYS, id: \.self) { k in
                    if Self.black(k) {
                        let left = CGFloat(Self.whites.firstIndex(of: k - 1)! + 1) * ww
                        MidiKey(mm: mm, key: k, black: true, height: bh).frame(width: bw, height: bh).offset(x: left - bw / 2)
                    }
                }
            }
        }
    }
}

private struct MidiKey: View {
    let mm: MidiMachine
    let key: Int
    let black: Bool
    let height: CGFloat
    @State private var pressed = false

    var body: some View {
        let n = mm.keyBase + key
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: black ? 5 : 7)
                .fill(black ? (pressed ? Color(hex: 0x6b4f8a) : Color(hex: 0x15181e)) : (pressed ? Color.pFill : Color(hex: 0xe6e8ee)))
                .overlay(RoundedRectangle(cornerRadius: black ? 5 : 7).stroke(Color(hex: black ? 0x000000 : 0x9aa1ad), lineWidth: 1))
                .padding(.horizontal, black ? 0 : 1.5)
            if !black && n % 12 == 0 {
                Text(MidiMachine.noteName(n)).font(.mono(10, n == 60 ? .bold : .regular))
                    .foregroundStyle(n == 60 ? Color(hex: 0x7a3fb0) : Color(hex: 0x6b7280)).padding(.bottom, 10)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard !pressed else { return }
                pressed = true
                mm.keyDown(key, pos: Double(v.startLocation.y / max(1, height)))
            }
            .onEnded { _ in pressed = false; mm.keyUp(key) })
        .accessibilityElement()
        .accessibilityLabel("Taste " + MidiMachine.noteName(n))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { mm.keyDown(key, pos: 0.8); mm.keyUp(key) }
    }
}

/// Sustain: klingt, solange der Knopf gedrückt ist
private struct SustainButton: View {
    let mm: MidiMachine
    var body: some View {
        Text("SUSTAIN").font(.mono(12, .semibold)).tracking(1.2)
            .foregroundStyle(mm.sustain ? Color.dark : Color.ink)
            .frame(maxWidth: .infinity).frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 10).fill(mm.sustain ? Color.pFill : Color.panel))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.line))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !mm.sustain { mm.setSustain(true) } }
                .onEnded { _ in mm.setSustain(false) })
            .accessibilityElement()
            .accessibilityLabel("Sustain, gedrückt halten")
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Räder

/// Pitch-Rad (springt zurück, −1 … +1) oder Mod-Rad (bleibt stehen, 0 … 1)
private struct Wheel: View {
    let label: String
    let value: Double
    let bipolar: Bool
    let set: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            let h = g.size.height - 30
            let pos = bipolar ? (1 - value) / 2 : 1 - value
            ZStack(alignment: .top) {
                Capsule().fill(Color.lcdBg).overlay(Capsule().stroke(Color.line))
                if bipolar { Rectangle().fill(Color.line).frame(height: 1).offset(y: h / 2 + 15) }
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [Color(hex: 0x3a414e), Color(hex: 0x262b35)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(value == 0 ? Color(hex: 0x4a5262) : Color.pFill, lineWidth: 1.5))
                    .frame(width: g.size.width - 12, height: 30)
                    .offset(y: CGFloat(pos) * h)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let p = Double(clamp((v.location.y - 15) / h, 0, 1))
                    set(bipolar ? 1 - p * 2 : 1 - p)
                }
                .onEnded { _ in if bipolar { set(0) } })
            .accessibilityElement()
            .accessibilityLabel(bipolar ? "Pitch-Rad" : "Modulationsrad")
            .accessibilityValue("\(Int((value * (bipolar ? 100 : 127)).rounded()))")
            .accessibilityAdjustableAction { d in set(clamp(value + (d == .increment ? 0.1 : -0.1), bipolar ? -1 : 0, 1)) }
        }
        .overlay(alignment: .bottom) {
            Text(label).font(.mono(9)).tracking(1.2).foregroundStyle(Color.dim).offset(y: 16)
        }
        .padding(.bottom, 16)
    }
}

// MARK: - Rechte Spalte

private struct MidiSettings: View {
    @Environment(Taktwerk.self) private var tw
    let mm: MidiMachine

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("MIDI-Kanal")
                HStack(spacing: 8) {
                    Button { mm.channel = max(0, mm.channel - 1) } label: { Image(systemName: "minus") }
                        .buttonStyle(PanelButtonStyle(height: 36)).disabled(mm.channel == 0).accessibilityLabel("Kanal runter")
                    Text("Kanal \(mm.channel + 1)").font(.mono(13, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity)
                    Button { mm.channel = min(15, mm.channel + 1) } label: { Image(systemName: "plus") }
                        .buttonStyle(PanelButtonStyle(height: 36)).disabled(mm.channel == 15).accessibilityLabel("Kanal hoch")
                }
                if mm.layout == .pads {
                    Toggle(isOn: Binding(get: { mm.padChannels }, set: { mm.padChannels = $0 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Jedes Pad eigener Kanal").font(.ui(13)).foregroundStyle(Color.ink)
                            Text("Pad 1 auf Kanal 1 bis Pad 16 auf Kanal 16. In Logic wird so jedes Instrument eine eigene Spur.")
                                .font(.ui(11, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Color.pFill)
                }

                SectionLabel("Anschlag").padding(.top, 6)
                Toggle(isOn: Binding(get: { mm.dynamic }, set: { mm.dynamic = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nach Tippstelle").font(.ui(13)).foregroundStyle(Color.ink)
                        Text(mm.layout == .pads ? "Weiter oben auf dem Pad tippen = lauter." : "Weiter unten auf der Taste tippen = lauter.")
                            .font(.ui(11, .regular)).foregroundStyle(Color.muted)
                    }
                }
                .tint(Color.pFill)
                if !mm.dynamic {
                    HStack {
                        Text("Fest").font(.ui(12)).foregroundStyle(Color.muted)
                        Slider(value: Binding(get: { mm.velocity }, set: { mm.velocity = $0.rounded() }), in: 1...127).tint(Color.pFill)
                        Text("\(Int(mm.velocity))").font(.mono(12)).foregroundStyle(Color.ink).frame(width: 30)
                    }
                }

                SectionLabel("Regler").padding(.top, 6)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(0..<MidiMachine.KNOBS.count, id: \.self) { i in
                        Knob(name: MidiMachine.KNOBS[i].name,
                             value: Binding(get: { mm.knobs[i] / 127 * 100 }, set: { mm.setKnob(i, $0 / 100 * 127) }),
                             display: { "CC \(MidiMachine.KNOBS[i].cc) · \(Int(($0 / 100 * 127).rounded()))" })
                    }
                }
                if mm.layout == .pads { SustainButton(mm: mm).padding(.top, 4) }

                SectionLabel("Klang am iPad").padding(.top, 6)
                Toggle(isOn: Binding(get: { mm.local }, set: { mm.local = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auch hier hören").font(.ui(13)).foregroundStyle(Color.ink)
                        Text(localDetail).font(.ui(11, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Color.pFill)
            }
            .padding(14)
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line))
    }

    private var localDetail: String {
        if mm.layout == .pads { return "Die Pads spielen das aktuelle Kit. Aus lassen, wenn Logic den Klang macht." }
        return tw.sampler.data == nil ? "Die Tasten spielen den Sound aus dem Sampler. Dort ist noch keiner geladen."
            : "Die Tasten spielen „\(tw.sampler.name)“ aus dem Sampler."
    }
}

// MARK: - Verbinden

private struct ConnectSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var bluetooth = false

    var body: some View {
        let link = MidiLink.shared
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    block("WLAN", icon: "wifi", lines: [
                        "Am Mac: Audio-MIDI-Setup öffnen → Fenster → MIDI-Studio einblenden → Doppelklick auf „Netzwerk“.",
                        "Unter „Meine Sitzungen“ mit + eine Sitzung anlegen und das Häkchen setzen. Mac und iPad im selben WLAN.",
                        "Dann erscheint der Mac hier unten. „Verbinden“ antippen. Das iPad heißt dort „\(link.sessionName)“.",
                    ]) {
                        VStack(spacing: 8) {
                            ForEach(link.connected, id: \.self) { n in
                                row(n, detail: "Verbunden", on: true) { Button("Trennen") { link.disconnect(n) }.buttonStyle(PanelButtonStyle(kind: .danger, height: 34)) }
                            }
                            ForEach(link.found, id: \.self) { n in
                                row(n, detail: "Im WLAN gefunden", on: false) { Button("Verbinden") { link.connect(n) }.buttonStyle(PanelButtonStyle(kind: .primary, height: 34)) }
                            }
                            if link.connected.isEmpty && link.found.isEmpty {
                                Text("Noch kein Mac mit eingeschalteter Sitzung gefunden.").font(.ui(12, .regular)).foregroundStyle(Color.dim)
                            }
                        }
                    }
                    block("Bluetooth", icon: "dot.radiowaves.left.and.right", lines: [
                        "Hier „Per Bluetooth anbieten“ antippen und das Fenster offen lassen.",
                        "Am Mac: Audio-MIDI-Setup → MIDI-Studio → Bluetooth-Symbol → beim iPad „Verbinden“.",
                        "Etwas mehr Verzögerung als WLAN oder Kabel.",
                    ]) {
                        Button { bluetooth = true } label: { Label("Per Bluetooth anbieten", systemImage: "dot.radiowaves.left.and.right") }
                            .buttonStyle(PanelButtonStyle(kind: .primary))
                    }
                    block("Kabel", icon: "cable.connector", lines: [
                        "iPad per USB an den Mac. Am Mac: Audio-MIDI-Setup → Fenster → Audiofenster einblenden.",
                        "Bietet der Mac beim iPad „Aktivieren“ an, das antippen. Taktwerk sendet dann auch über das Kabel.",
                        "Steckt ein USB-MIDI-Gerät am iPad, bekommt es die Noten ebenfalls.",
                    ]) { EmptyView() }
                    block("In Logic Pro", icon: "music.note.list", lines: [
                        "Neue Spur für Software-Instrumente anlegen, für die Pads am besten mit Drum Machine Designer oder Drum Kit Designer.",
                        "Spur scharf schalten und spielen – Logic hört auf alle MIDI-Eingänge. Aufnahme wie mit einem Keyboard.",
                        "Jedes Pad auf eigener Spur: in der MIDI Machine „Jedes Pad eigener Kanal“ einschalten, in Logic mehrere Spuren scharf schalten und je Spur den Kanal wählen.",
                    ]) { EmptyView() }
                    if !link.others.isEmpty {
                        Text("Weitere Empfänger: " + link.others.joined(separator: ", ")).font(.ui(12, .regular)).foregroundStyle(Color.muted)
                    }
                }
                .padding(22)
            }
            .background(Color.body)
            .navigationTitle("Mit dem Mac verbinden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .sheet(isPresented: $bluetooth) { BluetoothAdvertiser().ignoresSafeArea() }
        }
        .onAppear { link.refresh() }
    }

    private func block<C: View>(_ title: String, icon: String, lines: [String], @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.display(17)).foregroundStyle(Color.ink)
            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1).").font(.mono(11)).foregroundStyle(Color.dim)
                    Text(l).font(.ui(13, .regular)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line))
    }

    private func row<B: View>(_ name: String, detail: String, on: Bool, @ViewBuilder button: () -> B) -> some View {
        HStack(spacing: 10) {
            Circle().fill(on ? Color.pV : Color.dim).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.ui(14)).foregroundStyle(Color.ink)
                Text(detail).font(.ui(11, .regular)).foregroundStyle(Color.muted)
            }
            Spacer()
            button()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.lcdBg))
    }
}

/// Apples Fenster, mit dem sich das iPad als Bluetooth-MIDI-Gerät anbietet
private struct BluetoothAdvertiser: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: CABTMIDILocalPeripheralViewController())
    }
    func updateUIViewController(_ vc: UINavigationController, context: Context) {}
}
