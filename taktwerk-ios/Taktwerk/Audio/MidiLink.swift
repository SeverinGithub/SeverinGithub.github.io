import CoreMIDI
import Foundation
import Observation

/// MIDI-Ausgang der App. Was die MIDI Machine spielt, geht sofort an alle Empfänger:
/// - die WLAN-Sitzung (Mac: Audio-MIDI-Setup → MIDI-Netzwerk), mit Liste der Macs zum Verbinden
/// - Bluetooth-MIDI, sobald der Mac das iPad verbunden hat
/// - alles, was per Kabel als MIDI-Ziel am iPad hängt (auch IDAM, falls der Mac es anbietet)
/// - eine eigene Quelle „Taktwerk“ für andere Apps auf dem iPad (z. B. Logic Pro für iPad)
@Observable @MainActor
final class MidiLink {
    static let shared = MidiLink()

    /// Empfänger außer der WLAN-Sitzung (Bluetooth, Kabel)
    private(set) var others: [String] = []
    /// Macs, mit denen die WLAN-Sitzung gerade verbunden ist
    private(set) var connected: [String] = []
    /// Macs im WLAN mit eingeschalteter MIDI-Sitzung
    private(set) var found: [String] = []
    private(set) var ready = false

    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var port = MIDIPortRef()
    @ObservationIgnored private var source = MIDIEndpointRef()
    @ObservationIgnored private var dests: [MIDIEndpointRef] = []
    @ObservationIgnored private var services: [NetService] = []
    @ObservationIgnored private var browser: Browser? = nil

    private var session: MIDINetworkSession { .default() }

    /// Name, unter dem das iPad im WLAN erscheint
    var sessionName: String { session.networkName }

    func setup() {
        guard !ready else { return }
        let st = MIDIClientCreateWithBlock("Taktwerk" as CFString, &client) { n in
            if n.pointee.messageID == .msgSetupChanged || n.pointee.messageID == .msgObjectAdded || n.pointee.messageID == .msgObjectRemoved {
                Task { @MainActor in MidiLink.shared.refresh() }
            }
        }
        guard st == noErr else { return }
        MIDIOutputPortCreate(client, "Taktwerk Ausgang" as CFString, &port)
        MIDISourceCreateWithProtocol(client, "Taktwerk" as CFString, ._1_0, &source)
        session.isEnabled = true
        session.connectionPolicy = .anyone
        for name in [MIDINetworkNotificationSessionDidChange, MIDINetworkNotificationContactsDidChange] {
            NotificationCenter.default.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { MidiLink.shared.refresh() }
            }
        }
        let b = Browser { [weak self] list in self?.services = list; self?.refresh() }
        b.start()
        browser = b
        ready = true
        refresh()
    }

    func refresh() {
        let net = session.destinationEndpoint()
        var list: [MIDIEndpointRef] = [], names: [String] = []
        for i in 0..<MIDIGetNumberOfDestinations() {
            let d = MIDIGetDestination(i)
            guard d != 0 else { continue }
            list.append(d)
            if d != net { names.append(Self.name(d)) }
        }
        dests = list
        others = names
        let conn = session.connections().map { $0.host.name }
        connected = conn
        let own = session.networkName
        found = services.map(\.name).filter { $0 != own && !conn.contains($0) }
    }

    private static func name(_ e: MIDIEndpointRef) -> String {
        var s: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s)
        return (s?.takeRetainedValue() as String?) ?? "MIDI-Gerät"
    }

    // MARK: WLAN

    func connect(_ name: String) {
        guard let svc = services.first(where: { $0.name == name }) else { return }
        session.addConnection(MIDINetworkConnection(host: MIDINetworkHost(name: svc.name, netService: svc)))
        refresh()
    }

    func disconnect(_ name: String) {
        for c in session.connections() where c.host.name == name { session.removeConnection(c) }
        refresh()
    }

    // MARK: Senden

    var hasReceiver: Bool { !connected.isEmpty || !others.isEmpty }

    /// Eine MIDI-1.0-Nachricht sofort senden
    func send(_ status: UInt8, _ d1: UInt8, _ d2: UInt8 = 0) {
        guard ready else { return }
        var word: UInt32 = 0x2000_0000 | UInt32(status) << 16 | UInt32(d1 & 0x7f) << 8 | UInt32(d2 & 0x7f)
        var list = MIDIEventList()
        let src = source, out = port, targets = dests
        withUnsafeMutablePointer(to: &list) { lp in
            let pkt = MIDIEventListInit(lp, ._1_0)
            _ = MIDIEventListAdd(lp, MemoryLayout<MIDIEventList>.size, pkt, 0, 1, &word)
            MIDIReceivedEventList(src, lp)
            for d in targets { MIDISendEventList(out, d, lp) }
        }
    }

    func noteOn(_ ch: Int, _ note: Int, _ vel: Int) { send(0x90 | UInt8(ch & 15), UInt8(note), UInt8(clamp(vel, 1, 127))) }
    func noteOff(_ ch: Int, _ note: Int) { send(0x80 | UInt8(ch & 15), UInt8(note), 0) }
    func cc(_ ch: Int, _ num: Int, _ value: Int) { send(0xB0 | UInt8(ch & 15), UInt8(num), UInt8(clamp(value, 0, 127))) }
    /// Pitch-Bend −1 … +1
    func bend(_ ch: Int, _ v: Double) {
        let x = clamp(Int(((v + 1) / 2 * 16383).rounded()), 0, 16383)
        send(0xE0 | UInt8(ch & 15), UInt8(x & 0x7f), UInt8(x >> 7))
    }
    /// Alle Noten auf allen Kanälen aus
    func panic() {
        for ch in 0..<16 { cc(ch, 64, 0); cc(ch, 123, 0); cc(ch, 120, 0) }
    }
}

/// Sucht Macs mit eingeschalteter MIDI-Netzwerksitzung (Bonjour „_apple-midi._udp“)
private final class Browser: NSObject, NetServiceBrowserDelegate {
    private let b = NetServiceBrowser()
    private var list: [NetService] = []
    private let changed: @MainActor ([NetService]) -> Void

    init(_ changed: @escaping @MainActor ([NetService]) -> Void) { self.changed = changed }

    func start() {
        b.delegate = self
        b.searchForServices(ofType: "_apple-midi._udp", inDomain: "local.")
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        if !list.contains(service) { list.append(service) }
        if !moreComing { report() }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        list.removeAll { $0 == service }
        if !moreComing { report() }
    }

    private func report() {
        let l = list
        MainActor.assumeIsolated { changed(l) }
    }
}
