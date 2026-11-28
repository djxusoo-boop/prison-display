#if UNIFIED
import AppKit
import Carbon.HIToolbox
import CoreImage
import CoreMedia
import IOKit
import QuartzCore
import ScreenCaptureKit

// Corrected external monitor (for example a TV on VGA that only takes
// 1280 × 1024). The physical output keeps its own mode. The Mac's desktop
// lives on a virtual 16:9 display; this compositor captures it and draws it
// on the monitor inside a rectangle set by margins, scale and offset, with
// black borders around it. Nothing is stretched (the aspect ratio is kept) and
// nothing is cut (the rectangle always stays inside the monitor).

struct CorrectionSettings: Codable, Equatable {
    var desktopWidth = 1920, desktopHeight = 1080
    var scale = 1.0                      // 1 = as large as fits inside the margins
    var offsetX = 0.0, offsetY = 0.0     // monitor pixels; + right, + down
    var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0   // monitor pixels
    // Shape of the visible picture (width / height). A TV often stretches a
    // 5:4 signal across a 16:9 panel; the image is pre-squeezed to match so it
    // looks right on the glass. nil = automatic (physical size from the monitor).
    var screenAspect: Double?
    // Only the width, in percent (nil = 100): narrows or widens the picture
    // without changing its height, to match the TV by eye.
    var width: Double?
    static let widthRange = 40.0...160.0
    // The picture itself, for a TV with no controls of its own (nil = unchanged).
    var brightness: Double?     // added light: -0.5…0.5
    var contrast: Double?       // factor: 0.5…1.5
    var saturation: Double?     // colour factor: 0…2
    var sharpness: Double?      // -1 softer … 1 sharper
    var gamma: Double?          // power: 0.6 lighter shadows … 1.6 darker
    var temperature: Double?    // -1 warm … 1 cool
    static let brightnessRange = -0.5...0.5, contrastRange = 0.5...1.5, saturationRange = 0.0...2.0
    static let sharpnessRange = -1.0...1.0, gammaRange = 0.6...1.6, temperatureRange = -1.0...1.0
    struct Picture: Equatable {
        var brightness = 0.0, contrast = 1.0, saturation = 1.0, sharpness = 0.0, gamma = 1.0, temperature = 0.0
    }
    var picture: Picture {
        get { Picture(brightness: brightness ?? 0, contrast: contrast ?? 1, saturation: saturation ?? 1, sharpness: sharpness ?? 0, gamma: gamma ?? 1, temperature: temperature ?? 0) }
        set {
            brightness = newValue.brightness == 0 ? nil : newValue.brightness; contrast = newValue.contrast == 1 ? nil : newValue.contrast
            saturation = newValue.saturation == 1 ? nil : newValue.saturation; sharpness = newValue.sharpness == 0 ? nil : newValue.sharpness
            gamma = newValue.gamma == 1 ? nil : newValue.gamma; temperature = newValue.temperature == 0 ? nil : newValue.temperature
        }
    }
    var pictureChanged: Bool { picture != Picture() }
    // Ready-made pictures; the sliders start from them and can be changed.
    static let picturePresets: [(String, Picture)] = [
        ("Normal (sin cambios)", Picture()),
        ("Vivo", Picture(brightness: 0, contrast: 1.15, saturation: 1.3, sharpness: 0.3, gamma: 1, temperature: 0.1)),
        ("Cine", Picture(brightness: -0.03, contrast: 1.05, saturation: 0.95, sharpness: 0, gamma: 1.1, temperature: -0.25)),
        ("Ordenador · texto nítido", Picture(brightness: 0, contrast: 1.05, saturation: 0.9, sharpness: 0.5, gamma: 1, temperature: 0)),
        ("Más luz", Picture(brightness: 0.06, contrast: 1.05, saturation: 1.05, sharpness: 0, gamma: 0.85, temperature: 0)),
        ("Noche · suave", Picture(brightness: -0.1, contrast: 0.9, saturation: 0.9, sharpness: -0.2, gamma: 1, temperature: -0.4))]
    static let screenAspects: [(String, Double?)] = [("Automática", nil), ("16:9 · TV panorámica", 16.0 / 9), ("16:10", 16.0 / 10), ("4:3", 4.0 / 3), ("5:4 · sin estirar", 5.0 / 4)]
    // The desktop drawn on the monitor: 16:9 sizes, then 16:10, each from small to large.
    static let desktopSizes: [(Int, Int)] = [(1280, 720), (1600, 900), (1920, 1080), (2048, 1152), (2560, 1440), (3200, 1800), (3840, 2160),
                                             (1440, 900), (1680, 1050), (1920, 1200), (2560, 1600)]
    static let scaleRange = 0.3...1.5
    // Keep the margins; put the image back in the middle at the largest size.
    mutating func centerAndFit() { scale = 1; offsetX = 0; offsetY = 0 }
    // The image rectangle on the monitor, top-left origin, whole pixels.
    // How much the monitor stretches the signal horizontally.
    static func stretch(frame: CGSize, settings: CorrectionSettings, physicalAspect: Double?) -> CGFloat {
        let signal = Double(max(1, frame.width) / max(1, frame.height))
        guard let aspect = settings.screenAspect ?? physicalAspect, aspect.isFinite, (0.5...3).contains(aspect) else { return 1 }
        return CGFloat(aspect / signal)
    }
    static func layout(frame: CGSize, desktop: CGSize, settings: CorrectionSettings, physicalAspect: Double? = nil) -> CGRect {
        let w = max(1, frame.width), h = max(1, frame.height)
        // In signal pixels the desktop is narrower by the monitor's own stretch,
        // so on the screen it keeps its real proportion.
        let k = stretch(frame: frame, settings: settings, physicalAspect: physicalAspect)
        let widthFactor = CGFloat(min(max((settings.width ?? 100).isFinite ? (settings.width ?? 100) : 100, widthRange.lowerBound), widthRange.upperBound) / 100)
        let dw = max(1, desktop.width / k * widthFactor), dh = max(1, desktop.height)
        func margin(_ v: Double, _ size: CGFloat) -> CGFloat { min(max(0, CGFloat(v.isFinite ? v : 0)), size * 0.4) }
        let l = margin(settings.left, w), r = margin(settings.right, w), t = margin(settings.top, h), b = margin(settings.bottom, h)
        let area = CGRect(x: l, y: t, width: max(1, w - l - r), height: max(1, h - t - b))
        let scale = CGFloat(min(max(settings.scale.isFinite ? settings.scale : 1, scaleRange.lowerBound), scaleRange.upperBound))
        // Same factor on both axes: never deformed. Capped by the whole monitor: never cut.
        let fit = min(area.width / dw, area.height / dh) * scale
        let factor = min(fit, w / dw, h / dh)
        let size = CGSize(width: min(w, (dw * factor).rounded()), height: min(h, (dh * factor).rounded()))
        var x = area.midX - size.width / 2 + CGFloat(settings.offsetX.isFinite ? settings.offsetX : 0)
        var y = area.midY - size.height / 2 + CGFloat(settings.offsetY.isFinite ? settings.offsetY : 0)
        x = min(max(0, x), w - size.width); y = min(max(0, y), h - size.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }
    // How far "Escala" and "Mover" can go with the other settings as they are.
    // Beyond these the picture would be cut, so they would do nothing: the
    // sliders end there. A move range of zero means there is no room at all.
    struct Limits: Equatable { var scale: ClosedRange<Double>; var offsetX: ClosedRange<Double>; var offsetY: ClosedRange<Double> }
    static func limits(frame: CGSize, desktop: CGSize, settings: CorrectionSettings, physicalAspect: Double? = nil) -> Limits {
        func rect(_ change: (inout CorrectionSettings) -> Void) -> CGRect {
            var s = settings; change(&s); return layout(frame: frame, desktop: desktop, settings: s, physicalAspect: physicalAspect)
        }
        let biggest = rect { $0.scale = scaleRange.upperBound }.size
        var top = scaleRange.upperBound
        for percent in Int((scaleRange.lowerBound * 100).rounded())...Int((scaleRange.upperBound * 100).rounded()) where rect({ $0.scale = Double(percent) / 100 }).size == biggest {
            top = Double(percent) / 100; break
        }
        let centred = rect { $0.offsetX = 0; $0.offsetY = 0 }
        let w = Double(max(1, frame.width)), h = Double(max(1, frame.height))
        return Limits(scale: scaleRange.lowerBound...max(scaleRange.lowerBound, top),
                      offsetX: min(0, -Double(centred.minX))...max(0, w - Double(centred.maxX)),
                      offsetY: min(0, -Double(centred.minY))...max(0, h - Double(centred.maxY)))
    }
    // Keeps the values where they still do something (what the monitor shows).
    mutating func clamp(to limits: Limits) {
        func inside(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v.isFinite ? v : 0, r.lowerBound), r.upperBound) }
        scale = inside(scale, limits.scale); offsetX = inside(offsetX, limits.offsetX); offsetY = inside(offsetY, limits.offsetY)
    }
}

