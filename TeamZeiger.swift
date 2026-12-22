// TeamZeiger: ein farbiger Zeiger mit Namen pro verbundenem Gerät.
//
// macOS hat nur einen echten Mauszeiger. Die Team-Zeiger sind gezeichnet; Klicks
// laufen nacheinander über den echten Zeiger, der danach an seinen Platz zurückkehrt.
//
// Normal kommen die Eingaben vom angepassten Sunshine über einen lokalen Socket.
//
// Optionen: --web           zusätzlich die Steuerseite für Browser anbieten (mit Zugangscode)
//           --port N        Webseite auf N, WebSocket auf N+1 (Standard 47800)
//           --host IP       Web-Modus nur an diese lokale Adresse binden
//           --ohne-klicks   nur anzeigen und protokollieren, nichts anklicken
//           --testbild PFAD Overlay jede Sekunde als PNG speichern

import AppKit
import Network
import Security

setvbuf(stdout, nil, _IOLBF, 0)

// MARK: - Einstellungen

func option(_ name: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
let dryRun = CommandLine.arguments.contains("--ohne-klicks")
let httpPort = UInt16(option("--port") ?? "") ?? 47800
guard httpPort > 0, httpPort < UInt16.max else { fatalError("Ungültiger Port") }
let webMode = CommandLine.arguments.contains("--web")
let bindHost: String? = {
    guard CommandLine.arguments.contains("--host") else { return nil }
    guard webMode, let raw = option("--host") else { fatalError("Bitte --web und --host <ip> angeben") }
    let host = raw.lowercased()
    guard isIPAddress(host), host != "0.0.0.0", host != "::" else { fatalError("Ungültige Adresse für --host") }
    return host
}()
let snapshotPath = option("--testbild")
let baseDir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()

let maxClients = 8
let staleClick: TimeInterval = 2     // Wartende Klicks verfallen, statt verspätet auszulösen
let maxIdleHold: TimeInterval = 20   // Gehaltene Taste ohne Bewegung wird gelöst
let clientTimeout: TimeInterval = 8

func loadCode() -> String {
    let url = baseDir.appendingPathComponent(".zugangscode")
    if let s = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
       s.count >= 4 { return s }
    let alphabet = Array("abcdefghjkmnpqrstuvwxyz23456789")
    var rng = SystemRandomNumberGenerator()
    let code = String((0..<8).map { _ in alphabet.randomElement(using: &rng)! })
    guard FileManager.default.createFile(atPath: url.path, contents: Data(code.utf8),
                                         attributes: [.posixPermissions: 0o600])
    else { fatalError("Zugangscode konnte nicht gespeichert werden") }
    return code
}
let accessCode = webMode ? loadCode() : ""

// MARK: - Overlay

let palette: [(String, NSColor)] = [
    ("#E5484D", NSColor(srgbRed: 0.898, green: 0.282, blue: 0.302, alpha: 1)),
    ("#0B7BD8", NSColor(srgbRed: 0.043, green: 0.482, blue: 0.847, alpha: 1)),
    ("#218358", NSColor(srgbRed: 0.129, green: 0.514, blue: 0.345, alpha: 1)),
    ("#8E4EC6", NSColor(srgbRed: 0.557, green: 0.306, blue: 0.776, alpha: 1)),
    ("#C2410C", NSColor(srgbRed: 0.761, green: 0.255, blue: 0.047, alpha: 1)),
    ("#C2298A", NSColor(srgbRed: 0.761, green: 0.161, blue: 0.541, alpha: 1)),
    ("#0F766E", NSColor(srgbRed: 0.059, green: 0.463, blue: 0.431, alpha: 1)),
    ("#6B5B2E", NSColor(srgbRed: 0.420, green: 0.357, blue: 0.180, alpha: 1)),
]

final class FlippedView: NSView { override var isFlipped: Bool { true } }

final class Overlay {
    let window: NSWindow
    let view = FlippedView()

    init() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        view.wantsLayer = true
        window.contentView = view
        fit()
        window.orderFrontRegardless()
    }

    func fit() {
        // screens[0] ist der Hauptbildschirm mit Ursprung (0,0)
        if let s = NSScreen.screens.first { window.setFrame(s.frame, display: true) }
    }

    func makePointer(name: String, color: NSColor) -> CALayer {
        let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
        let root = CALayer()
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 20), CGPoint(x: 5.5, y: 15.5),
                                CGPoint(x: 14.5, y: 15)])
        path.closeSubpath()
        let arrow = CAShapeLayer()
        arrow.path = path
        arrow.fillColor = color.cgColor
        arrow.strokeColor = NSColor.white.cgColor
        arrow.lineWidth = 1.5
        arrow.lineJoin = .round
        arrow.contentsScale = scale

        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let text = NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: NSColor.white])
        let size = text.size()
        let tag = CALayer()
        tag.frame = CGRect(x: 13, y: 19, width: ceil(size.width) + 12, height: ceil(size.height) + 4)
        tag.backgroundColor = color.cgColor
        tag.cornerRadius = 5
        let label = CATextLayer()
        label.string = text
        label.contentsScale = scale
        label.frame = CGRect(x: 6, y: 2, width: ceil(size.width) + 2, height: ceil(size.height))
        tag.addSublayer(label)
        root.addSublayer(tag)
        root.addSublayer(arrow)
        view.layer?.addSublayer(root)
        return root
    }

    func savePNG(_ path: String) {
        let b = view.bounds
        guard let layer = view.layer, b.width > 0,
              let ctx = CGContext(data: nil, width: Int(b.width), height: Int(b.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(gray: 0.9, alpha: 1))
        ctx.fill(b)
        ctx.translateBy(x: 0, y: b.height)
        ctx.scaleBy(x: 1, y: -1)
        layer.render(in: ctx)
        if let img = ctx.makeImage() {
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: path))
        }
    }
}

