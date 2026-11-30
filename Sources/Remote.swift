#if UNIFIED
import AppKit
import CoreImage
import SystemConfiguration
import AudioToolbox
import CoreAudio
#if !LEGACY
import Network
#endif

// «Mando en el iPhone». The TV has no remote, so the iPhone is one: a small web
// page served by this Mac only to devices on its own network, behind a
// six-digit code asked once per phone. It drives the controls of Corregir monitor.
enum PhoneRemoteHTTP {
    struct Request { let method: String; let path: String; let headers: [String: String]; let body: Data }
    struct Invalid: Error {}
    static let maxHead = 8192, maxBody = 2048
    // The request once it has fully arrived; nil while more is coming.
    static func parse(_ data: Data) throws -> Request? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            if data.count > maxHead { throw Invalid() }
            return nil
        }
        guard end.lowerBound - data.startIndex <= maxHead, let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { throw Invalid() }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/") else { throw Invalid() }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { throw Invalid() }
            headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard let length = Int(headers["content-length"] ?? "0"), (0...maxBody).contains(length) else { throw Invalid() }
        guard data.endIndex - end.upperBound >= length else { return nil }
        return Request(method: String(first[0]), path: String(first[1]), headers: headers, body: Data(data[end.upperBound..<(end.upperBound + length)]))
    }
    static func response(_ status: Int, type: String = "application/json; charset=utf-8", _ body: Data, extra: [String: String] = [:]) -> Data {
        let reasons = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 429: "Too Many Requests"]
        var head = "HTTP/1.1 \(status) \(reasons[status] ?? "OK")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nReferrer-Policy: no-referrer\r\n"
        for (name, value) in extra.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
        return Data((head + "\r\n").utf8) + body
    }
    static func json(_ status: Int, _ object: [String: Any], extra: [String: String] = [:]) -> Data {
        response(status, (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8), extra: extra)
    }
    // WebSocket (the pointer): the handshake answer and the frames.
    static func sha1(_ message: Data) -> Data {
        var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]
        var bytes = [UInt8](message), length = UInt64(bytes.count) * 8
        bytes.append(0x80)
        while bytes.count % 64 != 56 { bytes.append(0) }
        for i in (0..<8).reversed() { bytes.append(UInt8((length >> (UInt64(i) * 8)) & 0xff)) }
        func rotate(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }
        for chunk in stride(from: 0, to: bytes.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 80)
            for i in 0..<16 { w[i] = (0..<4).reduce(UInt32(0)) { ($0 << 8) | UInt32(bytes[chunk + i * 4 + $1]) } }
            for i in 16..<80 { w[i] = rotate(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1) }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4]
            for i in 0..<80 {
                let (f, k): (UInt32, UInt32) = i < 20 ? ((b & c) | (~b & d), 0x5A827999) : i < 40 ? (b ^ c ^ d, 0x6ED9EBA1) : i < 60 ? ((b & c) | (b & d) | (c & d), 0x8F1BBCDC) : (b ^ c ^ d, 0xCA62C1D6)
                let t = rotate(a, 5) &+ f &+ e &+ k &+ w[i]
                e = d; d = c; c = rotate(b, 30); b = a; a = t
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d; h[4] = h[4] &+ e
        }
        return Data(h.flatMap { v in (0..<4).map { UInt8((v >> (24 - UInt32($0) * 8)) & 0xff) } })
    }
    static func socketAccept(_ key: String) -> String {
        sha1(Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)).base64EncodedString()
    }
    enum Frame { case text(String), close, other }
    // One frame from the phone (masked, small), and how many bytes it took;
    // nil while more is coming. Throws on anything not expected.
    static func frame(_ data: Data) throws -> (Frame, Int)? {
        let b = [UInt8](data.prefix(14))
        guard b.count >= 2 else { return nil }
        let opcode = b[0] & 0x0f, masked = b[1] & 0x80 != 0
        var length = Int(b[1] & 0x7f), at = 2
        guard masked, b[0] & 0x80 != 0, length != 127 else { throw Invalid() }
        if length == 126 { guard b.count >= 4 else { return nil }; length = Int(b[2]) << 8 | Int(b[3]); at = 4 }
        guard length <= 512 else { throw Invalid() }
        guard data.count >= at + 4 + length else { return nil }
        let all = [UInt8](data.prefix(at + 4 + length)), mask = Array(all[at..<(at + 4)])
        let payload = (0..<length).map { all[at + 4 + $0] ^ mask[$0 % 4] }
        switch opcode {
        case 1: return (.text(String(decoding: payload, as: UTF8.self)), at + 4 + length)
        case 8: return (.close, at + 4 + length)
        default: return (.other, at + 4 + length)
        }
    }
    static func cookie(_ headers: [String: String], _ name: String) -> String? {
        for part in (headers["cookie"] ?? "").split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, pair[0] == name { return pair[1] }
        }
        return nil
    }
    // Only requests addressed to this Mac by its own name or by a number: a web
    // page that points another name at this Mac (DNS rebinding) gets nothing.
    static func validHost(_ host: String?, localName: String?) -> Bool {
        guard var h = host?.lowercased(), !h.isEmpty else { return false }
        if h.hasPrefix("[") { return h.contains("]") }
        if let colon = h.lastIndex(of: ":") { h = String(h[..<colon]) }
        if h == "localhost" || h == localName?.lowercased() { return true }
        let parts = h.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { !$0.isEmpty && $0.count <= 3 && $0.allSatisfy { $0.isASCII && $0.isNumber } }
    }
    // Only devices on one of this Mac's own networks, or this Mac itself.
    static func isLocal(_ remote: [UInt8]) -> Bool {
        if remote.count == 16, remote.prefix(10).allSatisfy({ $0 == 0 }), remote[10] == 0xff, remote[11] == 0xff { return isLocal(Array(remote.suffix(4))) }
        if remote.count == 4, remote[0] == 127 { return true }
        if remote.count == 16, remote == [UInt8](repeating: 0, count: 15) + [1] { return true }
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return false }
        defer { freeifaddrs(list) }
        var cursor = list
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr, let mask = entry.pointee.ifa_netmask, Int32(entry.pointee.ifa_flags) & IFF_UP != 0 else { continue }
            let family = Int32(address.pointee.sa_family)
            guard (family == AF_INET && remote.count == 4) || (family == AF_INET6 && remote.count == 16) else { continue }
            let own = bytes(address, family: family), net = bytes(mask, family: family)
            // A mask of all zeros would let in the whole internet.
            guard own.count == remote.count, net.count == remote.count, net.contains(where: { $0 != 0 }) else { continue }
            if remote.indices.allSatisfy({ remote[$0] & net[$0] == own[$0] & net[$0] }) { return true }
        }
        return false
    }
    private static func bytes(_ socket: UnsafeMutablePointer<sockaddr>, family: Int32) -> [UInt8] {
        let length = max(0, Int(socket.pointee.sa_len)), raw = UnsafeRawPointer(socket)
        if family == AF_INET {
            var a = sockaddr_in()
            withUnsafeMutableBytes(of: &a) { $0.copyMemory(from: UnsafeRawBufferPointer(start: raw, count: min(length, MemoryLayout<sockaddr_in>.size))) }
            return withUnsafeBytes(of: a.sin_addr) { Array($0) }
        }
        var a = sockaddr_in6()
        withUnsafeMutableBytes(of: &a) { $0.copyMemory(from: UnsafeRawBufferPointer(start: raw, count: min(length, MemoryLayout<sockaddr_in6>.size))) }
        return withUnsafeBytes(of: a.sin6_addr) { Array($0) }
    }
    // Same text, compared in the same time whatever it is.
    static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var difference: UInt8 = 0
        for i in x.indices { difference |= x[i] ^ y[i] }
        return difference == 0
    }
}

final class PhoneRemote {
    static let defaultPort: UInt16 = 8765
    static let enabledKey = "PrisonDisplay.remote.on", pinKey = "PrisonDisplay.remote.pin", tokensKey = "PrisonDisplay.remote.tokens"
    let port: UInt16
    var defaults = UserDefaults.standard
    // Main thread: what the phone shows, and what it asks (a message back when it cannot be done).
    var status: () -> [String: Any] = { [:] }
    var perform: (String, String?) -> String? = { _, _ in nil }
    // Pointer orders answered right away on the network queue (true = done).
    var pointer: ((String, String) -> Bool)?
    // Orders sent many times a second (pointer, keys): answered without the whole state.
    static let lightOrders: Set<String> = ["raton", "rueda", "clic", "tecla", "texto", "media"]
    // The app's icon for the phone's home screen (PNG), when there is one.
    var icon: Data?
    private(set) var running = false
    private(set) var problem: String?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "PrisonDisplay.remote")
    private var attempts: [String: [Date]] = [:]   // wrong codes from each address (queue)
    private var open = 0                             // connections being answered (queue)
    private final class Exchange {
        let connection: NWConnection, remote: [UInt8]
        var buffer = Data(), done = false, socket = false, seen = Date()
        init(_ connection: NWConnection, _ remote: [UInt8]) { self.connection = connection; self.remote = remote }
    }
    init(port: UInt16 = PhoneRemote.defaultPort) { self.port = port }
    var enabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }
    // Six digits, made once and kept until «Código nuevo».
    var pin: String {
        if let saved = defaults.string(forKey: Self.pinKey), saved.count == 6, saved.allSatisfy({ $0.isASCII && $0.isNumber }) { return saved }
        let made = String(format: "%06d", Int.random(in: 0...999_999))
        defaults.set(made, forKey: Self.pinKey)
        return made
    }
    // A new code: the phones already in have to enter it again.
    func newPin() {
        defaults.removeObject(forKey: Self.pinKey); defaults.removeObject(forKey: Self.tokensKey)
        _ = pin
    }
    private var tokens: [String] { defaults.stringArray(forKey: Self.tokensKey) ?? [] }
    private func addToken() -> String {
        let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        defaults.set(Array(([token] + tokens).prefix(5)), forKey: Self.tokensKey)
        return token
    }
    private func authorized(_ request: PhoneRemoteHTTP.Request) -> Bool {
        guard let token = PhoneRemoteHTTP.cookie(request.headers, "prison"), token.count == 64 else { return false }
        return tokens.contains { PhoneRemoteHTTP.same($0, token) }
    }
    // Returns what went wrong, or nil when it is listening.
    @discardableResult func start() -> String? {
        guard listener == nil else { return nil }
        guard let number = NWEndpoint.Port(rawValue: port) else { return "Puerto no válido." }
        do {
            let listener = try NWListener(using: .tcp, on: number)
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.stateUpdateHandler = { [weak self] state in
                guard case .failed(let error) = state else { return }
                DispatchQueue.main.async { self?.stop(); self?.problem = "El mando se ha parado: \(error)." }
            }
            listener.start(queue: queue)
            self.listener = listener; running = true; problem = nil
            return nil
        } catch {
            problem = "No se pudo abrir el mando en el puerto \(port): \(error)."
            return problem
        }
    }
    func stop() { listener?.cancel(); listener = nil; running = false }
    private func accept(_ connection: NWConnection) {
        guard open < 16, let remote = Self.address(connection), PhoneRemoteHTTP.isLocal(remote) else { connection.cancel(); return }
        let exchange = Exchange(connection, remote); open += 1
        connection.start(queue: queue)
        // Nobody keeps a connection open: each request from the phone is a short one.
        queue.asyncAfter(deadline: .now() + 15) { [weak self] in if !exchange.socket { self?.finish(exchange) } }
        receive(exchange)
    }
    private func receive(_ exchange: Exchange) {
        exchange.connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, complete, error in
            guard let self = self, !exchange.done else { return }
            if let data = data { exchange.buffer.append(data) }
            let request: PhoneRemoteHTTP.Request?
            do { request = try PhoneRemoteHTTP.parse(exchange.buffer) } catch { self.reply(exchange, PhoneRemoteHTTP.json(400, ["error": "Petición no válida."])); return }
            if let request = request { self.answer(request, exchange); return }
            if complete || error != nil { self.finish(exchange); return }
            self.receive(exchange)
        }
    }
    private func reply(_ exchange: Exchange, _ data: Data) {
        guard !exchange.done else { return }
        exchange.connection.send(content: data, completion: .contentProcessed { [weak self] _ in self?.queue.async { self?.finish(exchange) } })
    }
    private func readSocket(_ exchange: Exchange) {
        exchange.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            guard let self = self, !exchange.done else { return }
            if let data = data { exchange.buffer.append(data); exchange.seen = Date() }
            do {
                while let (frame, used) = try PhoneRemoteHTTP.frame(exchange.buffer) {
                    exchange.buffer = Data(exchange.buffer.dropFirst(used))
                    switch frame {
                    case .text(let message):
                        let parts = message.split(separator: " ", maxSplits: 1).map(String.init)
                        let order = ["m": "raton", "r": "rueda", "c": "clic"][parts.first ?? ""]
                        if let order = order, parts.count == 2 { _ = self.pointer?(order, parts[1]) }
                    case .close: self.finish(exchange); return
                    case .other: break
                    }
                }
            } catch { self.finish(exchange); return }
            if complete || error != nil || exchange.buffer.count > 8192 { self.finish(exchange); return }
            self.readSocket(exchange)
        }
    }
    // A pointer line nobody uses for two minutes is closed (the phone opens it again).
    private func watchSocket(_ exchange: Exchange) {
        queue.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self = self, !exchange.done else { return }
            if Date().timeIntervalSince(exchange.seen) > 120 { self.finish(exchange) } else { self.watchSocket(exchange) }
        }
    }
    private func finish(_ exchange: Exchange) {
        guard !exchange.done else { return }
        exchange.done = true; open -= 1; exchange.connection.cancel()
    }
    private func answer(_ request: PhoneRemoteHTTP.Request, _ exchange: Exchange) {
        guard PhoneRemoteHTTP.validHost(request.headers["host"], localName: Self.localName) else {
            reply(exchange, PhoneRemoteHTTP.json(403, ["error": "Dirección no válida."])); return
        }
        let path = String(request.path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        let own = request.headers["x-prison"] == "1"   // only the page's own script sends it
        switch (request.method, path) {
        case ("GET", "/"):
            reply(exchange, PhoneRemoteHTTP.response(200, type: "text/html; charset=utf-8", Data(PhoneRemotePage.current().utf8),
                                                    extra: ["Content-Security-Policy": "default-src 'self'; connect-src 'self' ws://\(request.headers["host"] ?? ""); img-src 'self' https://i.ytimg.com; script-src 'unsafe-inline'; style-src 'unsafe-inline'"]))
        case ("GET", "/icono.png"):
            if let icon = icon { reply(exchange, PhoneRemoteHTTP.response(200, type: "image/png", icon)) } else { reply(exchange, PhoneRemoteHTTP.json(404, ["error": "No existe."])) }
        case ("POST", "/entrar"):
            guard own else { reply(exchange, PhoneRemoteHTTP.json(403, ["error": "Petición no válida."])); return }
            let who = exchange.remote.map(String.init).joined(separator: "."), now = Date()
            let recent = (attempts[who] ?? []).filter { now.timeIntervalSince($0) < 60 }
            guard recent.count < 5 else { attempts[who] = recent; reply(exchange, PhoneRemoteHTTP.json(429, ["error": "Demasiados intentos. Espera un minuto."])); return }
            let given = (((try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any])?["codigo"] as? String ?? "").filter { $0.isASCII && $0.isNumber }
            guard PhoneRemoteHTTP.same(given, pin) else {
                attempts[who] = recent + [now]
                reply(exchange, PhoneRemoteHTTP.json(401, ["error": "Código incorrecto."])); return
            }
            attempts[who] = nil
            reply(exchange, PhoneRemoteHTTP.json(200, ["ok": true], extra: ["Set-Cookie": "prison=\(addToken()); Path=/; Max-Age=31536000; HttpOnly; SameSite=Strict"]))
        case ("GET", "/raton"):
            // The pointer's own line, kept open: every move goes at once.
            let host = request.headers["host"] ?? "", origin = request.headers["origin"] ?? ""
            guard authorized(request), origin == "http://" + host, request.headers["upgrade"]?.lowercased() == "websocket",
                  let key = request.headers["sec-websocket-key"], key.count < 64 else {
                reply(exchange, PhoneRemoteHTTP.json(403, ["error": "No."])); return
            }
            let head = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(PhoneRemoteHTTP.socketAccept(key))\r\n\r\n"
            exchange.socket = true; exchange.buffer = Data(); exchange.seen = Date()
            exchange.connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            NSLog("PRISON ratón: línea directa abierta")
            readSocket(exchange); watchSocket(exchange)
        case ("GET", "/estado"), ("POST", "/orden"):
            guard authorized(request) else { reply(exchange, PhoneRemoteHTTP.json(401, ["error": "Escribe el código."])); return }
            var order: String?, value: String?
            if request.method == "POST" {
                guard own, let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any], let asked = body["orden"] as? String else {
                    reply(exchange, PhoneRemoteHTTP.json(400, ["error": "Orden no válida."])); return
                }
                order = asked; value = body["valor"] as? String
            }
            let light = order.map { Self.lightOrders.contains($0) } ?? false
            // The pointer goes straight from here, without waiting for the app.
            if let order = order, let pointer = pointer, pointer(order, value ?? "") {
                reply(exchange, PhoneRemoteHTTP.json(200, [:])); return
            }
            DispatchQueue.main.async {
                let message = order.flatMap { self.perform($0, value) }
                var state: [String: Any] = light ? [:] : self.status()
                if let message = message { state["aviso"] = message }
                self.queue.async { self.reply(exchange, PhoneRemoteHTTP.json(200, state)) }
            }
        default:
            reply(exchange, PhoneRemoteHTTP.json(404, ["error": "No existe."]))
        }
    }
    static func address(_ connection: NWConnection) -> [UInt8]? {
        guard case .hostPort(let host, _) = connection.endpoint else { return nil }
        switch host {
        case .ipv4(let address): return [UInt8](address.rawValue)
        #if !LEGACY
        case .ipv6(let address): return [UInt8](address.rawValue)
        #endif
        default: return nil
        }
    }
    // This Mac's name on the network (imac-de-xuso.local) and its numbers.
    static var localName: String? {
        guard let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty else { return nil }
        return name + ".local"
    }
    static func localAddresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var result: [String] = [], cursor = list
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr, Int32(address.pointee.sa_family) == AF_INET, Int32(entry.pointee.ifa_flags) & IFF_UP != 0,
                  String(cString: entry.pointee.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { result.append(String(cString: host)) }
        }
        return result
    }
}