enum CorrectionStore {
    static var defaults = UserDefaults.standard
    static func key(_ display: CGDirectDisplayID) -> String {
        String(format: "PrisonDisplay.correction.%x-%x-%x", CGDisplayVendorNumber(display), CGDisplayModelNumber(display), CGDisplaySerialNumber(display))
    }
    static func load(_ display: CGDirectDisplayID) -> CorrectionSettings {
        guard let data = defaults.data(forKey: key(display)), let saved = try? JSONDecoder().decode(CorrectionSettings.self, from: data) else { return CorrectionSettings() }
        return saved
    }
    // Whether the correction was left on for this monitor: it starts again by
    // itself when the monitor is connected or the app opens. Only stopping it
    // by hand (button or ⌃⌥⌘D) clears it.
    static func autoStart(_ display: CGDirectDisplayID) -> Bool { defaults.bool(forKey: key(display) + ".auto") }
    static func setAutoStart(_ on: Bool, for display: CGDirectDisplayID) {
        guard autoStart(display) != on || defaults.object(forKey: key(display) + ".auto") == nil else { return }
        defaults.set(on, forKey: key(display) + ".auto"); touched(key(display))
    }
    // Screen sizes chosen by the user while the correction runs. When macOS
    // switches the monitor on by itself it may pick others (1920 × 1080 on a
    // VGA TV, a smaller built-in screen); these are put back.
    // The monitor's size is taken only the first time, or while the screens are
    // stable: right after a change it may be macOS's choice, not the user's.
    // (The Mac's own screen is looked after by ModeKeeper.)
    static func rememberModes(monitor: CGDirectDisplayID) {
        let full = key(monitor) + ".mode"
        guard monitor != 0, let mode = CGDisplayCopyDisplayMode(monitor) else { return }
        let size = [mode.width, mode.height]
        guard defaults.array(forKey: full) as? [Int] != size, defaults.object(forKey: full) == nil || ModeKeeper.isStable else { return }
        defaults.set(size, forKey: full); touched(key(monitor))
    }
    static func restoreModes(monitor: CGDirectDisplayID) {
        if let size = defaults.array(forKey: key(monitor) + ".mode") as? [Int], size.count == 2 { CorrectionDisplays.setMode(monitor, width: size[0], height: size[1]) }
        ModeKeeper.restore()
    }
    // A size the user picked in macOS for a corrected monitor: the other Macs get it.
    static func modeChangedByUser(_ monitor: CGDirectDisplayID) { touched(key(monitor)) }
    // The resolution chosen in «Señal al monitor»: kept and put back like one
    // chosen in macOS, then applied.
    static func setSignal(_ monitor: CGDirectDisplayID, width: Int, height: Int) {
        defaults.set([width, height], forKey: key(monitor) + ".mode"); touched(key(monitor))
        CorrectionDisplays.setMode(monitor, width: width, height: height)
    }
    static func save(_ settings: CorrectionSettings, for display: CGDirectDisplayID) {
        guard let data = try? JSONEncoder().encode(settings), defaults.data(forKey: key(display)) != data else { return }
        defaults.set(data, forKey: key(display)); touched(key(display))
    }

    // Copies for the other Macs: each monitor's settings travel with the time
    // they were changed, and the newest wins on every Mac.
    static let prefix = "PrisonDisplay.correction."
    static let sharedChange = Notification.Name("PrisonDisplay.correction.changed")
    private static func touched(_ key: String) {
        defaults.set(Date().timeIntervalSince1970, forKey: key + ".updated")
        NotificationCenter.default.post(name: sharedChange, object: nil, userInfo: ["key": key, "local": true])
    }
    static func isMonitorKey(_ monitor: String) -> Bool {
        let parts = monitor.split(separator: "-", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { !$0.isEmpty && $0.count <= 8 && $0.allSatisfy { $0.isHexDigit && !$0.isUppercase } }
    }
    static func shares() -> [Data] {
        defaults.dictionaryRepresentation().keys.compactMap { full -> Data? in
            guard full.hasPrefix(prefix) else { return nil }
            let monitor = String(full.dropFirst(prefix.count))
            guard isMonitorKey(monitor), let settings = defaults.data(forKey: full).flatMap({ try? JSONDecoder().decode(CorrectionSettings.self, from: $0) }) else { return nil }
            // The monitor's output size depends on the cable of each Mac (VGA on
            // the Air: 1280 × 1024; Thunderbolt on the iMac: 1920 × 1080): it
            // stays on each Mac and is not sent.
            let share = CorrectionShare(monitor: monitor, settings: settings, auto: defaults.bool(forKey: full + ".auto"),
                                        mode: nil, updated: defaults.double(forKey: full + ".updated"))
            return share.data
        }
    }
    // Keeps a copy from another Mac when it is newer. True when it was kept.
    @discardableResult static func merge(_ data: Data) -> Bool {
        guard let share = try? CorrectionShare(data: data) else { return false }
        let full = prefix + share.monitor
        guard share.updated > defaults.double(forKey: full + ".updated"), let encoded = try? JSONEncoder().encode(share.settings) else { return false }
        defaults.set(encoded, forKey: full)
        defaults.set(share.auto, forKey: full + ".auto")
        // Older versions also send the output size: this Mac keeps its own.
        defaults.set(share.updated, forKey: full + ".updated")
        NotificationCenter.default.post(name: sharedChange, object: nil, userInfo: ["key": full, "local": false])
        return true
    }
}

struct CorrectionShare: Codable {
    let monitor: String
    let settings: CorrectionSettings
    let auto: Bool
    let mode: [Int]?
    let updated: Double
    init(monitor: String, settings: CorrectionSettings, auto: Bool, mode: [Int]?, updated: Double) {
        self.monitor = monitor; self.settings = settings; self.auto = auto; self.mode = mode; self.updated = updated
    }
    init(data: Data) throws {
        guard data.count <= 1024 else { throw AireError("Ajustes de monitor demasiado grandes.") }
        let share = try JSONDecoder().decode(Self.self, from: data)
        guard CorrectionStore.isMonitorKey(share.monitor), share.updated.isFinite, share.updated > 0,
              share.mode.map({ $0.count == 2 && $0.allSatisfy { (320...8192).contains($0) } }) ?? true,
              CorrectionSettings.desktopSizes.contains(where: { $0.0 == share.settings.desktopWidth && $0.1 == share.settings.desktopHeight }) else { throw AireError("Ajustes de monitor inválidos.") }
        let s = share.settings
        guard (0.2...3).contains(s.scale), abs(s.offsetX) <= 4096, abs(s.offsetY) <= 4096,
              [s.left, s.right, s.top, s.bottom].allSatisfy({ (0...4096).contains($0) }),
              s.width.map({ CorrectionSettings.widthRange.contains($0) }) ?? true,
              s.screenAspect.map({ (1...2.5).contains($0) }) ?? true,
              s.brightness.map({ CorrectionSettings.brightnessRange.contains($0) }) ?? true,
              s.contrast.map({ CorrectionSettings.contrastRange.contains($0) }) ?? true,
              s.saturation.map({ CorrectionSettings.saturationRange.contains($0) }) ?? true,
              s.sharpness.map({ CorrectionSettings.sharpnessRange.contains($0) }) ?? true,
              s.gamma.map({ CorrectionSettings.gammaRange.contains($0) }) ?? true,
              s.temperature.map({ CorrectionSettings.temperatureRange.contains($0) }) ?? true else { throw AireError("Ajustes de monitor inválidos.") }
        self = share
    }
    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

enum CorrectionDisplays {
    // From the live list: CGDisplayIsOnline can keep answering yes for a
    // display that has just been removed.
    static func isOnline(_ display: CGDirectDisplayID) -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32); var count: UInt32 = 0
        guard display != 0, CGGetOnlineDisplayList(32, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains(display)
    }
    // Monitors plugged in that macOS keeps switched off. Some TVs stay like
    // that until another screen exists; a virtual display wakes them.
    static func sleeping() -> [CGDirectDisplayID] {
        typealias List = @convention(c) (UInt32, UnsafeMutablePointer<CGDirectDisplayID>, UnsafeMutablePointer<UInt32>) -> CGError
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSGetDisplayList") else { return [] }
        let list = unsafeBitCast(symbol, to: List.self)
        var ids = [CGDirectDisplayID](repeating: 0, count: 32); var count: UInt32 = 0
        guard list(32, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).filter { !isOnline($0) && CGDisplayVendorNumber($0) != 0xA1DE && CGDisplayVendorNumber($0) != 0 && CGDisplayIsBuiltin($0) == 0 }
    }
    static func unmirror(_ displays: [CGDirectDisplayID]) {
        let mirrored = displays.filter { $0 != 0 && CGDisplayMirrorsDisplay($0) != kCGNullDirectDisplay }
        guard !mirrored.isEmpty else { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        for id in mirrored { CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay) }
        CGCompleteDisplayConfiguration(config, .forSession)
    }
    static func setMode(_ id: CGDirectDisplayID, width: Int, height: Int) { ModeKeeper.setMode(id, width: width, height: height) }
    // The resolutions the monitor really receives through its cable, largest
    // first. On Intel Macs macOS also lists sizes that the graphics card draws
    // scaled inside another signal (1600 × 900 inside 1920 × 1080 on the iMac's
    // TV): the monitor gets exactly the same signal, so they are left out.
    static func signals(_ display: CGDirectDisplayID) -> [(width: Int, height: Int)] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = ((CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode]) ?? []).filter { $0.isUsableForDesktopGUI() && $0.pixelWidth == $0.width && $0.pixelHeight == $0.height }
        let scaled = scaledModes(display)
        var seen = Set<[Int]>(), result: [(width: Int, height: Int)] = []
        for mode in modes where !scaled.contains(UInt32(bitPattern: mode.ioDisplayModeID)) && seen.insert([mode.width, mode.height]).inserted {
            result.append((mode.width, mode.height))
        }
        return result.sorted { ($0.width * $0.height, $0.width) > ($1.width * $1.height, $1.width) }
    }
    // Intel Macs: the mode numbers the framebuffer draws scaled into another
    // signal (its detailed timing has a scaled size). Empty elsewhere.
    static func scaledModes(_ display: CGDirectDisplayID) -> Set<UInt32> {
        typealias Port = @convention(c) (CGDirectDisplayID) -> io_service_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGDisplayIOServicePort") else { return [] }
        let service = unsafeBitCast(symbol, to: Port.self)(display)
        guard service != 0, let value = IORegistryEntryCreateCFProperty(service, "IOFBDetailedTimings" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
              let timings = value as? [Data] else { return [] }
        var result = Set<UInt32>()
        for timing in timings where timing.count >= 32 {
            func word(_ offset: Int) -> UInt32 {
                let b = [UInt8](timing[timing.startIndex + offset ..< timing.startIndex + offset + 4])
                return UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24
            }
            // IODetailedTimingInformationV2: mode number, then horizontalScaled
            // and verticalScaled at bytes 24 and 28 (zero for a real signal).
            if word(24) != 0 || word(28) != 0 { result.insert(word(0)) }
        }
        return result
    }
    // External physical monitors that can be corrected.
    static func candidates() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16); var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).filter { CGDisplayVendorNumber($0) != 0xA1DE && CGDisplayIsBuiltin($0) == 0 && CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
    }
    static func name(_ display: CGDirectDisplayID) -> String {
        for screen in NSScreen.screens where (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display {
            if #available(macOS 10.15, *) { return screen.localizedName }
        }
        return "Monitor externo"
    }
    // Width / height of the visible picture from the monitor's physical size.
    static func physicalAspect(_ display: CGDirectDisplayID) -> Double? {
        let size = CGDisplayScreenSize(display)
        guard size.width > 50, size.height > 50 else { return nil }
        let aspect = Double(size.width / size.height)
        guard (1.0...2.5).contains(aspect) else { return nil }
        // Sizes come in whole centimetres: snap to the nearest usual shape.
        for usual in [16.0 / 9, 16.0 / 10, 4.0 / 3, 5.0 / 4, 21.0 / 9] where abs(aspect / usual - 1) < 0.02 { return usual }
        return aspect
    }
    static func aspectName(_ aspect: Double?) -> String {
        guard let a = aspect else { return "desconocida" }
        for (name, value) in [("16:9", 16.0 / 9), ("16:10", 1.6), ("4:3", 4.0 / 3), ("5:4", 1.25), ("21:9", 21.0 / 9)] where abs(a - value) < 0.04 { return name }
        return String(format: "%.2f:1", a)
    }
    static func modeText(_ display: CGDirectDisplayID) -> String {
        guard let mode = CGDisplayCopyDisplayMode(display) else { return "—" }
        return "\(mode.pixelWidth) × \(mode.pixelHeight) a \(Int(mode.refreshRate.rounded())) Hz"
    }
    // Same output size, 60 Hz when macOS offers it. Returns a note for the user.
    static func preferSixtyHertz(_ display: CGDirectDisplayID) -> String {
        guard let current = CGDisplayCopyDisplayMode(display) else { return "" }
        if Int(current.refreshRate.rounded()) == 60 { return "" }
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode]) ?? []
        guard let sixty = modes.first(where: { $0.pixelWidth == current.pixelWidth && $0.pixelHeight == current.pixelHeight && $0.width == current.width && Int($0.refreshRate.rounded()) == 60 && $0.isUsableForDesktopGUI() }) else {
            return "El monitor no ofrece \(current.pixelWidth) × \(current.pixelHeight) a 60 Hz a macOS; se mantiene a \(Int(current.refreshRate.rounded())) Hz."
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return "" }
        CGConfigureDisplayWithDisplayMode(config, display, sixty, nil)
        return CGCompleteDisplayConfiguration(config, .forSession) == .success ? "" : "macOS no aceptó 60 Hz; se mantiene a \(Int(current.refreshRate.rounded())) Hz."
    }
}

