import Foundation

// Pattern-Erzeugung: aus der Vorlage eines Stils entstehen die sechs Teile.

typealias Parts = [PartKey: Pattern]

func rnd() -> Double { Double.random(in: 0..<1) }
func pick<T>(_ a: [T]) -> T { a[Int(rnd() * Double(a.count)) % a.count] }
func clamp<T: Comparable>(_ v: T, _ a: T, _ b: T) -> T { max(a, min(b, v)) }
func zeros(_ n: Int = 16) -> Steps { Array(repeating: 0, count: n) }

/// "x" betont, "o" an, "g" Ghost, "." aus
func parse(_ s: String, _ n: Int = 16) -> Steps {
    var out = s.map { c -> Double in c == "x" ? 1 : c == "o" ? 0.75 : c == "g" ? 0.38 : 0 }
    if out.count < n { out += Array(repeating: 0, count: n - out.count) }
    return Array(out.prefix(n))
}
func encodeStep(_ v: Double) -> Character { v >= 0.9 ? "x" : v >= 0.6 ? "o" : v > 0 ? "g" : "." }

func euclid(_ k: Int, _ n: Int, _ rot: Int) -> Steps {
    var out = Array(repeating: 0.0, count: n)
    for i in 0..<n where (i * k) % n < k { out[(i + rot) % n] = 1 }
    return out
}

/// Fehlende Spuren eigener Reihen ergänzen (optional aus einem älteren Stand übernehmen)
func fillRows(_ parts: inout Parts, _ rows: [Track], keepFrom: Parts? = nil, n: Int = 16) {
    for k in PartKey.allCases {
        var p = parts[k] ?? [:]
        for r in rows where p[r.id] == nil { p[r.id] = keepFrom?[k]?[r.id] ?? zeros(n) }
        parts[k] = p
    }
}

func basePattern(_ st: Style) -> Pattern {
    var o: Pattern = [:]
    for t in TRACKS { o[t.id] = parse(st.lanes[t.id] ?? "................") }
    return o
}

private let SOUND_POS: [PartKey: [[Int]]] = [
    .intro: [[0], [0, 8]], .a: [[0], [0, 10], [6, 14], [0, 7]], .b: [[3, 10], [0, 11], [2, 8, 14]],
    .v: [[0, 3, 6, 10], [4, 12], [2, 6, 10, 14]], .fill: [[0]], .brk: [[0], [0, 8]],
]

func makeParts(_ st: Style, variation: Double) -> Parts {
    let vr = variation / 100
    let A = basePattern(st)
    // Groove B: Kick verschieben/ergänzen, Percussion euklidisch neu
    var B = A
    if st.four {
        B["kick"]![14] = rnd() < 0.6 ? 0.55 : 0
        B["kick"]![7] = rnd() < 0.3 ? 0.45 : 0
    } else {
        let mv = pick([3, 6, 7, 11, 13, 14]); B["kick"]![mv] = 0.8
        if rnd() < 0.5 { B["kick"]![10] = 0; B["kick"]![pick([9, 11])] = 0.9 }
    }
    let k = 3 + Int(rnd() * (3 + vr * 3))
    B["perc"] = euclid(k, 16, Int(rnd() * 16)).enumerated().map { i, x in x > 0 ? (i % 4 == 0 ? 0.8 : 0.55) : 0 }
    if rnd() < 0.5 { B["open"]![14] = 0.8 }
    // Variation: Hats in 16teln, Clap verschoben, dichte Perc
    var V = A
    V["hat"] = V["hat"]!.enumerated().map { i, x in x > 0 ? x : (rnd() < 0.55 ? (i % 2 == 1 ? 0.3 : 0.5) : 0) }
    V["perc"] = euclid(pick([5, 7]), 16, Int(rnd() * 4)).map { $0 > 0 ? 0.45 + 0.4 * rnd() : 0 }
    if V["clap"]!.contains(where: { $0 > 0 }) { V["clap"]![15] = 0.5 } else { V["snare"]![15] = 0.4 }
    if rnd() < 0.5 { V["open"] = zeros(); V["open"]![6] = 0.7; V["open"]![14] = 0.7 }
    // Intro: Kick und dünne Hats
    var I: Pattern = ["kick": A["kick"]!, "snare": zeros(), "clap": zeros(),
                      "hat": A["hat"]!.enumerated().map { i, x in i % 4 == 2 ? max(x, 0.5) : 0 },
                      "open": zeros(), "perc": A["perc"]!.map { $0 * 0.5 }]
    if !st.four { I["snare"] = A["snare"]!.map { $0 >= 0.75 ? 0.6 : 0 } }
    // Fill: erste Hälfte Groove, zweite Hälfte Wirbel
    var F = A
    for t in ["hat", "open", "perc", "clap"] { for i in 8..<16 { F[t]![i] = 0 } }
    let tpl = pick([[8, 10, 12, 13, 14, 15], [9, 11, 12, 13, 14, 15], [8, 11, 12, 14, 15]])
    for i in 8..<16 { F["snare"]![i] = 0 }
    for (j, s) in tpl.enumerated() { F["snare"]![s] = 0.45 + 0.55 * Double(j) / Double(tpl.count - 1) }
    F["perc"]![10] = 0.6; F["perc"]![13] = 0.7; F["kick"]![8] = 1
    if st.four { F["kick"]![12] = 0 }
    F["open"]![15] = 0; F["hat"]![8] = 0.5
    // Break: ohne Kick, Hats halbiert, Perc betont
    var R: Pattern = ["kick": zeros(), "snare": A["snare"]!.map { $0 * 0.7 }, "clap": A["clap"]!.map { $0 * 0.8 },
                      "hat": A["hat"]!.enumerated().map { i, _ in i % 4 == 0 ? 0.6 : 0 },
                      "open": A["open"]!.map { $0 * 0.6 }, "perc": euclid(5, 16, 2).map { $0 > 0 ? 0.7 : 0 }]
    R["open"]![14] = 0.9
    var out: Parts = [.intro: I, .a: A, .b: B, .v: V, .fill: F, .brk: R]
    for key in PartKey.allCases {
        var arr = zeros()
        for s in pick(SOUND_POS[key]!) { arr[s] = 0.8 }
        out[key]!["sound"] = arr
    }
    return out
}