extension PhoneRemote {
    // The app's icon on a dark square, for «Añadir a pantalla de inicio». Main thread.
    static func makeIcon() -> Data? {
        guard let image = NSApp?.applicationIconImage,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 180, pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        NSColor(calibratedRed: 0.06, green: 0.067, blue: 0.083, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 180, height: 180).fill()
        image.draw(in: NSRect(x: 14, y: 14, width: 152, height: 152))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
    // The page address as a QR code, for the iPhone's camera.
    static func qr(_ text: String, size: CGFloat) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage"); filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage, code.extent.width > 0 else { return nil }
        let scale = max(1, (size / code.extent.width).rounded(.down))
        let image = code.samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: image)
        let result = NSImage(size: rep.size); result.addRepresentation(rep)
        return result
    }
}

// What the phone does on this Mac: pointer, keys, media keys (they need the
// Accessibility permission, like the shared mouse) and the sound volume.
enum PhoneControls {
    static var allowed: Bool { AXIsProcessTrusted() }
    static let missing = "Falta el permiso de Accesibilidad para PRISON DISPLAY en este Mac (Ajustes → Privacidad y seguridad → Accesibilidad)."
    private static func post(_ event: CGEvent?) { event?.post(tap: .cghidEventTap) }
    static func move(dx: Double, dy: Double) {
        guard let p = CGEvent(source: nil)?.location else { return }
        let all = CorrectionDisplays.online().reduce(CGRect.null) { $0.union(CGDisplayBounds($1)) }
        guard !all.isNull else { return }
        let next = CGPoint(x: min(max(p.x + dx, all.minX), all.maxX - 1), y: min(max(p.y + dy, all.minY), all.maxY - 1))
        post(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: next, mouseButton: .left))
    }
    static func click(_ kind: String) {
        guard let p = CGEvent(source: nil)?.location else { return }
        let right = kind == "derecho"
        let types: [CGEventType] = right ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp]
        for count in 1...(kind == "doble" ? 2 : 1) {
            for type in types {
                let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: right ? .right : .left)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(count)); post(event)
            }
        }
    }
    // The phone's moves arrive in uneven bursts over Wi‑Fi: the pointer glides
    // through each one (a little every 8 ms) instead of jumping.
    private static let glideQueue = DispatchQueue(label: "PrisonDisplay.pointer")
    private static var owedX = 0.0, owedY = 0.0, glider: DispatchSourceTimer?, idleTicks = 0
    private static func glideTick() {
        if abs(owedX) < 0.5 && abs(owedY) < 0.5 {
            idleTicks += 1
            if idleTicks > 60 { glider?.cancel(); glider = nil }
            return
        }
        idleTicks = 0
        let close = abs(owedX) < 2 && abs(owedY) < 2
        let sx = close ? owedX : owedX * 0.45, sy = close ? owedY : owedY * 0.45
        owedX -= sx; owedY -= sy
        move(dx: sx, dy: sy)
    }
    // Measured for the log: moves since the last look and the longest wait between two.
    private static var moves = 0, maxGap = 0.0, lastMove: Date?
    private static var minOffset: Double?, lateSum = 0.0, lateMax = 0.0, timed = 0, sendGap = 0.0, lastSent: Double?
    static func takeStats() -> (moves: Int, maxGap: Int, lateAverage: Int, lateMax: Int, sendGap: Int) {
        glideQueue.sync {
            let out = (moves, Int(maxGap * 1000), timed > 0 ? Int(lateSum / Double(timed)) : -1, Int(lateMax), Int(sendGap))
            moves = 0; maxGap = 0; lateSum = 0; lateMax = 0; timed = 0; sendGap = 0
            if let last = lastMove, Date().timeIntervalSince(last) > 0.5 { lastMove = nil; lastSent = nil }
            return out
        }
    }
    private static func flush() { if owedX != 0 || owedY != 0 { move(dx: owedX, dy: owedY); owedX = 0; owedY = 0 } }
    static func perform(_ order: String, _ text: String) {
        glideQueue.async {
            switch order {
            case "raton":
                let d = text.split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { Double($0) }
                guard d.count == 2 || d.count == 3, d[0].isFinite, d[1].isFinite, abs(d[0]) <= 3000, abs(d[1]) <= 3000 else { return }
                let now = Date()
                if let last = lastMove { maxGap = max(maxGap, now.timeIntervalSince(last)) }
                lastMove = now; moves += 1
                // With the phone's clock: how much later than the quickest one this move arrived.
                if d.count == 3, d[2].isFinite {
                    let offset = now.timeIntervalSince1970 * 1000 - d[2]
                    if minOffset == nil || offset < minOffset! { minOffset = offset }
                    let late = offset - (minOffset ?? offset)
                    lateSum += late; lateMax = max(lateMax, late); timed += 1
                    if let sent = lastSent { sendGap = max(sendGap, d[2] - sent) }
                    lastSent = d[2]
                }
                owedX += d[0]; owedY += d[1]
                if glider == nil {
                    let timer = DispatchSource.makeTimerSource(queue: glideQueue)
                    timer.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
                    timer.setEventHandler { glideTick() }
                    glider = timer; idleTicks = 0; timer.resume()
                }
            case "rueda": if let amount = Int32(text), abs(amount) <= 3000 { scroll(amount) }
            case "clic": if ["izquierdo", "derecho", "doble"].contains(text) { flush(); click(text) }
            default: break
            }
        }
    }
    static func scroll(_ amount: Int32) { post(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0)) }
    static let keys: [String: CGKeyCode] = ["intro": 36, "espacio": 49, "borrar": 51, "esc": 53, "tab": 48, "izquierda": 123, "derecha": 124, "abajo": 125, "arriba": 126, "f": 3]
    static func key(_ name: String) -> Bool {
        guard let code = keys[name] else { return false }
        post(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)); post(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false))
        return true
    }
    static func type(_ text: String) {
        for character in text {
            if character == "\n" { _ = key("intro"); continue }
            let units = Array(String(character).utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units); post(event)
            }
        }
    }
    // Play/pause, next and previous, as the keys of a Mac keyboard (YouTube in
    // the browser, Music, Spotify…).
    static func media(_ name: String) -> Bool {
        guard let key = ["play": 16, "siguiente": 17, "anterior": 18][name] else { return false }
        for down in [true, false] {
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00), timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: (key << 16) | ((down ? 0xa : 0xb) << 8), data2: -1)
            post(event?.cgEvent)
        }
        return true
    }
}