@available(macOS 12.3, *)
final class CorrectionEngine: NSObject, SCStreamOutput, SCStreamDelegate {
    private(set) var physical: CGDirectDisplayID = 0
    private(set) var virtualID: CGDirectDisplayID = 0
    private(set) var settings = CorrectionSettings()
    private(set) var imageRect = CGRect.zero
    private(set) var framesShown = 0
    private(set) var note = ""
    var onStopped: ((String) -> Void)?
    // Called with the monitor when the user stops it (not on disconnection or quit).
    var onUserStopped: ((CGDirectDisplayID) -> Void)?
    func stopByUser() {
        guard active else { return }
        let display = physical
        stop(reason: "Corrección detenida. No volverá a arrancar sola hasta que pulses Empezar.")
        onUserStopped?(display)
    }
    var onRestarted: (() -> Void)?
    var active: Bool { virtual != nil }
    private var virtual: ADVirtualScreen?
    private var window: NSWindow?
    private let imageLayer = CALayer()
    private var stream: SCStream?
    // CGDisplayStream: on the iMac (Intel, macOS 12) ScreenCaptureKit starts
    // without error but never delivers an image; the old capture does.
    private var legacy: ADLegacyCapture?
    private var shownPixel: CVPixelBuffer?
    private var fallback: DispatchWorkItem?
    static var prefersLegacyCapture: Bool {
        #if LEGACY
        if #available(macOS 13.0, *) { return false }
        return true
        #else
        return false
        #endif
    }
    private let queue = DispatchQueue(label: "PrisonDisplay.corrector", qos: .userInteractive)
    private var guardTimer: Timer?
    private var physicalOrigin: CGPoint?
    private var resize: DispatchWorkItem?
    private var captureSize = CGSize.zero
    private let lock = NSLock()
    private var pending: IOSurfaceRef?
    private var scheduled = false
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?

