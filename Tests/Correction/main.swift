import Foundation
import CoreGraphics
var checks = 0, failures = 0
func check(_ ok: Bool, _ title: String) { checks += 1; if !ok { failures += 1; print("FAIL", title) } }
let vga = CGSize(width: 1280, height: 1024), hd = CGSize(width: 1920, height: 1080)
var s = CorrectionSettings()
var r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: s)
check(r == CGRect(x: 0, y: 152, width: 1280, height: 720), "16:9 en 1280×1024: 1280×720 con 152 px negros arriba y abajo \(r)")
s.left = 40; s.right = 80; s.top = 30; s.bottom = 60
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: s)
check(r.width == 1160 && abs(r.height - 652.5) <= 1 && r.minX == 40 && abs(r.midY - (30 + (1024 - 90) / 2)) <= 1, "márgenes independientes \(r)")
s = CorrectionSettings(); s.scale = 0.5
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: s)
check(r.size == CGSize(width: 640, height: 360) && r.midX == 640 && r.midY == 512, "escala global centrada \(r)")
s.offsetX = 100; s.offsetY = -50
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: s)
check(r.minX == 420 && r.minY == 282, "desplazamiento horizontal y vertical \(r)")
s.offsetX = 9999; s.offsetY = 9999
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: s)
check(r.maxX == 1280 && r.maxY == 1024 && r.width == 640, "desplazar al límite no corta \(r)")
s = CorrectionSettings(); s.scale = 1.5
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: s)
check(r.width <= 1280 && r.height <= 1024 && r.minX >= 0 && r.minY >= 0, "escala máxima no corta \(r)")
for (w, h) in CorrectionSettings.desktopSizes {
    for scale in [0.3, 0.77, 1.0, 1.5] { for m in [0.0, 37, 400] { for o in [-700.0, 0, 333] {
        var t = CorrectionSettings(); t.desktopWidth = w; t.desktopHeight = h; t.scale = scale; t.left = m; t.top = m / 2; t.right = m / 3; t.bottom = m; t.offsetX = o; t.offsetY = -o
        let q = CorrectionSettings.layout(frame: vga, desktop: CGSize(width: w, height: h), settings: t)
        let ratio = (q.width / q.height) / (CGFloat(w) / CGFloat(h))
        check(q.minX >= 0 && q.minY >= 0 && q.maxX <= 1280 && q.maxY <= 1024 && abs(ratio - 1) < 0.01 && q.width >= 1, "nunca corta ni deforma \(w)x\(h) s\(scale) m\(m) o\(o): \(q)")
    }}}
}
var bad = CorrectionSettings(); bad.scale = .nan; bad.left = .infinity; bad.offsetX = -.infinity
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: bad)
check(r.width > 0 && r.minX >= 0 && r.maxX <= 1280, "valores inválidos no rompen el cálculo \(r)")
var fit = CorrectionSettings(); fit.scale = 0.6; fit.offsetX = 50; fit.left = 20; fit.centerAndFit()
check(fit.scale == 1 && fit.offsetX == 0 && fit.left == 20, "Centrar y ajustar conserva los márgenes")
// A 16:9 TV that stretches the 5:4 signal: the 16:9 desktop fills the whole signal.
var tvs = CorrectionSettings(); tvs.screenAspect = 16.0 / 9
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: tvs)
check(r == CGRect(x: 0, y: 0, width: 1280, height: 1024), "TV 16:9 que estira la señal: el escritorio ocupa toda la señal \(r)")
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: CorrectionSettings(), physicalAspect: 16.0 / 9)
check(r == CGRect(x: 0, y: 0, width: 1280, height: 1024), "automático usa el tamaño físico del monitor \(r)")
var tv10 = tvs; tv10.desktopHeight = 1200
r = CorrectionSettings.layout(frame: vga, desktop: CGSize(width: 1920, height: 1200), settings: tv10)
let k = CorrectionSettings.stretch(frame: vga, settings: tv10, physicalAspect: nil)
check(abs((r.width * k / r.height) / 1.6 - 1) < 0.01 && r.minX > 0 && r.minY == 0, "16:10 en TV 16:9: bordes a los lados y proporción correcta en pantalla \(r)")
var five = CorrectionSettings(); five.screenAspect = 1.25
check(CorrectionSettings.layout(frame: vga, desktop: hd, settings: five, physicalAspect: 16.0 / 9) == CGRect(x: 0, y: 152, width: 1280, height: 720), "5:4 elegido a mano manda sobre el automático")
// Only the width: height stays, width changes, never past the monitor.
var narrow = CorrectionSettings(); narrow.screenAspect = 16.0 / 9; narrow.width = 80
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: narrow)
check(r.height == 1024 && r.width == 1024 && r.minX == 128, "anchura 80 %: misma altura, más estrecho y centrado \(r)")
narrow.width = 160
r = CorrectionSettings.layout(frame: vga, desktop: hd, settings: narrow)
check(r.width <= 1280 && r.minX >= 0 && r.maxY <= 1024, "anchura 160 % no se sale del monitor \(r)")
narrow.width = 10
check(CorrectionSettings.layout(frame: vga, desktop: hd, settings: narrow).width == 512, "anchura limitada al 40 %")
// Copies between Macs: valid ones are kept only when newer; bad ones are refused.
let suite = "PrisonDisplay.CorrectionShareTest.\(UUID().uuidString)"
CorrectionStore.defaults = UserDefaults(suiteName: suite)!
var tv = CorrectionSettings(); tv.desktopWidth = 1280; tv.desktopHeight = 720; tv.screenAspect = 16.0 / 9
let shared = CorrectionShare(monitor: "34a9-a027-636", settings: tv, auto: true, mode: [1280, 1024], updated: 1000)
check(CorrectionStore.merge(shared.data), "guarda la copia de otro Mac")
check(CorrectionStore.defaults.bool(forKey: "PrisonDisplay.correction.34a9-a027-636.auto"), "la copia trae el arranque automático")
check(CorrectionStore.defaults.array(forKey: "PrisonDisplay.correction.34a9-a027-636.mode") == nil, "la resolución de salida no viaja: depende del cable de cada Mac")
CorrectionStore.defaults.set([1920, 1080], forKey: "PrisonDisplay.correction.34a9-a027-636.mode")
check(CorrectionStore.shares().compactMap { try? CorrectionShare(data: $0) }.allSatisfy { $0.mode == nil }, "al compartir no se envía la resolución de salida")
let saved = CorrectionStore.defaults.data(forKey: "PrisonDisplay.correction.34a9-a027-636").flatMap { try? JSONDecoder().decode(CorrectionSettings.self, from: $0) }
check(saved == tv, "los ajustes llegan iguales")
var older = tv; older.width = 70
check(!CorrectionStore.merge(CorrectionShare(monitor: "34a9-a027-636", settings: older, auto: false, mode: nil, updated: 999).data), "una copia más antigua no pisa la nueva")
check(CorrectionStore.merge(CorrectionShare(monitor: "34a9-a027-636", settings: older, auto: false, mode: nil, updated: 1001).data), "una copia más nueva sí la sustituye")
check(CorrectionStore.shares().count == 1, "comparte un monitor guardado")
check(CorrectionStore.shares().compactMap { try? CorrectionShare(data: $0) }.first?.settings.width == 70, "lo compartido es lo último")
var absurd = tv; absurd.scale = 50
for (title, share) in [("nombre de monitor raro", CorrectionShare(monitor: "../x", settings: tv, auto: true, mode: nil, updated: 5000)),
                       ("escala absurda", CorrectionShare(monitor: "1-2-3", settings: absurd, auto: true, mode: nil, updated: 5000)),
                       ("resolución absurda", CorrectionShare(monitor: "1-2-3", settings: tv, auto: true, mode: [1, 99999], updated: 5000)),
                       ("hora inválida", CorrectionShare(monitor: "1-2-3", settings: tv, auto: true, mode: nil, updated: -1))] {
    check(!CorrectionStore.merge(share.data), "rechaza: \(title)")
}
check(!CorrectionStore.merge(Data(repeating: 65, count: 2000)), "rechaza datos demasiado grandes")
// Límites de las barras: Escala y Mover acaban donde la imagen deja de cambiar.
var tele = CorrectionSettings(); tele.desktopWidth = 1680; tele.desktopHeight = 1050; tele.screenAspect = 16.0 / 9
let tvFrame = CGSize(width: 1280, height: 1024), tvDesk = CGSize(width: 1680, height: 1050)
let lim = CorrectionSettings.limits(frame: tvFrame, desktop: tvDesk, settings: tele)
check(abs(lim.scale.upperBound - 1) < 0.001, "con la imagen a todo el alto, la Escala acaba en 100 % (\(lim.scale))")
check(lim.offsetY == 0...0, "sin hueco arriba ni abajo, Mover vertical no tiene recorrido (\(lim.offsetY))")
check(lim.offsetX == -64...64, "Mover horizontal llega justo hasta los bordes (\(lim.offsetX))")
var smaller = tele; smaller.scale = 0.8
let lim2 = CorrectionSettings.limits(frame: tvFrame, desktop: tvDesk, settings: smaller)
check(lim2.offsetY.lowerBound < 0 && lim2.offsetY.upperBound > 0, "al bajar la Escala ya se puede mover en vertical")
for x in [lim2.offsetX.lowerBound, lim2.offsetX.upperBound] {
    var moved = smaller; moved.offsetX = x
    let r = CorrectionSettings.layout(frame: tvFrame, desktop: tvDesk, settings: moved)
    check(r.minX >= 0 && r.maxX <= tvFrame.width && (r.minX == 0 || r.maxX == tvFrame.width), "en el extremo de Mover, la imagen toca el borde sin cortarse")
}
var margins = tele; margins.top = 100; margins.bottom = 100
check(CorrectionSettings.limits(frame: tvFrame, desktop: tvDesk, settings: margins).scale.upperBound > 1, "con márgenes, la Escala puede pasar de 100 %")
var wild = tele; wild.scale = 1.5; wild.offsetX = 600; wild.offsetY = -400
wild.clamp(to: lim)
check(abs(wild.scale - 1) < 0.001 && wild.offsetX == 64 && wild.offsetY == 0, "los valores que no hacen nada se ajustan a lo que se ve")
check(CorrectionSettings.layout(frame: tvFrame, desktop: tvDesk, settings: wild) == CorrectionSettings.layout(frame: tvFrame, desktop: tvDesk, settings: { var t = tele; t.scale = 1.5; t.offsetX = 600; t.offsetY = -400; return t }()), "ajustarlos no cambia la imagen")
// Resolución del monitor: solo la que elige el usuario, no la que pone macOS al cambiar pantallas.
let screen = CGMainDisplayID(), modeKey = CorrectionStore.key(screen) + ".mode"
if let mode = CGDisplayCopyDisplayMode(screen) {
    ModeKeeper.isStable = false
    CorrectionStore.rememberModes(monitor: screen)
    check(CorrectionStore.defaults.array(forKey: modeKey) as? [Int] == [mode.width, mode.height], "la primera vez guarda la resolución aunque las pantallas estén cambiando")
    CorrectionStore.defaults.set([640, 480], forKey: modeKey)
    CorrectionStore.rememberModes(monitor: screen)
    check(CorrectionStore.defaults.array(forKey: modeKey) as? [Int] == [640, 480], "mientras las pantallas cambian no pisa la resolución guardada")
    ModeKeeper.isStable = true
    CorrectionStore.rememberModes(monitor: screen)
    check(CorrectionStore.defaults.array(forKey: modeKey) as? [Int] == [mode.width, mode.height], "con las pantallas quietas guarda la resolución elegida")
    check(CorrectionStore.defaults.array(forKey: "PrisonDisplay.correction.builtinMode") == nil, "no guarda la pantalla del Mac desde aquí")
} else { check(false, "hay una pantalla para probar") }
// «Señal al monitor»: the chosen resolution is kept, like one chosen in macOS.
CorrectionStore.defaults.removeObject(forKey: modeKey)
CorrectionStore.setSignal(screen, width: 1280, height: 720)
check(CorrectionStore.defaults.array(forKey: modeKey) as? [Int] == [1280, 720], "la señal elegida se guarda para ponerla al arrancar")
check(CorrectionStore.defaults.double(forKey: CorrectionStore.key(screen) + ".updated") > 0, "elegir la señal cuenta como un cambio de los ajustes")
check(CorrectionStore.shares().compactMap { try? CorrectionShare(data: $0) }.allSatisfy { $0.mode == nil }, "la señal elegida tampoco viaja a los otros Mac")
// The corrected desktop offers every size of the menu as a mode of one display
// (changing size without removing it): both lists must be the same.
if let source = try? String(contentsOfFile: "Sources/VirtualDisplay.m", encoding: .utf8),
   let start = source.range(of: "ADCorrectionSizes[][2] = {"), let end = source.range(of: "};", range: start.upperBound..<source.endIndex) {
    let numbers = source[start.upperBound..<end.lowerBound].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    let pairs = stride(from: 0, to: numbers.count - 1, by: 2).map { [numbers[$0], numbers[$0 + 1]] }
    check(pairs == CorrectionSettings.desktopSizes.map { [$0.0, $0.1] }, "el escritorio virtual ofrece exactamente los tamaños del menú Escritorio (\(pairs.count))")
} else { check(false, "se lee la lista de tamaños del escritorio virtual") }
// Brillo, contraste y color (a TV with no menu): saved, shared and checked.
var picture = CorrectionSettings(); picture.brightness = 0.2; picture.contrast = 1.3; picture.saturation = 0.8
let pictureBack = try? JSONDecoder().decode(CorrectionSettings.self, from: JSONEncoder().encode(picture))
check(pictureBack?.brightness == 0.2 && pictureBack?.contrast == 1.3 && pictureBack?.saturation == 0.8 && pictureBack?.pictureChanged == true, "brillo, contraste y color se guardan")
check(!CorrectionSettings().pictureChanged, "sin tocar nada la imagen sale tal cual (sin filtro)")
let olderJSON = #"{"desktopWidth":1600,"desktopHeight":900,"scale":0.78,"offsetX":0,"offsetY":0,"left":0,"right":0,"top":0,"bottom":0}"#
let olderBack = try? JSONDecoder().decode(CorrectionSettings.self, from: Data(olderJSON.utf8))
check(olderBack != nil && olderBack?.pictureChanged == false && olderBack?.scale == 0.78, "los ajustes de versiones anteriores se leen sin cambiar la imagen")
check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: picture, auto: true, mode: nil, updated: 1).data)) != nil, "otro Mac acepta brillo, contraste y color razonables")
var impossible = picture; impossible.contrast = 9
check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: impossible, auto: true, mode: nil, updated: 1).data)) == nil, "otro Mac rechaza un contraste imposible")
for (name, preset) in CorrectionSettings.picturePresets {
    var each = CorrectionSettings(); each.picture = preset
    check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: each, auto: true, mode: nil, updated: 1).data)) != nil, "el ajuste «\(name)» está dentro de los límites")
    check(each.picture == preset, "el ajuste «\(name)» se guarda tal cual")
}
check(CorrectionSettings.picturePresets.first?.1 == CorrectionSettings.Picture() && !CorrectionSettings().pictureChanged, "«Normal» es la imagen sin tocar")
var neutral = CorrectionSettings(); neutral.picture = CorrectionSettings.Picture()
check(neutral.brightness == nil && neutral.sharpness == nil && neutral.gamma == nil && neutral.temperature == nil, "la imagen sin tocar no guarda valores (versiones anteriores la leen igual)")
var sharp = CorrectionSettings(); sharp.sharpness = -0.4; sharp.gamma = 0.8; sharp.temperature = 0.5
let sharpBack = try? JSONDecoder().decode(CorrectionSettings.self, from: JSONEncoder().encode(sharp))
check(sharpBack?.sharpness == -0.4 && sharpBack?.gamma == 0.8 && sharpBack?.temperature == 0.5, "nitidez, gamma y temperatura se guardan")
impossible = picture; impossible.gamma = 4
check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: impossible, auto: true, mode: nil, updated: 1).data)) == nil, "otro Mac rechaza una gamma imposible")
impossible = picture; impossible.brightness = -3
check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: impossible, auto: true, mode: nil, updated: 1).data)) == nil, "otro Mac rechaza un brillo imposible")
// Cuidar el plasma: la órbita, el negro con la imagen quieta y las bandas.
var ring = Set<[Int]>(), steady = true
for step in 0..<16 {
    let a = PlasmaCare.orbit(step), b = PlasmaCare.orbit(step + 1)
    ring.insert([Int(a.x), Int(a.y)])
    steady = steady && abs(a.x - b.x) + abs(a.y - b.y) == 1 && abs(a.x) <= 2 && abs(a.y) <= 2
}
check(ring.count == 16 && steady && PlasmaCare.orbit(16) == PlasmaCare.orbit(0) && PlasmaCare.orbit(-1) == PlasmaCare.orbit(15), "la órbita recorre 16 sitios a 2 px como mucho, de 1 en 1 px, y vuelve al principio")
let stillPicture = [UInt8](repeating: 100, count: PlasmaCare.columns * PlasmaCare.rows)
var blink = stillPicture; blink[5] = 255
var video = stillPicture; for i in 0..<200 { video[i] = 10 }
var noise = stillPicture; for i in noise.indices { noise[i] = 100 &+ UInt8(i % 9) }
check(PlasmaCare.changed(stillPicture, stillPicture) == 0 && PlasmaCare.changed(stillPicture, blink) < PlasmaCare.stillShare && PlasmaCare.changed(stillPicture, video) >= PlasmaCare.stillShare, "un cursor que parpadea no cuenta como imagen que se mueve; un vídeo sí")
check(PlasmaCare.changed(stillPicture, noise) == 0, "el ruido pequeño de la señal no cuenta como cambio")
check(CorrectionSettings().orbitOn(plasma: true) && !CorrectionSettings().orbitOn(plasma: false) && CorrectionSettings().idleMinutes(plasma: true) == 15 && CorrectionSettings().idleMinutes(plasma: false) == 0 && CorrectionSettings().bandGrey == 0, "en un plasma los cuidados vienen puestos; en otro monitor, quitados")
var care = CorrectionSettings(); care.orbit = false; care.idleBlack = 30; care.bands = 0.1
let careBack = try? JSONDecoder().decode(CorrectionSettings.self, from: JSONEncoder().encode(care))
check(careBack == care && careBack?.orbitOn(plasma: true) == false && careBack?.idleMinutes(plasma: true) == 30 && careBack?.bandGrey == 0.1, "los cuidados del plasma se guardan")
check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: care, auto: true, mode: nil, updated: 1).data)) != nil, "otro Mac acepta los cuidados del plasma")
var wrongCare = care; wrongCare.idleBlack = 5000
check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: wrongCare, auto: true, mode: nil, updated: 1).data)) == nil, "otro Mac rechaza un tiempo de negro imposible")
wrongCare = care; wrongCare.bands = 0.9
check((try? CorrectionShare(data: CorrectionShare(monitor: "34a9-a027-636", settings: wrongCare, auto: true, mode: nil, updated: 1).data)) == nil, "otro Mac rechaza unas bandas casi blancas")
check(olderBack?.orbit == nil && olderBack?.idleBlack == nil && olderBack?.bands == nil, "los ajustes de antes no traen cuidados: se usan los del monitor")
var hugeBands = CorrectionSettings(); hugeBands.bands = .infinity
check(hugeBands.bandGrey == 0, "unas bandas inválidas se quedan negras")
// Cada señal guarda su tamaño y su posición.
var placed = CorrectionSettings(); placed.left = 181; placed.right = 39; placed.offsetX = -33; placed.scale = 1.02; placed.desktopWidth = 1440; placed.desktopHeight = 900
CorrectionStore.saveGeometry(placed, monitor: 0, width: 1280, height: 720)
check(CorrectionStore.geometry(monitor: 0, width: 1280, height: 720) == placed.geometry && CorrectionStore.geometry(monitor: 0, width: 1366, height: 768) == nil, "cada señal guarda sus márgenes")
var withPicture = CorrectionSettings(); withPicture.brightness = 0.17; withPicture.geometry = placed.geometry
check(withPicture.left == 181 && withPicture.offsetX == -33 && withPicture.desktopWidth == 1440 && withPicture.brightness == 0.17, "cambiar el tamaño y la posición no toca la imagen")
check(CorrectionStore.shares().compactMap({ try? CorrectionShare(data: $0) }).allSatisfy({ !$0.monitor.contains("signal") }), "los márgenes de cada señal no se envían a otros Macs")
let fullPicture = CorrectionSettings.fullGeometry(desktopWidth: 1600, desktopHeight: 900)
check(fullPicture.left == 0 && fullPicture.right == 0 && fullPicture.scale == 1 && fullPicture.offsetX == 0 && CorrectionSettings.desktopSizes.contains(where: { $0 == (1600, 900) }), "la resolución propia empieza sin márgenes con un escritorio 16:9 de la lista")
// El archivo de la BeoVision: el mismo que hace Tools/BeoVision/crear-archivo.py.
let beo = DisplayOverride.beoVision, edid = [UInt8](beo.edid)
check(edid.count == 256 && Array(edid[0..<8]) == [0, 255, 255, 255, 255, 255, 255, 0] && edid[0..<128].reduce(0, { ($0 + Int($1)) & 255 }) == 0 && edid[128..<256].reduce(0, { ($0 + Int($1)) & 255 }) == 0, "el EDID de la BeoVision está bien formado")
check(edid[8] == 0x34 && edid[9] == 0xa9 && edid[10] == 0x27 && edid[11] == 0xa0, "el EDID conserva el fabricante y el modelo: los ajustes guardados siguen valiendo")
check(beo.path == "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-34a9/DisplayProductID-a027", "se instala donde macOS lo busca")
let beoPlist = (try? PropertyListSerialization.propertyList(from: beo.plist, format: nil)) as? [String: Any]
check(beoPlist?["DisplayVendorID"] as? Int == 0x34a9 && beoPlist?["DisplayProductID"] as? Int == 0xa027 && beoPlist?["IODisplayEDID"] as? Data == beo.edid, "el archivo lleva el EDID y los números de la tele")
let generated = FileManager.default.temporaryDirectory.appendingPathComponent("beo-\(UUID().uuidString).plist")
let python = Process(); python.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
python.arguments = ["Tools/BeoVision/crear-archivo.py", generated.path]; python.standardOutput = FileHandle.nullDevice
if (try? python.run()) != nil { python.waitUntilExit() }
let fromPython = (try? Data(contentsOf: generated)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
check(fromPython?["IODisplayEDID"] as? Data == beo.edid && fromPython?["DisplayProductName"] as? String == beo.name, "el EDID de la app es el mismo que genera Tools/BeoVision/crear-archivo.py")
try? FileManager.default.removeItem(at: generated)
check(beo.native.first.map({ $0.width == 1366 && $0.height == 768 }) ?? false, "la resolución propia es 1366 × 768")
// Mando en el iPhone: peticiones, red de casa, código y un servidor de verdad.
func parsed(_ text: String) -> String { do { return try PhoneRemoteHTTP.parse(Data(text.utf8)) == nil ? "falta" : "completa" } catch { return "mala" } }
check(parsed("GET / HTTP/1.1\r\nHost: x") == "falta" && parsed("GET / HTTP/1.1\r\nHost: x\r\n\r\n") == "completa", "espera a que llegue la petición entera")
check(parsed("POST /entrar HTTP/1.1\r\nContent-Length: 10\r\n\r\n{\"a\"") == "falta" && parsed("POST /entrar HTTP/1.1\r\nContent-Length: 99999\r\n\r\n") == "mala", "espera el cuerpo y rechaza uno enorme")
check(parsed("HOLA\r\n\r\n") == "mala" && parsed(String(repeating: "a", count: 9000)) == "mala" && parsed("GET / HTTP/1.1\r\nsin dos puntos\r\n\r\n") == "mala", "rechaza peticiones que no son de un navegador")
let phoneRequest = try? PhoneRemoteHTTP.parse(Data("POST /orden HTTP/1.1\r\nHost: imac-de-xuso.local:8765\r\nCookie: a=1; prison=abc\r\nContent-Length: 4\r\n\r\nabcdSOBRA".utf8))
check(phoneRequest?.method == "POST" && phoneRequest?.path == "/orden" && phoneRequest?.body == Data("abcd".utf8) && phoneRequest.map({ PhoneRemoteHTTP.cookie($0.headers, "prison") }) == "abc", "lee la orden, su cuerpo y la cookie")
check(PhoneRemoteHTTP.validHost("imac-de-xuso.local:8765", localName: "iMac-de-xuso.local") && PhoneRemoteHTTP.validHost("192.168.1.83:8765", localName: nil) && PhoneRemoteHTTP.validHost("[fe80::1]:8765", localName: nil) && PhoneRemoteHTTP.validHost("localhost", localName: nil), "acepta el nombre del Mac y sus números")
check(!PhoneRemoteHTTP.validHost("malo.example.com", localName: "imac-de-xuso.local") && !PhoneRemoteHTTP.validHost(nil, localName: nil) && !PhoneRemoteHTTP.validHost("1.2.3.4.5", localName: nil), "una página que se hace pasar por el Mac no entra")
check(PhoneRemoteHTTP.isLocal([127, 0, 0, 1]) && PhoneRemoteHTTP.isLocal([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255, 127, 0, 0, 1]) && !PhoneRemoteHTTP.isLocal([8, 8, 8, 8]) && !PhoneRemoteHTTP.isLocal([0x20, 0x01, 0x48, 0x60, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x88, 0x88]), "solo deja entrar a la red de casa")
if let own = PhoneRemote.localAddresses().first { check(PhoneRemoteHTTP.isLocal(own.split(separator: ".").compactMap { UInt8($0) }), "un aparato de la misma wifi entra (\(own))") }
check(PhoneRemoteHTTP.same("123456", "123456") && !PhoneRemoteHTTP.same("123456", "123457") && !PhoneRemoteHTTP.same("12345", "123456"), "compara el código")
let remoteSuite = "PrisonDisplay.RemoteTest.\(UUID().uuidString)"
let remotePort = UInt16.random(in: 20000...40000)
let phone = PhoneRemote(port: remotePort); phone.defaults = UserDefaults(suiteName: remoteSuite)!
var phoneOrders: [String] = []
phone.status = { ["activa": true, "negro": phoneOrders.last == "negro"] }
phone.perform = { order, _ in phoneOrders.append(order); return nil }
check(phone.start() == nil && phone.running && phone.pin.count == 6, "el mando abre su puerto y tiene un código de 6 cifras")
let sessionSetup = URLSessionConfiguration.ephemeral; sessionSetup.httpShouldSetCookies = false; sessionSetup.httpCookieAcceptPolicy = .never; sessionSetup.httpCookieStorage = nil
let phoneSession = URLSession(configuration: sessionSetup)
func http(_ method: String, _ path: String, _ body: String? = nil, cookie: String? = nil, own: Bool = true) -> (code: Int, headers: [AnyHashable: Any], body: Data) {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(remotePort)\(path)")!); request.httpMethod = method; request.timeoutInterval = 5
    if let body = body { request.httpBody = Data(body.utf8); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
    if own { request.setValue("1", forHTTPHeaderField: "X-Prison") }
    if let cookie = cookie { request.setValue("prison=\(cookie)", forHTTPHeaderField: "Cookie") }
    var result: (Int, [AnyHashable: Any], Data)?
    phoneSession.dataTask(with: request) { data, response, _ in let r = response as? HTTPURLResponse; result = (r?.statusCode ?? 0, r?.allHeaderFields ?? [:], data ?? Data()) }.resume()
    let deadline = Date().addingTimeInterval(6)
    while result == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    return result ?? (0, [:], Data())
}
let home = http("GET", "/")
check(home.code == 200 && String(decoding: home.body, as: UTF8.self).contains("Mando de la tele"), "el iPhone recibe la página del mando (\(home.code))")
check(http("GET", "/estado").code == 401, "sin código no se ve nada")
check(http("POST", "/entrar", #"{"codigo":"\#(phone.pin)"}"#, own: false).code == 403, "otra página no puede entrar (le falta la cabecera propia)")
let wrongPin = phone.pin == "000000" ? "111111" : "000000"
check(http("POST", "/entrar", #"{"codigo":"\#(wrongPin)"}"#).code == 401, "un código equivocado no entra")
let login = http("POST", "/entrar", #"{"codigo":"\#(phone.pin)"}"#)
let setCookie = login.headers["Set-Cookie"] as? String ?? ""
let phoneToken = setCookie.components(separatedBy: ";").first?.components(separatedBy: "=").last ?? ""
check(login.code == 200 && phoneToken.count == 64 && setCookie.contains("HttpOnly") && setCookie.contains("SameSite=Strict"), "con el código bueno entra y el iPhone lo recuerda")
let phoneState = http("GET", "/estado", cookie: phoneToken)
check(phoneState.code == 200 && ((try? JSONSerialization.jsonObject(with: phoneState.body)) as? [String: Any])?["activa"] as? Bool == true, "con el código puesto ve el estado de la tele")
let blackOrder = http("POST", "/orden", #"{"orden":"negro"}"#, cookie: phoneToken)
check(blackOrder.code == 200 && phoneOrders == ["negro"] && ((try? JSONSerialization.jsonObject(with: blackOrder.body)) as? [String: Any])?["negro"] as? Bool == true, "la orden «negro» llega al Mac y vuelve el estado nuevo")
check(http("POST", "/orden", #"{"orden":"negro"}"#, cookie: phoneToken, own: false).code == 400 && phoneOrders.count == 1, "una orden sin la cabecera propia no se cumple")
let moveOrder = http("POST", "/orden", #"{"orden":"raton","valor":"12,-5"}"#, cookie: phoneToken)
check(moveOrder.code == 200 && phoneOrders.last == "raton" && ((try? JSONSerialization.jsonObject(with: moveOrder.body)) as? [String: Any])?["activa"] == nil, "mover el ratón responde enseguida, sin todo el estado")
let pageText = String(decoding: home.body, as: UTF8.self)
check(["data-tab=\"raton\"", "id=\"pad\"", "data-media=\"play\"", "data-vol=\"+\"", "id=\"deslizadores\"", "id=\"orbita\"", "apple-touch-icon"].allSatisfy { pageText.contains($0) }, "la página trae mando, ratón, imagen y tele")
var socketMoves: [String] = []
let socketLock = NSLock()
phone.pointer = { order, value in socketLock.lock(); socketMoves.append(order + " " + value); socketLock.unlock(); return true }
func pointerSocket(cookie: String?, origin: String) -> URLSessionWebSocketTask {
    var request = URLRequest(url: URL(string: "ws://127.0.0.1:\(remotePort)/raton")!)
    if let cookie = cookie { request.setValue("prison=\(cookie)", forHTTPHeaderField: "Cookie") }
    request.setValue(origin, forHTTPHeaderField: "Origin")
    let task = phoneSession.webSocketTask(with: request); task.resume(); return task
}
let goodSocket = pointerSocket(cookie: phoneToken, origin: "http://127.0.0.1:\(remotePort)")
for message in ["m 7 -2", "m 3 4", "r -40", "c izquierdo"] { goodSocket.send(.string(message)) { _ in } }
var waitUntil = Date().addingTimeInterval(4)
while Date() < waitUntil { socketLock.lock(); let n = socketMoves.count; socketLock.unlock(); if n >= 4 { break }; RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
socketLock.lock(); let got = socketMoves; socketLock.unlock()
check(got == ["raton 7 -2", "raton 3 4", "rueda -40", "clic izquierdo"], "la línea abierta del ratón entrega cada movimiento en orden (\(got))")
goodSocket.cancel(with: .goingAway, reason: nil)
socketLock.lock(); socketMoves = []; socketLock.unlock()
let badSockets = [pointerSocket(cookie: nil, origin: "http://127.0.0.1:\(remotePort)"), pointerSocket(cookie: phoneToken, origin: "http://otra-web.example")]
for task in badSockets { task.send(.string("m 50 50")) { _ in } }
waitUntil = Date().addingTimeInterval(1.5)
while Date() < waitUntil { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
socketLock.lock(); let leaked = socketMoves; socketLock.unlock()
check(leaked.isEmpty, "sin código, o desde otra web, la línea del ratón no se abre")
for task in badSockets { task.cancel() }
phone.pointer = nil
for _ in 0..<5 { _ = http("POST", "/entrar", #"{"codigo":"\#(wrongPin)"}"#) }
check(http("POST", "/entrar", #"{"codigo":"\#(phone.pin)"}"#).code == 429, "tras 5 códigos equivocados hay que esperar un minuto")
phone.newPin()
check(http("GET", "/estado", cookie: phoneToken).code == 401, "un código nuevo echa a los iPhone que ya entraban")
phone.stop(); UserDefaults().removePersistentDomain(forName: remoteSuite)
// La BeoVision a su resolución propia: escritorio igual que la tele, píxel a píxel.
let beoFrame = CGSize(width: 1366, height: 768)
let beoFull: CorrectionSettings = { var t = CorrectionSettings(); t.geometry = CorrectionSettings.fullGeometry(desktopWidth: DisplayOverride.beoVision.desktop.width, desktopHeight: DisplayOverride.beoVision.desktop.height); return t }()
check(CorrectionSettings.layout(frame: beoFrame, desktop: CGSize(width: beoFull.desktopWidth, height: beoFull.desktopHeight), settings: beoFull) == CGRect(x: 0, y: 0, width: 1366, height: 768), "con 1366 × 768 el escritorio ocupa la tele entera, píxel a píxel")
UserDefaults().removePersistentDomain(forName: suite)
// Línea abierta del ratón (WebSocket)
check(PhoneRemoteHTTP.socketAccept("dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", "respuesta del saludo WebSocket como en el RFC 6455")
check(PhoneRemoteHTTP.sha1(Data("abc".utf8)).map { String(format: "%02x", $0) }.joined() == "a9993e364706816aba3e25717850c26c9cd0d89d", "SHA-1 de abc")
do {
    let mask: [UInt8] = [1, 2, 3, 4], text = Array("m 5 -3".utf8)
    var bytes: [UInt8] = [0x81, 0x80 | UInt8(text.count)] + mask
    bytes += text.enumerated().map { $0.element ^ mask[$0.offset % 4] }
    let whole = Data(bytes)
    if case .text(let t)?? = (try? PhoneRemoteHTTP.frame(whole))?.map({ $0.0 }) { check(t == "m 5 -3", "trama de texto leída") } else { check(false, "trama de texto leída") }
    check((try? PhoneRemoteHTTP.frame(whole))??.1 == whole.count, "la trama dice cuánto ocupa")
    check(((try? PhoneRemoteHTTP.frame(whole.prefix(5))) ?? nil) == nil, "trama a medias: espera más")
    var unmasked = bytes; unmasked[1] &= 0x7f
    check((try? PhoneRemoteHTTP.frame(Data(unmasked))) == nil, "trama sin máscara rechazada")
    check((try? PhoneRemoteHTTP.frame(Data([0x81, 0xFF] + [UInt8](repeating: 0, count: 12)))) == nil, "trama enorme rechazada")
    if case .close?? = (try? PhoneRemoteHTTP.frame(Data([0x88, 0x80, 0, 0, 0, 0])))?.map({ $0.0 }) { check(true, "trama de cierre") } else { check(false, "trama de cierre") }
}
print("RESULT \(checks) checks \(failures) failures"); exit(failures == 0 ? 0 : 1)