// MARK: - Geräte

final class Client {
    let conn: NWConnection?   // nil bei Moonlight-Geräten
    let address: String
    var remoteName = ""        // von Sunshine gemeldeter Name
    var name = ""
    var slot = -1
    var pos = CGPoint.zero
    var layer: CALayer?
    var lastSeen = Date()
    var lastClick = Date.distantPast
    var lastClickPos = CGPoint.zero
    var clickCount = 0
    var lastButton = -1
    var joined: Bool { slot >= 0 }

    init(_ c: NWConnection) {
        conn = c
        if case let .hostPort(host, _) = c.endpoint { address = "\(host)" } else { address = "?" }
    }

    init(moonlight name: String) { conn = nil; address = "moonlight"; remoteName = name }

    func send(_ obj: [String: Any], thenClose: Bool = false) {
        guard let conn else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        let ctx = NWConnection.ContentContext(identifier: "t",
                    metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        conn.send(content: data, contentContext: ctx, isComplete: true, completion: .contentProcessed { _ in
            if thenClose { conn.cancel() }
        })
    }
}

enum Kind { case down(Int), up(Int), scroll(Double, Double) }
struct Action { let client: Client; let kind: Kind; let point: CGPoint; let time: Date }

// MARK: - Steuerung (alles auf dem Main-Thread)

final class Hub {
    let overlay = Overlay()
    var clients: [ObjectIdentifier: Client] = [:]
    var queue: [Action] = []
    var holder: Client?
    var heldButton = 0
    var home = CGPoint.zero
    var failures: [String: (count: Int, until: Date)] = [:]
    let source = CGEventSource(stateID: .hidSystemState)

    var screen: CGRect { CGDisplayBounds(CGMainDisplayID()) }

    func clamp(_ p: CGPoint) -> CGPoint {
        let s = screen
        return CGPoint(x: min(max(p.x, s.minX), s.maxX - 1), y: min(max(p.y, s.minY), s.maxY - 1))
    }