    // Main thread. Returns an error message, or nil once the image is on the monitor.
    private(set) var restarting = false
    static let permissionMissing = "Falta el permiso de Grabación de pantalla para PRISON DISPLAY: actívalo en Ajustes → Privacidad → Grabación de pantalla, cierra la app y vuelve a abrirla."
    // Only when the user starts it by hand: macOS shows its own request, lists
    // the app and the settings open at the right place.
    static func askForPermission() {
        ScreenCaptureAccess.request()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
    }
    // `prepared`: a corrected desktop already created (to wake the monitor);
    // it is used instead of a new one, or destroyed if the start fails.
    func start(display: CGDirectDisplayID, settings: CorrectionSettings, origin knownOrigin: CGPoint? = nil, prepared: ADVirtualScreen? = nil) -> String? {
        guard virtual == nil else { prepared?.destroy(); return "La corrección ya está activa." }
        if let prepared = prepared, let error = start(display: display, settings: settings, origin: knownOrigin, screen: prepared) { prepared.destroy(); return error }
        if prepared != nil { return nil }
        return start(display: display, settings: settings, origin: knownOrigin, screen: nil)
    }
    private func start(display: CGDirectDisplayID, settings: CorrectionSettings, origin knownOrigin: CGPoint?, screen prepared: ADVirtualScreen?) -> String? {
        guard CorrectionDisplays.isOnline(display), CGDisplayIsBuiltin(display) == 0, display != CGMainDisplayID(), CGDisplayMirrorsDisplay(display) == kCGNullDirectDisplay else {
            return "El monitor debe estar conectado como pantalla ampliada (no duplicada) y no puede ser la principal."
        }
        guard ScreenCaptureAccess.permitted() else { return Self.permissionMissing }
        self.settings = settings; physical = display
        note = CorrectionDisplays.preferSixtyHertz(display)
        let origin = knownOrigin ?? CGDisplayBounds(display).origin
        let screen = prepared ?? ADVirtualScreen(); screen.screenSlot = 3
        var message: NSString?
        guard prepared != nil || screen.createWidth(UInt(settings.desktopWidth), height: UInt(settings.desktopHeight), error: &message) else {
            return message as String? ?? "No se pudo crear el escritorio virtual."
        }
        let id = screen.displayID
        guard Self.wait(seconds: 10, until: { CorrectionDisplays.isOnline(id) && Int(CGDisplayPixelsWide(id)) == settings.desktopWidth }) else {
            NSLog("PRISON corrección: virtual %u en línea %d ancho %d (pedido %d) modo %@", id, CorrectionDisplays.isOnline(id) ? 1 : 0, Int(CGDisplayPixelsWide(id)), settings.desktopWidth, "\(CGDisplayBounds(id))")
            if prepared == nil { screen.destroy() }
            return "macOS no encendió el escritorio virtual. Este Mac admite dos pantallas externas y el monitor ya cuenta como una: detén las pantallas enviadas a otros Mac y vuelve a intentarlo."
        }
        virtual = screen; virtualID = id; physicalOrigin = origin
        arrange()
        showWindow()
        checkArrangementSoon()
        installHotKey()
        guardTimer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.keepPointerOut() }
        RunLoop.main.add(guardTimer!, forMode: .common)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        startCapture()
        return nil
    }

    func update(_ next: CorrectionSettings) {
        // A desktop size change is under way: apply the newest settings after it.
        if switching { queued = next; return }
        guard next != settings else { return }
        let sizeChanged = next.desktopWidth != settings.desktopWidth || next.desktopHeight != settings.desktopHeight
        if sizeChanged, active, switchDesktop(to: next) { return }
        settings = next
        if sizeChanged, active { recreateDesktop(next); return }
        applyLayout()
    }
    // The old way, when the display cannot change size: remove the virtual
    // display first (the Mac allows two external displays), keep the monitor's
    // original place, then create a new one of the new size.
    private func recreateDesktop(_ next: CorrectionSettings) {
        let display = physical, origin = physicalOrigin, old = virtualID
        restarting = true
        stop(reason: nil, restoreOrigin: false)
        Self.waitAsync(seconds: 15, until: { !CorrectionDisplays.isOnline(old) }) { _ in Self.onRunLoop { [weak self] in
            guard let self = self else { return }
            self.restarting = false
            if let error = self.start(display: display, settings: next, origin: origin) { self.onStopped?(error) }
            else { self.onRestarted?() }
        } }
    }
    // The corrected desktop offers every size as a mode of the same display:
    // change its mode, and move the monitor to its new edge, in one step. No
    // display is removed or added, so no screen goes dark (the old way recreated
    // the virtual display and every screen of the Mac flashed for seconds).
    // False when that display cannot (one created by an older version).
    private(set) var switching = false
    private var queued: CorrectionSettings?
    private(set) var desktopSwitches = 0
    private func switchDesktop(to next: CorrectionSettings) -> Bool {
        guard let origin = physicalOrigin, let screen = virtual else { return false }
        let id = virtualID, w = next.desktopWidth, h = next.desktopHeight
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        if let mode = modes.first(where: { $0.width == w && $0.height == h && $0.pixelWidth == w && $0.pixelHeight == h }) {
            // macOS 12: the display lists its sizes. Change it and move the monitor in one step.
            var config: CGDisplayConfigRef?
            guard CGBeginDisplayConfiguration(&config) == .success else { return false }
            guard CGConfigureDisplayWithDisplayMode(config, id, mode, nil) == .success else { CGCancelDisplayConfiguration(config); return false }
            CGConfigureDisplayOrigin(config, id, Int32(origin.x), Int32(origin.y))
            CGConfigureDisplayOrigin(config, physical, Int32(origin.x) + Int32(w), Int32(origin.y))
            guard CGCompleteDisplayConfiguration(config, .forSession) == .success else { return false }
        } else {
            // macOS 26 lists no sizes of a virtual display: the helper that owns
            // it gives it the new one (same display, nothing removed).
            guard screen.selectWidth(UInt(w), height: UInt(h)) else { return false }
        }
        settings = next; switching = true; desktopSwitches += 1
        // Without blocking: macOS reports the new size through this same thread.
        Self.waitAsync(seconds: 5, until: { Int(CGDisplayPixelsWide(id)) == w && Int(CGDisplayPixelsHigh(id)) == h }) { [weak self] done in Self.onRunLoop {
            guard let self = self, self.active, self.virtualID == id else { return }
            self.switching = false
            let target = self.queued ?? self.settings; self.queued = nil
            if !done {
                NSLog("PRISON corrección: el escritorio no cambió a %d × %d (está en %d × %d); se crea de nuevo", w, h, Int(CGDisplayPixelsWide(id)), Int(CGDisplayPixelsHigh(id)))
                self.recreateDesktop(target); return
            }
            self.arrange(); self.reassertWindow(); self.restartCapture(); self.checkArrangementSoon()
            self.onRestarted?()
            if target != self.settings { self.update(target) }
        } }
        return true
    }
    // The picture menu of a TV that has none: Core Image filters on the picture
    // layer only (the black borders stay black), drawn by the graphics card.
    // Only the ones that change something; none at all for «Normal».
    private var pictureApplied: CorrectionSettings.Picture?
    var pictureFilters: Int { imageLayer.filters?.count ?? 0 }
    private func applyPicture() {
        let p = settings.picture
        if pictureApplied == p { return }
        pictureApplied = p
        var filters: [CIFilter] = []
        if p.brightness != 0 || p.contrast != 1 || p.saturation != 1, let f = CIFilter(name: "CIColorControls") {
            f.setDefaults()
            f.setValue(p.brightness, forKey: kCIInputBrightnessKey); f.setValue(p.contrast, forKey: kCIInputContrastKey); f.setValue(p.saturation, forKey: kCIInputSaturationKey)
            filters.append(f)
        }
        if p.gamma != 1, let f = CIFilter(name: "CIGammaAdjust") { f.setDefaults(); f.setValue(p.gamma, forKey: "inputPower"); filters.append(f) }
        if p.temperature != 0, let f = CIFilter(name: "CIColorMatrix") {
            // Warm lowers blue (and a little green), cool lowers red: whites never burn.
            let t = CGFloat(abs(p.temperature))
            f.setDefaults()
            if p.temperature < 0 {
                f.setValue(CIVector(x: 0, y: 1 - 0.04 * t, z: 0, w: 0), forKey: "inputGVector"); f.setValue(CIVector(x: 0, y: 0, z: 1 - 0.2 * t, w: 0), forKey: "inputBVector")
            } else {
                f.setValue(CIVector(x: 1 - 0.2 * t, y: 0, z: 0, w: 0), forKey: "inputRVector"); f.setValue(CIVector(x: 0, y: 1 - 0.04 * t, z: 0, w: 0), forKey: "inputGVector")
            }
            filters.append(f)
        }
        if p.sharpness > 0, let f = CIFilter(name: "CISharpenLuminance") {
            f.setDefaults(); f.setValue(p.sharpness * 1.2, forKey: kCIInputSharpnessKey); filters.append(f)
        } else if p.sharpness < 0, let f = CIFilter(name: "CIGaussianBlur") {
            f.setDefaults(); f.setValue(-p.sharpness * 1.2, forKey: kCIInputRadiusKey); filters.append(f)
        }
        imageLayer.masksToBounds = true
        imageLayer.filters = filters.isEmpty ? nil : filters
    }
    // A new size of the captured desktop: capture it again from the start.
    private func restartCapture() {
        if legacy != nil { startLegacyCapture(size: imageRect.size); return }
        if let stream = stream { self.stream = nil; stream.stopCapture { _ in } }
        startCapture()
    }

    // An orange frame around the picture and a circle in its middle, drawn on
    // the monitor for a few seconds after each adjustment: where the TV cuts
    // the picture shows at once, and the circle shows if it looks squashed.
    private let guideLayer = CAShapeLayer()
    private var guideHide: DispatchWorkItem?
    private(set) var guideVisible = false
    func showGuide(seconds: Double = 6) {
        guard window != nil else { return }
        guideVisible = true; drawGuide()
        guideHide?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hideGuide() }
        guideHide = work; DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    func hideGuide() {
        guideHide?.cancel(); guideHide = nil
        guideVisible = false; guideLayer.isHidden = true
    }
    private func drawGuide() {
        guard guideVisible, let view = window?.contentView, let layer = view.layer else { guideLayer.isHidden = true; return }
        if guideLayer.superlayer !== layer { layer.addSublayer(guideLayer) }
        let picture = imageLayer.frame
        guard picture.width > 8, picture.height > 8 else { guideLayer.isHidden = true; return }
        let line: CGFloat = 4
        let path = CGMutablePath()
        path.addRect(picture.insetBy(dx: line / 2, dy: line / 2))
        // A circle of the desktop, drawn as the picture draws it (squeezed the same way).
        let radius = CGFloat(settings.desktopHeight) * 0.3
        let rx = radius * picture.width / CGFloat(max(1, settings.desktopWidth)), ry = radius * picture.height / CGFloat(max(1, settings.desktopHeight))
        path.addEllipse(in: CGRect(x: picture.midX - rx, y: picture.midY - ry, width: rx * 2, height: ry * 2))
        path.move(to: CGPoint(x: picture.midX - 12, y: picture.midY)); path.addLine(to: CGPoint(x: picture.midX + 12, y: picture.midY))
        path.move(to: CGPoint(x: picture.midX, y: picture.midY - 12)); path.addLine(to: CGPoint(x: picture.midX, y: picture.midY + 12))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        guideLayer.frame = view.bounds
        guideLayer.path = path
        guideLayer.fillColor = nil
        guideLayer.strokeColor = NSColor(calibratedRed: 1, green: 0.55, blue: 0, alpha: 1).cgColor
        guideLayer.lineWidth = line
        guideLayer.contentsScale = window?.backingScaleFactor ?? 1
        guideLayer.isHidden = false
        CATransaction.commit()
    }

    // The map moved the corrected desktop: the monitor (only its canvas) goes with it,
    // and comes back to that place when the correction stops.
    func moveDesktop(to origin: CGPoint) {
        guard active else { return }
        physicalOrigin = CGPoint(x: origin.x.rounded(), y: origin.y.rounded())
        arrange(); reassertWindow(); checkArrangementSoon()
    }

    // Main thread. Restores the monitor as an ordinary extended display.
    // `waitNow`: the app is quitting, so the monitor is put back before returning.
    func stop(reason: String? = "Corrección detenida.", restoreOrigin: Bool = true, waitNow: Bool = false) {
        guard let screen = virtual else { return }
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        guardTimer?.invalidate(); guardTimer = nil
        removeHotKey()
        if let stream = stream { self.stream = nil; stream.stopCapture { _ in } }
        stopLegacy()
        fallback?.cancel(); fallback = nil
        resize?.cancel(); resize = nil
        switching = false; queued = nil
        hideGuide(); guideLayer.removeFromSuperlayer()
        window?.orderOut(nil); window = nil
        imageLayer.contents = nil; shownPixel = nil
        virtual = nil
        let id = virtualID; virtualID = 0
        screen.destroy()
        // Put the monitor back once macOS has removed the virtual desktop. Waiting
        // without blocking: the removal is reported through this same thread.
        let monitor = physical, origin = restoreOrigin ? physicalOrigin : nil
        let putBack = {
            guard let origin = origin, CorrectionDisplays.isOnline(monitor) else { return }
            var config: CGDisplayConfigRef?
            if CGBeginDisplayConfiguration(&config) == .success {
                CGConfigureDisplayOrigin(config, monitor, Int32(origin.x), Int32(origin.y))
                CGCompleteDisplayConfiguration(config, .forSession)
            }
        }
        if waitNow { _ = Self.wait(seconds: 3) { !CorrectionDisplays.isOnline(id) }; putBack() }
        else { Self.waitAsync(seconds: 15, until: { !CorrectionDisplays.isOnline(id) }) { _ in putBack() } }
        physicalOrigin = nil; framesShown = 0; rearranged = []
        if let reason = reason { onStopped?(reason) }
    }

    // The virtual desktop takes the monitor's place in the arrangement; the
    // monitor itself moves just beyond it, where the pointer is kept out.
    private func arrange() {
        guard let origin = physicalOrigin else { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        CGConfigureDisplayOrigin(config, virtualID, Int32(origin.x), Int32(origin.y))
        CGConfigureDisplayOrigin(config, physical, Int32(origin.x) + Int32(settings.desktopWidth), Int32(origin.y))
        CGCompleteDisplayConfiguration(config, .forSession)
        _ = Self.wait(seconds: 2) { CGDisplayBounds(self.virtualID).origin == origin }
    }
    private func physicalFrameInCocoa() -> NSRect {
        let bounds = CGDisplayBounds(physical), primary = CGDisplayBounds(CGMainDisplayID())
        return NSRect(x: bounds.minX, y: primary.height - bounds.maxY, width: bounds.width, height: bounds.height)
    }
    private func showWindow() {
        let window = NSPanel(contentRect: physicalFrameInCocoa(), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.setFrame(physicalFrameInCocoa(), display: false)
        // Above the Dock and menu bar of that monitor. (The shielding level is
        // reserved for captured displays and is never shown or captured.)
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.ignoresMouseEvents = true; window.isOpaque = true; window.hasShadow = false
        window.backgroundColor = .black; window.isReleasedWhenClosed = false; window.animationBehavior = .none
        let view = NSView(frame: NSRect(origin: .zero, size: window.frame.size)); view.wantsLayer = true
        view.layerUsesCoreImageFilters = true
        pictureApplied = nil
        view.layer?.backgroundColor = NSColor.black.cgColor
        imageLayer.backgroundColor = NSColor.black.cgColor
        imageLayer.contentsGravity = .resize; imageLayer.magnificationFilter = .linear; imageLayer.minificationFilter = .linear
        imageLayer.actions = ["contents": NSNull(), "frame": NSNull(), "bounds": NSNull(), "position": NSNull()]
        view.layer?.addSublayer(imageLayer)
        window.contentView = view
        window.orderFrontRegardless()
        self.window = window
        applyLayout()
        // macOS finishes moving the displays after the configuration returns;
        // place the canvas again once the new arrangement is known.
        for delay in [0.3, 1.0, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.reassertWindow() }
        }
    }
    private func reassertWindow() {
        guard let window = window else { return }
        window.setFrame(physicalFrameInCocoa(), display: true)
        window.orderFrontRegardless()
        applyLayout()
        rescueWindows()
    }
    // Windows left on the monitor itself sit under the canvas, out of sight and
    // out of reach of the pointer: bring them onto the corrected desktop, at the
    // same place. This app's own windows always; other apps' through
    // Accessibility when it is allowed.
    private func rescueWindows() {
        guard active, let canvas = window else { return }
        let monitor = CGDisplayBounds(physical), desktop = CGDisplayBounds(virtualID)
        guard !monitor.isEmpty, !desktop.isEmpty else { return }
        func onMonitor(_ r: CGRect) -> Bool { monitor.contains(CGPoint(x: r.midX, y: r.midY)) }
        func target(_ r: CGRect) -> CGPoint {
            let x = desktop.minX + (r.minX - monitor.minX), y = desktop.minY + (r.minY - monitor.minY)
            return CGPoint(x: min(max(desktop.minX, x), max(desktop.minX, desktop.maxX - r.width)),
                           y: min(max(desktop.minY, y), max(desktop.minY, desktop.maxY - r.height)))
        }
        let primary = CGDisplayBounds(CGMainDisplayID()).height
        for w in NSApp.windows where w !== canvas && w.isVisible {
            let f = w.frame, r = CGRect(x: f.minX, y: primary - f.maxY, width: f.width, height: f.height)
            guard onMonitor(r) else { continue }
            let p = target(r); w.setFrameOrigin(NSPoint(x: p.x, y: primary - p.y - f.height))
        }
        guard AXIsProcessTrusted() else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var owners = Set<pid_t>()
        for info in list {
            guard info[kCGWindowLayer as String] as? Int == 0, let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: bounds), onMonitor(r) else { continue }
            owners.insert(pid)
        }
        for pid in owners {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success, let windows = value as? [AXUIElement] else { continue }
            for w in windows {
                var position: CFTypeRef?, size: CFTypeRef?
                guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &position) == .success,
                      AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &size) == .success,
                      let pv = position, let sv = size, CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { continue }
                var p = CGPoint.zero, s = CGSize.zero
                AXValueGetValue(pv as! AXValue, .cgPoint, &p); AXValueGetValue(sv as! AXValue, .cgSize, &s)
                let r = CGRect(origin: p, size: s)
                guard onMonitor(r) else { continue }
                var t = target(r)
                if let moved = AXValueCreate(.cgPoint, &t) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, moved) }
            }
        }
    }
    // Whether the canvas is really on the monitor (for the status and the self-test).
    var canvasVisible: Bool {
        guard let window = window else { return false }
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window.windowNumber)) as? [[String: Any]] ?? []
        return list.first?[kCGWindowIsOnscreen as String] as? Bool ?? false
    }
    private func applyLayout() {
        guard let window = window else { return }
        if window.frame != physicalFrameInCocoa() { window.setFrame(physicalFrameInCocoa(), display: true) }
        let frame = CGDisplayBounds(physical).size
        let scale = window.backingScaleFactor
        let rect = CorrectionSettings.layout(frame: CGSize(width: frame.width * scale, height: frame.height * scale), desktop: CGSize(width: settings.desktopWidth, height: settings.desktopHeight), settings: settings, physicalAspect: CorrectionDisplays.physicalAspect(physical))
        imageRect = rect
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // Layer coordinates have their origin at the bottom; the rectangle at the top.
        imageLayer.frame = CGRect(x: rect.minX / scale, y: (frame.height * scale - rect.maxY) / scale, width: rect.width / scale, height: rect.height / scale)
        imageLayer.contentsScale = scale
        applyPicture()
        CATransaction.commit()
        if guideVisible { drawGuide() }
        // Capture at the drawn size: one GPU scale, sharp text. Collapse slider movement.
        resize?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.resizeCapture(to: rect.size) }
        resize = work; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func configuration(size drawn: CGSize) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        // Before macOS 14 (the iMac on macOS 12) a capture with another shape
        // than the desktop gets black bars added: capture with the desktop's own
        // shape at the drawn height; the layer stretches it into the rectangle.
        var size = drawn
        if #available(macOS 14.0, *) {} else {
            size.width = (drawn.height * CGFloat(settings.desktopWidth) / CGFloat(max(1, settings.desktopHeight))).rounded()
        }
        config.width = max(2, Int(size.width) & ~1); config.height = max(2, Int(size.height) & ~1)
        config.minimumFrameInterval = CMTimeMake(value: 1, timescale: 60)
        config.queueDepth = 5; config.showsCursor = true; config.pixelFormat = kCVPixelFormatType_32BGRA
        // The output may be narrower than the desktop on purpose (a TV that
        // stretches it back); macOS must fill it, not add its own black bars.
        if #available(macOS 14.0, *) { config.preservesAspectRatio = false }
        return config
    }
    private func legacySize(_ drawn: CGSize) -> CGSize {
        // CGDisplayStream keeps the desktop's shape: ask for it at the drawn height.
        let width = (drawn.height * CGFloat(settings.desktopWidth) / CGFloat(max(1, settings.desktopHeight))).rounded()
        return CGSize(width: max(2, Int(width) & ~1), height: max(2, Int(drawn.height) & ~1))
    }
    private func stopLegacy() {
        guard let capture = legacy else { return }
        legacy = nil; capture.onPixel = nil; capture.onError = nil
        capture.stop(completion: {})
    }
    private func startLegacyCapture(size: CGSize) {
        stopLegacy()
        let id = virtualID, capture = ADLegacyCapture(), pixels = legacySize(size)
        capture.onPixel = { [weak self] pixel in self?.deliver(pixel: pixel) }
        capture.onError = { [weak self] message in DispatchQueue.main.async { if self?.virtualID == id { self?.stop(reason: message) } } }
        if let error = capture.startDisplay(id, width: UInt(pixels.width), height: UInt(pixels.height), fps: 60, cursor: true, queue: queue) {
            stop(reason: "No se pudo capturar el escritorio virtual: \(error)"); return
        }
        legacy = capture; captureSize = size
    }
    // Called on the capture queue with a pixel buffer the capture no longer uses.
    private func deliver(pixel: CVPixelBuffer) {
        lock.lock(); pendingPixel = pixel; let schedule = !scheduledPixel; scheduledPixel = true; lock.unlock()
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock(); let next = self.pendingPixel; self.pendingPixel = nil; self.scheduledPixel = false; self.lock.unlock()
            guard self.window != nil, let next = next, let surface = CVPixelBufferGetIOSurface(next)?.takeUnretainedValue() else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            self.imageLayer.contents = surface
            CATransaction.commit()
            self.shownPixel = next // kept until replaced, so the pool does not reuse it on screen
            self.framesShown += 1
        }
    }
    private var pendingPixel: CVPixelBuffer?
    private var scheduledPixel = false
    private func startCapture() {
        let id = virtualID, size = imageRect.size
        if Self.prefersLegacyCapture { startLegacyCapture(size: size); return }
        // Anywhere else: if ScreenCaptureKit gives nothing at all, use the old capture.
        let check = DispatchWorkItem { [weak self] in
            guard let self = self, self.virtualID == id, self.framesShown == 0 else { return }
            if let stream = self.stream { self.stream = nil; stream.stopCapture { _ in } }
            self.startLegacyCapture(size: self.imageRect.size)
        }
        fallback?.cancel(); fallback = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: check)
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            DispatchQueue.main.async {
                guard let self = self, self.virtualID == id else { return }
                guard let display = content?.displays.first(where: { $0.displayID == id }) else {
                    self.stop(reason: "No se pudo capturar el escritorio virtual: \(error?.localizedDescription ?? "no aparece en macOS").")
                    return
                }
                let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: self.configuration(size: size), delegate: self)
                do { try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue) }
                catch { self.stop(reason: "No se pudo capturar: \(error.localizedDescription)"); return }
                self.stream = stream; self.captureSize = size
                stream.startCapture { error in
                    if let error = error { DispatchQueue.main.async { self.stop(reason: "macOS no dejó capturar el escritorio: \(error.localizedDescription)") } }
                }
            }
        }
    }
    private func resizeCapture(to size: CGSize) {
        if legacy != nil { if size != captureSize { startLegacyCapture(size: size) }; return }
        guard let stream = stream, size != captureSize else { return }
        captureSize = size
        stream.updateConfiguration(configuration(size: size)) { _ in }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in self?.stop(reason: "La captura se detuvo: \(error.localizedDescription)") }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferIsValid(sampleBuffer),
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pixel = CMSampleBufferGetImageBuffer(sampleBuffer), let surface = CVPixelBufferGetIOSurface(pixel)?.takeUnretainedValue() else { return }
        // Only the newest image waits for the main thread; older ones are dropped.
        lock.lock(); pending = surface; let schedule = !scheduled; scheduled = true; lock.unlock()
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock(); let next = self.pending; self.pending = nil; self.scheduled = false; self.lock.unlock()
            guard self.window != nil, let next = next else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            self.imageLayer.contents = next
            CATransaction.commit()
            self.framesShown += 1
        }
    }

    // The raw monitor is only a canvas: keep the pointer on the virtual desktop.
    private func keepPointerOut() {
        guard virtual != nil, let location = CGEvent(source: nil)?.location else { return }
        let monitor = CGDisplayBounds(physical)
        guard monitor.contains(location) else { return }
        let desktop = CGDisplayBounds(virtualID).insetBy(dx: 1, dy: 1)
        let target = CGPoint(x: min(max(location.x, desktop.minX), desktop.maxX), y: min(max(location.y, desktop.minY), desktop.maxY))
        CGWarpMouseCursorPosition(target); CGAssociateMouseAndMouseCursorPosition(1)
    }
    @objc private func screensChanged() {
        guard virtual != nil else { return }
        if !CorrectionDisplays.isOnline(physical) { stop(reason: "El monitor se ha desconectado; corrección detenida."); return }
        if !CorrectionDisplays.isOnline(virtualID) { stop(reason: "macOS retiró el escritorio virtual; corrección detenida."); return }
        keepArrangement()
        reassertWindow()
    }
    // macOS 12 puts the displays back where it remembers them about a second
    // after the arrangement: put it right again (a few times, never in a loop).
    private var rearranged: [Date] = []
    private func keepArrangement() {
        guard let origin = physicalOrigin, virtual != nil else { return }
        let desktop = CGDisplayBounds(virtualID), monitor = CGDisplayBounds(physical)
        // What matters is the monitor right after the desktop (macOS may shift both).
        _ = origin
        guard monitor.minX != desktop.maxX || monitor.minY != desktop.minY else { return }
        rearranged = rearranged.filter { $0.timeIntervalSinceNow > -20 }
        guard rearranged.count < 6 else { return }
        rearranged.append(Date())
        arrange()
    }
    private func checkArrangementSoon() {
        for delay in [1.0, 2.0, 4.0] {
            Self.onRunLoop(after: delay) { [weak self] in
                guard let self = self, self.virtual != nil else { return }
                self.keepArrangement(); self.reassertWindow()
            }
        }
    }

    // ⌃⌥⌘D stops the correction from anywhere (no permission needed).
    private func installHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data = data else { return noErr }
            let engine = Unmanaged<CorrectionEngine>.fromOpaque(data).takeUnretainedValue()
            DispatchQueue.main.async { engine.stopByUser() }
            return noErr
        }, 1, &spec, me, &hotKeyHandler)
        let id = EventHotKeyID(signature: OSType(0x50524453), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &hotKey)
    }
    private func removeHotKey() {
        if let hotKey = hotKey { UnregisterEventHotKey(hotKey) }; hotKey = nil
        if let handler = hotKeyHandler { RemoveEventHandler(handler) }; hotKeyHandler = nil
    }
    static func waitAsync(seconds: Double, until condition: @escaping () -> Bool, then done: @escaping (Bool) -> Void) {
        let deadline = Date().addingTimeInterval(seconds)
        func poll() {
            if condition() { done(true); return }
            if Date() > deadline { done(false); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: poll)
        }
        poll()
    }
    // Runs `block` from a run-loop timer on the main thread, never inside a
    // block of the main dispatch queue: while such a block runs, macOS cannot
    // deliver display changes to this app (they come through that same queue),
    // so `wait` would never see the new desktop appear (the iMac on macOS 12).
    static func onRunLoop(after delay: Double = 0, _ block: @escaping () -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in block() }
        RunLoop.main.add(timer, forMode: .common)
    }
    static func wait(seconds: Double, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > deadline { return false }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        return true
    }
}