// YouTube in Brave or Google Chrome on this Mac. AppleScript finds the tab
// (it never launches a browser that is not open), brings it forward and,
// when the browser allows «JavaScript from Apple Events», drives the video
// itself; otherwise it falls back to YouTube's keyboard shortcuts.
enum BrowserVideo {
    enum Site: String {
        case youtube, netflix
        var label: String { self == .youtube ? "YouTube" : "Netflix" }
        var host: String { self == .youtube ? "youtube.com" : "netflix.com" }
        var home: String { self == .youtube ? "https://www.youtube.com" : "https://www.netflix.com/browse" }
        // Netflix is in Chrome; YouTube in whichever is open.
        var browsers: [(String, String)] { self == .youtube ? BrowserVideo.browsers : BrowserVideo.browsers.reversed() }
        func search(_ words: String) -> URL? {
            var parts = URLComponents(string: self == .youtube ? "https://www.youtube.com/results" : "https://www.netflix.com/search")
            parts?.queryItems = [URLQueryItem(name: self == .youtube ? "search_query" : "q", value: words)]
            return parts?.url
        }
        var info: String {
            switch self {
            case .youtube: return "(function(){var v=document.querySelector('video');var o={t:document.title.replace(/^[(][0-9]+[)] /,'').replace(/ - YouTube$/,'')};if(v){o.p=v.paused;o.c=v.currentTime||0;o.d=isFinite(v.duration)?v.duration:0;o.r=v.playbackRate;o.m=v.muted;var P=document.getElementById('movie_player');o.vo=P&&P.getVolume?P.getVolume():Math.round(v.volume*100)}o.l=" + BrowserVideo.listing + ";return JSON.stringify(o)})()"
            case .netflix: return "(function(){var v=document.querySelector('video');var e=document.querySelector('[data-uia=video-title]');var t=e?[...e.childNodes].map(function(x){return x.textContent.trim()}).filter(Boolean).join(' · '):document.title;var o={t:t,intro:!!document.querySelector('[data-uia=player-skip-intro],[data-uia=player-skip-recap],[data-uia=player-skip-preplay]')};if(v){o.p=v.paused;o.c=v.currentTime||0;o.d=isFinite(v.duration)?v.duration:0;o.m=v.muted;o.vo=Math.round(v.volume*100)}return JSON.stringify(o)})()"
            }
        }
        func action(_ name: String) -> String? {
            if name.hasPrefix("nav:") {
                let way = String(name.dropFirst(4))
                return ["arriba", "abajo", "izquierda", "derecha", "ok"].contains(way) ? BrowserVideo.navigation.replacingOccurrences(of: "DIRECCION", with: way) : nil
            }
            if name == "volver" { return "history.back()" }
            let video = "var v=document.querySelector('video');"
            if self == .netflix {
                // Netflix's own player: changing the video's time directly breaks it.
                let player = video + "var a=null;try{var vp=netflix.appContext.state.playerApp.getAPI().videoPlayer;var ids=vp.getAllPlayerSessionIds();a=vp.getVideoPlayerBySessionId(ids[ids.length-1])}catch(e){}"
                switch name {
                case "play": return player + "if(a){a.isPaused()?a.play():a.pause()}else if(v){v.paused?v.play():v.pause()}"
                case "atras": return player + "if(a)a.seek(Math.max(0,a.getCurrentTime()-10000))"
                case "adelante": return player + "if(a)a.seek(a.getCurrentTime()+10000)"
                case "anterior": return player + "if(a)a.seek(0)"
                case "siguiente": return "var b=document.querySelector('[data-uia=control-next],[data-uia=next-episode-seamless-button]');if(b)b.click()"
                case "silencio": return player + "if(a)a.setMuted(!a.isMuted());else if(v)v.muted=!v.muted"
                case "volmas", "volmenos":
                    let step = name == "volmas" ? "0.1" : "-0.1"
                    return player + "if(a&&a.setVolume){a.setVolume(Math.max(0,Math.min(1,a.getVolume()+\(step))));if(a.isMuted())a.setMuted(false)}else if(v){v.volume=Math.max(0,Math.min(1,v.volume+\(step)));v.muted=false}"
                case "saltar": return "var b=document.querySelector('[data-uia=player-skip-intro],[data-uia=player-skip-recap],[data-uia=player-skip-preplay]');if(b)b.click()"
                default:
                    guard name.hasPrefix("ir:"), let f = Double(name.dropFirst(3)), f.isFinite, (0...1).contains(f) else { return nil }
                    return player + "if(a)a.seek(Math.floor(a.getDuration()*\(f)))"
                }
            }
            switch name {
            case "play": return video + "if(v){v.paused?v.play():v.pause()}"
            case "atras": return video + "if(v)v.currentTime=Math.max(0,v.currentTime-10)"
            case "adelante": return video + "if(v)v.currentTime=v.currentTime+10"
            case "siguiente": return "var b=document.querySelector('.ytp-next-button');if(b)b.click()"
            case "anterior": return video + "if(v&&v.currentTime>3)v.currentTime=0;else history.back()"
            case "silencio": return video + "if(v)v.muted=!v.muted"
            case "volmas", "volmenos":
                let step = name == "volmas" ? "10" : "-10"
                return video + "var P=document.getElementById('movie_player');if(P&&P.setVolume){P.setVolume(Math.max(0,Math.min(100,P.getVolume()+\(step))));if(P.isMuted())P.unMute()}else if(v){v.volume=Math.max(0,Math.min(1,v.volume+\(step)/100));v.muted=false}"
            case "subtitulos": return "var b=document.querySelector('.ytp-subtitles-button');if(b)b.click()"
            case "lento": return video + "if(v)v.playbackRate=Math.max(0.25,v.playbackRate-0.25)"
            case "rapido": return video + "if(v)v.playbackRate=Math.min(2,v.playbackRate+0.25)"
            default:
                guard name.hasPrefix("ir:"), let f = Double(name.dropFirst(3)), f.isFinite, (0...1).contains(f) else { return nil }
                return video + "if(v&&isFinite(v.duration))v.currentTime=v.duration*\(f)"
            }
        }
        // The site's own keys, for when the browser does not allow JavaScript.
        var keys: [String: (CGKeyCode, Bool)] {
            self == .youtube
                ? ["play": (40, false), "atras": (38, false), "adelante": (37, false), "siguiente": (45, true), "anterior": (35, true),
                   "silencio": (46, false), "volmas": (126, false), "volmenos": (125, false), "subtitulos": (8, false), "lento": (43, true), "rapido": (47, true), "pantalla": (3, false),
                   "nav:arriba": (126, false), "nav:abajo": (125, false), "nav:izquierda": (123, false), "nav:derecha": (124, false), "nav:ok": (36, false)]
                : ["play": (49, false), "atras": (123, false), "adelante": (124, false), "silencio": (46, false), "volmas": (126, false), "volmenos": (125, false), "saltar": (1, false), "pantalla": (3, false),
                   "nav:arriba": (126, false), "nav:abajo": (125, false), "nav:izquierda": (123, false), "nav:derecha": (124, false), "nav:ok": (36, false)]
        }
    }
    static let browsers = [("com.brave.Browser", "Brave Browser"), ("com.google.Chrome", "Google Chrome")]
    // Arrows and OK like a TV: a purple frame moves between the videos the
    // page shows (pictures that are links) and OK opens the framed one.
    static let navigation = "(function(d){var W=window,S=W.__pdSel;function vis(e){var r=e.getBoundingClientRect();return r.width>50&&r.height>30&&e.offsetParent!==null}var all=[].slice.call(document.querySelectorAll('a[href]')).filter(function(a){return a.querySelector('img')&&vis(a)});[].slice.call(document.querySelectorAll('[data-uia=play-button],[data-uia=player-skip-intro]')).forEach(function(b){if(vis(b))all.push(b)});function mark(e){if(W.__pdSel){W.__pdSel.style.outline=W.__pdOld||'';W.__pdSel.style.outlineOffset=''}W.__pdSel=e;W.__pdOld=e.style.outline;e.style.outline='5px solid #8f7cf6';e.style.outlineOffset='3px';e.scrollIntoView({block:'center',inline:'center',behavior:'smooth'});return 'ok'}if(d==='ok'){if(S&&document.contains(S)){S.click();return 'clic'}return 'nada'}if(!S||!document.contains(S)||!vis(S)){var b0=null,s0=1e9;all.forEach(function(e){var r=e.getBoundingClientRect();if(r.top<-5||r.top>innerHeight)return;var v=r.top*2+r.left;if(v<s0){s0=v;b0=e}});return b0?mark(b0):'nada'}var c=S.getBoundingClientRect(),cx=c.left+c.width/2,cy=c.top+c.height/2,best=null,bd=1e9;all.forEach(function(e){if(e===S||S.contains(e)||e.contains(S))return;var r=e.getBoundingClientRect(),x=r.left+r.width/2-cx,y=r.top+r.height/2-cy,a,b;if(d==='derecha'){a=x;b=y}else if(d==='izquierda'){a=-x;b=y}else if(d==='abajo'){a=y;b=x}else{a=-y;b=x}if(a<10)return;var s=a+Math.abs(b)*2.5;if(s<bd){bd=s;best=e}});if(best)return mark(best);W.scrollBy(0,d==='abajo'?innerHeight*0.6:(d==='arriba'?-innerHeight*0.6:0));return 'borde'})('DIRECCION')"
    // The videos the YouTube page shows (home, search, subscriptions, or the
    // ones beside the video being watched): id, title and channel.
    static let listing = "(function(){var out=[],seen={},now=(location.search.match(/v=([A-Za-z0-9_-]{11})/)||[])[1];document.querySelectorAll('a[href*=watch]').forEach(function(a){if(out.length>=40)return;var m=(a.getAttribute('href')||'').match(/v=([A-Za-z0-9_-]{11})/);if(!m||seen[m[1]]||m[1]===now)return;var r=a.closest('ytd-rich-item-renderer,ytd-video-renderer,ytd-compact-video-renderer,ytd-grid-video-renderer,ytd-playlist-video-renderer,yt-lockup-view-model,ytd-playlist-panel-video-renderer');if(!r)return;var te=r.querySelector('#video-title,h3 a,h3');var t=te?(te.getAttribute('title')||te.textContent||'').trim():'';if(!t)return;var c=null;r.querySelectorAll('a').forEach(function(x){var h=x.getAttribute('href')||'';if(!c&&(h.indexOf('/@')===0||h.indexOf('/channel/')===0)&&x.textContent.trim())c=x});if(!c)c=r.querySelector('.ytContentMetadataViewModelMetadataText,.yt-content-metadata-view-model__metadata-text');seen[m[1]]=1;out.push({i:m[1],t:t.slice(0,140),c:c?c.textContent.trim().slice(0,60):''})});return out})()"
    struct Found { let app: NSRunningApplication; let name: String }
    // The browser chosen on the phone for each site ("brave", "chrome" or automatic).
    static func preferred(_ site: Site) -> String { UserDefaults.standard.string(forKey: "PrisonDisplay.video.\(site.rawValue)") ?? "" }
    static func setPreferred(_ site: Site, _ value: String) {
        UserDefaults.standard.set(["brave", "chrome"].contains(value) ? value : "", forKey: "PrisonDisplay.video.\(site.rawValue)")
        cached[site] = nil; lists[site] = nil
    }
    static func browsers(_ site: Site) -> [(String, String)] {
        switch preferred(site) {
        case "brave": return [browsers[0]]
        case "chrome": return [browsers[1]]
        default: return site.browsers
        }
    }
    static func running(_ site: Site) -> [Found] {
        let found = browsers(site).compactMap { id, name in NSRunningApplication.runningApplications(withBundleIdentifier: id).first.map { Found(app: $0, name: name) } }
        return found.enumerated().sorted { ($0.element.app.isActive ? 0 : 1, $0.offset) < ($1.element.app.isActive ? 0 : 1, $1.offset) }.map { $0.element }
    }
    static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    // Everything that talks to the browser runs here, never on the main
    // thread: macOS may hold an AppleScript while it asks for permission.
    static let queue = DispatchQueue(label: "local.airedisplay.video")
    private static let ignorePipe: Void = { signal(SIGPIPE, SIG_IGN) }()
    // osascript in a separate process, so a stuck answer can be cut off.
    private static func run(_ source: String, timeout: Double = 20) -> (String?, String?) {
        let process = Process(), output = Pipe(), errors = Pipe(), input = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-"]
        process.standardInput = input; process.standardOutput = output; process.standardError = errors
        _ = ignorePipe
        do { try process.run() } catch { return (nil, "error") }
        // write(2), not FileHandle: a closed pipe must not stop the app.
        let fd = input.fileHandleForWriting.fileDescriptor, bytes = Array(source.utf8)
        var sent = 0
        while sent < bytes.count {
            let n = bytes[sent...].withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if n <= 0 { break }; sent += n
        }
        input.fileHandleForWriting.closeFile()
        let done = DispatchSemaphore(value: 0)
        var outData = Data(), errData = Data()
        DispatchQueue.global().async { outData = output.fileHandleForReading.readDataToEndOfFile(); done.signal() }
        DispatchQueue.global().async { errData = errors.fileHandleForReading.readDataToEndOfFile(); done.signal() }
        lock.lock(); busyMark = Date(); lock.unlock()
        defer { lock.lock(); busyMark = nil; lock.unlock() }
        if done.wait(timeout: .now() + timeout) == .timedOut || done.wait(timeout: .now() + 2) == .timedOut {
            process.terminate(); return (nil, "tiempo")
        }
        process.waitUntilExit()
        let text = String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if process.terminationStatus != 0 {
            let problem = String(decoding: errData, as: UTF8.self)
            return (nil, problem.contains("-1743") ? "permiso" : (problem.isEmpty ? "error" : problem))
        }
        return (text, nil)
    }
    // For the phone, from the main thread: the last state read, a message
    // and whether the Mac is waiting for an answer.
    private static var cached: [Site: [String: Any]] = [:]
    private static var lists: [Site: [[String: String]]] = [:]
    private static var message: (String, Date)?
    private static var reading = false, pending = 0
    static func request(_ job: @escaping () -> String?) -> String? {
        // Too many taps at once: drop this one (the phone shows if the Mac is stuck).
        if pending >= 3 { return nil }
        pending += 1
        queue.async {
            let answer = job()
            DispatchQueue.main.async { pending -= 1; message = answer.map { ($0, Date()) } }
        }
        return nil
    }
    static let waiting = "El Mac está esperando: si en el iMac hay una ventana que pide controlar el navegador, pulsa «Aceptar»."
    static func snapshot(_ site: Site) -> [String: Any] {
        if !reading {
            reading = true
            queue.async {
                var state = status(site)
                if let list = state["lista"] as? [[String: String]] { state["lista"] = nil; DispatchQueue.main.async { lists[site] = list } }
                DispatchQueue.main.async { cached[site] = state; reading = false }
            }
        }
        var out = cached[site] ?? ["sitio": site.rawValue, "navegador": "", "pestana": false, "cargando": true]
        if let (text, when) = message, Date().timeIntervalSince(when) < 12 { out["aviso"] = text }
        lock.lock(); let since = busyMark; lock.unlock()
        if let since = since, Date().timeIntervalSince(since) > 4 { out["aviso"] = waiting }
        if let list = lists[site] { out["lista"] = list }
        out["preferido"] = preferred(site)
        return out
    }
    private static let lock = NSLock()
    private static var busyMark: Date?
    // Puts the site's tab in front of its window and the window in front,
    // then runs the JavaScript (or answers "si"); "no" when there is no tab.
    static func script(_ name: String, _ site: Site, javascript: String?, address: Bool = false) -> String {
        let host = quoted(site.host)
        let tail = javascript.map { "tell application \(quoted(name)) to return execute active tab of front window javascript \(quoted($0))" }
            ?? (address ? "tell application \(quoted(name)) to return URL of active tab of front window" : "return \"si\"")
        return """
        tell application \(quoted(name))
        if (count of windows) is 0 then return "no"
        if URL of active tab of front window contains \(host) then return my seguir()
        repeat with w in windows
        set i to 0
        repeat with t in tabs of w
        set i to i + 1
        if URL of t contains \(host) then
        set active tab index of w to i
        set index of w to 1
        return my seguir()
        end if
        end repeat
        end repeat
        return "no"
        end tell
        on seguir()
        \(tail)
        end seguir
        """
    }
    // Reads the site's tab without bringing it forward.
    static func lookScript(_ name: String, _ site: Site, javascript: String?) -> String {
        let read = javascript.map { "execute t javascript \(quoted($0))" } ?? "title of t", host = quoted(site.host)
        return """
        tell application \(quoted(name))
        if (count of windows) is 0 then return "no"
        set t to active tab of front window
        if URL of t contains \(host) then return \(read)
        repeat with w in windows
        repeat with t in tabs of w
        if URL of t contains \(host) then return \(read)
        end repeat
        end repeat
        return "no"
        end tell
        """
    }
    // When the browser refused JavaScript, try it again a minute later (the
    // user may have just allowed it).
    private static var refusedAt: Date?
    static var javascriptOff: Bool {
        get { refusedAt.map { Date().timeIntervalSince($0) < 60 } ?? false }
        set { refusedAt = newValue ? Date() : nil }
    }
    private static func press(_ app: NSRunningApplication, _ code: CGKeyCode, _ flags: CGEventFlags, after: Double) {
        DispatchQueue.main.async { app.activate(options: [.activateIgnoringOtherApps]) }
        DispatchQueue.main.asyncAfter(deadline: .now() + after) {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
                event?.flags = flags
                event?.post(tap: .cghidEventTap)
            }
        }
    }
    // Returns a message for the phone, or nil when it worked.
    static func perform(_ site: Site, _ name: String) -> String? {
        if name == "abrir" { return open(site, URL(string: site.home)!) }
        if site == .youtube, let page = ["inicio": "https://www.youtube.com", "suscripciones": "https://www.youtube.com/feed/subscriptions",
                                         "historial": "https://www.youtube.com/feed/history", "despues": "https://www.youtube.com/playlist?list=WL"][name] {
            return open(site, URL(string: page)!)
        }
        if site == .youtube, name.hasPrefix("ver:") {
            let id = String(name.dropFirst(4))
            guard id.count == 11, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return "Vídeo no válido." }
            if let problem = open(site, URL(string: "https://www.youtube.com/watch?v=\(id)")!) { return problem }
            // Once it loads, the video in full screen.
            queue.asyncAfter(deadline: .now() + 3.5) {
                guard !javascriptOff, PhoneControls.allowed, let browser = running(site).first,
                      run(script(browser.name, site, javascript: "document.fullscreenElement?'1':'0'")).0 == "0" else { return }
                press(browser.app, 3, [], after: 0.2)
            }
            return nil
        }
        if name.hasPrefix("buscar:") {
            let words = String(name.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words.isEmpty, let url = site.search(String(words.prefix(150))) else { return nil }
            return open(site, url)
        }
        let open = running(site)
        if open.isEmpty { NSLog("PRISON vídeo: «%@» sin navegador abierto (elegido «%@»)", name, preferred(site)) }
        guard !open.isEmpty else { return "Abre \(site.label) en Brave o en Chrome en el Mac." }
        if name == "pantalla" {
            // On a video, the site's F (the video fills the screen); anywhere
            // else, the browser's full screen (Ctrl+Cmd+F). Pressing again undoes it.
            // With JavaScript: look first, then put or take away full screen.
            let look = "JSON.stringify({fs:!!document.fullscreenElement,win:innerHeight>=screen.height-2&&innerWidth>=screen.width-2,watch:location.pathname.indexOf('/watch')===0})"
            if !javascriptOff, PhoneControls.allowed {
                for browser in open {
                    let (answer, problem) = run(script(browser.name, site, javascript: look))
                    if problem == "permiso" { return permission(browser.name) }
                    if answer == "no" { continue }
                    guard problem == nil, let data = answer?.data(using: .utf8), let state = (try? JSONSerialization.jsonObject(with: data)) as? [String: Bool] else { javascriptOff = true; break }
                    let browserKeys: CGEventFlags = [.maskCommand, .maskControl]
                    if state["fs"] == true {
                        // The video fills the screen: leave it, and the browser's full screen too.
                        _ = run(script(browser.name, site, javascript: "document.exitFullscreen();'ok'"))
                        queue.asyncAfter(deadline: .now() + 1.2) {
                            let again = run(script(browser.name, site, javascript: look)).0.flatMap { $0.data(using: .utf8) }.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Bool] }
                            if again?["win"] == true { press(browser.app, 3, browserKeys, after: 0.2) }
                        }
                    } else if state["win"] == true {
                        press(browser.app, 3, browserKeys, after: 0.2)
                    } else {
                        press(browser.app, 3, state["watch"] == true ? [] : browserKeys, after: 0.3)
                    }
                    return nil
                }
            }
            for browser in open {
                let (answer, problem) = run(script(browser.name, site, javascript: nil, address: true))
                if problem == "permiso" { return permission(browser.name) }
                guard let address = answer, address != "no", problem == nil else { continue }
                guard PhoneControls.allowed else { return PhoneControls.missing }
                let watching = address.contains("/watch")
                press(browser.app, 3, watching ? [] : [.maskCommand, .maskControl], after: 0.3)
                return nil
            }
            return "No encuentro ninguna pestaña de \(site.label)."
        }
        let js = site.action(name)
        if js == nil && site.keys[name] == nil { return "Orden desconocida." }
        var chosen: Found?
        for browser in open {
            if let js = js, !javascriptOff {
                let (answer, problem) = run(script(browser.name, site, javascript: js))
                if problem == "permiso" { return permission(browser.name) }
                if answer == "no" { continue }
                if problem == nil { return nil }
                javascriptOff = true
            }
            let (answer, problem) = run(script(browser.name, site, javascript: nil))
            if problem == "permiso" { return permission(browser.name) }
            if answer == "no" { continue }
            chosen = browser; break
        }
        guard let browser = chosen else { return "No encuentro ninguna pestaña de \(site.label) en Brave ni en Chrome." }
        guard let (code, shift) = site.keys[name] else { return nil }
        guard PhoneControls.allowed else { return PhoneControls.missing }
        press(browser.app, code, shift ? .maskShift : [], after: 0.25)
        return nil
    }
    // Chrome's people (profiles) on this Mac: [folder, name].
    static func chromeProfiles() -> [[String]] {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome/Local State")
        guard let data = try? Data(contentsOf: file), let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cache = (root["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] else { return [] }
        return cache.keys.sorted { $0 == "Default" ? true : ($1 == "Default" ? false : $0.localizedStandardCompare($1) == .orderedAscending) }.map { key in
            let entry = cache[key] ?? [:], name = entry["name"] as? String ?? key, account = entry["gaia_name"] as? String ?? ""
            return [key, account.isEmpty || account == name ? name : "\(name) · \(account)"]
        }
    }
    // «… en la tele»: takes the site's tab (or opens one, in the chosen Chrome
    // person for Netflix) to the given screen area, picks the Netflix profile
    // and puts it in full screen there.
    static func toScreen(_ site: Site, _ area: CGRect, chromeProfile: String? = nil, netflixProfile: String? = nil, opened: Bool = false) -> String? {
        let open = running(site)
        let withTab = open.first { run(lookScript($0.name, site, javascript: nil)).0.map { $0 != "no" } ?? false }
        if withTab == nil, !opened {
            // Open a window in the right Chrome person, or start a browser.
            let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")
            if let profile = chromeProfile, let chrome = chrome, preferred(site) != "brave", chromeProfiles().contains(where: { $0[0] == profile }) {
                let process = Process()
                process.executableURL = chrome.appendingPathComponent("Contents/MacOS/Google Chrome")
                process.arguments = ["--profile-directory=\(profile)", site.home]
                do { try process.run() } catch { return "No se pudo abrir Chrome." }
                queue.asyncAfter(deadline: .now() + 4) { _ = toScreen(site, area, netflixProfile: netflixProfile, opened: true) }
                return nil
            }
            if open.isEmpty {
                guard let app = browsers(site).lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.0) }).first else {
                    return "No encuentro Brave ni Chrome en el Mac."
                }
                if #available(macOS 10.15, *) { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
                else { _ = try? NSWorkspace.shared.launchApplication(at: app, options: [], configuration: [:]) }
                queue.asyncAfter(deadline: .now() + 4) { _ = toScreen(site, area, netflixProfile: netflixProfile, opened: true) }
                return nil
            }
        }
        guard let chosen = withTab ?? running(site).first else { return "No encuentro Brave ni Chrome abiertos." }
        let box = "{\(Int(area.minX)), \(Int(area.minY)), \(Int(area.maxX)), \(Int(area.maxY))}"
        let (answer, problem) = run("""
            tell application \(quoted(chosen.name))
            set wid to missing value
            repeat with w in windows
            set i to 0
            repeat with t in tabs of w
            set i to i + 1
            if URL of t contains \(quoted(site.host)) then
            set active tab index of w to i
            set wid to id of w
            exit repeat
            end if
            end repeat
            if wid is not missing value then exit repeat
            end repeat
            if wid is missing value then
            set nueva to make new window
            set URL of active tab of nueva to \(quoted(site.home))
            set wid to id of nueva
            end if
            set target to window id wid
            try
            set bounds of target to \(box)
            end try
            set index of target to 1
            activate
            return URL of active tab of target
            end tell
            """)
        if problem == "permiso" { return permission(chosen.name) }
        if let problem = problem { return "No se pudo llevar \(site.label) a la tele: \(problem)" }
        guard PhoneControls.allowed else { return PhoneControls.missing }
        let watching = answer?.contains("/watch") ?? false
        if site == .netflix, !watching, let wanted = netflixProfile?.filter({ $0.isLetter || $0.isNumber || $0 == " " }).prefix(40), !wanted.isEmpty {
            // Netflix's «¿Quién está viendo?»: choose the profile by its name.
            let pick = "(function(n){var l=[...document.querySelectorAll('.profile-name,[data-uia=profile-link] span,.profile-link span')];var e=l.find(function(x){return x.textContent.trim().toLowerCase()===n});if(e){(e.closest('a')||e).click();return '1'}return '0'})('\(wanted.lowercased())')"
            queue.asyncAfter(deadline: .now() + 2) { _ = run(script(chosen.name, site, javascript: pick)) }
        }
        queue.asyncAfter(deadline: .now() + (watching ? 1.2 : 3)) {
            if !javascriptOff, run(script(chosen.name, site, javascript: "document.fullscreenElement?'1':'0'")).0 == "1" { return }
            // On a video, the site's F; elsewhere the browser's full screen (Ctrl+Cmd+F).
            press(chosen.app, 3, watching ? [] : [.maskCommand, .maskControl], after: 0.2)
        }
        return nil
    }
    static func permission(_ name: String) -> String {
        "Falta el permiso para que PRISON DISPLAY controle \(name): en el Mac, Ajustes → Privacidad y seguridad → Automatización."
    }
    private static func open(_ site: Site, _ url: URL) -> String? {
        if let browser = running(site).first {
            let (_, problem) = run("""
                tell application \(quoted(browser.name))
                if (count of windows) is 0 then make new window
                if URL of active tab of front window contains \(quoted(site.host)) then
                set URL of active tab of front window to \(quoted(url.absoluteString))
                else
                tell front window to make new tab with properties {URL:\(quoted(url.absoluteString))}
                end if
                activate
                end tell
                """)
            if problem == "permiso" { return permission(browser.name) }
            if problem == nil { return nil }
        }
        let installed = browsers(site).lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.0) }.first
        guard let app = installed else { NSWorkspace.shared.open(url); return nil }
        if #available(macOS 10.15, *) { NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
        else { _ = try? NSWorkspace.shared.open([url], withApplicationAt: app, options: [], configuration: [:]) }
        return nil
    }
    // What the phone shows: browser, title, time…
    static func status(_ site: Site) -> [String: Any] {
        var out: [String: Any] = ["sitio": site.rawValue, "navegador": "", "js": !javascriptOff, "pestana": false]
        if site == .netflix { out["perfilesChrome"] = chromeProfiles() }
        let open = running(site)
        guard let first = open.first else { return out }
        out["navegador"] = first.name
        var browser = first, answer: String?, problem: String?
        for candidate in open {
            browser = candidate; out["navegador"] = candidate.name
            (answer, problem) = run(lookScript(candidate.name, site, javascript: javascriptOff ? nil : site.info))
            if problem == "permiso" { out["aviso"] = permission(candidate.name); return out }
            if answer != "no" { break }
        }
        if answer == "no" { out["navegador"] = first.name; return out }
        out["pestana"] = true
        if problem != nil && !javascriptOff {
            javascriptOff = true; out["js"] = false
            (answer, problem) = run(lookScript(browser.name, site, javascript: nil))
        }
        if javascriptOff, let title = answer { out["t"] = title.replacingOccurrences(of: " - YouTube", with: ""); return out }
        if let answer = answer, let data = answer.data(using: .utf8), var j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if let list = j.removeValue(forKey: "l") as? [[String: Any]] {
                out["lista"] = list.map { item in ["i": item["i"] as? String ?? "", "t": item["t"] as? String ?? "", "c": item["c"] as? String ?? ""] }.filter { $0["i"]?.count == 11 }
            }
            for (k, v) in j { out[k] = v }
        }
        return out
    }
}