    func place(_ c: Client) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        c.layer?.position = c.pos
        CATransaction.commit()
    }

    // MARK: Verbindung

    func accept(_ conn: NWConnection) {
        guard clients.count < maxClients * 2 else { conn.cancel(); return }
        let c = Client(conn)
        clients[ObjectIdentifier(conn)] = c
        conn.stateUpdateHandler = { [weak self, weak c] state in
            guard let c else { return }
            switch state {
            case .ready:
                if !localBindOK(conn) { conn.cancel() }
            case .failed, .cancelled: self?.remove(c)
            default: break
            }
        }
        conn.start(queue: .main)
        guard localBindOK(conn) else {
            conn.stateUpdateHandler = nil
            clients[ObjectIdentifier(conn)] = nil
            conn.cancel()
            return
        }
        receive(c)
    }

    func receive(_ c: Client) {
        c.conn?.receiveMessage { [weak self] data, ctx, _, error in
            guard let self else { return }
            let meta = ctx?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if error != nil || meta == nil || meta?.opcode == .close { c.conn?.cancel(); self.remove(c); return }
            if let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                self.handle(c, obj)
            }
            self.receive(c)
        }
    }

    func remove(_ c: Client) {
        guard let key = clients.first(where: { $0.value === c })?.key else { return }
        clients[key] = nil
        moonlight = moonlight.filter { $0.value !== c }
        c.conn?.stateUpdateHandler = nil
        queue.removeAll { $0.client === c }
        if holder === c { release(at: c.pos) }
        c.layer?.removeFromSuperlayer()
        if c.joined { print("GETRENNT \(c.name)") }
        drain()
    }

    func join(_ c: Client, _ m: [String: Any]) {
        if let f = failures[c.address], f.count >= 5, f.until > Date() {
            c.send(["t": "error", "text": "Zu viele falsche Versuche. Bitte eine Minute warten."], thenClose: true)
            return
        }
        let given = Array(((m["code"] as? String) ?? "").lowercased().utf8), want = Array(accessCode.utf8)
        var diff = given.count ^ want.count
        for i in want.indices { diff |= Int(want[i] ^ (i < given.count ? given[i] : 0)) }
        guard diff == 0 else {
            let old = failures[c.address].flatMap { $0.until > Date() ? $0.count : nil } ?? 0
            failures[c.address] = (old + 1, Date().addingTimeInterval(60))
            c.send(["t": "error", "text": "Der Zugangscode stimmt nicht."], thenClose: true)
            return
        }
        failures[c.address] = nil
        let used = Set(clients.values.map(\.slot))
        guard let slot = (0..<maxClients).first(where: { !used.contains($0) }) else {
            c.send(["t": "error", "text": "Es sind schon \(maxClients) Geräte verbunden."], thenClose: true)
            return
        }
        let raw = ((m["name"] as? String) ?? "").components(separatedBy: .controlCharacters).joined()
            .trimmingCharacters(in: .whitespaces)
        show(c, name: raw, slot: slot)
        c.send(["t": "welcome", "name": c.name, "color": palette[slot].0,
                "clicks": dryRun || CGPreflightPostEventAccess()])
    }

    func show(_ c: Client, name: String, slot: Int) {
        c.name = name.isEmpty ? "Gerät \(slot + 1)" : String(name.prefix(24))
        c.slot = slot
        c.pos = clamp(CGPoint(x: screen.midX + CGFloat(slot - 3) * 70, y: screen.midY))
        c.layer = overlay.makePointer(name: c.name, color: palette[slot].1)
        place(c)
        print("VERBUNDEN \(c.name)")
    }

    func rename(_ c: Client, to name: String) {
        let clean = name.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces)
        guard c.joined, !clean.isEmpty else { return }
        c.name = String(clean.prefix(24))
        c.layer?.removeFromSuperlayer()
        c.layer = overlay.makePointer(name: c.name, color: palette[c.slot].1)
        place(c)
    }

    // MARK: Moonlight-Geräte (Nachrichten siehe src/team_pointer.h)

    var moonlight: [Int: Client] = [:]
    var askName: ((Client) -> Void)?

    func moonlightMessage(_ text: String) {
        let p = text.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard p.count >= 2, let id = Int(p[1]) else { return }
        let rest = p.count > 2 ? p[2] : ""
        if p[0] == "J" {
            if let c = moonlight[id] { c.lastSeen = Date(); return }
            let used = Set(clients.values.map(\.slot))
            guard let slot = (0..<maxClients).first(where: { !used.contains($0) }) else { return }
            var name = rest.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces)
            let taken = Set(clients.values.map(\.name))
            if taken.contains(name) { name = (2...99).map { "\(name) \($0)" }.first { !taken.contains($0) } ?? name }
            let c = Client(moonlight: rest)
            moonlight[id] = c
            clients[ObjectIdentifier(c)] = c
            show(c, name: name, slot: slot)
            if name.isEmpty { askName?(c) }
            return
        }
        guard let c = moonlight[id] else { return }
        if p[0] == "L" { remove(c); return }
        let v = rest.split(separator: " ").compactMap { Double($0) }.filter(\.isFinite)
        switch p[0] {
        case "M" where v.count == 2:
            c.lastSeen = Date()
            moveTo(c, CGPoint(x: c.pos.x + v[0], y: c.pos.y + v[1]))
        case "A" where v.count == 2:
            c.lastSeen = Date()
            let s = screen
            moveTo(c, CGPoint(x: s.minX + v[0] * s.width, y: s.minY + v[1] * s.height))
        case "D" where v.count == 1, "U" where v.count == 1:
            c.lastSeen = Date()
            guard let b = [1: 0, 2: 1, 3: 2][Int(max(0, min(v[0], 99)))] else { return }
            enqueue(c, p[0] == "D" ? .down(b) : .up(b))
        case "S" where v.count == 2:
            c.lastSeen = Date()
            // 120 Einheiten sind eine Raste, hier rund 30 Pixel
            enqueue(c, .scroll(-max(-3000, min(v[0], 3000)) / 4, -max(-3000, min(v[1], 3000)) / 4))
        default: break
        }
    }

    func moveTo(_ c: Client, _ p: CGPoint) {
        c.pos = clamp(p)
        place(c)
        if holder === c { mouse(.dragged, c.pos, heldButton) }
    }

    func handle(_ c: Client, _ m: [String: Any]) {
        guard let t = m["t"] as? String else { return }
        c.lastSeen = Date()
        if !c.joined { if t == "hello" { join(c, m) }; return }
        func num(_ k: String) -> Double { min(max((m[k] as? NSNumber)?.doubleValue ?? 0, -3000), 3000) }
        let button = (m["b"] as? NSNumber)?.intValue == 2 ? 2 : 0
        switch t {
        case "m":
            moveTo(c, CGPoint(x: c.pos.x + num("x"), y: c.pos.y + num("y")))
        case "d": enqueue(c, .down(button))
        case "u": enqueue(c, .up(button))
        case "s": enqueue(c, .scroll(num("x"), num("y")))
        default: break
        }
    }

    // MARK: Klicks nacheinander ausführen

    func enqueue(_ c: Client, _ k: Kind) {
        guard queue.count < 500 else { return }
        queue.append(Action(client: c, kind: k, point: c.pos, time: Date()))
        drain()
    }

    /// Solange jemand eine Taste hält, kommen nur dessen Aktionen dran; alle anderen warten.
    func drain() {
        while true {
            let i: Int?
            if let h = holder { i = queue.firstIndex { $0.client === h } }
            else {
                // Echte Maus (z. B. über Moonlight) zieht gerade: abwarten
                if !dryRun && (CGEventSource.buttonState(.combinedSessionState, button: .left)
                    || CGEventSource.buttonState(.combinedSessionState, button: .right)) { return }
                i = queue.isEmpty ? nil : 0
            }
            guard let i else { return }
            run(queue.remove(at: i))
        }
    }

    func run(_ a: Action) {
        let c = a.client
        switch a.kind {
        case .down(let b):
            guard holder == nil else { return }
            guard Date().timeIntervalSince(a.time) < staleClick else {
                c.send(["t": "expired"]); print("VERFALLEN \(c.name)"); return
            }
            let near = c.lastButton == b && hypot(a.point.x - c.lastClickPos.x, a.point.y - c.lastClickPos.y) < 5
            c.clickCount = near && a.time.timeIntervalSince(c.lastClick) < NSEvent.doubleClickInterval ? c.clickCount + 1 : 1
            c.lastClick = a.time
            c.lastClickPos = a.point
            c.lastButton = b
            home = CGEvent(source: nil)?.location ?? a.point
            holder = c
            heldButton = b
            mouse(.moved, a.point, b)
            mouse(.down, a.point, b, c.clickCount)
            print("DRÜCKEN \(c.name) \(["links", "Mitte", "rechts"][b]) \(Int(a.point.x)),\(Int(a.point.y)) x\(c.clickCount)")
        case .up(let b):
            guard holder === c, heldButton == b else { return }
            release(at: a.point)
        case .scroll(let x, let y):
            guard holder == nil, Date().timeIntervalSince(a.time) < staleClick else { return }
            let back = CGEvent(source: nil)?.location ?? a.point
            mouse(.moved, a.point, 0)
            if !dryRun {
                let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                wheel1: Int32(-y), wheel2: Int32(-x), wheel3: 0)
                e?.location = a.point
                e?.post(tap: .cghidEventTap)
            }
            mouse(.moved, back, 0)
        }
    }

    func release(at p: CGPoint) {
        guard let c = holder else { return }
        if hypot(p.x - c.lastClickPos.x, p.y - c.lastClickPos.y) >= 5 {
            mouse(.dragged, p, heldButton)
        }
        mouse(.up, p, heldButton, c.clickCount)
        holder = nil
        mouse(.moved, home, 0)
        print("LOSLASSEN \(c.name) \(Int(p.x)),\(Int(p.y))")
    }

    enum Phase { case moved, down, dragged, up }

    /// button: 0 links, 1 Mitte, 2 rechts
    func mouse(_ phase: Phase, _ p: CGPoint, _ button: Int, _ count: Int = 1) {
        if dryRun { return }
        let type: CGEventType
        switch phase {
        case .moved: type = .mouseMoved
        case .down: type = [.leftMouseDown, .otherMouseDown, .rightMouseDown][button]
        case .dragged: type = [.leftMouseDragged, .otherMouseDragged, .rightMouseDragged][button]
        case .up: type = [.leftMouseUp, .otherMouseUp, .rightMouseUp][button]
        }
        let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p,
                        mouseButton: [.left, .center, .right][button])
        e?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        e?.post(tap: .cghidEventTap)
    }

    func tick() {
        let now = Date()
        for c in Array(clients.values) where now.timeIntervalSince(c.lastSeen) > clientTimeout {
            c.conn?.cancel()
            remove(c)
        }
        failures = failures.filter { $0.value.until > now }
        drain()
    }

    var lastHoldPos = CGPoint.zero
    var lastHoldMove = Date()
    func checkHold() {
        guard let h = holder else { lastHoldMove = Date(); return }
        if h.pos != lastHoldPos { lastHoldPos = h.pos; lastHoldMove = Date() }
        else if Date().timeIntervalSince(lastHoldMove) > maxIdleHold { release(at: h.pos); drain() }
    }
}

