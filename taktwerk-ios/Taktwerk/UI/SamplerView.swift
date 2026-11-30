import SwiftUI
import UniformTypeIdentifiers

/// Sampler: oben Sound und Wellenform, in der Mitte die Regler, unten Pitch-Rad und 25 Tasten
struct SamplerView: View {
    @Environment(Taktwerk.self) private var tw
    @State private var picking = false

    var body: some View {
        let sm = tw.sampler!
        VStack(spacing: 0) {
            // Kopfzeile
            HStack(spacing: 14) {
                Button { tw.screen = .home } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.muted)
                        Text("SAMPLER").font(.display(17)).tracking(0.4).foregroundStyle(Color.ink)
                    }
                    .frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zum Home-Bildschirm")
                Spacer(minLength: 0)
                LatencyBadge()
                Text("Sound").font(.mono(10)).tracking(1.4).foregroundStyle(Color.dim)
                SoundMenu(current: sm.src, synth: false, title: "Sound aus den Quellen") { sm.load(src: $0) }
                    .frame(width: 260)
                    .disabled(tw.library == nil)
                Button { picking = true } label: { Label(sm.loading ? "Lade …" : "Datei laden", systemImage: "folder") }
                    .buttonStyle(PanelButtonStyle(kind: .primary)).disabled(sm.loading)
            }
            .padding(.horizontal, 18).frame(height: 72)
            Divider().overlay(Color.line)

            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    SoundCard(sm: sm)
                    SamplerControls(sm: sm).frame(width: 330)
                }
                .frame(height: 250)
                HStack(spacing: 14) {
                    knob("Tonhöhe", sm.transpose, from: { ($0 + 24) / 48 * 100 }, to: { sm.transpose = (($0 / 100) * 48 - 24).rounded() }) { v in
                        let t = Int(((v / 100) * 48 - 24).rounded()); return t == 0 ? "±0 HT" : String(format: "%+d HT", t)
                    }
                    knob("Fein", sm.fine, from: { ($0 + 100) / 2 }, to: { sm.fine = ($0 * 2 - 100).rounded() }) { v in
                        let c = Int((v * 2 - 100).rounded()); return c == 0 ? "±0 ct" : String(format: "%+d ct", c)
                    }
                    knob("Attack", sm.attack, from: { sqrt($0 / 1000) * 100 }, to: { sm.attack = pow($0 / 100, 2) * 1000 }) { v in
                        "\(Int((pow(v / 100, 2) * 1000).rounded())) ms"
                    }
                    knob("Release", sm.release, from: { sqrt(($0 - 10) / 2990) * 100 }, to: { sm.release = 10 + pow($0 / 100, 2) * 2990 }) { v in
                        let ms = 10 + pow(v / 100, 2) * 2990; return ms >= 1000 ? String(format: "%.1f s", ms / 1000) : "\(Int(ms.rounded())) ms"
                    }
                    knob("Lautstärke", sm.level, from: { $0 }, to: { sm.level = $0 }) { v in
                        v < 1 ? "−∞ dB" : String(format: "%+.1f dB", 40 * log10(v / 80))
                    }
                    knob("Hall", sm.send, from: { $0 }, to: { sm.send = $0 }) { "\(Int($0.rounded()))" }
                    Spacer(minLength: 0)
                    PlayedDisplay(sm: sm)
                }
                HStack(spacing: 14) {
                    PitchWheel(sm: sm).frame(width: 64)
                    Keyboard(sm: sm)
                }
                .frame(maxHeight: .infinity)
            }
            .padding(18)
        }
        .background(Color.body.ignoresSafeArea())
        .instrumentScreen(tw)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { r in
            guard case let .success(url) = r else { return }
            Task { await sm.load(file: url) }
        }
    }

    private func knob(_ name: String, _ value: Double, from: @escaping (Double) -> Double, to: @escaping (Double) -> Void,
                      display: @escaping (Double) -> String) -> some View {
        Knob(name: name, value: Binding(get: { from(value) }, set: { to(clamp($0, 0, 100)) }), display: display)
    }

}