// The volume of this Mac's sound output (no permission needed).
enum SystemVolume {
    private static func output() -> AudioObjectID? {
        var device = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else { return nil }
        return device
    }
    // 'vmvc': the virtual main volume, the one the volume keys move.
    private static var volumeAddress = AudioObjectPropertyAddress(mSelector: 0x766D7663, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    private static var muteAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
    static var level: Double? {
        guard let device = output() else { return nil }
        var value = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        guard AudioHardwareServiceGetPropertyData(device, &volumeAddress, 0, nil, &size, &value) == noErr else { return nil }
        return Double(value)
    }
    static func set(_ level: Double) {
        guard let device = output() else { return }
        var value = Float32(min(max(level, 0), 1))
        _ = AudioHardwareServiceSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }
    static var muted: Bool {
        get {
            guard let device = output() else { return false }
            var value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &value) == noErr && value != 0
        }
        set {
            guard let device = output() else { return }
            var value = UInt32(newValue ? 1 : 0)
            _ = AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        }
    }
}

// The page on the iPhone: Spanish, dark, big buttons, no outside files.
enum PhoneRemotePage {
    // A newer page for this same version of the app, put in place without
    // reinstalling it (Tools/mando-al-imac.sh): «mando-<versión>.html» in
    // ~/Library/Application Support/PRISON DISPLAY. An app update ignores it.
    static func current() -> String {
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return html }
        let file = folder.appendingPathComponent("PRISON DISPLAY/mando-\(version).html")
        guard let data = try? Data(contentsOf: file), data.count < 600_000, let text = String(data: data, encoding: .utf8),
              text.contains("<title>Mando de la tele</title>") else { return html }
        return text
    }
    static let html = """
    <!doctype html><html lang="es"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
    <meta name="apple-mobile-web-app-capable" content="yes"><meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
    <meta name="apple-mobile-web-app-title" content="Mando TV"><meta name="theme-color" content="#0f1115">
    <link rel="apple-touch-icon" href="/icono.png"><link rel="icon" href="/icono.png"><title>Mando de la tele</title>
    <style>
    :root{color-scheme:dark;--bg:#0f1115;--card:#181b22;--card2:#252a34;--line:#4d5565;--lineCtl:#69768a;--text:#f5f6f8;--dim:#b7bdc8;--accent:#6b57d9;--accent2:#b9adff;--ok:#4cd08a;--warn:#ffb657;--red:#ff7070;--yt:#ff4e45;--nf:#e50914}
    *{box-sizing:border-box;-webkit-tap-highlight-color:transparent;-webkit-user-select:none;user-select:none}
    html{text-size-adjust:100%;-webkit-text-size-adjust:100%}
    html,body{margin:0;background:var(--bg);color:var(--text);font:17px/1.35 -apple-system,system-ui,sans-serif;overscroll-behavior:none}
    body{padding:calc(env(safe-area-inset-top) + 8px) calc(env(safe-area-inset-right) + 14px) calc(env(safe-area-inset-bottom) + 96px) calc(env(safe-area-inset-left) + 14px)}
    header{display:flex;align-items:center;gap:10px;margin:4px 2px 12px;flex-wrap:wrap}
    header h1{font-size:24px;margin:0;flex:1 1 auto;min-width:0;font-weight:800}
    #tamano{width:auto;min-height:44px;min-width:52px;padding:4px 12px;border-radius:99px;font-weight:800;flex:none;font-size:17px}
    .pill{font-size:15px;font-weight:700;padding:8px 12px;border-radius:99px;background:var(--card2);color:var(--dim);white-space:nowrap;display:flex;align-items:center;gap:7px}
    .pill:before{content:'';width:10px;height:10px;border-radius:50%;background:currentColor}
    .pill.ok{background:rgba(76,208,138,.16);color:var(--ok)}.pill.off{background:rgba(255,112,112,.15);color:var(--red)}.pill.warn{background:rgba(255,182,87,.15);color:var(--warn)}
    #aviso{color:#1a1200;background:var(--warn);border-radius:16px;padding:12px 14px;margin:0 0 12px;font-size:16px;font-weight:600;line-height:1.35}#aviso:empty{display:none}
    section{background:var(--card);border:1px solid var(--line);border-radius:22px;padding:16px;margin:0 0 14px}
    h2{font-size:17px;color:var(--text);margin:0 0 12px;font-weight:700}
    h2 small{display:block;font-size:15px;color:var(--dim);font-weight:400;margin-top:2px}
    button{font:inherit;color:var(--text);background:var(--card2);border:1px solid var(--lineCtl);border-radius:16px;min-height:56px;padding:10px;width:100%;display:flex;align-items:center;justify-content:center;gap:8px;transition:transform .08s,background .15s;touch-action:manipulation;font-weight:600}
    button:active{transform:scale(.95);background:#323846}
    button.on{background:var(--accent);border-color:var(--accent);color:#fff}
    button:disabled{opacity:.45}button.tenue{opacity:.55}
    :focus-visible{outline:3px solid var(--accent2);outline-offset:2px}
    svg{width:28px;height:28px;fill:none;stroke:currentColor;stroke-width:2.2;stroke-linecap:round;stroke-linejoin:round;flex:none}
    .row{display:flex;gap:10px;flex-wrap:wrap}.row>*{flex:1 1 110px}
    .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:10px}
    .chips{display:flex;gap:8px;overflow-x:auto;scrollbar-width:none;margin:0 -16px;padding:2px 16px}.chips::-webkit-scrollbar{display:none}
    .chips button{width:auto;white-space:nowrap;min-height:48px;padding:8px 16px;border-radius:99px;flex:none}
    .estadoFila{display:flex;align-items:center;gap:12px}.estadoTexto{flex:1;text-align:left}.estadoTexto b{display:block;font-size:18px;margin:0 0 2px}.estadoTexto .center{text-align:left;font-size:15px}
    .power{width:64px;height:64px;border-radius:50%;margin:0;flex:none;min-height:0;background:rgba(255,112,112,.12);border:3px solid rgba(255,112,112,.5);color:var(--red)}
    .power.on{background:rgba(76,208,138,.14);border-color:rgba(76,208,138,.65);color:var(--ok)}
    .power svg{width:30px;height:30px;stroke-width:2.6}
    .center{text-align:center;color:var(--dim);font-size:16px}
    .tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(120px,1fr));gap:12px}
    .tile{min-height:112px;flex-direction:column;gap:6px;font-size:19px;font-weight:800;border-radius:20px}
    .tile svg{width:44px;height:44px}.tile.yt svg{color:var(--yt)}.tile.nf svg{color:var(--nf);stroke-width:2.8}
    .tile small{font-size:14px;font-weight:500;color:var(--dim)}
    .ctl{flex-direction:column;gap:4px;font-size:14px;min-height:80px}.ctl svg{width:32px;height:32px}
    .ctl.on{font-weight:700}
    .vol{display:flex;align-items:center;gap:12px}.vol button{width:72px;flex:none;min-height:64px}
    .bar{flex:1;height:14px;border-radius:99px;background:var(--card2);overflow:hidden}.bar i{display:block;height:100%;background:var(--accent);width:0;transition:width .2s}
    .ajuste{display:flex;align-items:center;gap:10px;margin:0 0 10px}.ajuste button{width:68px;flex:none;min-height:60px}.ajuste div{flex:1;text-align:center}.ajuste span{display:block;color:var(--dim);font-size:15px}.ajuste b{font-size:22px;font-variant-numeric:tabular-nums}
    #pad{height:calc(min(52vh,400px) / var(--z,1));border-radius:22px;background:radial-gradient(circle at 50% 40%,#1f2430,#14171d);border:2px solid var(--lineCtl);touch-action:none;display:flex;align-items:center;justify-content:center;color:var(--dim);font-size:16px;padding:18px;text-align:center;line-height:1.5}
    #pad.toca{border-color:var(--accent)}
    input[type=text],input[inputmode]{font:inherit;width:100%;padding:14px;border-radius:16px;border:1px solid var(--lineCtl);background:#0b0d11;color:var(--text);-webkit-user-select:text;user-select:text;min-height:56px}
    select{font:inherit;padding:12px;border-radius:14px;border:1px solid var(--lineCtl);background:var(--card2);color:var(--text);min-width:150px;min-height:50px}
    .field{display:flex;justify-content:space-between;align-items:center;gap:12px;margin:4px 0 14px;flex-wrap:wrap}.field span{color:var(--text)}.field select{max-width:100%}
    .switch{width:64px;height:38px;border-radius:99px;background:var(--card2);border:1px solid var(--lineCtl);position:relative;flex:none;min-height:0;padding:0}
    .switch:after{content:'';position:absolute;top:3px;left:3px;width:30px;height:30px;border-radius:50%;background:#b7bdc8;transition:left .15s}
    .switch.on{background:var(--accent);border-color:var(--accent)}.switch.on:after{left:29px;background:#fff}
    nav{position:fixed;left:0;right:0;bottom:0;display:flex;background:rgba(15,17,21,.95);-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px);border-top:1px solid var(--line);padding:6px calc(env(safe-area-inset-right) + 6px) calc(env(safe-area-inset-bottom) + 4px) calc(env(safe-area-inset-left) + 6px);z-index:5}
    nav button{background:none;border:none;flex-direction:column;gap:3px;font-size:13px;color:var(--dim);min-height:58px;padding:4px;border-radius:14px;font-weight:600}
    nav button.on{background:rgba(143,124,246,.18);color:var(--accent2);font-weight:800}nav svg{width:27px;height:27px}
    .page{display:none}.page.on{display:block}
    .secciones{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin:0 0 4px}.secciones button{min-height:48px;padding:8px;font-size:16px}
    .grande .tiles{grid-template-columns:repeat(auto-fit,minmax(150px,1fr))}
    .grande .field select{width:100%;min-width:0}.grande select{min-width:0}
    .grande .ajuste{display:grid;grid-template-columns:56px 1fr 56px;gap:8px}.grande .ajuste button{width:56px}
    .grande #ytPlay{width:72px;height:72px}
    .grande .lista button{flex-direction:column;align-items:stretch}.grande .lista img{width:100%;height:auto;aspect-ratio:16/9}
    .grande nav button{font-size:12px}.grande .cruz{max-width:100%}
    body.nf .solo-yt,body:not(.nf) .solo-nf{display:none!important}
    .seg{display:flex;gap:4px;background:var(--card2);border:1px solid var(--lineCtl);border-radius:18px;padding:4px;margin:0 0 14px}
    .seg button{border:none;background:none;min-height:52px;border-radius:14px;font-size:18px;font-weight:700;color:var(--dim)}
    .seg button.on{background:var(--accent);color:#fff}
    .seg svg{width:24px;height:24px}
    .cruz{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;max-width:320px;margin:0 auto}.cruz button{min-height:74px}.cruz svg{width:34px;height:34px}
    .cruz .ok{border-radius:50%;background:var(--accent);border-color:var(--accent);color:#fff;font-weight:800;font-size:20px}
    .lista{display:flex;flex-direction:column;gap:10px}.lista button{display:flex;justify-content:flex-start;align-items:flex-start;gap:12px;padding:8px;text-align:left;min-height:0}
    .lista img{width:136px;height:76px;border-radius:12px;object-fit:cover;flex:none;background:#0b0d11}.lista b{display:block;font-size:16px;font-weight:600;line-height:1.3;display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden}.lista small{display:block;color:var(--dim);font-size:14px;margin-top:4px;font-weight:400}
    .ahora small{color:var(--dim);font-size:15px;display:block;margin:0 2px 4px}
    .yttitulo{font-size:19px;font-weight:700;line-height:1.3;margin:0 2px 12px;min-height:24px}
    .barraCaja{height:44px;display:flex;align-items:center;margin:0 0 2px}#ytBarra{position:relative;height:18px;width:100%;border-radius:99px;background:var(--card2);overflow:hidden;cursor:pointer;touch-action:none;border:1px solid var(--lineCtl)}#ytBarra i{display:block;height:100%;background:var(--accent);width:0;transition:width .15s}#ytBarra:focus-visible{outline:3px solid var(--accent2);outline-offset:3px}.tiempos{display:flex;justify-content:space-between;color:var(--dim);font-size:15px;margin:0 2px 12px;font-variant-numeric:tabular-nums}
    .reproductor{display:flex;align-items:center;gap:10px;flex-wrap:wrap}.reproductor>button{flex:1 1 64px}
    #ytPlay{width:96px;height:96px;flex:none;border-radius:50%;min-height:0;flex-direction:column;gap:2px;font-size:13px}#ytPlay svg{width:38px;height:38px}
    #ytSilencio{flex:none;width:56px;padding:8px}#ytSilencio span{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0)}
    details{background:var(--card);border:1px solid var(--line);border-radius:22px;margin:0 0 14px;overflow:hidden}
    summary{list-style:none;display:flex;align-items:center;gap:12px;padding:16px;font-size:18px;font-weight:700;min-height:64px;cursor:pointer}
    summary::-webkit-details-marker{display:none}
    summary:after{content:'';margin-left:auto;width:11px;height:11px;border-right:3px solid var(--dim);border-bottom:3px solid var(--dim);transform:rotate(45deg);transition:transform .15s}
    details[open] summary:after{transform:rotate(-135deg)}
    summary small{display:block;font-size:14px;color:var(--dim);font-weight:400}
    details>div{padding:0 16px 16px}
    details h3{font-size:16px;margin:16px 0 10px;color:var(--dim);font-weight:600}
    #codigo{font-size:32px;letter-spacing:.3em;text-align:center;margin-bottom:12px}
    p{color:var(--dim);margin:0 0 12px;line-height:1.45}.nota{font-size:15px;margin:12px 2px 0}[hidden]{display:none!important}
    .con{display:flex;align-items:center;gap:10px;font-size:16px;font-weight:700;margin:0 0 12px;line-height:1.35;padding:12px 14px;border-radius:16px;background:var(--card2)}.con:before{content:'';width:16px;height:16px;box-shadow:0 0 10px currentColor;border-radius:50%;background:currentColor;flex:none}.con span{flex:1}.con button{width:auto;flex:none;min-height:44px;padding:8px 14px;border-radius:12px;background:rgba(0,0,0,.18);border-color:currentColor;color:inherit;font-size:15px}.con.bien{color:var(--ok);background:rgba(76,208,138,.13)}.con.lenta{color:var(--warn);background:rgba(255,182,87,.14)}.con.mal{background:rgba(255,112,112,.15);color:var(--red)}
    #toast{position:fixed;left:calc(env(safe-area-inset-left) + 16px);right:calc(env(safe-area-inset-right) + 16px);bottom:calc(env(safe-area-inset-bottom) + 84px);background:#f5f6f8;color:#111;font-weight:700;font-size:17px;text-align:center;padding:14px 16px;border-radius:16px;box-shadow:0 8px 30px rgba(0,0,0,.5);opacity:0;transform:translateY(10px);transition:opacity .2s,transform .2s;pointer-events:none;z-index:6}
    #toast.ve{opacity:1;transform:none}
    @media (orientation:landscape) and (max-height:500px){
    body{padding-top:calc(env(safe-area-inset-top) + 4px);padding-bottom:calc(env(safe-area-inset-bottom) + 70px)}
    header{margin:0 2px 6px}header h1{font-size:20px}
    section{padding:12px;margin-bottom:10px}
    #p-mando.on{display:grid;grid-template-columns:1fr 1fr;gap:10px;align-items:start}
    #p-mando.on>section{margin:0}
    #p-mando.on>section:nth-child(1){grid-column:1;grid-row:1}
    #p-mando.on>section:nth-child(2){grid-column:1;grid-row:2}
    #p-mando.on>section:nth-child(3){grid-column:2;grid-row:1 / span 2}
    #p-mando.on>section:nth-child(4){grid-column:2;grid-row:3}
    #p-mando.on>details{grid-column:1 / -1}
    #p-raton.on{display:grid;grid-template-columns:1fr 1fr;gap:10px;align-items:start}
    #p-raton.on>section{margin:0}
    #p-youtube.on{display:grid;grid-template-columns:1fr 1fr;gap:10px;align-items:start}
    #p-youtube.on>section{margin:0}
    #p-youtube.on>section:nth-child(1){grid-column:1;grid-row:1 / span 3}
    #p-youtube.on>section:nth-child(2){grid-column:2;grid-row:1}
    #p-youtube.on>section:nth-child(3){grid-column:2;grid-row:2}
    #p-youtube.on>section:nth-child(4){grid-column:2;grid-row:3}
    #p-youtube.on>section:nth-child(5){grid-column:1;grid-row:4}
    #p-youtube.on>details{grid-column:2;grid-row:4}
    }
    @media (prefers-reduced-motion:reduce){*{transition:none!important}}
    </style></head><body>
    <header><h1 id="tituloPagina">Mando</h1><button id="tamano" aria-label="Cambiar el tamaño de las letras">Aa</button><span class="pill" id="estado" role="status" aria-live="polite">Conectando…</span></header>
    <div class="con" id="conexion" role="status" aria-live="polite"><span id="conexionTexto">Conectando con el iMac…</span><button id="reintentar" hidden>Reintentar</button></div>
    <div id="aviso" role="alert"></div>
    <section id="entrar" hidden><h2>Código del mando</h2><p>Escribe el código de 6 cifras que sale en el Mac: PRISON DISPLAY → Corregir monitor → Mando en el iPhone, o en el icono de arriba.</p>
    <input id="codigo" inputmode="numeric" pattern="[0-9]*" autocomplete="one-time-code" maxlength="6" placeholder="000000" aria-label="Código de 6 cifras"><button class="on" id="entrarBoton" style="min-height:64px">Entrar</button></section>
    <main id="mando" hidden>
    <div class="page" id="p-mando">
    <section><div class="estadoFila"><div class="estadoTexto"><b id="estadoMando">La tele</b><div class="center" id="negroTexto"></div></div><button class="power" id="negro" aria-label="Encender o apagar la tele"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3v8"/><path d="M6.6 6.6a7.5 7.5 0 1 0 10.8 0"/></svg></button></div>
    <button class="on" id="empezar" hidden style="margin:12px 0 0;min-height:64px">Empezar la corrección</button></section>
    <section><h2>¿Qué ponemos?<small>Lo abre en la tele a pantalla completa</small></h2><div class="tiles">
    <button class="tile yt" data-tele="youtube"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="2" y="5" width="20" height="14" rx="4"/><path d="M10 9l5 3-5 3z" fill="currentColor"/></svg>YouTube</button>
    <button class="tile nf" data-tele="netflix"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 3v18M17 3v18M7 3l10 18"/></svg>Netflix</button></div>
    <button id="pantallaMando" style="margin-top:12px"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"/></svg><span id="pantallaTexto">Pantalla completa</span></button></section>
    <section><h2>Ahora<small id="mandoSitio">YouTube</small></h2>
    <div class="yttitulo" id="mandoTitulo">…</div>
    <button class="on solo-nf" data-yt="saltar" id="mandoSaltar" hidden style="margin:0 0 12px;min-height:60px">Saltar intro</button>
    <div class="row">
    <button class="ctl" data-yt="volver"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h11a5 5 0 0 1 0 10h-3"/></svg><span>Volver</span></button>
    <button class="ctl" data-yt="silencio"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M17 9l4 6M21 9l-4 6"/></svg><span>Silenciar</span></button>
    <button class="ctl on" data-yt="play"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 4l13 8-13 8z" fill="currentColor"/></svg><span class="ptext">Play</span></button>
    </div>
    <div class="row" style="margin-top:10px">
    <button class="ctl" data-yt="atras"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 12a9 9 0 1 0 3-6.7"/><path d="M3 4v5h5"/></svg>−10 s</button>
    <button class="ctl" data-yt="adelante"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12a9 9 0 1 1-3-6.7"/><path d="M21 4v5h-5"/></svg>+10 s</button>
    </div></section>
    <section><h2>Volumen del iMac</h2><div class="vol">
    <button data-vol="-" aria-label="Bajar el volumen del iMac"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12h14"/></svg></button><div class="bar" role="progressbar" aria-label="Volumen del iMac" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0"><i class="volBarra"></i></div>
    <button data-vol="+" aria-label="Subir el volumen del iMac"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg></button></div>
    <button id="silencio" style="margin-top:12px"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M17 9l4 6M21 9l-4 6"/></svg><span>Silenciar</span></button></section>
    <details><summary><div>Teclas del Mac<small>Si el vídeo no responde</small></div></summary><div>
    <div class="grid"><button data-media="anterior">Anterior</button><button data-media="play">Play / Pausa</button><button data-media="siguiente">Siguiente</button></div></div></details>
    </div>
    <div class="page" id="p-youtube">
    <div class="seg" id="sitios" role="tablist"><button data-sitio="youtube" role="tab">YouTube</button><button data-sitio="netflix" role="tab">Netflix</button></div>
    <section class="ahora"><div class="row" style="align-items:center;margin-bottom:8px"><button id="ytVolver" data-yt="volver" style="flex:none;width:auto;min-width:100px"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h11a5 5 0 0 1 0 10h-3"/></svg><span>Volver</span></button><button class="ctl silencioIcono" data-yt="silencio" id="ytSilencio" aria-label="Silenciar el vídeo"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M17 9l4 6M21 9l-4 6"/></svg><span>Silenciar</span></button><small id="ytNavegador" style="flex:1;text-align:right">YouTube</small></div>
    <div class="yttitulo" id="ytTitulo" aria-live="polite">…</div>
    <button class="on solo-nf" data-yt="saltar" id="ytSaltar" hidden style="margin:0 0 12px;min-height:60px">Saltar intro</button>
    <div class="barraCaja" id="barraCaja"><div id="ytBarra" role="slider" tabindex="0" aria-label="Ir a un momento del vídeo" aria-valuemin="0" aria-valuemax="0" aria-valuenow="0" aria-valuetext="0:00 de 0:00"><i id="ytProgreso"></i></div></div><div class="tiempos"><span id="ytAhora"></span><span id="ytTotal"></span></div>
    <div class="reproductor"><button class="ctl" data-yt="atras"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 12a9 9 0 1 0 3-6.7"/><path d="M3 4v5h5"/></svg>−10 s</button>
    <button class="on" data-yt="play" id="ytPlay" aria-label="Reproducir o pausar"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 4l13 8-13 8z" fill="currentColor"/></svg><span class="ptext">Play</span></button>
    <button class="ctl" data-yt="adelante"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12a9 9 0 1 1-3-6.7"/><path d="M21 4v5h-5"/></svg>+10 s</button></div>
    <div class="row" style="margin-top:12px"><button data-yt="anterior"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M19 5 9 12l10 7z" fill="currentColor"/><path d="M5 5v14"/></svg>Anterior</button><button data-yt="siguiente">Siguiente<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 5l10 7-10 7z" fill="currentColor"/><path d="M19 5v14"/></svg></button></div>
    <div class="row" style="margin-top:10px"><button id="ytTele"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="2" y="5" width="20" height="13" rx="2"/><path d="M8 21h8"/></svg><span id="ytTeleTexto">En la tele</span></button>
    <button data-yt="pantalla"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"/></svg>Pantalla completa</button></div>
    <p class="nota" id="ytNota"></p></section>
    <section><h2>Volumen del vídeo</h2>
    <div class="ajuste"><button data-yt="volmenos" aria-label="Bajar el volumen del vídeo"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12h14"/></svg></button><div><span>Del vídeo</span><b id="ytVol" class="volVideoTexto" aria-live="polite">–</b></div><button data-yt="volmas" aria-label="Subir el volumen del vídeo"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg></button></div></section>
    <section><h2 id="buscarTitulo">Buscar en YouTube</h2><div class="row"><input type="text" id="ytBuscar" placeholder="Canción, vídeo, canal…" aria-label="Qué buscar" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false" enterkeyhint="search"><button style="flex:none;width:auto;min-width:100px" id="ytBuscarBoton" class="on">Buscar</button></div></section>
    <section class="solo-yt"><h2>Elegir vídeo</h2><div class="secciones" id="ytSecciones"><button data-yt="inicio">Inicio</button><button data-yt="suscripciones">Suscripciones</button><button data-yt="historial">Historial</button><button data-yt="despues">Ver más tarde</button></div>
    <h2 id="listaTitulo" style="margin-top:16px">Vídeos</h2><div class="lista" id="lista"></div><p class="nota" id="listaNota"></p></section>
    <section><h2>Moverse por la pantalla<small>Las flechas mueven un marco morado por la tele; OK lo abre</small></h2><div class="cruz">
    <button data-yt="volver" aria-label="Volver a la página anterior"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h11a5 5 0 0 1 0 10h-3"/></svg></button><button data-yt="nav:arriba" aria-label="Arriba"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 15l6-6 6 6"/></svg></button><span></span>
    <button data-yt="nav:izquierda" aria-label="Izquierda"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6"/></svg></button><button class="ok" data-yt="nav:ok">OK</button><button data-yt="nav:derecha" aria-label="Derecha"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg></button>
    <span></span><button data-yt="nav:abajo" aria-label="Abajo"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg></button><span></span></div></section>
    <details id="masControles"><summary><div>Más controles<small id="masTexto">Silencio, subtítulos, velocidad</small></div></summary><div>
    <div class="grid"><button data-yt="silencio"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9h4l5-4v14l-5-4H4z"/><path d="M17 9l4 6M21 9l-4 6"/></svg><span>Silenciar</span></button><button data-yt="subtitulos" class="solo-yt">Subtítulos</button><button data-yt="saltar" class="solo-nf">Saltar intro</button></div>
    <div class="vol solo-yt" style="margin-top:12px"><button data-yt="lento" aria-label="Más lento"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12h14"/></svg></button><div class="center" style="flex:1;color:var(--text)" id="ytVelocidad">Velocidad</div><button data-yt="rapido" aria-label="Más rápido"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg></button></div>
    <button id="ytAbrir" style="margin-top:12px">Abrir YouTube</button></div></details>
    </div>
    <div class="page" id="p-raton">
    <section><div id="pad">Desliza un dedo para mover<br>Toca para hacer clic<br>Dos dedos: subir y bajar la página</div>
    <div class="row" style="margin-top:12px"><button data-clic="izquierdo">Clic</button><button data-clic="doble">Doble clic</button><button data-clic="derecho">Clic derecho</button></div>
    <h3>Mover el ratón</h3>
    <div class="cruz mover">
    <span></span><button data-mover="arriba" aria-label="Mover el ratón arriba"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 15l6-6 6 6"/></svg></button><span></span>
    <button data-mover="izquierda" aria-label="Mover el ratón a la izquierda"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6"/></svg></button><span></span><button data-mover="derecha" aria-label="Mover el ratón a la derecha"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg></button>
    <span></span><button data-mover="abajo" aria-label="Mover el ratón abajo"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg></button><span></span></div>
    <div class="row" style="margin-top:10px"><button data-rueda="-3">Subir página</button><button data-rueda="3">Bajar página</button></div>
    <div class="field"><span>Velocidad del ratón</span><select id="sensibilidad" aria-label="Velocidad del ratón"><option value="lento">Lento</option><option value="normal">Normal</option><option value="rapido">Rápido</option></select></div>
    <p class="nota" id="padEstado">Conectando el ratón…</p></section>
    <section><h2>Escribir</h2><div class="row"><input type="text" id="texto" maxlength="200" placeholder="Escribe aquí" aria-label="Texto para escribir en el Mac" autocomplete="off" autocorrect="off" autocapitalize="off" spellcheck="false"><button style="flex:none;width:auto;min-width:100px" id="enviarTexto" class="on">Enviar</button></div>
    <div class="grid" style="margin-top:12px"><button data-tecla="intro">Intro</button><button data-tecla="borrar">Borrar</button><button data-tecla="espacio">Espacio</button><button data-tecla="esc">Esc</button><button data-tecla="tab">Tab</button><button data-tecla="f">Pantalla completa (F)</button></div>
    <div class="row" style="margin-top:10px"><button data-tecla="izquierda" aria-label="Flecha izquierda"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6"/></svg></button><button data-tecla="arriba" aria-label="Flecha arriba"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 15l6-6 6 6"/></svg></button><button data-tecla="abajo" aria-label="Flecha abajo"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg></button><button data-tecla="derecha" aria-label="Flecha derecha"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg></button></div></section>
    </div>
    <div class="page" id="p-ajustes">
    <details open><summary><div>Imagen<small>Brillo, contraste, color…</small></div></summary><div>
    <div class="grid" id="ajustes"></div>
    <h3>Ajustes finos</h3><div id="deslizadores"></div>
    <p class="nota">Mantén pulsado para ir más rápido.</p>
    <button id="original">Volver a la imagen original</button></div></details>
    <details><summary><div>Tele<small>Señal, cuidar el plasma, corrección</small></div></summary><div>
    <h3 style="margin-top:0">Señal a la tele</h3><div class="grid" id="senales"></div>
    <h3>Cuidar el plasma</h3>
    <div class="field"><span>Mover la imagen poco a poco</span><button class="switch" id="orbita" role="switch" aria-label="Mover la imagen poco a poco"></button></div>
    <div class="field"><span>Negro si no cambia en</span><select id="negroTras" aria-label="Negro si no cambia en"></select></div>
    <div class="field"><span>Bandas de los lados</span><select id="bandas" aria-label="Bandas de los lados"></select></div>
    <div class="field"><span>Duración de la limpieza</span><select id="limpiarMin" aria-label="Duración de la limpieza"></select></div>
    <button id="limpiar">Limpiar marcas</button>
    <h3>Corrección</h3><button id="correccion">…</button></div></details>
    <details id="detalleSitios"><summary><div>YouTube y Netflix<small>Navegador y perfiles</small></div></summary><div>
    <h3 style="margin-top:0">Navegador para YouTube</h3><div class="row" data-navsitio="youtube"><button data-nav="">Automático</button><button data-nav="brave">Brave</button><button data-nav="chrome">Chrome</button></div>
    <h3>Navegador para Netflix</h3><div class="row" data-navsitio="netflix"><button data-nav="">Automático</button><button data-nav="brave">Brave</button><button data-nav="chrome">Chrome</button></div>
    <h3>Netflix</h3><div class="field"><span>Perfil de Chrome</span><select id="perfilChrome" aria-label="Perfil de Chrome"><option value="Default">Principal</option></select></div>
    <div class="field"><span>Perfil de Netflix</span><input type="text" id="perfilNetflix" maxlength="40" style="max-width:170px" aria-label="Perfil de Netflix" autocomplete="off" autocorrect="off" spellcheck="false"></div>
    <p class="nota">El botón Netflix abre Netflix en ese perfil de Chrome y entra solo en ese perfil de Netflix.</p></div></details>
    <details><summary><div>Tamaño del mando<small>Letras y botones más grandes</small></div></summary><div>
    <div class="grid" id="tamanos"></div><p class="nota">También puedes cambiarlo con el botón «Aa» de arriba.</p></div></details>
    </div>
    </main>
    <div id="toast" role="status" aria-live="polite"></div>
    <nav id="nav" hidden>
    <button data-tab="mando"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="7" y="2" width="10" height="20" rx="3"/><circle cx="12" cy="8" r="2"/><path d="M10 14h4M10 17h4"/></svg>Mando</button>
    <button data-tab="youtube"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="2" y="5" width="20" height="14" rx="4"/><path d="M10 9l5 3-5 3z" fill="currentColor"/></svg>Vídeo</button>
    <button data-tab="raton"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="6" y="3" width="12" height="18" rx="6"/><path d="M12 7v4"/></svg>Ratón</button>
    <button data-tab="ajustes"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/></svg>Ajustes</button>
    </nav>
    <script>
    const $=id=>document.getElementById(id);let s=null,firma='',arrastrando=null,sitio='youtube';
    let ultimaOk=0,fallos=0,ms=0,mostrarHasta=Date.now()+3000;
    function ponTexto(e,t){if(e&&e.textContent!==t)e.textContent=t}
    function ponClase(e,c){if(e&&e.className!==c)e.className=c}
    function ponHtml(e,h){if(e&&e.innerHTML!==h)e.innerHTML=h}
    function conexion(){if(document.hidden)return;const e=$('conexion'),t=$('conexionTexto'),b=$('reintentar');if(!ultimaOk&&!fallos){ponClase(e,'con');ponTexto(t,'Conectando con el iMac…');b.hidden=true;e.hidden=false;return}if(fallos>0||Date.now()-ultimaOk>9000){ponClase(e,'con mal');ponTexto(t,'Sin conexión con el iMac · mira que el iPhone esté en la wifi de casa y que el iMac y PRISON DISPLAY estén encendidos.');b.hidden=false;e.hidden=false}else if(ms>400){ponClase(e,'con lenta');ponTexto(t,'Conectado con el iMac · va lento ('+ms+' ms)');b.hidden=true;e.hidden=false}else if(Date.now()<mostrarHasta){ponClase(e,'con bien');ponTexto(t,'Conectado con el iMac · va bien'+(ms?' ('+ms+' ms)':''));b.hidden=true;e.hidden=false}else{e.hidden=true}}
    setInterval(conexion,2000);
    async function pedir(url,metodo,cuerpo){const t0=performance.now();const ctl=new AbortController();const temporizador=setTimeout(()=>ctl.abort(),8000);let r;try{r=await fetch(url,{method:metodo,headers:{'X-Prison':'1','Content-Type':'application/json'},body:cuerpo?JSON.stringify(cuerpo):undefined,cache:'no-store',signal:ctl.signal})}catch(e){fallos++;conexion();throw e}finally{clearTimeout(temporizador)}if(metodo==='GET')ms=Math.round(performance.now()-t0);if(fallos>0)mostrarHasta=Date.now()+3000;fallos=0;ultimaOk=Date.now();conexion();let j={};try{j=await r.json()}catch(e){}return[r.status,j]}
    function aviso(t){ponTexto($('aviso'),t||'')}
    let toastT=null;function toast(t){const e=$('toast');ponTexto(e,t);ponClase(e,'ve');clearTimeout(toastT);toastT=setTimeout(()=>ponClase(e,''),2600)}
    function marca(b,v){b.classList.toggle('on',!!v);b.setAttribute('aria-pressed',v?'true':'false')}
    function sinConexion(){ponTexto($('estado'),'Sin conexión');ponClase($('estado'),'pill off');conexion()}
    function boton(texto,accion){const b=document.createElement('button');b.textContent=texto;b.onclick=accion;return b}
    function opcion(valor,texto){const o=document.createElement('option');o.value=valor;o.textContent=texto;return o}
    const deslizadores=[['brillo','Brillo',-50,50],['contraste','Contraste',50,150],['color','Color',0,200],['nitidez','Nitidez',-100,100],['gamma','Gamma (sombras)',60,160],['temperatura','Temperatura',-100,100]];
    function textoValor(k,v){v=+v;if(k==='gamma')return(v/100).toFixed(2).replace('.',',');if(k==='temperatura')return v===0?'Neutra':(v<0?'Cálida '+(-v):'Fría '+v);if(k==='contraste'||k==='color')return v+' %';return(v>0?'+':'')+v}
    const valores={};let ultimoToque=0,envioImagen=null;
    function paso(k,a,b,dir){if(valores[k]===undefined)return;valores[k]=Math.max(a,Math.min(b,valores[k]+dir));arrastrando=k;ultimoToque=Date.now();ponTexto($('v-'+k),textoValor(k,valores[k]));clearTimeout(envioImagen);envioImagen=setTimeout(()=>rapido('imagen',k+':'+valores[k]),180)}
    function montaDeslizadores(){const c=$('deslizadores');c.innerHTML='';for(const[k,n,a,b]of deslizadores){const d=document.createElement('div');d.className='ajuste';
    d.innerHTML='<button aria-label="Bajar '+n+'"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12h14"/></svg></button><div><span>'+n+'</span><b id="v-'+k+'"></b></div><button aria-label="Subir '+n+'"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg></button>';c.appendChild(d);
    const[menos,mas]=d.querySelectorAll('button');for(const[bt,dir]of[[menos,-1],[mas,1]]){let espera=null,repite=null;const para=()=>{clearTimeout(espera);clearInterval(repite);espera=repite=null};
    bt.addEventListener('pointerdown',e=>{e.preventDefault();paso(k,a,b,dir);espera=setTimeout(()=>{repite=setInterval(()=>paso(k,a,b,dir),110)},450)});
    for(const ev of['pointerup','pointerleave','pointercancel'])bt.addEventListener(ev,para)}}}
    function pinta(j){s=j;$('entrar').hidden=true;$('mando').hidden=false;$('nav').hidden=false;
    const e=$('estado');if(!j.activa){ponTexto(e,'Parada');ponClase(e,'pill warn')}else if(j.limpiando){ponTexto(e,'Limpiando · '+j.limpiando+' min');ponClase(e,'pill warn')}else if(j.negro){ponTexto(e,'Tele en negro');ponClase(e,'pill off')}else{ponTexto(e,'Tele encendida');ponClase(e,'pill ok')}
    aviso(j.aviso||(j.permisoTeclado===false?'Para el ratón, el teclado y la reproducción falta el permiso de Accesibilidad para PRISON DISPLAY en el Mac.':''));
    ponClase($('negro'),'power'+(j.negro?'':' on'));$('empezar').hidden=!!j.activa;$('negro').disabled=!j.activa;$('negro').setAttribute('aria-label',j.negro?'Encender la tele':'Poner la tele en negro');
    ponTexto($('negroTexto'),!j.activa?'La corrección está parada: pulsa el botón de abajo para ponerla en marcha':(j.negro?'La tele está en negro · toca para encenderla':'La tele está encendida · toca para ponerla en negro'));
    ponTexto($('estadoMando'),!j.activa?'Corrección parada':(j.limpiando?'Limpiando la tele':(j.negro?'Tele en negro':'Tele encendida')));
    const f=JSON.stringify([j.ajustes,j.senales,j.opcionesNegro,j.opcionesBandas,j.limpiezas]);
    if(f!==firma){firma=f;
    const a=$('ajustes');a.innerHTML='';(j.ajustes||[]).forEach((n,i)=>a.appendChild(boton(n.replace(' (sin cambios)',''),()=>{orden('ajuste',String(i));toast('Imagen: '+n.replace(' (sin cambios)',''))})));
    const g=$('senales');g.innerHTML='';(j.senales||[]).forEach(n=>g.appendChild(boton(n,()=>orden('senal',n))));
    const nt=$('negroTras');nt.innerHTML='';(j.opcionesNegro||[]).forEach(([n,m])=>nt.appendChild(opcion(m,n)));
    const bd=$('bandas');bd.innerHTML='';(j.opcionesBandas||[]).forEach((n,i)=>bd.appendChild(opcion(i,n)));
    const lm=$('limpiarMin');lm.innerHTML='';(j.limpiezas||[]).forEach(m=>lm.appendChild(opcion(m,m+' minutos')));lm.value='15'}
    [...$('ajustes').children].forEach((b,i)=>marca(b,i===j.ajuste));
    [...$('senales').children].forEach(b=>marca(b,b.textContent===j.senal));
    const im=j.imagen||{};
    if(Date.now()-ultimoToque>1500)arrastrando=null;for(const[k]of deslizadores){if(arrastrando===k||im[k]===undefined)continue;valores[k]=im[k];ponTexto($('v-'+k),textoValor(k,im[k]))}
    pintaVolImac(j.volumen>=0?j.volumen:0);pintaMuteImac(j.silencio);
    ponClase($('orbita'),'switch'+(j.orbita?' on':''));$('orbita').setAttribute('aria-checked',j.orbita?'true':'false');if(document.activeElement!==$('negroTras'))$('negroTras').value=String(j.negroTras);if(document.activeElement!==$('bandas'))$('bandas').value=String(j.bandas);
    ponTexto($('limpiar'),j.limpiando?'Parar la limpieza':'Limpiar marcas');$('limpiar').disabled=!j.activa;
    ponTexto($('correccion'),j.activa?'Detener la corrección':'Empezar la corrección');ponClase($('correccion'),j.activa?'':'on');if(j.video){llenaPerfiles(j.video);if(j.video.sitio===sitio)pintaYT(j.video)}}
    function hora(x){x=Math.max(0,Math.floor(x||0));const h=Math.floor(x/3600),m=Math.floor(x/60)%60,sg=x%60;return(h?h+':'+String(m).padStart(2,'0'):String(m))+':'+String(sg).padStart(2,'0')}
    let yt=null,ytDesde=0;
    function pintaNav(x,pref){guarda('nav-'+x,pref);for(const b of document.querySelectorAll('[data-navsitio='+x+'] [data-nav]'))marca(b,b.dataset.nav===pref)}
    function llenaPerfiles(y){if(!y||!y.perfilesChrome||!y.perfilesChrome.length)return;const c=$('perfilChrome');const actual=c.value||perfilChrome();const igual=c.options.length===y.perfilesChrome.length&&[...c.options].every((o,i)=>o.value===y.perfilesChrome[i][0]);if(!igual){c.innerHTML='';y.perfilesChrome.forEach(([d,m])=>c.appendChild(opcion(d,m)));c.value=actual;if(!c.value)c.value=y.perfilesChrome[0][0]}}
    function cargaPerfiles(){for(const x of ['youtube','netflix']){pedir('/orden','POST',{orden:x,valor:'estado'}).then(([c,j])=>{if(c===200&&j.video){llenaPerfiles(j.video);if(j.video.preferido!==undefined&&j.video.sitio===sitio)pintaNav(sitio,j.video.preferido)}}).catch(()=>{})}}
    function pintaYT(y){yt=y;ytDesde=Date.now();const hay=y.pestana===true;
    const n=nombreSitio();ponTexto($('ytNavegador'),hay?(y.navegador?'Ahora en '+n+' · '+y.navegador:n):n);
    ponTexto($('ytTitulo'),hay?(y.t||n):(y.navegador?'No hay ninguna pestaña de '+n+' abierta':'Brave y Chrome están cerrados'));
    ponTexto($('mandoSitio'),hay?(n+(y.navegador?' · '+y.navegador:'')):n);
    ponTexto($('mandoTitulo'),hay?(y.t||n):(y.navegador?'No hay ninguna pestaña de '+n+' abierta':'Brave y Chrome están cerrados'));
    if(y.perfilesChrome&&y.perfilesChrome.length&&$('perfilChrome').options.length!==y.perfilesChrome.length){const c=$('perfilChrome');c.innerHTML='';y.perfilesChrome.forEach(([d,m])=>c.appendChild(opcion(d,m)));c.value=perfilChrome()}
    if(y.preferido!==undefined)pintaNav(sitio,y.preferido);pintaLista(y);
    for(const b of document.querySelectorAll('[data-yt]'))b.classList.toggle('tenue',!hay);
    ponClase($('ytTele'),hay?'':'on');
    const intro=hay&&y.intro===true&&sitio==='netflix';for(const b of document.querySelectorAll('[data-yt=saltar]'))b.hidden=!intro;
    pintaPlay(hay?y.p:undefined);pintaMuteVideo(y.m);pintaVolVideo(y.vo,y.m);
    ponTexto($('ytVelocidad'),y.r?'Velocidad '+String(y.r).replace('.',',')+'×':'Velocidad');
    $('barraCaja').hidden=!y.d;ponTexto($('ytTotal'),y.d?hora(y.d):'');ytReloj();
    ponTexto($('ytNota'),y.aviso||(!y.navegador?'Pulsa «En la tele» para abrir '+n+' en la tele.':(!hay?'Pulsa «En la tele» para abrir '+n+'.':(y.js===false?'Para ver el tiempo y la lista, en el Mac: '+y.navegador+' → menú Ver → Opciones para desarrolladores → «Permitir JavaScript de eventos de Apple». Mientras tanto el mando usa las teclas.':''))))}
    function pintaVolVideo(v,m){const t=m?'Silencio':(v!=null?Math.round(v)+' %':'–');for(const e of document.querySelectorAll('.volVideoTexto'))ponTexto(e,t)}
    function pintaMuteVideo(m){for(const b of document.querySelectorAll('[data-yt=silencio]')){marca(b,m);ponTexto(b.querySelector('span'),m?'Quitar el silencio':'Silenciar');b.setAttribute('aria-label',m?'Quitar el silencio del vídeo':'Silenciar el vídeo')}}
    function pintaPlay(p){const h=p===false?'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 4v16M17 4v16"/></svg><span class="ptext">Pausa</span>':'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 4l13 8-13 8z" fill="currentColor"/></svg><span class="ptext">Play</span>';for(const b of document.querySelectorAll('[data-yt=play]')){ponHtml(b,h);b.setAttribute('aria-label',p===false?'Pausar':'Reproducir')}}
    let firmaLista='';
    function pintaLista(y){const l=y.lista||[];const f=l.map(x=>x.i).join(',');ponTexto($('listaTitulo'),'Vídeos');
    ponTexto($('listaNota'),l.length?'Toca un vídeo para ponerlo en la tele.':(y.pestana===true&&y.js===false?'Para ver aquí la lista de vídeos hace falta «Permitir JavaScript de eventos de Apple» en el navegador del Mac.':(y.cargando?'Cargando…':'Elige una sección de arriba o busca para ver los vídeos.')));
    if(f===firmaLista)return;firmaLista=f;const c=$('lista');c.innerHTML='';
    for(const x of l){const b=document.createElement('button');const im=document.createElement('img');im.loading='lazy';im.alt='';im.onerror=()=>{im.style.display='none'};im.src='https://i.ytimg.com/vi/'+x.i+'/mqdefault.jpg';
    const d=document.createElement('div');const t=document.createElement('b');t.textContent=x.t;const ch=document.createElement('small');ch.textContent=x.c||'';d.appendChild(t);d.appendChild(ch);b.appendChild(im);b.appendChild(d);
    b.onclick=async()=>{const r=await orden('youtube','ver:'+x.i);if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);else toast('Poniendo «'+(x.t||'').slice(0,60)+'»');const suave=!matchMedia('(prefers-reduced-motion: reduce)').matches;window.scrollTo({top:0,behavior:suave?'smooth':'auto'})};c.appendChild(b)}}
    let barraArrastre=false,barraFrac=0;
    function ytReloj(){if(!yt||!yt.d){ponTexto($('ytAhora'),'');return}const c=Math.min(yt.d,(yt.c||0)+(yt.p===false?(Date.now()-ytDesde)/1000*(yt.r||1):0));if(!barraArrastre){ponTexto($('ytAhora'),hora(c));$('ytProgreso').style.width=(c/yt.d*100)+'%';$('ytBarra').setAttribute('aria-valuemax',String(Math.round(yt.d)));$('ytBarra').setAttribute('aria-valuenow',String(Math.round(c)));$('ytBarra').setAttribute('aria-valuetext',hora(c)+' de '+hora(yt.d))}}
    setInterval(ytReloj,500);
    function pintaBarraTemporal(f){if(!yt||!yt.d)return;const c=f*yt.d;$('ytProgreso').style.width=(f*100)+'%';ponTexto($('ytAhora'),hora(c));$('ytBarra').setAttribute('aria-valuenow',String(Math.round(c)));$('ytBarra').setAttribute('aria-valuetext',hora(c)+' de '+hora(yt.d))}
    function irA(f){if(!yt||!yt.d)return;yt.c=f*yt.d;ytDesde=Date.now();ytReloj();orden(sitio,'ir:'+f.toFixed(4))}
    function mueveTiempo(d){if(!yt||!yt.d)return;yt.c=Math.max(0,Math.min(yt.d,(yt.c||0)+d));ytDesde=Date.now();ytReloj()}
    async function estado(){const[c,j]=await pedir('/estado','GET');if(c===401){$('mando').hidden=true;$('nav').hidden=true;$('entrar').hidden=false;ponTexto($('estado'),'Falta el código');ponClase($('estado'),'pill warn');setTimeout(()=>$('codigo').focus({preventScroll:true}),60);return}if(c===200)pinta(j)}
    async function orden(o,v){try{const[c,j]=await pedir('/orden','POST',{orden:o,valor:v==null?null:String(v)});if(c===401)return estado();if(c===200){if(j.activa!==undefined)pinta(j);else if(j.aviso)aviso(j.aviso)}}catch(e){sinConexion()}}
    function rapido(o,v){pedir('/orden','POST',{orden:o,valor:String(v)}).then(([c,j])=>{if(c===401)return estado();if(j&&j.aviso)aviso(j.aviso)}).catch(sinConexion)}
    const pad=$('pad');let ult=null,mov=0,ini=0,dedos=0,ac={x:0,y:0,r:0};
    let ws=null,wsListo=false,wsIntentos=0;
    function abreWs(){if(ws)return;try{ws=new WebSocket('ws://'+location.host+'/raton')}catch(e){ws=null;return}
    ws.onopen=()=>{wsListo=true;wsIntentos=0;ponTexto($('padEstado'),'Ratón: conexión directa ✓')};ws.onclose=()=>{ws=null;wsListo=false;wsIntentos++;ponTexto($('padEstado'),'Ratón: sin conexión directa (va más lento)')};ws.onerror=()=>{}}
    setInterval(()=>{if(!document.hidden&&!wsListo){wsIntentos=0;abreWs()}},10000);
    function porWs(t){if(wsListo&&ws&&ws.readyState===1){ws.send(t);return true}abreWs();return false}
    let enVuelo=false;
    function vacia(){
    if(wsListo){const x=Math.round(ac.x),y=Math.round(ac.y);if(x||y){if(porWs('m '+x+' '+y+' '+Date.now())){ac.x-=x;ac.y-=y}}const r=Math.round(ac.r);if(r&&porWs('r '+r))ac.r=0;if(!Math.round(ac.x)&&!Math.round(ac.y)&&!Math.round(ac.r))return}
    if(enVuelo)return;let o=null,v=null;
    if(Math.round(ac.x)||Math.round(ac.y)){o='raton';v=Math.round(ac.x)+','+Math.round(ac.y);ac.x-=Math.round(ac.x);ac.y-=Math.round(ac.y)}else if(Math.round(ac.r)){o='rueda';v=String(Math.round(ac.r));ac.r=0}
    if(!o)return;enVuelo=true;pedir('/orden','POST',{orden:o,valor:v}).catch(sinConexion).finally(()=>{enVuelo=false;if(Math.round(ac.x)||Math.round(ac.y)||Math.round(ac.r))vacia()})}
    pad.addEventListener('touchstart',e=>{e.preventDefault();abreWs();if(e.touches.length===1){mov=0;ini=Date.now();dedos=1}else dedos=Math.max(dedos,e.touches.length);const t=e.touches[0];ult={x:t.clientX,y:t.clientY};pad.className='toca'},{passive:false});
    pad.addEventListener('touchmove',e=>{e.preventDefault();const t=e.touches[0];const dx=t.clientX-ult.x,dy=t.clientY-ult.y;ult={x:t.clientX,y:t.clientY};mov+=Math.abs(dx)+Math.abs(dy);
    if(e.touches.length>1){ac.r+=dy*2}else{const v=Math.hypot(dx,dy),mul={lento:.7,normal:1,rapido:1.5}[$('sensibilidad').value]||1,k=(v>14?3.4:(v>6?2.3:1.4))*mul;ac.x+=dx*k;ac.y+=dy*k}if(!enVuelo)vacia()},{passive:false});
    pad.addEventListener('touchend',e=>{e.preventDefault();if(e.touches.length===0){pad.className='';if(mov<10&&Date.now()-ini<350){const k=dedos>1?'derecho':'izquierdo';if(!porWs('c '+k))rapido('clic',k)}dedos=0}},{passive:false});
    pad.addEventListener('touchcancel',e=>{pad.className='';dedos=0;ult=null;mov=0;ac={x:0,y:0,r:0}},{passive:false});
    const nombres={mando:'Mando',youtube:'Vídeo',raton:'Ratón',ajustes:'Ajustes'};
    let actual='mando',ultimoVideo=0;function pestana(t){if(!nombres[t])t=(t==='imagen'||t==='tele')?'ajustes':'mando';actual=t;ponTexto($('tituloPagina'),nombres[t]);if(t==='raton'){wsIntentos=0;abreWs()}if(t==='youtube'||t==='mando'){ultimoVideo=Date.now();orden(sitio,'estado')}if(t==='ajustes')cargaPerfiles()
    for(const b of document.querySelectorAll('nav button')){const on=b.dataset.tab===t;b.className=on?'on':'';if(on)b.setAttribute('aria-current','page');else b.removeAttribute('aria-current')}
    for(const p of document.querySelectorAll('.page'))p.className='page'+(p.id==='p-'+t?' on':'');window.scrollTo(0,0);try{localStorage.setItem('pestana',t)}catch(e){}}
    for(const b of document.querySelectorAll('nav button'))b.onclick=()=>pestana(b.dataset.tab);
    const tamanos=[['Normal',1],['Grande',1.18],['Muy grande',1.36],['Enorme',1.45]];let tam=1.18;
    function ponTamano(z){tam=z;document.documentElement.style.zoom=z;document.documentElement.style.setProperty('--z',z);document.body.classList.toggle('grande',z>=1.3);try{localStorage.setItem('tamano',String(z))}catch(e){}
    const nom=(tamanos.find(t=>t[1]===z)||tamanos[0])[0];$('tamano').setAttribute('aria-label','Tamaño: '+nom+'. Cambiar');
    [...$('tamanos').children].forEach((b,i)=>marca(b,tamanos[i][1]===z))}
    tamanos.forEach(([n,z])=>$('tamanos').appendChild(boton(n,()=>ponTamano(z))));
    $('tamano').onclick=()=>{const i=tamanos.findIndex(t=>t[1]===tam);const n=tamanos[(i+1)%tamanos.length];ponTamano(n[1]);toast('Tamaño: '+n[0])};
    try{const g=parseFloat(localStorage.getItem('tamano'));if(tamanos.some(t=>t[1]===g))tam=g}catch(e){}ponTamano(tam);
    let entrando=false;
    async function entrar(){if(entrando)return;const cod=$('codigo').value;if(cod.length!==6){aviso('Escribe las 6 cifras del código.');return}entrando=true;try{const[c,j]=await pedir('/entrar','POST',{codigo:cod});if(c===200){$('codigo').value='';aviso('');estado()}else aviso(j.error||'El código no es correcto. Vuelve a mirarlo en el Mac.')}catch(e){sinConexion()}finally{entrando=false}}
    $('entrarBoton').onclick=entrar;
    $('codigo').addEventListener('input',()=>{const v=$('codigo').value.split('').filter(c=>c>='0'&&c<='9').join('').slice(0,6);if(v!==$('codigo').value)$('codigo').value=v;if(v.length===6)entrar()});
    $('codigo').addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();entrar()}});
    $('negro').onclick=()=>orden(s&&s.negro?'encender':'negro');
    for(const b of document.querySelectorAll('[data-media]'))b.onclick=()=>rapido('media',b.dataset.media);
    for(const b of document.querySelectorAll('[data-vol]'))b.onclick=async()=>{const d=b.dataset.vol==='+'?6:-6;mueveVolImac(d);const r=await orden('volumen',b.dataset.vol);if(r&&r[1]&&r[1].aviso&&s){s.volumen=Math.max(0,Math.min(100,(s.volumen||0)-d));pintaVolImac(s.volumen);toast(r[1].aviso)}};
    $('silencio').onclick=async()=>{const prev=s?s.silencio:undefined;if(s){s.silencio=!s.silencio;pintaMuteImac(s.silencio)}const r=await orden('silencio','');if(r&&r[1]&&r[1].aviso&&s){s.silencio=prev;pintaMuteImac(prev);toast(r[1].aviso)}};
    $('reintentar').onclick=()=>{ultimaOk=0;fallos=0;mostrarHasta=0;conexion();estado().catch(sinConexion);abreWs();toast('Probando otra vez…')};
    for(const b of document.querySelectorAll('[data-clic]'))b.onclick=()=>rapido('clic',b.dataset.clic);
    for(const b of document.querySelectorAll('[data-tecla]'))b.onclick=()=>rapido('tecla',b.dataset.tecla);
    $('sensibilidad').value=guardado('sensibilidad','normal');
    $('sensibilidad').onchange=()=>{guarda('sensibilidad',$('sensibilidad').value);toast('Velocidad del ratón: '+$('sensibilidad').options[$('sensibilidad').selectedIndex].text)};
    for(const b of document.querySelectorAll('[data-mover]'))b.onclick=()=>{const m={lento:.7,normal:1,rapido:1.5}[$('sensibilidad').value]||1;const p=36*m;const d={arriba:[0,-p],abajo:[0,p],izquierda:[-p,0],derecha:[p,0]}[b.dataset.mover];rapido('raton',Math.round(d[0])+','+Math.round(d[1]))};
    for(const b of document.querySelectorAll('[data-rueda]'))b.onclick=()=>rapido('rueda',b.dataset.rueda);
    $('enviarTexto').onclick=()=>{const t=$('texto').value;if(t){rapido('texto',t);$('texto').value='';toast('Escrito en el Mac')}};
    $('texto').addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();$('enviarTexto').onclick()}});
    $('original').onclick=async()=>{const r=await orden('original','');if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);else toast('Imagen original')};
    function sinPestana(){return yt&&yt.pestana!==true}
    function pintaVolImac(v){const x=Math.max(0,Math.min(100,v));for(const b of document.querySelectorAll('.volBarra')){b.style.width=x+'%';if(b.parentElement)b.parentElement.setAttribute('aria-valuenow',String(Math.round(x)))}}
    function pintaMuteImac(v){marca($('silencio'),v);ponTexto($('silencio').querySelector('span'),v?'Quitar el silencio':'Silenciar')}
    function mueveVolImac(d){if(!s)return;s.volumen=Math.max(0,Math.min(100,(s.volumen||0)+d));pintaVolImac(s.volumen)}
    function mueveVolVideo(d){if(!yt)return;yt.vo=Math.max(0,Math.min(100,(yt.vo==null?50:yt.vo)+d));pintaVolVideo(yt.vo,yt.m)}
    const avisos={pantalla:'Pantalla completa…',inicio:'Abriendo Inicio…',suscripciones:'Abriendo Suscripciones…',historial:'Abriendo Historial…',despues:'Abriendo Ver más tarde…',subtitulos:'Subtítulos',saltar:'Saltando la intro…'};
    async function accionYT(a){if(sinPestana()){toast('Abre '+nombreSitio()+' en la tele primero');return}
    if(a==='play'){const prev=yt?yt.p:undefined;if(yt){yt.p=!(yt.p===false);pintaPlay(yt.p)}const r=await orden(sitio,'play');if(r&&r[1]&&r[1].aviso&&yt){yt.p=prev;pintaPlay(prev);toast(r[1].aviso)}return}
    if(a==='silencio'){const prev=yt?yt.m:undefined;if(yt){yt.m=!yt.m;pintaMuteVideo(yt.m)}const r=await orden(sitio,'silencio');if(r&&r[1]&&r[1].aviso&&yt){yt.m=prev;pintaMuteVideo(prev);toast(r[1].aviso)}return}
    if(a==='atras'||a==='adelante'){mueveTiempo(a==='atras'?-10:10);const r=await orden(sitio,a);if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);return}
    if(a==='volmas'||a==='volmenos'){mueveVolVideo(a==='volmas'?6:-6);const r=await orden(sitio,a);if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);return}
    const r=await orden(sitio,a);if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);else if(avisos[a])toast(avisos[a])}
    for(const b of document.querySelectorAll('[data-yt]'))b.onclick=()=>accionYT(b.dataset.yt);
    function fraccionBarra(e){const r=$('ytBarra').getBoundingClientRect();return Math.min(1,Math.max(0,(e.clientX-r.left)/r.width))}
    $('ytBarra').addEventListener('pointerdown',e=>{if(!yt||!yt.d)return;e.preventDefault();barraArrastre=true;barraFrac=fraccionBarra(e);try{$('ytBarra').setPointerCapture(e.pointerId)}catch(err){}pintaBarraTemporal(barraFrac)});
    $('ytBarra').addEventListener('pointermove',e=>{if(!barraArrastre)return;barraFrac=fraccionBarra(e);pintaBarraTemporal(barraFrac)});
    $('ytBarra').addEventListener('pointerup',e=>{if(!barraArrastre)return;barraArrastre=false;barraFrac=fraccionBarra(e);irA(barraFrac)});
    $('ytBarra').addEventListener('pointercancel',()=>{barraArrastre=false;ytReloj()});
    $('ytBarra').addEventListener('keydown',e=>{if(!yt||!yt.d)return;if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();mueveTiempo(e.key==='ArrowLeft'?-10:10);orden(sitio,'ir:'+(yt.c/yt.d).toFixed(4))}});
    $('ytBuscarBoton').onclick=async()=>{const t=$('ytBuscar').value.trim();if(!t)return;const r=await orden(sitio,'buscar:'+t);$('ytBuscar').value='';$('ytBuscar').blur();if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);else toast('Buscando «'+t+'»…')};
    $('ytBuscar').addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();$('ytBuscarBoton').onclick()}});
    $('ytAbrir').onclick=async()=>{const r=await orden(sitio,'abrir');if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);else toast('Abriendo '+nombreSitio()+'…')};
    function guardado(k,d){try{const v=localStorage.getItem(k);return v===null?d:v}catch(e){return d}}
    function guarda(k,v){try{localStorage.setItem(k,v)}catch(e){}}
    function perfilChrome(){return guardado('perfilChrome','Default')||'Default'}
    function perfilNetflix(){return guardado('perfilNetflix','Vanessa')||'Vanessa'}
    async function enLaTele(x){const r=await orden(x,x==='netflix'?'tele|'+perfilChrome()+'|'+perfilNetflix():'tele');if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);else toast('Poniendo '+(x==='netflix'?'Netflix':'YouTube')+' en la tele…')}
    $('ytTele').onclick=()=>enLaTele(sitio);
    for(const b of document.querySelectorAll('[data-tele]'))b.onclick=()=>{ponSitio(b.dataset.tele);enLaTele(b.dataset.tele);pestana('youtube')};
    $('perfilChrome').onchange=()=>guarda('perfilChrome',$('perfilChrome').value);
    $('perfilNetflix').value=perfilNetflix();$('perfilNetflix').onchange=()=>guarda('perfilNetflix',$('perfilNetflix').value.trim()||'Vanessa');
    $('perfilNetflix').addEventListener('input',()=>{const v=$('perfilNetflix').value.split('|').join('').slice(0,40);if(v!==$('perfilNetflix').value)$('perfilNetflix').value=v});
    $('detalleSitios').addEventListener('toggle',()=>{if($('detalleSitios').open)cargaPerfiles()});
    function nombreSitio(){return sitio==='netflix'?'Netflix':'YouTube'}
    function ponSitio(x){sitio=x==='netflix'?'netflix':'youtube';guarda('sitio',sitio);document.body.classList.toggle('nf',sitio==='netflix');
    for(const b of document.querySelectorAll('[data-sitio]')){const on=b.dataset.sitio===sitio;b.className=on?'on':'';b.setAttribute('aria-selected',on?'true':'false')}const n=nombreSitio();
    ponTexto($('ytTeleTexto'),'En la tele');ponTexto($('pantallaTexto'),'Pantalla completa de '+n);ponTexto($('buscarTitulo'),'Buscar en '+n);ponTexto($('ytAbrir'),'Abrir '+n);ponTexto($('masTexto'),sitio==='netflix'?'Silencio, saltar intro':'Silencio, subtítulos, velocidad');$('ytBuscar').placeholder=sitio==='netflix'?'Serie, película…':'Canción, vídeo, canal…';
    $('ytBuscar').value='';yt=null;firmaLista='';$('lista').innerHTML='';ponTexto($('listaNota'),'');ponTexto($('listaTitulo'),'Vídeos');ponTexto($('ytTitulo'),'…');ponTexto($('mandoTitulo'),'…');ponTexto($('ytNavegador'),n);ponTexto($('mandoSitio'),n);ponTexto($('ytNota'),'');
    for(const b of document.querySelectorAll('[data-yt=saltar]'))b.hidden=true;
    if(actual==='youtube'||actual==='mando')orden(sitio,'estado')}
    for(const b of document.querySelectorAll('[data-sitio]'))b.onclick=()=>ponSitio(b.dataset.sitio);
    for(const fila of document.querySelectorAll('[data-navsitio]')){const x=fila.dataset.navsitio;pintaNav(x,guardado('nav-'+x,''));
    for(const b of fila.querySelectorAll('[data-nav]'))b.onclick=()=>{pintaNav(x,b.dataset.nav);orden(x,'navegador:'+b.dataset.nav);toast((x==='netflix'?'Netflix':'YouTube')+': '+b.textContent)}}
    $('pantallaMando').onclick=async()=>{const r=await orden(sitio,'pantalla');if(r&&r[1]&&r[1].aviso)toast(r[1].aviso);else toast('Pantalla completa…')};
    $('orbita').onclick=()=>orden('orbita',s&&s.orbita?'no':'si');
    $('negroTras').onchange=()=>orden('negroTras',$('negroTras').value);
    $('bandas').onchange=()=>orden('bandas',$('bandas').value);
    $('limpiar').onclick=()=>orden(s&&s.limpiando?'parar':'limpiar',$('limpiarMin').value);
    $('empezar').onclick=()=>{orden('empezar');toast('Poniendo en marcha la corrección…')};
    $('correccion').onclick=()=>orden(s&&s.activa?'detener':'empezar');
    montaDeslizadores();
    ponSitio(guardado('sitio','youtube'));
    let guardada='mando';try{guardada=localStorage.getItem('pestana')||'mando'}catch(e){}if(location.protocol!=='file:'&&(guardada==='raton'||guardada==='ajustes'))guardada='mando';pestana(guardada);
    estado().catch(sinConexion);
    function sondeo(){if(document.hidden)return;if(actual==='youtube'){ultimoVideo=Date.now();orden(sitio,'estado')}else{estado().catch(sinConexion);if(actual==='mando'&&Date.now()-ultimoVideo>9000){ultimoVideo=Date.now();orden(sitio,'estado')}}}
    setInterval(sondeo,2500);
    document.addEventListener('visibilitychange',sondeo);
    </script></body></html>
    """
}
#endif