// MARK: - Webseite

func isIPAddress(_ s: String) -> Bool {
    var v4 = in_addr(), v6 = in6_addr()
    return s.withCString { inet_pton(AF_INET, $0, &v4) == 1 || inet_pton(AF_INET6, $0, &v6) == 1 }
}

func plainHost(_ raw: String) -> String {
    var h = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if h.hasPrefix("["), let end = h.firstIndex(of: "]") {
        h = String(h[h.index(after: h.startIndex)..<end])
    }
    if let pct = h.firstIndex(of: "%") { h = String(h[..<pct]) }
    if h.hasPrefix("::ffff:") { h = String(h.dropFirst(7)) }
    if h.hasSuffix(".") { h = String(h.dropLast()) }
    return h
}

func hostAndPort(_ value: String) -> (String, UInt16?) {
    let v = value.trimmingCharacters(in: .whitespaces)
    if v.hasPrefix("[") {
        guard let end = v.firstIndex(of: "]") else { return (plainHost(v), nil) }
        let host = plainHost(String(v[...end]))
        let rest = v[v.index(after: end)...]
        if rest.first == ":", let p = UInt16(rest.dropFirst()) { return (host, p) }
        return (host, nil)
    }
    if v.filter({ $0 == ":" }).count == 1, let colon = v.lastIndex(of: ":"),
       let p = UInt16(v[v.index(after: colon)...]) {
        return (plainHost(String(v[..<colon])), p)
    }
    return (plainHost(v), nil)
}