func emptyPart(_ n: Int = 16) -> Pattern {
    var o: Pattern = [:]
    for t in TRACKS { o[t.id] = zeros(n) }
    return o
}

/// Alle Teile in einen anderen Step-Modus umrechnen
func resampleParts(_ P: Parts, from f: StepMode, to t: StepMode) -> Parts {
    P.mapValues { $0.mapValues { resample($0, from: f, to: t) } }
}

/// Teile eines Stils im gewählten Step-Modus. Bei 16 genau wie bisher.
func genParts(_ st: Style, variation: Double, mode: StepMode) -> Parts {
    let P = makeParts(st, variation: variation)
    switch mode {
    case .s16:
        return P
    case .bars2:
        // Zwei Takte: der zweite antwortet auf den ersten, statt ihn nur zu wiederholen
        func cat(_ a: Pattern, _ b: Pattern) -> Pattern {
            var o: Pattern = [:]
            for k in Set(a.keys).union(b.keys) { o[k] = (a[k] ?? zeros()) + (b[k] ?? zeros()) }
            return o
        }
        /// a, aber ab Step `from` mit b weiter (kleiner Turnaround am Ende)
        func turn(_ a: Pattern, _ b: Pattern, from: Int) -> Pattern {
            var o = a
            for (k, lane) in a { let other = b[k] ?? zeros(); o[k] = (0..<16).map { $0 < from ? lane[$0] : other[$0] } }
            return o
        }
        let I = P[.intro]!, A = P[.a]!, B = P[.b]!, V = P[.v]!, F = P[.fill]!, R = P[.brk]!
        return [.intro: cat(I, turn(I, A, from: 8)), .a: cat(A, turn(A, V, from: 12)), .b: cat(B, turn(B, A, from: 12)),
                .v: cat(V, turn(V, B, from: 8)), .fill: cat(A, F), .brk: cat(R, R)]
    case .fine:
        // 32tel: das Muster auf den geraden Plätzen, dazu Hat-Wirbel und Vorschläge, die nur in 32teln gehen
        var O = resampleParts(P, from: .s16, to: .fine)
        func setHat(_ k: PartKey, _ i: Int, _ v: Double) { if (O[k]?["hat"]?[i] ?? 1) == 0 { O[k]!["hat"]![i] = v } }
        for k in [PartKey.a, .b] where rnd() < 0.6 { setHat(k, pick([13, 29]), 0.3); if rnd() < 0.5 { setHat(k, pick([5, 21]), 0.28) } }
        for i in [7, 15, 23, 31] where rnd() < 0.7 { setHat(.v, i, 0.32) }
        for (j, i) in (24..<32).enumerated() { O[.fill]!["hat"]![i] = 0.3 + 0.5 * Double(j) / 7 } // Wirbel auf dem letzten Viertel
        if rnd() < 0.5 { setHat(.intro, 31, 0.3) }
        return O
    }
}

// MARK: - Eigene Grooves (gleiches Format wie die Web-Fassung, damit sie austauschbar bleiben)

struct RowDoc: Codable, Hashable { var id: String; var name: String; var src: String }

struct GrooveDoc: Codable, Identifiable {
    var id: String
    var name: String
    var bpm: Int
    var swing: Double
    var rows: [RowDoc]
    /// Teil -> Spur -> 16 oder 32 Zeichen ("x", "o", "g", ".")
    var parts: [String: [String: String]]
    var updated: Double
    /// nil = 16 Steps wie im Web; sonst "bars2" oder "fine" (32 Steps, die Web-Fassung liest dann nur die ersten 16)
    var steps: String? = nil
    var mode: StepMode { steps.flatMap(StepMode.init(rawValue:)) ?? .s16 }
}

func encodeParts(_ P: Parts, rows: [Track], n: Int = 16) -> [String: [String: String]] {
    var o: [String: [String: String]] = [:]
    for k in PartKey.allCases {
        var lanes: [String: String] = [:]
        for t in TRACKS + rows { lanes[t.id] = String((P[k]?[t.id] ?? zeros(n)).map(encodeStep)) }
        o[k.rawValue] = lanes
    }
    return o
}

func decodeParts(_ E: [String: [String: String]], rows: [Track], n: Int = 16) -> Parts {
    var o: Parts = [:]
    for k in PartKey.allCases {
        var p: Pattern = [:]
        for t in TRACKS + rows { p[t.id] = parse(E[k.rawValue]?[t.id] ?? "", n) }
        o[k] = p
    }
    return o
}

func sanitizeRows(_ rows: [RowDoc]) -> [Track] {
    let idOK = try! NSRegularExpression(pattern: "^r[a-z0-9]{1,16}$")
    let srcOK = try! NSRegularExpression(pattern: "^(synth\\|[a-z]+|sample\\|[a-z]+\\|[^|]{1,80})$")
    func m(_ re: NSRegularExpression, _ s: String) -> Bool { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    return rows.filter { m(idOK, $0.id) && m(srcOK, $0.src) }.prefix(8)
        .map { Track(id: $0.id, name: String(($0.name.isEmpty ? "Reihe" : $0.name).prefix(16)), src: $0.src) }
}