/// Gespielte Töne – eigene Ansicht, damit ein Anschlag nicht den ganzen Bildschirm neu zeichnet
private struct PlayedDisplay: View {
    let sm: Sampler
    var body: some View {
        let keys = sm.down.sorted()
        VStack(alignment: .leading, spacing: 4) {
            Text("Gespielt").font(.mono(10)).tracking(1.4).foregroundStyle(Color.dim)
            Text(keys.isEmpty ? "–" : keys.map { sm.noteName($0) }.joined(separator: " "))
                .font(.mono(18, .semibold)).foregroundStyle(Color.amber).lineLimit(1)
            Text(keys.isEmpty ? " " : keys.map { semiText(sm.semis($0)) }.joined(separator: " "))
                .font(.mono(11)).foregroundStyle(Color.muted).lineLimit(1)
        }
        .frame(width: 210, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.lcdBg))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.line))
    }

    private func semiText(_ s: Double) -> String {
        abs(s) < 0.005 ? "±0" : String(format: s == s.rounded() ? "%+.0f" : "%+.2f", s)
    }
}

// MARK: - Sound

private struct SoundCard: View {
    let sm: Sampler
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(sm.name).font(.display(22)).foregroundStyle(sm.data == nil ? Color.muted : Color.ink).lineLimit(1)
                Spacer()
                if sm.data != nil {
                    Button { sm.play(Sampler.ROOT) } label: { Label("Anhören", systemImage: "play.fill") }
                        .buttonStyle(PanelButtonStyle(height: 34))
                }
            }
            Text(sm.detail).font(.ui(12, .regular)).foregroundStyle(Color.muted).lineLimit(1)
            Canvas { ctx, size in
                let mid = size.height / 2
                var base = Path(); base.move(to: CGPoint(x: 0, y: mid)); base.addLine(to: CGPoint(x: size.width, y: mid))
                ctx.stroke(base, with: .color(Color.line), lineWidth: 1)
                guard !sm.peaks.isEmpty else { return }
                let w = size.width / CGFloat(sm.peaks.count)
                for (i, p) in sm.peaks.enumerated() {
                    let h = max(1, CGFloat(p) * (size.height / 2 - 4))
                    let r = CGRect(x: CGFloat(i) * w, y: mid - h, width: max(1, w * 0.7), height: h * 2)
                    ctx.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(Color.pV.opacity(0.85)))
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.lcdBg))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.line))
            .overlay {
                if sm.data == nil {
                    Text("Oben einen Sound aus den Quellen wählen oder eine Audiodatei laden (WAV, AIFF, MP3, M4A).")
                        .font(.ui(13, .regular)).foregroundStyle(Color.muted).multilineTextAlignment(.center).padding(30)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line))
    }
}

private struct SamplerControls: View {
    let sm: Sampler
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Spielweise")
            Picker("Spielweise", selection: Binding(get: { sm.hold }, set: { sm.hold = $0 })) {
                Text("Halten").tag(true)
                Text("Ganz abspielen").tag(false)
            }
            .pickerStyle(.segmented)
            Text(sm.hold ? "Klingt, solange du die Taste hältst, dann Release." : "Jeder Anschlag spielt den ganzen Sound.")
                .font(.ui(11, .regular)).foregroundStyle(Color.muted)
            SectionLabel("Tastatur").padding(.top, 4)
            HStack(spacing: 8) {
                Button { sm.octave = max(-2, sm.octave - 1) } label: { Image(systemName: "minus") }
                    .buttonStyle(PanelButtonStyle(height: 36)).disabled(sm.octave <= -2).accessibilityLabel("Oktave tiefer")
                Text("Oktave " + (sm.octave == 0 ? "0" : String(format: "%+d", sm.octave)))
                    .font(.mono(12, .semibold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity)
                Button { sm.octave = min(2, sm.octave + 1) } label: { Image(systemName: "plus") }
                    .buttonStyle(PanelButtonStyle(height: 36)).disabled(sm.octave >= 2).accessibilityLabel("Oktave höher")
            }
            HStack(spacing: 8) {
                Text("Pitch-Rad").font(.ui(12)).foregroundStyle(Color.muted)
                Picker("Pitch-Rad", selection: Binding(get: { sm.bendRange }, set: { sm.bendRange = $0 })) {
                    Text("±2").tag(2); Text("±7").tag(7); Text("±12").tag(12)
                }
                .pickerStyle(.segmented)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line))
    }
}

