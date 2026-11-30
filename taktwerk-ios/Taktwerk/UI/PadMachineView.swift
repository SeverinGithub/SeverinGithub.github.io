import SwiftUI

/// Pad Machine: links 16 Pads zum Spielen, rechts das gewählte Pad und das Pattern
struct PadMachineView: View {
    @Environment(Taktwerk.self) private var tw
    /// Farbe je Reihe zu vier Pads
    static let ROW_HEX: [UInt32] = [0xff7a59, 0xffb547, 0x4fd1a5, 0xc58cff]
    static func hex(_ i: Int) -> UInt32 { ROW_HEX[(i / 4) % 4] }

    var body: some View {
        let pm = tw.pads!
        VStack(spacing: 0) {
            PadTopBar(pm: pm).frame(height: 72)
            Divider().overlay(Color.line)
            HStack(spacing: 0) {
                VStack(spacing: 14) {
                    PadGrid(pm: pm)
                    Text(hint(pm)).font(.ui(12, .regular)).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(18)
                .frame(width: 530)
                Divider().overlay(Color.line)
                VStack(spacing: 14) {
                    PadPanel(pm: pm)
                    PatternGrid(pm: pm)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
            .frame(maxHeight: .infinity)
        }
        .background(Color.body.ignoresSafeArea())
        .instrumentScreen(tw)
    }

    private func hint(_ pm: PadMachine) -> String {
        if pm.recording { return "Aufnahme läuft: Was du spielst, landet auf dem nächsten 16tel. Rec noch mal drücken zum Beenden." }
        if pm.playing { return "Pattern läuft. Rec drücken und mitspielen, oder rechts Steps antippen." }
        return "Pads antippen zum Spielen. Play startet das Pattern, Rec nimmt auf."
    }
}

// MARK: - Kopfzeile

private struct PadTopBar: View {
    @Environment(Taktwerk.self) private var tw
    let pm: PadMachine
    var body: some View {
        HStack(spacing: 14) {
            Button { tw.screen = .home } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.muted)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("PAD").foregroundStyle(Color.ink)
                        Text("MACHINE").foregroundStyle(Color.pB)
                    }
                    .font(.display(13)).tracking(0.6)
                }
                .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zum Home-Bildschirm")
            PlayButton(playing: pm.playing) { pm.toggle() }
            RecButton(on: pm.recording) { pm.toggleRecord() }
            TempoLCD(bpm: pm.bpm) { pm.setBpm($0) }
            TapButton { pm.tap() }.padding(.leading, -6)
            LCD {
                LCDField(label: "Swing", value: "\(Int(pm.swing.rounded()))", minWidth: 28)
                Slider(value: Binding(get: { pm.swing }, set: { pm.setSwing($0) }), in: 0...100)
                    .tint(Color.amber).frame(width: 100).accessibilityLabel("Swing")
            }
            Button { pm.toggleMetronome() } label: {
                Image(systemName: "metronome.fill").font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(pm.metronome ? Color.dark : Color.muted).frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10).fill(pm.metronome ? Color.amber : Color.panel))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.line))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(pm.metronome ? "Metronom aus" : "Metronom an")
            Spacer(minLength: 0)
            LatencyBadge()
            Menu {
                Button("Synth-Klänge") { pm.fill(kit: "synth") }
                if !tw.kits.isEmpty {
                    Section("Kits") { ForEach(tw.kits, id: \.id) { k in Button(k.name) { pm.fill(kit: k.id) } } }
                }
            } label: { SelectLabel(text: "Pads aus Kit füllen") }
            .frame(width: 200)
            StepLCD(pm: pm)
        }
        .padding(.horizontal, 18)
    }
}

/// Eigene kleine Ansicht, damit pro Step nicht die ganze Kopfzeile neu gezeichnet wird
private struct StepLCD: View {
    let pm: PadMachine
    var body: some View {
        LCD { LCDField(label: "Step", value: pm.head < 0 ? "--" : String(format: "%02d", pm.head + 1), minWidth: 26) }
    }
}

private struct RecButton: View {
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Circle().fill(on ? Color.white : Color.pBrk).frame(width: 12, height: 12)
                Text("REC").font(.mono(12, .semibold)).tracking(1)
            }
            .foregroundStyle(on ? Color.white : Color.ink)
            .frame(width: 78, height: 48)
            .background(RoundedRectangle(cornerRadius: 12).fill(on ? Color.pBrk : Color.panel))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Color.pBrk : Color.line))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Aufnahme beenden" : "Aufnahme starten")
    }
}

