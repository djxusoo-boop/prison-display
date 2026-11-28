#if UNIFIED
import AppKit
import CoreImage
import SystemConfiguration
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
    private(set) var running = false
    private(set) var problem: String?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "PrisonDisplay.remote")
    private var attempts: [String: [Date]] = [:]   // wrong codes from each address (queue)
    private var open = 0                             // connections being answered (queue)
    private final class Exchange {
        let connection: NWConnection, remote: [UInt8]
        var buffer = Data(), done = false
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
        queue.asyncAfter(deadline: .now() + 15) { [weak self] in self?.finish(exchange) }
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
            reply(exchange, PhoneRemoteHTTP.response(200, type: "text/html; charset=utf-8", Data(PhoneRemotePage.html.utf8),
                                                    extra: ["Content-Security-Policy": "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'"]))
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
        case ("GET", "/estado"), ("POST", "/orden"):
            guard authorized(request) else { reply(exchange, PhoneRemoteHTTP.json(401, ["error": "Escribe el código."])); return }
            var order: String?, value: String?
            if request.method == "POST" {
                guard own, let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any], let asked = body["orden"] as? String else {
                    reply(exchange, PhoneRemoteHTTP.json(400, ["error": "Orden no válida."])); return
                }
                order = asked; value = body["valor"] as? String
            }
            DispatchQueue.main.async {
                let message = order.flatMap { self.perform($0, value) }
                var state = self.status()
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

// The page on the iPhone: Spanish, dark, big buttons, no outside files.
enum PhoneRemotePage {
    static let html = """
    <!doctype html><html lang="es"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
    <meta name="apple-mobile-web-app-capable" content="yes"><meta name="apple-mobile-web-app-title" content="Mando TV">
    <meta name="theme-color" content="#111318"><title>Mando de la tele</title>
    <style>
    :root{color-scheme:dark;--bg:#111318;--card:#1b1e25;--line:#2c313b;--text:#f2f3f5;--dim:#9aa1ad;--accent:#8f7cf6;--warn:#ffb057}
    *{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
    body{margin:0;background:var(--bg);color:var(--text);font:17px -apple-system,system-ui,sans-serif;padding:calc(env(safe-area-inset-top) + 8px) 16px 28px}
    h1{font-size:22px;margin:12px 0 4px}#estado{color:var(--dim);min-height:22px}#aviso{color:var(--warn);min-height:22px;margin:4px 0 6px}
    section{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:14px;margin:12px 0}
    h2{font-size:12px;letter-spacing:.08em;color:var(--dim);margin:0 0 10px;text-transform:uppercase;font-weight:600}
    .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:8px}
    button{font:inherit;color:var(--text);background:#262a33;border:1px solid var(--line);border-radius:12px;padding:12px 10px;min-height:52px;width:100%}
    button.on{background:var(--accent);border-color:var(--accent);color:#fff;font-weight:600}
    button.big{font-size:21px;font-weight:600;min-height:76px}
    button:disabled{opacity:.4}
    .row{display:flex;gap:8px;align-items:center;margin-top:10px}.row span{flex:1;text-align:center;font-variant-numeric:tabular-nums}.row button{width:76px;font-size:24px}
    input{font:inherit;font-size:30px;letter-spacing:.3em;text-align:center;width:100%;padding:12px;border-radius:12px;border:1px solid var(--line);background:#0c0e12;color:var(--text);margin-bottom:12px}
    p{color:var(--dim);margin:0 0 12px}[hidden]{display:none!important}
    </style></head><body>
    <h1>Mando de la tele</h1><div id="estado">Conectando…</div><div id="aviso"></div>
    <section id="entrar" hidden><h2>Código</h2><p>Escribe el código de 6 cifras que sale en el Mac: PRISON DISPLAY → Corregir monitor → Mando en el iPhone.</p>
    <input id="codigo" inputmode="numeric" autocomplete="one-time-code" maxlength="7" placeholder="000000"><button class="big" id="entrarBoton">Entrar</button></section>
    <div id="mando" hidden>
    <section><button class="big" id="negro">Apagar (negro)</button></section>
    <section><h2>Imagen</h2><div class="grid" id="ajustes"></div>
    <div class="row"><button data-o="brillo" data-v="-1">−</button><span id="brillo">Brillo</span><button data-o="brillo" data-v="+1">+</button></div></section>
    <section><h2>Señal a la tele</h2><div class="grid" id="senales"></div></section>
    <section><h2>Pantalla de plasma</h2><button id="limpiar">Limpiar marcas (15 min)</button></section>
    <section><h2>Corrección</h2><button id="correccion">…</button></section>
    </div>
    <script>
    const $=id=>document.getElementById(id);let s=null,ocupado=false;
    async function pedir(url,metodo,cuerpo){const r=await fetch(url,{method:metodo,headers:{'X-Prison':'1','Content-Type':'application/json'},body:cuerpo?JSON.stringify(cuerpo):undefined,cache:'no-store'});let j={};try{j=await r.json()}catch(e){}return[r.status,j]}
    function boton(texto,activo,accion){const b=document.createElement('button');b.textContent=texto;if(activo)b.className='on';b.onclick=accion;return b}
    function pinta(j){s=j;$('entrar').hidden=true;$('mando').hidden=false;
    $('estado').textContent=!j.activa?'Corrección parada: la tele no recibe la imagen corregida.':j.limpiando?'Limpiando marcas: quedan '+j.limpiando+' min.':j.negro?'Tele en negro.':'Tele encendida · '+(j.monitor||'');
    $('aviso').textContent=j.aviso||'';
    $('negro').textContent=j.negro?'Encender la imagen':'Apagar (negro)';$('negro').className=j.negro?'big on':'big';
    const a=$('ajustes');a.innerHTML='';(j.ajustes||[]).forEach((n,i)=>a.appendChild(boton(n,i===j.ajuste,()=>orden('ajuste',String(i)))));
    $('brillo').textContent='Brillo '+(j.brillo>0?'+':'')+(j.brillo||0);
    const g=$('senales');g.innerHTML='';(j.senales||[]).forEach(n=>g.appendChild(boton(n,n===j.senal,()=>orden('senal',n))));
    $('limpiar').textContent=j.limpiando?'Parar la limpieza':'Limpiar marcas (15 min)';
    $('correccion').textContent=j.activa?'Detener la corrección':'Empezar la corrección';
    $('negro').disabled=!j.activa;$('limpiar').disabled=!j.activa}
    function sinConexion(){$('estado').textContent='Sin conexión con el Mac.'}
    async function estado(){const[c,j]=await pedir('/estado','GET');if(c===401){$('mando').hidden=true;$('entrar').hidden=false;$('estado').textContent='Hace falta el código.';return}if(c===200)pinta(j)}
    async function orden(o,v){if(ocupado)return;ocupado=true;try{const[c,j]=await pedir('/orden','POST',{orden:o,valor:v||null});ocupado=false;if(c===401)return estado();if(c===200)pinta(j)}catch(e){sinConexion()}finally{ocupado=false}}
    $('entrarBoton').onclick=async()=>{try{const[c,j]=await pedir('/entrar','POST',{codigo:$('codigo').value});if(c===200){$('codigo').value='';$('aviso').textContent='';estado()}else $('aviso').textContent=j.error||'No se pudo entrar.'}catch(e){sinConexion()}};
    $('negro').onclick=()=>orden(s&&s.negro?'encender':'negro');
    $('limpiar').onclick=()=>orden(s&&s.limpiando?'parar':'limpiar');
    $('correccion').onclick=()=>orden(s&&s.activa?'detener':'empezar');
    for(const b of document.querySelectorAll('[data-o]'))b.onclick=()=>orden(b.dataset.o,b.dataset.v);
    estado().catch(sinConexion);
    setInterval(()=>{if(!document.hidden&&!ocupado)estado().catch(sinConexion)},3000);
    </script></body></html>
    """
}
#endif