func allowedWebHosts() -> Set<String> {
    let loopback: Set<String> = ["localhost", "127.0.0.1", "::1"]
    if bindHost == "127.0.0.1" || bindHost == "::1" { return loopback }
    var hosts: Set<String> = []
    if let bindHost {
        hosts.insert(bindHost)
    } else {
        hosts.formUnion(loopback)
        for a in Host.current().addresses { hosts.insert(plainHost(a)) }
    }
    for n in [Host.current().name, Host.current().localizedName].compactMap({ $0 }) {
        let h = plainHost(n)
        hosts.insert(h)
        if !h.hasSuffix(".local") { hosts.insert(h + ".local") }
    }
    return hosts
}

func originOK(_ origin: String?) -> Bool {
    guard let origin, !origin.isEmpty else { return true }
    guard origin.lowercased() != "null",
          let parts = URLComponents(string: origin),
          parts.scheme?.lowercased() == "http",
          parts.user == nil, parts.password == nil,
          parts.query == nil, parts.fragment == nil,
          parts.path.isEmpty || parts.path == "/",
          let host = parts.host.map(plainHost),
          allowedWebHosts().contains(host)
    else { return false }
    return (parts.port ?? 80) == Int(httpPort)
}

func hostHeaderOK(_ value: String?, port: UInt16) -> Bool {
    guard let value, !value.isEmpty else { return true }
    let (host, given) = hostAndPort(value)
    guard allowedWebHosts().contains(host) else { return false }
    if let given { return given == port }
    return port == 80
}