// MARK: - Pads

private struct PadGrid: View {
    let pm: PadMachine
    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(0..<4, id: \.self) { r in
                GridRow {
                    ForEach(0..<4, id: \.self) { c in
                        let i = r * 4 + c
                        PadKey(pm: pm, index: i)
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Ein Pad: schlägt schon beim Berühren an, mehrere Finger gleichzeitig gehen.
/// Liest nur sein eigenes Leuchten, damit ein Schlag nicht alle Pads neu zeichnet.
private struct PadKey: View {
    let pm: PadMachine
    let index: Int
    @State private var down = false

    private func hit() { pm.hit(index) }

    var body: some View {
        let hex = PadMachineView.hex(index)
        let pad = pm.pads[index]
        let selected = pm.selected == index
        let glow = down || pm.lights[index].on
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14)
                .fill(glow ? mix(hex, 0x1e222b, down ? 0.75 : 0.5) : mix(hex, 0x1e222b, 0.1))
            RoundedRectangle(cornerRadius: 14)
                .stroke(selected ? Color(hex: hex) : Color(hex: 0x303744), lineWidth: selected ? 2 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(index + 1)").font(.mono(10, .semibold)).foregroundStyle(glow ? Color.dark : Color(hex: hex))
                Spacer(minLength: 0)
                Text(pad.name).font(.ui(12)).foregroundStyle(glow ? Color.dark : Color.ink).lineLimit(2).minimumScaleFactor(0.8)
                if pad.mute { Text("STUMM").font(.mono(9, .semibold)).foregroundStyle(Color.pBrk) }
            }
            .padding(10)
        }
        .scaleEffect(down ? 0.97 : 1)
        .opacity(pad.mute ? 0.55 : 1)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !down { down = true; hit() } }
                .onEnded { _ in down = false }
        )
        .animation(.easeOut(duration: 0.06), value: down)
        .accessibilityElement()
        .accessibilityLabel("Pad \(index + 1): \(pad.name)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { hit() }
    }
}

// MARK: - Gewähltes Pad

private struct PadPanel: View {
    @Environment(Taktwerk.self) private var tw
    let pm: PadMachine
    @State private var name = ""
    @FocusState private var focus: Bool

    var body: some View {
        let i = pm.selected
        let pad = pm.pads[i]
        HStack(spacing: 12) {
            Text("\(i + 1)").font(.mono(13, .semibold)).foregroundStyle(Color.dark)
                .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: PadMachineView.hex(i))))
            TextField("Name", text: $name)
                .font(.ui(14)).foregroundStyle(Color.ink).padding(.horizontal, 10).frame(width: 130, height: 36)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.panel))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.line))
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .focused($focus)
                .onSubmit { commit() }
                .onChange(of: focus) { _, f in if !f { commit() } }
                .accessibilityLabel("Name des Pads")
            SoundMenu(current: pad.src) { pm.setSound(i, $0) }.frame(maxWidth: 210)
            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(Color.muted)
                Slider(value: Binding(get: { pm.pads[i].level }, set: { pm.setLevel(i, $0) }), in: 0...100)
                    .tint(Color(hex: PadMachineView.hex(i))).frame(minWidth: 80)
                    .accessibilityLabel("Lautstärke Pad \(i + 1)")
            }
            Button("Stumm") { pm.toggleMute(i) }
                .buttonStyle(PanelButtonStyle(kind: pad.mute ? .armed : .normal, height: 36))
            Button("Leeren") { pm.clearPad(i) }.buttonStyle(PanelButtonStyle(height: 36))
                .accessibilityLabel("Steps von Pad \(i + 1) leeren")
        }
        .onAppear { name = pad.name }
        .onChange(of: pm.selected) { _, _ in name = pm.pads[pm.selected].name }
        .onChange(of: pad.name) { _, n in if !focus { name = n } }
    }

    private func commit() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { name = pm.pads[pm.selected].name } else { pm.rename(pm.selected, n) }
    }
}

// MARK: - Pattern

private struct PatternGrid: View {
    let pm: PadMachine
    @State private var armClear = false