// "Corregir monitor" page. Every control drives the live compositor.
@available(macOS 12.3, *)
final class CorrectionPage: NSObject {
    let view: NSView
    let engine = CorrectionEngine()
    private let root = PrisonStack()
    private let monitorPopup = NSPopUpButton()
    private let signalPopup = NSPopUpButton()
    private var signalSizes: [(width: Int, height: Int)] = []
    private let desktopPopup = NSPopUpButton()
    private let aspectPopup = NSPopUpButton()
    private let startButton = NSButton(title: "Empezar corrección", target: nil, action: nil)
    private let fitButton = NSButton(title: "Centrar y ajustar", target: nil, action: nil)
    private let resetMarginsButton = NSButton(title: "Quitar márgenes", target: nil, action: nil)
    private let pictureButton = NSButton(title: "Imagen original", target: nil, action: nil)
    private let presetPopup = NSPopUpButton()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private var sliders: [String: (NSSlider, NSTextField)] = [:]
    private var monitors: [CGDirectDisplayID] = []
    private var settings = CorrectionSettings()
    // Why a monitor cannot be corrected now (Monitor HDMI is using it), or nil.
    var monitorBusy: (CGDirectDisplayID) -> String? = { _ in nil }

    override init() {
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        view = scroll
        super.init()
        root.orientation = .vertical; root.alignment = .leading; root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 12, left: 24, bottom: 24, right: 24); root.translatesAutoresizingMaskIntoConstraints = false
        let document = PrisonSidebarDocument(); document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document; document.addSubview(root)
        let fill = root.widthAnchor.constraint(equalTo: document.widthAnchor); fill.priority = .defaultHigh
        NSLayoutConstraint.activate([document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), root.centerXAnchor.constraint(equalTo: document.centerXAnchor), root.topAnchor.constraint(equalTo: document.topAnchor), root.bottomAnchor.constraint(equalTo: document.bottomAnchor), root.widthAnchor.constraint(lessThanOrEqualTo: document.widthAnchor), root.widthAnchor.constraint(lessThanOrEqualToConstant: 920), fill])

        let first = card("1 · MONITOR Y ESCRITORIO")
        text("Dentro de la señal que recibe el monitor se dibuja el escritorio del Mac con su proporción, con bordes negros donde sobre. La pantalla del Mac no cambia: desde aquí puedes detenerlo siempre, o con ⌃⌥⌘D.", in: first)
        monitorPopup.target = self; monitorPopup.action = #selector(chooseMonitor)
        row("Monitor", monitorPopup, in: first)
        signalPopup.target = self; signalPopup.action = #selector(chooseSignal)
        row("Señal al monitor", signalPopup, in: first)
        text("Solo salen las resoluciones que el cable manda de verdad. Si la TV corre o corta la imagen, prueba otra: cada TV coloca bien unas y mal otras. Al cambiarla, la TV se queda a oscuras un par de segundos.", in: first)
        for (w, h) in CorrectionSettings.desktopSizes {
            let ratio = w * 9 == h * 16 ? "16:9" : "16:10"
            desktopPopup.addItem(withTitle: "\(w) × \(h) · \(ratio)")
        }
        desktopPopup.target = self; desktopPopup.action = #selector(chooseDesktop)
        row("Escritorio", desktopPopup, in: first)
        for (name, _) in CorrectionSettings.screenAspects { aspectPopup.addItem(withTitle: name) }
        aspectPopup.target = self; aspectPopup.action = #selector(chooseAspect)
        row("Forma de la pantalla", aspectPopup, in: first)
        text("Si la imagen se ve ensanchada o aplastada, elige aquí la forma real de la TV: el escritorio se corrige para verse con su proporción.", in: first)
        let buttons = NSStackView(); buttons.orientation = .horizontal; buttons.spacing = 10
        for (button, action) in [(startButton, #selector(toggle)), (fitButton, #selector(centerAndFit)), (resetMarginsButton, #selector(resetMargins))] {
            button.bezelStyle = .rounded; button.target = self; button.action = action; buttons.addArrangedSubview(button)
        }
        first.addArrangedSubview(buttons)
        statusLabel.font = .systemFont(ofSize: 12); statusLabel.textColor = NSColor(calibratedWhite: 0.7, alpha: 1)
        first.addArrangedSubview(statusLabel); statusLabel.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true

        let size = card("2 · TAMAÑO Y POSICIÓN")
        text("Al mover estos ajustes, el monitor enseña unos segundos un marco naranja alrededor de la imagen y un círculo en el centro: ajusta hasta ver el marco entero, pegado a los bordes de la TV, y el círculo redondo.", in: size)
        slider("scale", "Escala", 30, 150, unit: " %", in: size)
        slider("width", "Anchura (solo ancho)", CorrectionSettings.widthRange.lowerBound, CorrectionSettings.widthRange.upperBound, unit: " %", in: size)
        slider("offsetX", "Mover horizontal", -640, 640, unit: " px", in: size)
        slider("offsetY", "Mover vertical", -512, 512, unit: " px", in: size)
        let margins = card("3 · MÁRGENES (para la parte que la TV recorta)")
        slider("left", "Izquierdo", 0, 600, unit: " px", in: margins)
        slider("right", "Derecho", 0, 600, unit: " px", in: margins)
        slider("top", "Superior", 0, 400, unit: " px", in: margins)
        slider("bottom", "Inferior", 0, 400, unit: " px", in: margins)
        let picture = card("4 · IMAGEN (el menú de una TV que no tiene)")
        text("Ajustes de la imagen que se dibuja en el monitor, como los de una TV. Los bordes negros siguen negros. Elige un ajuste y retócalo si quieres; se guarda solo.", in: picture)
        for (name, _) in CorrectionSettings.picturePresets { presetPopup.addItem(withTitle: name) }
        presetPopup.addItem(withTitle: "Personalizado")
        presetPopup.target = self; presetPopup.action = #selector(choosePreset)
        row("Ajuste", presetPopup, in: picture)
        slider("brightness", "Brillo", -50, 50, unit: "", in: picture)
        slider("contrast", "Contraste", 50, 150, unit: " %", in: picture)
        slider("saturation", "Color", 0, 200, unit: " %", in: picture)
        slider("sharpness", "Nitidez", -100, 100, unit: "", in: picture)
        slider("gamma", "Gamma (sombras)", 60, 160, unit: "", in: picture)
        slider("temperature", "Temperatura", -100, 100, unit: "", in: picture)
        text("Nitidez: hacia la izquierda, más suave; hacia la derecha, bordes más marcados (útil para leer texto). Gamma: por debajo de 1 aclara las sombras; por encima las oscurece. Temperatura: a la izquierda más cálida (amarillenta), a la derecha más fría (azulada).", in: picture)
        pictureButton.bezelStyle = .rounded; pictureButton.target = self; pictureButton.action = #selector(resetPicture)
        picture.addArrangedSubview(pictureButton)
        engine.onStopped = { [weak self] reason in self?.refresh(reason) }
        engine.onUserStopped = { display in CorrectionStore.setAutoStart(false, for: display) }
        // The size of a corrected monitor is kept like the Mac's own screen.
        ModeKeeper.monitorKey = { id in CorrectionStore.autoStart(id) ? CorrectionStore.key(id) + ".mode" : nil }
        ModeKeeper.onMonitorSaved = { id in CorrectionStore.modeChangedByUser(id) }
        // Start again by itself when the monitor comes back or the app opens.
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        if !CommandLine.arguments.contains("--layout-preview") && !CommandLine.arguments.contains("--correction-self-test") {
            CorrectionEngine.onRunLoop(after: 2) { [weak self] in self?.autoStartIfNeeded() }
            // A TV left switched off by macOS sends no notice: look every 3 s.
            let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.wakeSleepingIfNeeded() }
            RunLoop.main.add(timer, forMode: .common)
        }
        engine.onRestarted = { [weak self] in self?.refresh("Tamaño del escritorio cambiado.") }
        NotificationCenter.default.addObserver(forName: CorrectionStore.sharedChange, object: nil, queue: .main) { [weak self] note in
            guard note.userInfo?["local"] as? Bool == false, let key = note.userInfo?["key"] as? String else { return }
            CorrectionEngine.onRunLoop { [weak self] in
            guard let self = self else { return }
            // Settings changed on another Mac for this same monitor.
            if self.engine.active, CorrectionStore.key(self.engine.physical) == key {
                let next = CorrectionStore.load(self.engine.physical); self.settings = next; self.engine.update(next)
                self.showSettings(); self.refresh("Ajustes recibidos de otro Mac.")
            } else if let id = self.selected, CorrectionStore.key(id) == key {
                self.settings = CorrectionStore.load(id); self.showSettings(); self.refresh("Ajustes recibidos de otro Mac.")
            }
            self.autoStartIfNeeded()
            }
        }
        reload()
    }

    // Called when the page is shown and when screens change.
    func reload() {
        monitors = CorrectionDisplays.candidates()
        if engine.active, !monitors.contains(engine.physical) { monitors.insert(engine.physical, at: 0) }
        monitorPopup.removeAllItems()
        for id in monitors { monitorPopup.addItem(withTitle: "\(CorrectionDisplays.name(id)) · \(CorrectionDisplays.modeText(id))") }
        if monitors.isEmpty { monitorPopup.addItem(withTitle: "No hay monitor externo ampliado") }
        if engine.active, let index = monitors.firstIndex(of: engine.physical) { monitorPopup.selectItem(at: index) }
        chooseMonitor()
    }
    private var selected: CGDirectDisplayID? { monitors.indices.contains(monitorPopup.indexOfSelectedItem) ? monitors[monitorPopup.indexOfSelectedItem] : nil }
    @objc private func chooseMonitor() {
        if let id = selected, !(engine.active && engine.physical != id) { settings = engine.active ? engine.settings : CorrectionStore.load(id) }
        showSignals(); showSettings(); refresh(nil)
    }
    // The monitor's real resolutions; a scaled one in use is shown as such.
    private func showSignals() {
        signalPopup.removeAllItems(); signalSizes = []
        guard let id = selected else { signalPopup.addItem(withTitle: "—"); signalPopup.isEnabled = false; return }
        signalSizes = CorrectionDisplays.signals(id)
        for s in signalSizes { signalPopup.addItem(withTitle: "\(s.width) × \(s.height)") }
        if let current = CGDisplayCopyDisplayMode(id) {
            if let index = signalSizes.firstIndex(where: { $0.width == current.width && $0.height == current.height }) { signalPopup.selectItem(at: index) }
            else { signalPopup.addItem(withTitle: "\(current.width) × \(current.height) · escalada dentro de otra señal"); signalPopup.selectItem(at: signalPopup.numberOfItems - 1) }
        }
        signalPopup.isEnabled = !signalSizes.isEmpty
    }
    @objc private func chooseSignal() {
        guard let id = selected, signalSizes.indices.contains(signalPopup.indexOfSelectedItem) else { showSignals(); return }
        let s = signalSizes[signalPopup.indexOfSelectedItem]
        applySignal(id, width: s.width, height: s.height)
    }
    // For the menu bar icon: the monitor in use, its signals and the presets.
    var menuMonitor: CGDirectDisplayID? { engine.active ? engine.physical : (selected ?? CorrectionDisplays.candidates().first) }
    var menuPreset: Int? { CorrectionSettings.picturePresets.firstIndex(where: { $0.1 == settings.picture }) }
    func menuApplyPreset(_ index: Int) {
        guard CorrectionSettings.picturePresets.indices.contains(index) else { return }
        settings.picture = CorrectionSettings.picturePresets[index].1; showSettings(); changed(guide: false)
    }
    func menuApplySignal(width: Int, height: Int) {
        guard let id = menuMonitor else { return }
        applySignal(id, width: width, height: height)
    }
    private func applySignal(_ id: CGDirectDisplayID, width: Int, height: Int) {
        if let current = CGDisplayCopyDisplayMode(id), current.width == width, current.height == height { return }
        let s = (width: width, height: height)
        CorrectionStore.setSignal(id, width: s.width, height: s.height)
        refresh("Señal cambiada a \(s.width) × \(s.height). La TV tarda un par de segundos en volver a mostrar la imagen.")
        CorrectionEngine.onRunLoop(after: 2.5) { [weak self] in
            guard let self = self else { return }
            self.reload()
            if self.engine.active { self.engine.showGuide(seconds: 10) }
        }
    }
    @objc private func chooseDesktop() {
        let (w, h) = CorrectionSettings.desktopSizes[max(0, desktopPopup.indexOfSelectedItem)]
        settings.desktopWidth = w; settings.desktopHeight = h; changed()
    }
    // For the "Pantallas" list: switch the corrected desktop on or off.
    func setActive(_ on: Bool) -> String? {
        guard on else { engine.stopByUser(); refresh(nil); return nil }
        guard !engine.active, !engine.restarting else { return nil }
        guard let id = selected ?? CorrectionDisplays.candidates().first else {
            return PhysicalDisplays.off.isEmpty ? "Conecta el monitor como pantalla ampliada." : "Primero activa el monitor en esta lista."
        }
        if let busy = monitorBusy(id) { return busy }
        autoStarts = []; autoGaveUp = false
        guard ScreenCaptureAccess.permitted() else { CorrectionEngine.askForPermission(); return CorrectionEngine.permissionMissing }
        ModeKeeper.noteBuiltinIfMissing()
        let saved = CorrectionStore.load(id)
        // Another tool (Monitor HDMI) may have left the monitor at another size.
        CorrectionStore.restoreModes(monitor: id)
        if let error = engine.start(display: id, settings: saved) { return error }
        CorrectionStore.setAutoStart(true, for: id); CorrectionStore.rememberModes(monitor: id); settings = saved; reload()
        return nil
    }
    // The monitor is being switched off from "Pantallas": stop without
    // forgetting, so the correction comes back when it is switched on.
    func pauseForMonitorOff() {
        guard engine.active else { return }
        engine.stop(reason: "Monitor apagado desde Pantallas. La corrección vuelve sola al activarlo.")
    }
    private var autoPending: Timer?
    @objc private func screensChanged() {
        // Wait for macOS to settle (a monitor appears in steps), then check once.
        autoPending?.invalidate()
        let timer = Timer(timeInterval: 2.5, repeats: false) { [weak self] _ in self?.autoStartIfNeeded(); self?.showSignals() }
        autoPending = timer; RunLoop.main.add(timer, forMode: .common)
    }
    // Automatic starts in the last two minutes: if it keeps stopping by itself,
    // stop trying (the screens would flash black every few seconds).
    private var autoStarts: [Date] = []
    private var autoGaveUp = false
    func autoStartIfNeeded() {
        guard !engine.active, !engine.restarting, !waking, !autoGaveUp else { return }
        guard let id = CorrectionDisplays.candidates().first(where: { CorrectionStore.autoStart($0) && monitorBusy($0) == nil }) else { return }
        autoStarts = autoStarts.filter { $0.timeIntervalSinceNow > -120 }
        if autoStarts.count >= 3 {
            autoGaveUp = true
            refresh("La corrección se ha detenido sola varias veces seguidas; no vuelve a arrancar sola hasta que pulses Empezar.")
            return
        }
        autoStarts.append(Date())
        let saved = CorrectionStore.load(id)
        CorrectionStore.restoreModes(monitor: id)
        if let error = engine.start(display: id, settings: saved) { reload(); refresh("No se pudo reanudar la corrección: \(error)"); return }
        settings = saved; reload(); refresh("Corrección reanudada con tus ajustes guardados.")
        restoreModesSoon(id)
    }
    // A monitor with the correction left on that macOS keeps dark (the TV with
    // «Preguntar qué mostrar»): create the corrected desktop first, which makes
    // macOS switch the monitor on, then start the correction on it.
    private var waking = false
    private var wakeFailed: [CGDirectDisplayID: Date] = [:]
    func wakeSleepingIfNeeded() {
        guard !engine.active, !engine.restarting, !waking, ScreenCaptureAccess.permitted() else { return }
        guard let id = CorrectionDisplays.sleeping().first(where: { CorrectionStore.autoStart($0) && Date().timeIntervalSince(wakeFailed[$0] ?? .distantPast) > 60 }) else { return }
        let saved = CorrectionStore.load(id)
        let screen = ADVirtualScreen(); screen.screenSlot = 3
        var message: NSString?
        guard screen.createWidth(UInt(saved.desktopWidth), height: UInt(saved.desktopHeight), error: &message) else { wakeFailed[id] = Date(); return }
        waking = true; refresh("Encendiendo el monitor…")
        CorrectionEngine.waitAsync(seconds: 8, until: { CorrectionDisplays.isOnline(id) }) { [weak self] up in
            guard let self = self, up else { self?.waking = false; self?.wakeFailed[id] = Date(); screen.destroy(); return }
            CorrectionDisplays.unmirror([id, screen.displayID])
            CorrectionStore.restoreModes(monitor: id)
            CorrectionEngine.waitAsync(seconds: 4, until: { CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay && CGDisplayMirrorsDisplay(screen.displayID) == kCGNullDirectDisplay }) { _ in CorrectionEngine.onRunLoop { [weak self] in
                guard let self = self else { screen.destroy(); return }
                self.waking = false
                if let error = self.engine.start(display: id, settings: saved, prepared: screen) {
                    self.wakeFailed[id] = Date(); self.reload(); self.refresh("No se pudo encender el monitor: \(error)"); return
                }
                self.settings = saved; self.reload(); self.refresh("Monitor encendido y corrección puesta con tus ajustes guardados.")
                self.restoreModesSoon(id)
            } }
        }
    }
    // macOS may change the screens again once the corrected desktop appears.
    private func restoreModesSoon(_ id: CGDirectDisplayID) {
        for delay in [1.5, 4.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, self.engine.active, self.engine.physical == id else { return }
                CorrectionStore.restoreModes(monitor: id)
            }
        }
    }
    @objc private func chooseAspect() {
        settings.screenAspect = CorrectionSettings.screenAspects[max(0, aspectPopup.indexOfSelectedItem)].1; changed()
    }
    @objc private func toggle() {
        guard !engine.restarting else { return }
        if engine.active { engine.stopByUser(); return }
        guard let id = selected else { refresh("Conecta el monitor como pantalla ampliada."); return }
        if let busy = monitorBusy(id) { refresh(busy); return }
        autoStarts = []; autoGaveUp = false
        guard ScreenCaptureAccess.permitted() else { CorrectionEngine.askForPermission(); refresh(CorrectionEngine.permissionMissing); return }
        ModeKeeper.noteBuiltinIfMissing()
        startButton.isEnabled = false; statusLabel.stringValue = "Preparando el escritorio corregido…"
        CorrectionEngine.onRunLoop {
            // Another tool (Monitor HDMI) may have left the monitor at another size.
            CorrectionStore.restoreModes(monitor: id)
            let error = self.engine.start(display: id, settings: self.settings)
            if error == nil { CorrectionStore.setAutoStart(true, for: id); CorrectionStore.rememberModes(monitor: id) }
            self.startButton.isEnabled = true
            self.refresh(error)
        }
    }
    @objc private func centerAndFit() { settings.centerAndFit(); showSettings(); changed() }
    @objc private func resetMargins() { settings.left = 0; settings.right = 0; settings.top = 0; settings.bottom = 0; showSettings(); changed() }
    @objc private func resetPicture() { settings.picture = .init(); showSettings(); changed(guide: false) }
    @objc private func choosePreset() {
        let index = presetPopup.indexOfSelectedItem
        guard CorrectionSettings.picturePresets.indices.contains(index) else { showSettings(); return }
        settings.picture = CorrectionSettings.picturePresets[index].1; showSettings(); changed(guide: false)
    }
    @objc private func sliderMoved(_ slider: NSSlider) {
        guard let key = sliders.first(where: { $0.value.0 === slider })?.key else { return }
        var value = slider.doubleValue.rounded()
        // Easy to leave exactly at the neutral value: 100 % wide, not moved.
        if key == "width", abs(value - 100) <= 3 { value = 100; slider.doubleValue = 100 }
        if key == "offsetX" || key == "offsetY", abs(value) <= 4 { value = 0; slider.doubleValue = 0 }
        if key == "brightness" || key == "sharpness" || key == "temperature", abs(value) <= 2 { value = 0; slider.doubleValue = 0 }
        if key == "contrast" || key == "saturation" || key == "gamma", abs(value - 100) <= 2 { value = 100; slider.doubleValue = 100 }
        switch key {
        case "scale": settings.scale = value / 100
        case "width": settings.width = value == 100 ? nil : value
        case "offsetX": settings.offsetX = value
        case "offsetY": settings.offsetY = value
        case "left": settings.left = value
        case "right": settings.right = value
        case "top": settings.top = value
        case "brightness": settings.picture.brightness = value / 100
        case "contrast": settings.picture.contrast = value / 100
        case "saturation": settings.picture.saturation = value / 100
        case "sharpness": settings.picture.sharpness = value / 100
        case "gamma": settings.picture.gamma = value / 100
        case "temperature": settings.picture.temperature = value / 100
        default: settings.bottom = value
        }
        sliders[key]?.1.stringValue = label(key, value)
        let pictureKey = ["brightness", "contrast", "saturation", "sharpness", "gamma", "temperature"].contains(key)
        if pictureKey { showPreset() }
        changed(guide: !pictureKey)
    }
    // (The monitor's own size is kept by ModeKeeper when the user changes it in macOS.)
    private func changed(guide: Bool = true) {
        applyLimits()
        if let id = selected { CorrectionStore.save(settings, for: id) }
        if engine.active, !engine.restarting { engine.update(settings); if guide { engine.showGuide() } }
        refresh(nil)
    }
    // The monitor in signal pixels, as the compositor sees it.
    private func signalSize(_ id: CGDirectDisplayID) -> CGSize {
        let size = CGDisplayBounds(id).size
        let scale = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }?.backingScaleFactor ?? 1
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
    // Scale and move sliders end where the picture stops changing.
    private func applyLimits() {
        guard let id = selected ?? (engine.active ? engine.physical : nil) else { return }
        let limits = CorrectionSettings.limits(frame: signalSize(id), desktop: CGSize(width: settings.desktopWidth, height: settings.desktopHeight), settings: settings, physicalAspect: CorrectionDisplays.physicalAspect(id))
        settings.clamp(to: limits)
        let full = settings.scale >= limits.scale.upperBound - 0.001
        let rows: [(String, ClosedRange<Double>, Double, String)] = [
            ("scale", limits.scale, 100, "La imagen ya es lo más grande que cabe sin cortarla. Para agrandarla más, quita márgenes."),
            ("offsetX", limits.offsetX, 1, full ? "La imagen ya ocupa todo el ancho: no hay sitio para moverla. Baja la Escala para poder moverla." : "La imagen ya ocupa todo el ancho: no hay sitio para moverla."),
            ("offsetY", limits.offsetY, 1, full ? "La imagen ya ocupa todo el alto: no hay sitio para moverla. Baja la Escala para poder moverla." : "La imagen ya ocupa todo el alto: no hay sitio para moverla.")]
        for (key, range, factor, why) in rows {
            guard let (slider, value) = sliders[key] else { continue }
            let low = (range.lowerBound * factor).rounded(), high = (range.upperBound * factor).rounded()
            let room = high > low
            slider.minValue = room ? low : low - 1; slider.maxValue = room ? high : low + 1
            slider.isEnabled = room
            slider.toolTip = room ? nil : why
            value.toolTip = slider.toolTip
            // A value pulled back inside the range shows where it really is.
            let current = key == "scale" ? settings.scale * 100 : (key == "offsetX" ? settings.offsetX : settings.offsetY)
            slider.doubleValue = current
            value.stringValue = room ? label(key, current) : "sin hueco"
        }
    }
    private func showSettings() {
        applyLimits()
        let values: [String: Double] = ["scale": settings.scale * 100, "width": settings.width ?? 100, "offsetX": settings.offsetX, "offsetY": settings.offsetY, "left": settings.left, "right": settings.right, "top": settings.top, "bottom": settings.bottom,
                                        "brightness": (settings.picture.brightness * 100).rounded(), "contrast": (settings.picture.contrast * 100).rounded(), "saturation": (settings.picture.saturation * 100).rounded(),
                                        "sharpness": (settings.picture.sharpness * 100).rounded(), "gamma": (settings.picture.gamma * 100).rounded(), "temperature": (settings.picture.temperature * 100).rounded()]
        for (key, value) in values { sliders[key]?.0.doubleValue = value; sliders[key]?.1.stringValue = sliders[key]?.0.isEnabled == false ? "sin hueco" : label(key, value) }
        if let index = CorrectionSettings.desktopSizes.firstIndex(where: { $0.0 == settings.desktopWidth && $0.1 == settings.desktopHeight }) { desktopPopup.selectItem(at: index) }
        let automatic = selected.flatMap { CorrectionDisplays.physicalAspect($0) }
        aspectPopup.item(at: 0)?.title = "Automática · " + CorrectionDisplays.aspectName(automatic)
        aspectPopup.selectItem(at: CorrectionSettings.screenAspects.firstIndex(where: { $0.1 == settings.screenAspect }) ?? 0)
        showPreset()
    }
    // The preset the sliders match, or «Personalizado».
    private func showPreset() {
        let index = CorrectionSettings.picturePresets.firstIndex(where: { $0.1 == settings.picture }) ?? CorrectionSettings.picturePresets.count
        presetPopup.selectItem(at: index)
    }
    private func label(_ key: String, _ value: Double) -> String {
        switch key {
        case "scale", "width", "contrast", "saturation": return "\(Int(value)) %"
        case "brightness", "sharpness": return value > 0 ? "+\(Int(value))" : "\(Int(value))"
        case "gamma": return String(format: "%.2f", value / 100).replacingOccurrences(of: ".", with: ",")
        case "temperature": return value == 0 ? "Neutra" : (value < 0 ? "Cálida \(Int(-value))" : "Fría \(Int(value))")
        default: return "\(Int(value)) px"
        }
    }
    private func refresh(_ message: String?) {
        if let message = message { NSLog("PRISON corrección: %@", message) }
        startButton.title = engine.active ? "Detener corrección" : "Empezar corrección"
        monitorPopup.isEnabled = !engine.active
        var lines: [String] = []
        if let message = message { lines.append(message) }
        if let id = selected ?? (engine.active ? engine.physical : nil) {
            let frame = CGDisplayBounds(id).size
            let rect = engine.active ? engine.imageRect : CorrectionSettings.layout(frame: frame, desktop: CGSize(width: settings.desktopWidth, height: settings.desktopHeight), settings: settings, physicalAspect: CorrectionDisplays.physicalAspect(id))
            lines.append("Salida al monitor: \(CorrectionDisplays.modeText(id)).")
            lines.append("Imagen: \(Int(rect.width)) × \(Int(rect.height)) en x \(Int(rect.minX)), y \(Int(rect.minY)) · bordes: arriba \(Int(rect.minY)), abajo \(Int(frame.height - rect.maxY)), izquierda \(Int(rect.minX)), derecha \(Int(frame.width - rect.maxX)) px.")
        }
        if engine.active {
            lines.append("Activo. Mueve el ratón hacia el monitor para usar ese escritorio.")
            if !engine.note.isEmpty { lines.append(engine.note) }
        }
        statusLabel.stringValue = lines.joined(separator: "\n")
    }

    private func slider(_ key: String, _ title: String, _ min: Double, _ max: Double, unit: String, in stack: NSStackView) {
        let slider = NSSlider(value: 0, minValue: min, maxValue: max, target: self, action: #selector(sliderMoved(_:)))
        slider.isContinuous = true; slider.setAccessibilityLabel(title)
        let value = NSTextField(labelWithString: "")
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); value.textColor = NSColor(calibratedWhite: 0.75, alpha: 1); value.alignment = .right
        value.widthAnchor.constraint(equalToConstant: 70).isActive = true
        let row = NSStackView(); row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 12
        let label = NSTextField(labelWithString: title); label.font = .systemFont(ofSize: 13, weight: .medium); label.textColor = .white
        label.widthAnchor.constraint(equalToConstant: 150).isActive = true
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for view in [label, slider, value] { row.addArrangedSubview(view) }
        stack.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        sliders[key] = (slider, value)
    }
    private func row(_ title: String, _ control: NSView, in stack: NSStackView) {
        let row = NSStackView(); row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 12
        let label = NSTextField(labelWithString: title); label.font = .systemFont(ofSize: 13, weight: .medium); label.textColor = .white
        label.widthAnchor.constraint(equalToConstant: 150).isActive = true
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.addArrangedSubview(label); row.addArrangedSubview(control)
        stack.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    private func card(_ title: String) -> NSStackView {
        let box = NSView(); box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(calibratedRed: 0.105, green: 0.115, blue: 0.14, alpha: 1).cgColor
        box.layer?.borderColor = NSColor(calibratedRed: 0.19, green: 0.20, blue: 0.23, alpha: 1).cgColor
        box.layer?.borderWidth = 1; box.layer?.cornerRadius = 12; box.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -(root.edgeInsets.left + root.edgeInsets.right)).isActive = true
        let inner = PrisonStack(); inner.orientation = .vertical; inner.alignment = .leading; inner.spacing = 10
        inner.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(inner)
        NSLayoutConstraint.activate([inner.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 18), inner.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -18), inner.topAnchor.constraint(equalTo: box.topAnchor, constant: 18), inner.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -18)])
        let label = NSTextField(labelWithString: title); label.font = .systemFont(ofSize: 11, weight: .semibold); label.textColor = NSColor(calibratedWhite: 0.55, alpha: 1)
        inner.addArrangedSubview(label)
        return inner
    }
    private func text(_ string: String, in stack: NSStackView) {
        let label = NSTextField(wrappingLabelWithString: string); label.font = .systemFont(ofSize: 13); label.textColor = NSColor(calibratedWhite: 0.65, alpha: 1)
        stack.addArrangedSubview(label); label.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
}
#endif