func requestAllowed(origin: String?, host: String?, port: UInt16) -> Bool {
    if origin == nil && (host == nil || host?.isEmpty == true) { return true }
    if host == nil || host?.isEmpty == true { return false }
    return hostHeaderOK(host, port: port) && originOK(origin)
}

func httpHeader(_ request: String, _ name: String) -> String? {
    let want = name.lowercased()
    for line in request.components(separatedBy: "\r\n").dropFirst() {
        if line.isEmpty { break }
        guard let colon = line.firstIndex(of: ":") else { continue }
        if line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == want {
            return String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
    }
    return nil
}

func localBindOK(_ conn: NWConnection) -> Bool {
    guard let bindHost else { return true }
    guard let endpoint = conn.currentPath?.localEndpoint,
          case let .hostPort(host, _) = endpoint else { return true }
    let local = plainHost("\(host)")
    if bindHost == "127.0.0.1" || bindHost == "::1" {
        return local == "127.0.0.1" || local == "::1" || local == "localhost"
    }
    return local == bindHost
}

func webParams(_ params: NWParameters) -> NWParameters {
    if bindHost == "127.0.0.1" || bindHost == "::1" { params.requiredInterfaceType = .loopback }
    return params
}

func serveHTTP(_ conn: NWConnection, page: Data) {
    var buffer = Data()
    func reply(_ status: String, _ body: Data) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(body.count)\r\nCache-Control: no-store\r\nX-Frame-Options: DENY\r\n"
            + "X-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in conn.cancel() })
    }
    func read() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, done, error in
            if let data { buffer.append(data) }
            guard buffer.range(of: Data("\r\n\r\n".utf8)) != nil else {
                if done || error != nil || buffer.count > 16384 { conn.cancel() } else { read() }
                return
            }
            let request = String(decoding: buffer, as: UTF8.self)
            let line = request.components(separatedBy: "\r\n")[0]
            guard localBindOK(conn),
                  requestAllowed(origin: httpHeader(request, "Origin"),
                                 host: httpHeader(request, "Host"), port: httpPort)
            else { reply("403 Forbidden", Data("Nicht erlaubt".utf8)); return }
            let ok = line.hasPrefix("GET / ") || line.hasPrefix("GET /?")
            reply(ok ? "200 OK" : "404 Not Found", ok ? page : Data("Nicht gefunden".utf8))
        }
    }
    conn.start(queue: .main)
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { conn.cancel() }
    read()
}