    var body: some View {
        VStack(spacing: 4) {
            StepHeader(pm: pm)
            VStack(spacing: 4) {
                ForEach(0..<PadMachine.COUNT, id: \.self) { i in
                    PatternRow(pm: pm, index: i)
                }
            }
            .overlay { PlayheadColumn(pm: pm).allowsHitTesting(false) }
            HStack(spacing: 10) {
                StepModeMenu(mode: pm.mode, height: 32) { pm.setMode($0) }.frame(width: 190)
                Text(pm.isEmpty ? "Noch leer: Steps antippen oder mit Rec einspielen." : "Antippen setzt oder löscht einen Step.")
                    .font(.ui(11, .regular)).foregroundStyle(Color.dim).lineLimit(2)
                Spacer()
                Button(armClear ? "Wirklich alles leeren?" : "Alles leeren") {
                    if armClear { pm.clearAll(); armClear = false } else {
                        armClear = true
                        Task { try? await Task.sleep(for: .seconds(3)); armClear = false }
                    }
                }
                .buttonStyle(PanelButtonStyle(kind: armClear ? .armed : .danger, height: 32))
                .disabled(pm.isEmpty)
            }
            .padding(.top, 6)
        }
    }
}

/// Breite der Namensspalte links im Pattern
private let LABEL_W: CGFloat = 108
/// Abstand der Zellen: bei 32 Steps enger
@MainActor private func padGap(_ pm: PadMachine) -> CGFloat { pm.stepCount > 16 ? 2 : 3 }

/// Zahlen über dem Pattern – nur diese Zeile folgt dem Playhead
private struct StepHeader: View {
    let pm: PadMachine
    var body: some View {
        HStack(spacing: padGap(pm)) {
            SectionLabel("Pattern").frame(width: LABEL_W)
            ForEach(0..<pm.stepCount, id: \.self) { s in
                Text(pm.mode.ruler(s)).font(.mono(9)).foregroundStyle(pm.head == s ? Color.amber : s % pm.mode.perBeat == 0 ? Color.muted : Color.dim)
                    .lineLimit(1).fixedSize().frame(maxWidth: .infinity)
            }
        }
    }
}

/// Ein Rahmen über der laufenden Spalte, statt 256 Zellen pro Step neu zu zeichnen
private struct PlayheadColumn: View {
    let pm: PadMachine
    var body: some View {
        GeometryReader { g in
            if pm.head >= 0 {
                let n = CGFloat(pm.stepCount), gap = padGap(pm)
                let cw = (g.size.width - LABEL_W - gap - gap * (n - 1)) / n
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.amber.opacity(0.85), lineWidth: 1.5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.amber.opacity(0.06)))
                    .frame(width: cw + 2, height: g.size.height + 2)
                    .offset(x: LABEL_W + gap + CGFloat(pm.head) * (cw + gap) - 1, y: -1)
            }
        }
    }
}

private struct RowLabel: View {
    let pm: PadMachine
    let index: Int
    var body: some View {
        let sel = pm.selected == index
        Button { pm.selected = index } label: {
            HStack(spacing: 6) {
                Text("\(index + 1)").font(.mono(9, .semibold)).foregroundStyle(Color(hex: PadMachineView.hex(index))).frame(width: 16, alignment: .trailing)
                Text(pm.pads[index].name).font(.ui(11)).foregroundStyle(sel ? Color.ink : Color.muted).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4).frame(width: LABEL_W, height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(sel ? Color.line : .clear))
        }
        .buttonStyle(.plain)
    }
}

private struct PatternRow: View {
    let pm: PadMachine
    let index: Int
    var body: some View {
        let hex = PadMachineView.hex(index)
        let mute = pm.pads[index].mute
        let lane = pm.steps[index]
        let m = pm.mode
        HStack(spacing: padGap(pm)) {
            RowLabel(pm: pm, index: index)
            ForEach(0..<lane.count, id: \.self) { s in
                let on = lane[s] > 0
                Button { pm.toggleStep(index, s) } label: {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(on ? Color(hex: hex).opacity(mute ? 0.35 : 1) : m.shaded(s) ? Color(hex: 0x161a21) : Color.panel)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.line))
                        .frame(maxWidth: .infinity).frame(height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pad \(index + 1), Step \(s + 1), \(on ? "an" : "aus")")
            }
        }
    }
}