// MARK: - Pitch-Rad

private struct PitchWheel: View {
    let sm: Sampler
    var body: some View {
        GeometryReader { g in
            let h = g.size.height - 30
            ZStack(alignment: .top) {
                Capsule().fill(Color.lcdBg).overlay(Capsule().stroke(Color.line))
                Rectangle().fill(Color.line).frame(height: 1).offset(y: h / 2 + 15)
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [Color(hex: 0x3a414e), Color(hex: 0x262b35)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(sm.wheel == 0 ? Color(hex: 0x4a5262) : Color.amber, lineWidth: 1.5))
                    .frame(width: g.size.width - 12, height: 30)
                    .offset(y: CGFloat(1 - sm.wheel) / 2 * h)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in sm.wheel = Double(clamp(1 - (v.location.y - 15) / h * 2, -1, 1)) }
                .onEnded { _ in withAnimation(.spring(duration: 0.2)) { sm.wheel = 0 } })
            .accessibilityElement()
            .accessibilityLabel("Pitch-Rad")
            .accessibilityValue(String(format: "%+.1f Halbtöne", sm.wheel * Double(sm.bendRange)))
        }
        .overlay(alignment: .bottom) {
            Text("PITCH").font(.mono(9)).tracking(1.2).foregroundStyle(Color.dim).offset(y: 16)
        }
        .padding(.bottom, 16)
    }
}

// MARK: - Tastatur

private struct Keyboard: View {
    let sm: Sampler
    private static func black(_ k: Int) -> Bool { [1, 3, 6, 8, 10].contains(k % 12) }
    private static let whites = (0..<Sampler.KEYS).filter { !black($0) }

    var body: some View {
        GeometryReader { g in
            let ww = g.size.width / CGFloat(Self.whites.count)
            let bw = ww * 0.62, bh = g.size.height * 0.6
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(Self.whites, id: \.self) { k in
                        Key(sm: sm, key: k, black: false).frame(width: ww, height: g.size.height)
                    }
                }
                ForEach(0..<Sampler.KEYS, id: \.self) { k in
                    if Self.black(k) {
                        let left = CGFloat(Self.whites.firstIndex(of: k - 1)! + 1) * ww
                        Key(sm: sm, key: k, black: true).frame(width: bw, height: bh).offset(x: left - bw / 2)
                    }
                }
            }
        }
    }
}

private struct Key: View {
    let sm: Sampler
    let key: Int
    let black: Bool
    @State private var pressed = false

    var body: some View {
        let on = pressed // eigener Zustand der Taste, nicht sm.down: sonst zeichnet jeder Anschlag alle 25 Tasten neu
        let root = key == Sampler.ROOT
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: black ? 5 : 7)
                .fill(black
                      ? (on ? Color(hex: 0x6b5a45) : Color(hex: 0x15181e))
                      : (on ? Color.amber : Color(hex: 0xe6e8ee)))
                .overlay(RoundedRectangle(cornerRadius: black ? 5 : 7).stroke(Color(hex: black ? 0x000000 : 0x9aa1ad), lineWidth: 1))
                .padding(.horizontal, black ? 0 : 1.5)
            if !black && key % 12 == 0 {
                Text(sm.noteName(key)).font(.mono(10, root ? .bold : .regular))
                    .foregroundStyle(root ? Color(hex: 0xc0562f) : Color(hex: 0x6b7280)).padding(.bottom, 10)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !pressed { pressed = true; sm.press(key) } }
            .onEnded { _ in pressed = false; sm.lift(key) })
        .accessibilityElement()
        .accessibilityLabel("Taste " + sm.noteName(key))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { sm.press(key); sm.lift(key) }
    }
}