// MARK: - Start

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let hub = Hub()

func listen(_ params: NWParameters, _ port: UInt16, _ handler: @escaping (NWConnection) -> Void) -> NWListener {
    guard let l = try? NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!) else {
        fatalError("Port \(port) nicht verfügbar")
    }
    l.newConnectionHandler = handler
    l.stateUpdateHandler = { if case .failed(let e) = $0 { print("Port \(port): \(e)"); exit(1) } }
    l.start(queue: .main)
    return l
}
let wsOptions = NWProtocolWebSocket.Options()
wsOptions.autoReplyPing = true
wsOptions.maximumMessageSize = 4096
wsOptions.setClientRequestHandler(.main) { _, headers in
    let origin = headers.first { $0.name.lowercased() == "origin" }?.value
    let host = headers.first { $0.name.lowercased() == "host" }?.value
    let ok = requestAllowed(origin: origin, host: host, port: httpPort + 1)
    return NWProtocolWebSocket.Response(status: ok ? .accept : .reject, subprotocol: nil)
}
let tcp = NWProtocolTCP.Options()
tcp.noDelay = true
let wsParams = NWParameters(tls: nil, tcp: tcp)
wsParams.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

var listeners: [NWListener] = []
if webMode {
    guard let page = try? Data(contentsOf: baseDir.appendingPathComponent("steuerseite.html")) else {
        fatalError("steuerseite.html fehlt neben dem Programm")
    }
    listeners = [listen(webParams(.tcp), httpPort) { serveHTTP($0, page: page) },
                 listen(webParams(wsParams), httpPort + 1) { hub.accept($0) }]
}

// Lokaler Socket für Sunshine: nur für diesen Benutzer erreichbar, nicht über das Netzwerk
func openSocket() -> DispatchSourceRead {
    let path = ProcessInfo.processInfo.environment["TEAMZEIGER_SOCKET"]
        ?? NSHomeDirectory() + "/.config/teamzeiger/input.sock"
    let dir = (path as NSString).deletingLastPathComponent
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { fatalError("Socket-Pfad zu lang") }
    withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    let fd = socket(AF_UNIX, SOCK_DGRAM, 0)
    let inUse = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) }
    } == 0
    if inUse { print("TeamZeiger läuft bereits."); exit(0) }
    close(fd)
    unlink(path)
    let server = socket(AF_UNIX, SOCK_DGRAM, 0)
    var buffer: Int32 = 1 << 20
    setsockopt(server, SOL_SOCKET, SO_RCVBUF, &buffer, socklen_t(MemoryLayout<Int32>.size))
    _ = fcntl(server, F_SETFL, O_NONBLOCK)
    let old = umask(0o177)
    let bound = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, size) }
    }
    umask(old)
    guard bound == 0 else { fatalError("Socket nicht verfügbar: \(String(cString: strerror(errno)))") }
    let source = DispatchSource.makeReadSource(fileDescriptor: server, queue: .main)
    source.setEventHandler {
        var data = [UInt8](repeating: 0, count: 2048)
        while true {
            let n = recv(server, &data, data.count, 0)
            if n < 0 { break }
            hub.moonlightMessage(String(decoding: data[0..<n], as: UTF8.self))
        }
    }
    source.resume()
    return source
}
let sunshineSocket = openSocket()

// MARK: - Menüleiste: Wer ist dran?

final class NameUI: NSObject, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var window: NSWindow?
    let field = NSTextField(frame: NSRect(x: 20, y: 60, width: 280, height: 24))
    weak var target: Client?

    override init() {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "TeamZeiger")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let joined = hub.clients.values.filter(\.joined).sorted { $0.slot < $1.slot }
        menu.addItem(withTitle: joined.isEmpty ? "Team-Zeiger erscheinen ab zwei Geräten" : "Name ändern:",
                     action: nil, keyEquivalent: "")
        for c in joined {
            let i = menu.addItem(withTitle: c.name, action: #selector(pick(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = c
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "TeamZeiger beenden", action: #selector(quit), keyEquivalent: "").target = self
    }

    @objc func pick(_ sender: NSMenuItem) { if let c = sender.representedObject as? Client { ask(c) } }
    @objc func quit() { if let h = hub.holder { hub.release(at: h.pos) }; exit(0) }

    func ask(_ c: Client) {
        window?.close()
        target = c
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 130), styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = "Wer ist dran?"
        w.level = .floating
        let label = NSTextField(labelWithString: "Name für den Zeiger „\(c.name)“:")
        label.frame = NSRect(x: 20, y: 94, width: 280, height: 20)
        field.stringValue = c.remoteName.isEmpty ? "" : c.name
        let ok = NSButton(title: "OK", target: self, action: #selector(save))
        ok.frame = NSRect(x: 210, y: 14, width: 96, height: 32)
        ok.keyEquivalent = "\r"
        [label, field, ok].forEach { w.contentView?.addSubview($0) }
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(field)
    }

    @objc func save() {
        if let c = target { hub.rename(c, to: field.stringValue) }
        window?.close()
        window = nil
    }
}
let nameUI = NameUI()
hub.askName = { nameUI.ask($0) }

NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                       object: nil, queue: .main) { _ in
    hub.overlay.fit()
    for c in hub.clients.values where c.joined { c.pos = hub.clamp(c.pos); hub.place(c) }
}
let fast = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
    hub.checkHold()
    if !hub.queue.isEmpty { hub.drain() }
}
let slow = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    hub.tick()
    if let p = snapshotPath { hub.overlay.savePNG(p) }
}

// Beim Beenden eine gehaltene Maustaste loslassen
signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
let stops = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler { if let h = hub.holder { hub.release(at: h.pos) }; exit(0) }
    s.resume()
    return s
}

print("TeamZeiger läuft\(dryRun ? " (ohne Klicks)" : "").")
if webMode {
    print("Auf den Geräten im Browser öffnen:")
    if let bindHost {
        print("  http://\(bindHost.contains(":") ? "[\(bindHost)]" : bindHost):\(httpPort)")
    } else {
        for a in Host.current().addresses where a.contains(".") && !a.hasPrefix("127.") && !a.hasPrefix("169.254.") {
            print("  http://\(a):\(httpPort)")
        }
    }
    print("Zugangscode: \(accessCode)")
}
if !dryRun && !CGPreflightPostEventAccess() {
    print("Für Klicks fehlt noch die Freigabe unter Datenschutz & Sicherheit → Bedienungshilfen.")
    _ = CGRequestPostEventAccess()
}
app.run()
