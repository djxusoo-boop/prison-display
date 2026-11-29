import AppKit
import AVFoundation
#if !LEGACY
import Network
#endif
import CoreMedia
import CommonCrypto
import Security
import os.log


// A connection is green only after image delivery, never merely after TCP/TLS.
enum StreamPhase: Equatable {
    case idle, available, connecting, preparing, streaming, applying, reconnecting, failed
    var title: String {
        switch self {
        case .idle: return "Sin conexión"
        case .available: return "Disponible para conectar"
        case .connecting: return "Conectando con el otro Mac…"
        case .preparing: return "Conectado · esperando la primera imagen"
        case .streaming: return "Imagen en directo"
        case .applying: return "Aplicando cambios de pantalla…"
        case .reconnecting: return "Conexión interrumpida · reconectando"
        case .failed: return "Necesita atención"
        }
    }
    var color: NSColor {
        switch self {
        case .streaming: return .systemGreen
        case .failed: return .systemRed
        case .connecting, .preparing, .applying, .reconnecting: return .systemOrange
        default: return prisonSecondaryText
        }
    }
}

final class PrisonDocument: NSView { override var isFlipped: Bool { true } }

final class PrisonStack: NSStackView { override var isFlipped: Bool { true } }

func prisonMonoFont(_ size: CGFloat) -> NSFont { NSFont(name: "Menlo", size: size) ?? .systemFont(ofSize: size) }
let prisonAccent = NSColor(calibratedRed: 0.52, green: 0.40, blue: 1, alpha: 1)
let prisonSecondaryText = NSColor(calibratedWhite: 0.74, alpha: 1)
var virtualDisplaySupported: Bool {
    ["CGVirtualDisplay", "CGVirtualDisplayDescriptor", "CGVirtualDisplayMode", "CGVirtualDisplaySettings"].allSatisfy { NSClassFromString($0) != nil }
}
// A remembered window place may be on a screen that is gone, moved or smaller
// now (a monitor unplugged or changed): the window then opened where nobody
// could see it. Bring it to the middle of the main screen when too little of
// it, or its title bar, is visible.
func prisonKeepOnScreen(_ window: NSWindow) {
    guard !window.styleMask.contains(.fullScreen) else { return }
    let frame = window.frame
    let seen = NSScreen.screens.contains { screen in
        let part = screen.visibleFrame.intersection(frame)
        return part.width >= min(300, frame.width) && part.height >= min(200, frame.height) && screen.visibleFrame.contains(NSPoint(x: frame.midX, y: frame.maxY - 10))
    }
    guard !seen, let main = NSScreen.screens.first else { return }
    let area = main.visibleFrame
    let size = NSSize(width: min(frame.width, area.width), height: min(frame.height, area.height))
    window.setFrame(NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height), display: true)
}
// Draw inside the control bounds even when a device name or translation is long.
func prisonButtonTitle(_ title: String, bounds: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment = .center) {
    NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
    NSBezierPath(rect: bounds).addClip()
    let paragraph = NSMutableParagraphStyle(); paragraph.alignment = alignment; paragraph.lineBreakMode = .byTruncatingTail
    let area = bounds.insetBy(dx: 12, dy: 0)
    (title as NSString).draw(in: NSRect(x: area.minX, y: bounds.midY-font.ascender/2-2, width: max(0, area.width), height: ceil(font.ascender-font.descender)+3), withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
}
final class PrisonActionButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        let color = isEnabled ? prisonAccent : NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.20, alpha: 1)
        (cell?.isHighlighted == true ? color.blended(withFraction: 0.2, of: .black)! : color).setFill()
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9)
        if isEnabled { NSGradient(starting: color, ending: color.blended(withFraction: 0.13, of: .white)!)?.draw(in: shape, angle: 80) } else { shape.fill() }
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]
        prisonButtonTitle(title, bounds: bounds, font: attributes[.font] as! NSFont, color: attributes[.foregroundColor] as! NSColor)
    }
}

final class PrisonSecondaryButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        let base = NSColor(calibratedWhite: isEnabled ? 0.17 : 0.11, alpha: 1)
        (cell?.isHighlighted == true ? base.blended(withFraction: 0.18, of: .white)! : base).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9).fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: isEnabled ? NSColor.white : NSColor.disabledControlTextColor]
        prisonButtonTitle(title, bounds: bounds, font: attributes[.font] as! NSFont, color: attributes[.foregroundColor] as! NSColor)
    }
}

final class PrisonPopUpButton: NSPopUpButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
    override func draw(_ dirtyRect: NSRect) {
        let base = NSColor(calibratedWhite: isEnabled ? 0.16 : 0.10, alpha: 1)
        base.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8).fill()
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: isEnabled ? NSColor.white : prisonSecondaryText, .paragraphStyle: paragraph]
        (title as NSString).draw(in: NSRect(x: 12, y: (bounds.height-18)/2, width: max(0, bounds.width-42), height: 20), withAttributes: attributes)
        prisonSecondaryText.setStroke()
        let arrow = NSBezierPath(); arrow.lineWidth = 1.5
        arrow.move(to: NSPoint(x: bounds.width-23, y: bounds.midY+2)); arrow.line(to: NSPoint(x: bounds.width-19, y: bounds.midY-2)); arrow.line(to: NSPoint(x: bounds.width-15, y: bounds.midY+2)); arrow.stroke()
    }
}

// Native vector illustration: scales with the window on High Sierra and later.
final class PrisonStatusPill: NSTextField {
    override func draw(_ dirtyRect: NSRect) {
        prisonButtonTitle(stringValue, bounds: bounds, font: font ?? .systemFont(ofSize: 11), color: textColor ?? .white)
    }
}
final class PrisonConnectionOverview: NSView {
    var localName = Host.current().localizedName ?? "Este Mac" { didSet { if oldValue != localName { needsDisplay = true } } }
    var remoteName = "Otra pantalla" { didSet { if oldValue != remoteName { needsDisplay = true } } }
    var live = false { didSet { if oldValue != live { needsDisplay = true } } }
    override var intrinsicContentSize: NSSize { NSSize(width: 400, height: 178) }
    private func label(_ value: String, at center: CGFloat, y: CGFloat, width: CGFloat, bold: Bool) {
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
        (value as NSString).draw(in: NSRect(x: center-width/2, y: y, width: width, height: 20), withAttributes: [.font: NSFont.systemFont(ofSize: bold ? 13 : 11, weight: bold ? .semibold : .regular), .foregroundColor: bold ? NSColor.white : prisonSecondaryText, .paragraphStyle: paragraph])
    }
    private func device(center: CGFloat, width: CGFloat, laptop: Bool) {
        let height = width * 0.61
        let screen = NSRect(x: center-width/2, y: 62, width: width, height: height)
        let frame = NSBezierPath(roundedRect: screen.insetBy(dx: -4, dy: -4), xRadius: 5, yRadius: 5)
        NSColor(calibratedWhite: 0.045, alpha: 1).setFill(); frame.fill()
        NSColor(calibratedWhite: 0.58, alpha: 1).setStroke(); frame.lineWidth = 1; frame.stroke()
        NSGradient(starting: NSColor(calibratedRed: 0.29, green: 0.22, blue: 0.58, alpha: 1), ending: NSColor(calibratedRed: 0.09, green: 0.07, blue: 0.22, alpha: 1))?.draw(in: screen, angle: -50)
        let wave = NSBezierPath(); wave.move(to: NSPoint(x: screen.minX, y: screen.maxY*0.85))
        wave.curve(to: NSPoint(x: screen.maxX, y: screen.minY+height*0.28), controlPoint1: NSPoint(x: center, y: screen.maxY), controlPoint2: NSPoint(x: center, y: screen.minY))
        wave.line(to: NSPoint(x: screen.maxX, y: screen.minY)); wave.line(to: screen.origin); wave.close()
        NSColor(calibratedRed: 0.12, green: 0.09, blue: 0.31, alpha: 0.7).setFill(); wave.fill()
        let metal = NSColor(calibratedWhite: 0.63, alpha: 1); metal.setFill()
        if laptop {
            NSBezierPath(roundedRect: NSRect(x: center-width*0.63, y: 53, width: width*1.26, height: 5), xRadius: 2, yRadius: 2).fill()
        } else {
            NSBezierPath(rect: NSRect(x: center-width/2-4, y: 52, width: width+8, height: 9)).fill()
            NSBezierPath(rect: NSRect(x: center-7, y: 39, width: 14, height: 14)).fill()
            NSBezierPath(roundedRect: NSRect(x: center-23, y: 36, width: 46, height: 4), xRadius: 2, yRadius: 2).fill()
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let left = bounds.width*0.25, right = bounds.width*0.75
        let width = min(150, bounds.width*0.28)
        let start = left+width*0.65, end = right-width*0.65
        (live ? prisonAccent : NSColor(calibratedWhite: 0.37, alpha: 1)).setFill()
        if end > start { for x in stride(from: start, through: end, by: 12) { NSBezierPath(ovalIn: NSRect(x: x, y: 98, width: 4, height: 4)).fill() } }
        device(center: left, width: width*0.85, laptop: true); device(center: right, width: width, laptop: false)
        label("Este Mac", at: left, y: 20, width: bounds.width*0.44, bold: true)
        label(localName, at: left, y: 2, width: bounds.width*0.44, bold: false)
        label(remoteName, at: right, y: 16, width: bounds.width*0.44, bold: true)
    }
}

final class PrisonHeader: NSView {
    private let logo = Bundle.main.url(forResource: "PrisonLogo", withExtension: "jpg").flatMap { NSImage(contentsOf: $0) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        if let logo = logo {
            let width = min(bounds.width - 48, 390, (bounds.height-48)*850/185)
            logo.draw(in: NSRect(x: (bounds.width-width)/2, y: bounds.height - width*185/850 - 10, width: width, height: width*185/850), from: NSRect(x: 55, y: 105, width: 850, height: 185), operation: .sourceOver, fraction: 1)
        }
        let text = "DISPLAY" as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white, .kern: 7]
        let size = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: (bounds.width-size.width)/2, y: 15), withAttributes: attributes)
    }
}

final class VideoView: NSView {
    let videoLayer = AVSampleBufferDisplayLayer()
    let badge = NSTextField(labelWithString: "PRISON DISPLAY · v\(AppVersion.current)")
    let connectionStatus = NSTextField(wrappingLabelWithString: "Conectando con el otro Mac…")
    var mouseEnabled = true { didSet { if !mouseEnabled { releaseLocalButtons(); localInputUntil = 0 } } }
    var keyboardEnabled = false { didSet { if !keyboardEnabled { releaseKeyboard() } } }
    var onKeyboard: ((KeyboardMessage) -> Void)?
    private var keyboardFocused = false
    var desktopControlActive = false { didSet { layoutCursor() } }
    var cursorInVideo = false { didSet { window?.invalidateCursorRects(for: self); layoutCursor() } }
    private let emptyCursor = NSCursor(image: NSImage(size: NSSize(width: 1, height: 1)), hotSpot: .zero)
    private var hasImage = false
    private var imageSize = CGSize.zero
    private var imageFormat: CMVideoFormatDescription?
    private let cursorLayer = CALayer()
    private var cursorPosition: CGPoint?
    private var cursorVisible = false
    private var localInputUntil: UInt64 = 0
    private var heldLeft = false
    private var heldRight = false
    private var heldMiddle = false
    private var lastPointer = CGPoint(x: 0.5, y: 0.5)
    // Pushing the mouse against a screen edge that continues onto another
    // display of the sending Mac. Returns true when the push was consumed.
    var onEdgePush: ((Int) -> Bool)?
    func releaseLocalButtons() {
        if heldLeft { onPointer?(PointerMessage(action: .leftUp, x: Double(lastPointer.x), y: Double(lastPointer.y))) }
        if heldRight { onPointer?(PointerMessage(action: .rightUp, x: Double(lastPointer.x), y: Double(lastPointer.y))) }
        if heldMiddle { onPointer?(PointerMessage(action: .middleUp, x: Double(lastPointer.x), y: Double(lastPointer.y))) }
        heldLeft = false; heldRight = false; heldMiddle = false
    }
    // The keyboard follows the pointer when it travels to another screen.
    func focusKeyboard() { keyboardFocused = hasImage; window?.makeFirstResponder(self) }
    // Edge of the screen being pushed, only while the image fills that edge.
    func pushedEdge(_ event: NSEvent) -> Int? {
        guard mouseEnabled, hasImage, !heldLeft, !heldRight, !heldMiddle, let window = window, let screen = window.screen else { return nil }
        let frame = screen.frame
        guard window.frame.insetBy(dx: -1, dy: -1).contains(frame) else { return nil }
        let visible = imageRect.intersection(bounds)
        guard !visible.isEmpty else { return nil }
        let image = window.convertToScreen(convert(visible, to: nil))
        let mouse = NSEvent.mouseLocation
        if mouse.x >= frame.maxX - 1.5, event.deltaX > 0, image.maxX >= frame.maxX - 2 { return DesktopEdge.right.rawValue }
        if mouse.x <= frame.minX + 1.5, event.deltaX < 0, image.minX <= frame.minX + 2 { return DesktopEdge.left.rawValue }
        if mouse.y >= frame.maxY - 1.5, event.deltaY < 0, image.maxY >= frame.maxY - 2 { return DesktopEdge.above.rawValue }
        if mouse.y <= frame.minY + 1.5, event.deltaY > 0, image.minY <= frame.minY + 2 { return DesktopEdge.below.rawValue }
        return nil
    }
    // Global (Quartz) position of a normalized point of the received image.
    func globalPoint(normalized point: CGPoint) -> CGPoint? {
        guard let window = window, imageRect.width > 0, imageRect.height > 0 else { return nil }
        let r = imageRect, inside = r.intersection(bounds).insetBy(dx: 3, dy: 3)
        guard !inside.isEmpty else { return nil }
        let local = CGPoint(x: min(max(r.minX + point.x * r.width, inside.minX), inside.maxX),
                            y: min(max(r.maxY - point.y * r.height, inside.minY), inside.maxY))
        let screen = window.convertPoint(toScreen: convert(local, to: nil))
        return CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - screen.y)
    }
    private var tracking: NSTrackingArea?
    var onPointer: ((PointerMessage) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    private var imageRect: CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let horizontal = bounds.width / imageSize.width, vertical = bounds.height / imageSize.height
        let scale = videoLayer.videoGravity == .resizeAspectFill ? max(horizontal, vertical) : min(horizontal, vertical)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (bounds.width-size.width)/2, y: (bounds.height-size.height)/2, width: size.width, height: size.height)
    }
    override func updateTrackingAreas() {
        if let tracking = tracking { removeTrackingArea(tracking) }
        let next = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(next); tracking = next; super.updateTrackingAreas()
        window?.acceptsMouseMovedEvents = true
    }
    override func resetCursorRects() { addCursorRect(imageRect.intersection(bounds), cursor: cursorInVideo ? emptyCursor : .arrow) }
    func setFullscreenPresentation(_ fullscreen: Bool) {
        releaseLocalButtons()
        videoLayer.videoGravity = fullscreen ? .resizeAspectFill : .resizeAspect
        window?.invalidateCursorRects(for: self)
        layoutCursor()
    }
    func releaseKeyboard() { if keyboardFocused { onKeyboard?(KeyboardMessage(action: .releaseAll)) }; keyboardFocused = false }
    func forwardKey(_ event: NSEvent, action: KeyboardMessage.Action) -> Bool {
        guard keyboardEnabled, keyboardFocused, hasImage, window?.isKeyWindow == true, window?.firstResponder === self else { return false }
        if event.modifierFlags.contains(.command), [12, 4, 48].contains(event.keyCode) { return false }
        if event.keyCode == 53, window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil); releaseKeyboard(); return true }
        onKeyboard?(KeyboardMessage(action: action, keyCode: event.keyCode, flags: UInt64(event.modifierFlags.rawValue), repeated: action == .down && event.isARepeat)); return true
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, forwardKey(event, action: .down) { return true }
        return super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) { if !forwardKey(event, action: .down) { super.keyDown(with: event) } }
    override func keyUp(with event: NSEvent) { if !forwardKey(event, action: .up) { super.keyUp(with: event) } }
    override func flagsChanged(with event: NSEvent) { if !forwardKey(event, action: .modifiers) { super.flagsChanged(with: event) } }
    func remoteCursor(x: Double, y: Double, visible: Bool) {
        cursorPosition = CGPoint(x: x, y: y); cursorVisible = visible; layoutCursor()
    }
    private func layoutCursor() {
        // A remote pointer does not require a WindowServer mouse query. Only
        // check the local position while suppressing a recent local-input echo.
        let suppressLocalEcho = window?.isKeyWindow == true && monotonicNS() < localInputUntil
        let local = suppressLocalEcho ? window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) } : nil
        let localInside = local.flatMap { PointerMessage.normalized($0, in: imageRect.intersection(bounds)) } != nil
        // Keep the received cursor overlay visible during desktop crossing.
        // The OS may accept injected movement while its native cursor is not
        // rendered in this receiver's video window; suppressing the overlay
        // here made input work with no visible pointer.
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        cursorLayer.isHidden = cursorInVideo || !hasImage || !cursorVisible || (suppressLocalEcho && localInside)
        guard let position = cursorPosition else { return }
        let r = imageRect
        cursorLayer.frame = CGRect(x: r.minX + position.x*r.width, y: r.maxY - position.y*r.height - 24, width: 24, height: 24)
    }
    private func sendPointer(_ event: NSEvent, action: PointerMessage.Action) {
        if action == .move, let edge = pushedEdge(event), onEdgePush?(edge) == true { return }
        guard mouseEnabled, hasImage else { return }
        let r = imageRect, visibleRect = r.intersection(bounds)
        guard !visibleRect.isEmpty else { return }
        var point = convert(event.locationInWindow, from: nil)
        let release = action == .leftUp || action == .rightUp || action == .middleUp
        if release { point.x = min(max(point.x, visibleRect.minX), visibleRect.maxX-0.001); point.y = min(max(point.y, visibleRect.minY), visibleRect.maxY-0.001) }
        guard visibleRect.contains(point) else { return }
        guard let normalized = PointerMessage.normalized(point, in: r) else { return }
        lastPointer = CGPoint(x: normalized.x, y: 1-normalized.y)
        localInputUntil = monotonicNS() + 500_000_000
        if action == .leftDown { heldLeft = true }; if action == .leftUp { heldLeft = false }
        if action == .rightDown { heldRight = true }; if action == .rightUp { heldRight = false }
        if action == .middleDown { heldMiddle = true }; if action == .middleUp { heldMiddle = false }
        onPointer?(PointerMessage(action: action, x: Double(normalized.x), y: Double(1-normalized.y), delta: action == .scroll ? max(-120, min(120, event.scrollingDeltaY)) : 0, clicks: [.leftDown, .rightDown, .middleDown, .leftUp, .rightUp, .middleUp].contains(action) ? max(1, min(3, event.clickCount)) : 1, deltaX: action == .scroll ? max(-120, min(120, event.scrollingDeltaX)) : 0, flags: keyboardEnabled ? UInt64(event.modifierFlags.rawValue) : 0))
        layoutCursor()
    }
    override func mouseMoved(with event: NSEvent) { sendPointer(event, action: .move) }
    override func mouseDragged(with event: NSEvent) { sendPointer(event, action: .move) }
    override func rightMouseDragged(with event: NSEvent) { sendPointer(event, action: .move) }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self); keyboardFocused = hasImage && imageRect.intersection(bounds).contains(convert(event.locationInWindow, from: nil)); sendPointer(event, action: .leftDown) }
    override func mouseUp(with event: NSEvent) { sendPointer(event, action: .leftUp) }
    override func rightMouseDown(with event: NSEvent) { window?.makeFirstResponder(self); keyboardFocused = hasImage && imageRect.intersection(bounds).contains(convert(event.locationInWindow, from: nil)); sendPointer(event, action: .rightDown) }
    override func rightMouseUp(with event: NSEvent) { sendPointer(event, action: .rightUp) }
    override func scrollWheel(with event: NSEvent) { sendPointer(event, action: .scroll) }
    override func otherMouseDown(with event: NSEvent) { if event.buttonNumber == 2 { sendPointer(event, action: .middleDown) } else { super.otherMouseDown(with: event) } }
    override func otherMouseUp(with event: NSEvent) { if event.buttonNumber == 2 { sendPointer(event, action: .middleUp) } else { super.otherMouseUp(with: event) } }
    override func otherMouseDragged(with event: NSEvent) { sendPointer(event, action: .move) }
    override func mouseExited(with event: NSEvent) { layoutCursor() }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect); wantsLayer = true; layer?.backgroundColor = NSColor.black.cgColor; layer?.masksToBounds = true
        videoLayer.videoGravity = .resizeAspect; layer?.addSublayer(videoLayer)
        // Render a concrete cursor bitmap: older AppKit template cursor images
        // can become transparent when used as CALayer contents on High Sierra.
        cursorLayer.contents = Self.cursorBitmap(); cursorLayer.contentsScale = 2
        cursorLayer.contentsGravity = .resizeAspect; cursorLayer.zPosition = 100
        cursorLayer.isHidden = true; layer?.addSublayer(cursorLayer)
        badge.textColor = NSColor(calibratedWhite: 0.82, alpha: 1); badge.font = .systemFont(ofSize: 10, weight: .medium)
        badge.drawsBackground = true; badge.backgroundColor = NSColor.black.withAlphaComponent(0.45)
        addSubview(badge)
        connectionStatus.textColor = .white; connectionStatus.alignment = .center
        connectionStatus.font = .systemFont(ofSize: 17, weight: .medium)
        addSubview(connectionStatus)
    }
    private static func cursorBitmap() -> CGImage? {
        guard let context = CGContext(data: nil, width: 48, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: 2, y: 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 2, y: 22))
        for point in [CGPoint(x: 2, y: 3), CGPoint(x: 7, y: 8), CGPoint(x: 11, y: 1), CGPoint(x: 15, y: 3), CGPoint(x: 11, y: 10), CGPoint(x: 19, y: 10)] { path.addLine(to: point) }
        path.closeSubpath(); context.addPath(path)
        context.setFillColor(NSColor.white.cgColor); context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.5); context.setLineJoin(.round); context.drawPath(using: .fillStroke)
        return context.makeImage()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); layoutCursor(); CATransaction.begin(); CATransaction.setDisableActions(true); videoLayer.frame = bounds; CATransaction.commit(); badge.frame = NSRect(x: 12, y: 12, width: 280, height: 22); connectionStatus.frame = NSRect(x: 30, y: max(45, bounds.midY - 45), width: max(0, bounds.width - 60), height: 90) }
    func updateStatus(_ text: String) { connectionStatus.stringValue = text; connectionStatus.isHidden = hasImage }
    @discardableResult func present(_ pixel: CVPixelBuffer) throws -> Bool {
        imageSize = CGSize(width: CVPixelBufferGetWidth(pixel), height: CVPixelBufferGetHeight(pixel))
        // Reuse only when CoreMedia confirms dimensions, pixel format and
        // image attachments still match. Resolution or colour changes rebuild it.
        if imageFormat.map({ CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: pixel) }) != true {
            var format: CMVideoFormatDescription?
            guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixel, formatDescriptionOut: &format) == noErr, let format = format else { throw AireError("No se pudo mostrar el fotograma.") }
            imageFormat = format
        }
        guard let f = imageFormat else { throw AireError("Formato de imagen no disponible.") }
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel, formatDescription: f, sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let s = sample else { throw AireError("No se pudo preparar la imagen.") }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: true) as? [NSMutableDictionary] { attachments.first?["DisplayImmediately" as NSString] = true } // literal key: the Swift CoreMedia constant is missing on macOS 12
        if videoLayer.status == .failed { videoLayer.flush() }
        guard videoLayer.isReadyForMoreMediaData else { backpressureFrames += 1; return false }
        videoLayer.enqueue(s)
        acceptedFrames += 1
        hasImage = true; connectionStatus.isHidden = true; layoutCursor(); return true
    }
    func clear() { releaseKeyboard(); cursorInVideo = false; videoLayer.flushAndRemoveImage(); hasImage = false; connectionStatus.isHidden = false; cursorLayer.isHidden = true; imageSize = .zero; imageFormat = nil }
    private(set) var acceptedFrames = 0
    private(set) var backpressureFrames = 0
}

final class PrisonViewerWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Keep application exit/hide and macOS app switching local.
        if ![12, 4, 48].contains(event.keyCode), firstResponder === contentView,
           let view = contentView as? VideoView, view.forwardKey(event, action: .down) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

#if SENDER || UNIFIED
struct StreamOptions: Equatable {
    // width/height: desktop size (virtual screen). outputWidth/outputHeight:
    // encoded video size; zero means the same as the desktop.
    let extend: Bool; let width: Int; let height: Int; let fps: Int; let bitrate: Int; var nativeCursor = false
    var outputWidth = 0; var outputHeight = 0
    var videoWidth: Int { outputWidth > 0 ? outputWidth : width }
    var videoHeight: Int { outputHeight > 0 ? outputHeight : height }
    // At 60 FPS a QP cap of 32 forced RTVC to omit most scrolling desktop
    // images. Keep a bounded text-quality cap while allowing continuous motion.
    var maxFrameQP: Int? { bitrate >= 20_000_000 ? (fps >= 50 ? 36 : 32) : nil }
    func sameCapture(as other: StreamOptions) -> Bool {
        extend == other.extend && width == other.width && height == other.height && videoWidth == other.videoWidth && videoHeight == other.videoHeight && fps == other.fps && nativeCursor == other.nativeCursor
    }
}
final class SenderEngine {
    // Brightness uses the existing authenticated connection, never a public service.
    var onBrightnessPacket: ((Wire.Kind, Data) -> Void)?
    func sendBrightness(_ kind: Wire.Kind, _ data: Data) {
        guard kind == .brightnessCommand || kind == .brightnessResult || kind == .correctionShare, data.count <= 1024 else { return }
        queue.async { [weak self] in
            guard let self = self, self.authenticated else { return }
            self.peer?.send(kind, data)
        }
    }
    func requestFullscreen() {
        queue.async { [weak self] in
            guard let self = self, self.authenticated, self.phase == .streaming else { return }
            self.peer?.send(.fullscreenCommand)
        }
    }

    var screenSlot = 0
    var discoveryLabel: String?
    let queue = DispatchQueue(label: "AireDisplay.sender", qos: .userInteractive)
    var onStatus: ((String) -> Void)?
    var onPhase: ((StreamPhase) -> Void)?
    var onPeerConnected: ((String) -> Void)?
    private(set) var phase = StreamPhase.idle
    private func setPhase(_ value: StreamPhase) {
        guard phase != value else { return }; phase = value; onPhase?(value)
    }
    var onSessionActive: (() -> Void)?
    var onMetrics: ((String) -> Void)?
    var onFirstImage: (() -> Void)?
    private var imageConfirmed = false
    private var captureSequenceFloor: UInt64 = 0
    private var presentedSequence: UInt64 = 0
    private func confirmPresentedImage() {
        guard !imageConfirmed, !adjusting, !rebuilding, presentedSequence > captureSequenceFloor, let options = appliedOptions else { return }
        imageConfirmed = true; setPhase(.streaming)
        onStatus?(options.extend ? "Escritorio extendido activo. El otro Mac está mostrando la imagen." : "Pantalla duplicada. El otro Mac está mostrando la imagen.")
        onFirstImage?()
    }
    var onFrameRoundTrip: ((Double) -> Void)?
    var onClipboard: ((Data) -> Void)?
    func sendClipboard(_ data: Data) { queue.async { if self.authenticated { self.peer?.send(.clipboard, data) } } }
    private var listener: NWListener?
    var onListenerPrepared: ((NWListener) -> Void)?
    private lazy var pairing = PairingServer(queue: queue)
    var onLink: ((ConnectionLink?) -> Void)?
    var onConfirm: ((String, String, @escaping (Bool) -> Void) -> Void)?
    private var peer: Peer?
    private var encoder: H264Encoder?
    private var capture: Capture?
    let pointer = PointerInjector()
    let keyboard = KeyboardInjector()
    var desktopPermission: () -> Bool = { AXIsProcessTrusted() }
    private let desktopOwner = UUID()
    private var desktopToken: UInt64?
    private var desktopExpiry: DispatchWorkItem?
    // Continuous mode bookkeeping: the cursor must leave the streamed display
    // before reaching it again ends the lease and hands control back.
    private var globalLeft = false
    private var globalBlocked = 0
    private func endDesktopControl() {
        desktopExpiry?.cancel(); desktopExpiry = nil; desktopToken = nil
        DesktopInputOwnership.shared.release(desktopOwner)
        pointer.releaseButtons(); keyboard.releaseKeys(); pointer.desktopDisplayID = nil; pointer.globalMode = false
        globalLeft = false; globalBlocked = 0
    }
    private func followGlobalCursor(reply: @escaping (Wire.Kind, Data) -> Void) {
        guard pointer.globalMode, let token = desktopToken else { return }
        let display = DisplayGeometry.shared.bounds(pointer.displayID)
        guard !display.isEmpty else { return }
        if !display.contains(pointer.position) { globalLeft = true; globalBlocked = 0; return }
        // Back on this viewer's display, or pushing against an edge that has
        // no display beyond it: hand the mouse back instead of trapping it.
        if pointer.lastMoveBlocked { globalBlocked += 1 }
        guard globalLeft || globalBlocked >= 2 else { return }
        let x = Double((pointer.position.x - display.minX) / max(1, display.width - 1))
        let y = Double((pointer.position.y - display.minY) / max(1, display.height - 1))
        endDesktopControl()
        reply(.desktopControl, DesktopControlMessage.returned(token: token, x: x, y: y).serialize())
    }
    private var lastScreenEdges: UInt8?
    private var edgesTimer: DispatchSourceTimer?
    // Tell the receiver which edges of its display continue onto another one.
    private func startScreenEdges() {
        edgesTimer?.cancel(); lastScreenEdges = nil
        let session = generation
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            guard let self = self, self.generation == session, self.authenticated else { return }
            let display = self.pointer.displayID, displays = self.pointer.displays
            self.displayQueue.async { [weak self] in
                let bounds = DisplayGeometry.shared.bounds(display)
                let mask = display == 0 || bounds.isEmpty ? 0 : ScreenEdges.mask(of: bounds, among: displays())
                self?.queue.async {
                    guard let self = self, self.generation == session, self.lastScreenEdges != mask else { return }
                    self.lastScreenEdges = mask; self.peer?.send(.screenEdges, Data([mask]))
                }
            }
        }
        edgesTimer = timer; timer.resume()
    }
    private func stopScreenEdges() { edgesTimer?.cancel(); edgesTimer = nil; lastScreenEdges = nil }
    private func desktopControl(_ message: DesktopControlMessage, reply: @escaping (Wire.Kind, Data) -> Void) throws {
        guard [.begin, .beginGlobal, .end, .heartbeat].contains(message.action) else { throw AireError("Control de escritorio inesperado.") }
        if message.action == .end { if desktopToken == message.token { endDesktopControl() }; return }
        if message.action == .heartbeat, desktopToken != message.token {
            reply(.desktopControl, DesktopControlMessage(action: .rejected, token: message.token).serialize()); return
        }
        guard mouseSharing, desktopPermission(), !adjusting, !rebuilding, pointer.displayID != 0 else {
            if desktopToken == message.token { endDesktopControl() }
            reply(.desktopControl, DesktopControlMessage(action: .rejected, token: message.token).serialize()); return
        }
        if message.action == .begin || message.action == .beginGlobal {
            endDesktopControl()
            guard DesktopInputOwnership.shared.acquire(desktopOwner) else {
                reply(.desktopControl, DesktopControlMessage(action: .rejected, token: message.token).serialize()); return
            }
            desktopToken = message.token
            if message.action == .beginGlobal { pointer.globalMode = true } else { pointer.desktopDisplayID = CGMainDisplayID() }
        }
        desktopExpiry?.cancel()
        let lease = DispatchWorkItem { [weak self] in
            guard let self = self, self.desktopToken == message.token else { return }
            self.endDesktopControl()
            reply(.desktopControl, DesktopControlMessage(action: .rejected, token: message.token).serialize())
        }
        desktopExpiry = lease; queue.asyncAfter(deadline: .now()+3, execute: lease)
        let b = DisplayGeometry.shared.bounds(pointer.globalMode ? pointer.displayID : CGMainDisplayID())
        reply(.desktopControl, DesktopControlMessage(action: .accepted, token: message.token, width: UInt32(b.width), height: UInt32(b.height)).serialize())
    }
    private func allowedPointer(_ message: PointerMessage) -> PointerMessage {
        guard !keyboardSharing else { return message }
        return PointerMessage(action: message.action, x: message.x, y: message.y, delta: message.delta, clicks: message.clicks, deltaX: message.deltaX, flags: 0)
    }
    private var mouseSharing = true
    private var keyboardSharing = true
    func setInputSharing(mouse: Bool, keyboard: Bool) {
        queue.async {
            self.mouseSharing = mouse; self.keyboardSharing = keyboard
            if !mouse {
                if self.desktopToken != nil { self.endDesktopControl() }
                else { self.pointer.releaseButtons() }
            }
            if !keyboard { self.keyboard.releaseKeys() }
        }
    }
    private func receiveInput(_ kind: Wire.Kind, _ data: Data, reply: @escaping (Wire.Kind, Data) -> Void) throws {
        if kind == .desktopControl { try desktopControl(DesktopControlMessage(data), reply: reply) }
        else if kind == .desktopPointer || kind == .desktopKeyboard {
            var reader = Reader(data); let token = try reader.u64(); let body = try reader.rest()
            if kind == .desktopPointer {
                let message = try PointerMessage(body)
                if mouseSharing, desktopToken == token, !adjusting, !rebuilding {
                    pointer.receive(allowedPointer(message))
                    if message.action == .moveBy { followGlobalCursor(reply: reply) }
                }
            } else {
                let message = try KeyboardMessage(body)
                if keyboardSharing, desktopToken == token { keyboard.receive(message) }
            }
        } else if kind == .keyboard {
            let message = try KeyboardMessage(data)
            if keyboardSharing, desktopToken == nil, pointer.displayID != 0 { keyboard.receive(message) }
        } else if kind == .pointer {
            let message = try PointerMessage(data)
            if mouseSharing, desktopToken == nil, !adjusting, !rebuilding { pointer.receive(allowedPointer(message)) }
        } else { throw AireError("Entrada inesperada.") }
    }
    var screenPermission: () -> Bool = { ScreenCaptureAccess.permitted() }
    private let cursorChannel = CursorChannel()
    let streamActivity = StreamActivity()
    private var inputDelivery: OrderedInputDelivery?
    // Cursor and input use a separate encrypted socket without video decoding.
    var dedicatedCursorEnabled = true
    private var fastInputUsed = false
    private var advertisedService: NWListener.Service?
    private var pairingConfiguration: (key: String, service: String)?
    var videoFlightLimit = 2
    var cursorLocation: () -> CGPoint = { CGEvent(source: nil)?.location ?? CGPoint(x: -100000, y: -100000) }
    private var virtual: ADVirtualScreen?
    // Display creation/retirement may wait on macOS. Keep it off both the UI
    // thread and the encrypted video/input queues, and serialize its lifetime.
    private let displayQueue = DispatchQueue(label: "PrisonDisplay.displays", qos: .userInitiated)
    var graphicsLoadReader: () -> Double? = GraphicsLoadMonitor.systemLoad
    private lazy var graphicsMonitor = GraphicsLoadMonitor(reader: { [weak self] in self?.graphicsLoadReader() })
    private var graphicsEpoch = UUID()
    private var active = false
    private var authenticated = false
    private var encoding = 0
    private var encoderWarmed = false
    private var encoderDrainRequested = false
    private var latest = LatestFrame<(CVPixelBuffer, UInt64)>()
    private var quality = AdaptiveQuality(ceiling: 12_000_000)
    private var window = VideoWindow()
    var compatibilityEncoderEnabled: Bool = {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return system.majorVersion == 10 && system.minorVersion == 13
    }()
    private var requestedOptions: StreamOptions?
    var onOptionsApplied: ((StreamOptions) -> Void)?
    private var appliedOptions: StreamOptions?
    private var adjusting = false
    private var rebuilding = false
    private var lastSequence: UInt64 = 0
    private var generation = UUID()
    private var frames = 0
    private var videoBytes = 0
    private var roundTripTotal = 0.0
    private var metricStart = monotonicNS()
    private var pendingCaptureStops = 0
    private var captureRecoveries: [UInt64] = []
    private var captureStopping: Bool { pendingCaptureStops > 0 }
    func start(key: String, options: StreamOptions, rememberedService: String? = nil) throws {
        guard screenPermission() else { throw AireError("Activa PRISON DISPLAY en Grabación de pantalla y del audio del sistema (bloque superior de Ajustes) y vuelve a abrir la app. Solo audio no permite compartir la pantalla.") }
        let p = try networkParameters(key: key)
        let listener = try NWListener(using: p, on: .any)
        let serviceName = rememberedService ?? ("AireDisplay-" + UUID().uuidString)
        listener.service = NWListener.Service(name: serviceName, type: Wire.service)
        
        queue.async {
            self.window = VideoWindow(limit: self.dedicatedCursorEnabled ? 1 : self.videoFlightLimit)
            self.captureRecoveries.removeAll()
            self.requestedOptions = options; self.appliedOptions = nil; self.adjusting = false; self.rebuilding = false; self.lastSequence = 0
            self.active = true; self.authenticated = false; self.generation = UUID(); self.listener = listener; self.setPhase(.connecting)
            self.advertisedService = listener.service; self.fastInputUsed = false
            self.pairingConfiguration = (key, serviceName)
            listener.stateUpdateHandler = { [weak self] state in
                guard let self = self, self.active, self.listener === listener else { return }
                if case .ready = state {
                    guard let port = listener.port?.rawValue else { return }
                    do {
                        self.pairing.onConfirm = self.onConfirm; self.pairing.onStatus = self.onStatus
                        // The authenticated stream hello supplies the peer name on every reconnect.
                        self.pairing.onPeerConnected = nil
                        self.pairing.onRequest = { [weak self] waiting in
                            guard let self = self, self.active, !self.authenticated else { return }
                            self.setPhase(waiting ? .connecting : .available)
                        }
                        try self.pairing.start(streamPort: port, streamKey: key, serviceName: serviceName, displayLabel: self.discoveryLabel)
                        let host = localConnectionHostname()
                        self.onLink?(try ConnectionLink(host: host, port: port, key: key, serviceName: serviceName))
                        self.setPhase(.available)
                        self.onStatus?("Disponible para conectar. En el otro Mac, elige Recibir pantalla y selecciona este equipo.")
                    } catch { self.stopOnQueue("\(error)") }
                }
                if case .failed(let error) = state { self.stopOnQueue("No se pudo escuchar: \(error)") }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self = self, self.active, self.listener === listener, self.peer == nil else { connection.cancel(); return }
                let peer = Peer(connection, queue: self.queue); self.peer = peer
                let updates = UpdateSession(send: { [weak peer] kind, data in peer?.send(kind, data) }, status: { [weak self] in self?.onStatus?($0) })
                peer.onReady = { peer.send(.hello, Wire.hello(role: "sender")) }
                peer.onPacket = { [weak self, weak peer] kind, data in
                    guard let self = self, let peer = peer, self.peer === peer else { return }
                    do {
                        if UpdateSession.kinds.contains(kind) { try updates.handle(kind, data); return }
                        if kind == .hello {
                            guard !self.authenticated else { throw AireError("Saludo duplicado.") }
                            guard try acceptHello(data, expected: "receiver", updates: updates) else { return }; self.onPeerConnected?(try Wire.peerName(data)); self.authenticated = true; self.streamActivity.start(); self.pairing.stop()
                            self.listener?.service = nil
                            let session = self.generation
                            if self.dedicatedCursorEnabled {
                                self.cursorChannel.onReady = { [weak self] in self?.queue.async {
                                    guard let self = self, self.generation == session, self.authenticated else { return }
                                    self.window.setLimit(self.videoFlightLimit); self.encodeLatest()
                                } }
                                let delivery = OrderedInputDelivery(queue: self.queue, receive: { [weak self] kind, data in
                                    guard let self = self, self.generation == session, self.authenticated else { return }
                                    do {
                                        self.fastInputUsed = true
                                        try self.receiveInput(kind, data, reply: { [weak self] in self?.cursorChannel.sendInput($0, $1) })
                                    } catch { self.peer?.end("\(error)") }
                                }, overflow: { [weak self] in
                                    guard let self = self, self.generation == session, self.authenticated else { return }
                                    self.peer?.end("Demasiados eventos de entrada pendientes. Reconectando…")
                                })
                                self.inputDelivery = delivery
                                self.cursorChannel.onInput = { [weak delivery] in delivery?.submit($0, $1) }
                                self.cursorChannel.onUnavailable = { [weak self] _ in self?.queue.async {
                                    guard let self = self, self.generation == session else { return }
                                    if self.fastInputUsed || (self.encoder?.inputCapacity ?? 1) > 1 { self.peer?.end("El canal de ratón y teclado se interrumpió. Reconectando…") }
                                    else { self.window.setLimit(1) }
                                } }
                                try? self.cursorChannel.startServer(host: localConnectionHostname()) { [weak self] offer in self?.queue.async {
                                    guard let self = self, self.active, self.authenticated, self.generation == session else { return }
                                    self.peer?.send(.cursorOffer, offer.data)
                                } }
                            }
                            if !self.captureStopping { self.beginCapture(self.requestedOptions ?? options) }
                        } else if kind == .brightnessCommand || kind == .brightnessResult || kind == .correctionShare {
                            guard self.authenticated, data.count <= 1024 else { throw AireError("Ajuste de brillo no autorizado o inválido.") }
                            self.onBrightnessPacket?(kind, data)
                        } else if kind == .ack, self.authenticated {
                            var r = Reader(data); let seq = try r.u64(); let sent = try r.u64()
                            let decodedNS = try r.u64()
                            guard data.count == 24, sent <= monotonicNS() else { throw AireError("Confirmación de vídeo inválida.") }
                            let transportNS = try self.window.acknowledge(sequence: seq, timestamp: sent)
                            let roundTrip = Double(monotonicNS() - sent) / 1e6
                            self.onFrameRoundTrip?(roundTrip)
                            if let rate = self.quality.observe(roundTripMS: Double(transportNS)/1e6, now: monotonicNS()) { try self.encoder?.updateBitrate(rate) }
                            self.encodeLatest()
                            self.applyWhenDrained()
                            self.frames += 1; self.roundTripTotal += roundTrip
                            let now = monotonicNS(); let elapsed = Double(now - self.metricStart) / 1e9
                            if elapsed >= 1 {
                                let rtt = self.roundTripTotal / Double(self.frames)
                                self.onMetrics?(String(format: "%d × %d · %.0f FPS · ida/vuelta %.1f ms · decod. %.1f ms · vídeo %.1f Mb/s · objetivo %.1f / %d Mb/s", (self.appliedOptions ?? options).width, (self.appliedOptions ?? options).height, Double(self.frames) / elapsed, rtt, Double(decodedNS) / 1e6, Double(self.videoBytes) * 8 / elapsed / 1e6, Double(self.quality.bitrate) / 1e6, self.quality.ceiling / 1_000_000))
                                self.frames = 0; self.videoBytes = 0; self.roundTripTotal = 0; self.metricStart = now
                            }
                        } else if kind == .presented, self.authenticated {
                            var r = Reader(data); let sequence = try r.u64()
                            guard data.count == 8, sequence > 0, sequence <= self.lastSequence else { throw AireError("Confirmación del visor inválida.") }
                            // A delayed presentation from the retired capture must not
                            // confirm settings whose first image has not arrived yet.
                            if sequence > self.captureSequenceFloor {
                                self.presentedSequence = sequence; self.confirmPresentedImage()
                            }
                        } else if [.pointer, .keyboard, .desktopControl, .desktopPointer, .desktopKeyboard].contains(kind), self.authenticated {
                            try self.receiveInput(kind, data, reply: { [weak peer] in peer?.send($0, $1) })
                        } else if kind == .clipboard, self.authenticated {
                            _ = try ClipboardPayload(data); self.onClipboard?(data)
                        } else if kind == .failure { throw AireError(String(data: data, encoding: .utf8) ?? "Error del receptor.") }
                        else { throw AireError("Mensaje inesperado.") }
                    } catch { peer.end("\(error)") }
                }
                peer.onEnd = { [weak self, weak peer] reason in
                    guard let self = self, let peer = peer, self.peer === peer else { return }
                    if self.authenticated { self.suspendConnection(reason) }
                    else { self.peer = nil; self.setPhase(.available); self.onStatus?("Conexión rechazada. Esperando una conexión autorizada.") }
                }
                peer.start()
            }
            self.onListenerPrepared?(listener)
            listener.start(queue: self.queue)
        }
    }
    func update(options: StreamOptions) {
        queue.async {
            self.requestedOptions = options
            guard self.active, self.authenticated else { return }
            if !self.adjusting, !self.rebuilding, let applied = self.appliedOptions,
               applied.sameCapture(as: options), let encoder = self.encoder {
                do {
                    self.quality.reconfigure(ceiling: options.bitrate)
                    try encoder.updateBitrate(self.quality.bitrate)
                    encoder.updateQualityLimit(options.maxFrameQP)
                    self.appliedOptions = options
                    self.onOptionsApplied?(options)
                    self.onStatus?("Calidad actualizada. La conexión sigue activa.")
                } catch { self.failSession("\(error)") }
                return
            }
            self.latest.clear()
            self.pointer.releaseButtons()
            self.adjusting = true
            self.setPhase(.applying)
            self.onStatus?("Aplicando ajustes…")
            self.applyWhenDrained()
        }
    }
    private func encodeLatest() {
        defer { drainIdleEncoder() }
        #if arch(x86_64)
        // Enable at the first free input slot. Waiting for both slots to be
        // empty prevented the switch during a continuous stream: one image was
        // always awaiting its ACK. encodeLatest still reserves every slot.
        if encoding == 0, cursorChannel.isReady, window.hasRoom {
            encoder?.enablePipelining()
        }
        #endif
        guard active, authenticated, !adjusting, !rebuilding, window.availableSlots > encoding, encoding < (encoder?.inputCapacity ?? 1),
              let (pixel, timestamp) = latest.take() else { return }
        encoding += 1; encoder?.encode(pixel, capturedAt: timestamp)
        if !encoderWarmed, let encoder = encoder, encoder.inputCapacity > 1, window.availableSlots > encoding {
            encoderWarmed = true; encoding += 1; encoder.encode(pixel, capturedAt: timestamp)
        }
    }
    private func drainIdleEncoder() {
        if let encoder = encoder, encoder.inputCapacity > 1, encoding > 0, window.isEmpty, !latest.hasValue {
            let session = generation
            let submitted = encoder.lastSubmittedSequence
            // Damage-based capture can become idle with the last image still
            // buffered by Intel. Finish it after a bounded idle interval; when
            // images keep arriving, the next input preserves inter-frame coding.
            queue.asyncAfter(deadline: .now()+0.1) { [weak self, weak encoder] in
                guard let self = self, let encoder = encoder, self.active,
                      self.generation == session, self.encoder === encoder,
                      self.encoding > 0, self.window.isEmpty, !self.latest.hasValue,
                      encoder.lastSubmittedSequence == submitted else { return }
                encoder.drain()
            }
        }
    }
    private func applyWhenDrained() {
        if adjusting, encoding > 0, !encoderDrainRequested { encoderDrainRequested = true; encoder?.drain() }
        guard active, authenticated, adjusting, !rebuilding, encoding == 0, window.isEmpty,
              let options = requestedOptions else { return }
        rebuilding = true
        let token = generation
        let previous = capture; capture = nil
        previous?.onPixel = nil; previous?.onError = nil; previous?.onRecoverableError = nil
        let resume = { [weak self] in
            guard let self = self else { return }
            self.queue.async {
                guard self.active, self.generation == token else { return }
                self.encoder?.onFrame = nil; self.encoder?.onError = nil
                self.encoder?.stop(); self.encoder = nil
                self.beginCapture(self.requestedOptions ?? options)
            }
        }
        if let previous = previous { previous.stop(completion: resume) } else { resume() }
    }
    private func beginCapture(_ options: StreamOptions) {
        let token = generation
        rebuilding = true; imageConfirmed = false; captureSequenceFloor = lastSequence; presentedSequence = 0
        setPhase(adjusting ? .applying : .preparing)
        let existingVirtual = virtual
        let previousOptions = appliedOptions
        onMetrics?(""); onStatus?("Conectado. Preparando la pantalla…")
        displayQueue.async {
            // Register before reconfiguration, outside the cursor hot path.
            _ = DisplayGeometry.shared
            let v = existingVirtual ?? ADVirtualScreen(); v.screenSlot = UInt(self.screenSlot); var display = CGMainDisplayID()
            if options.extend {
                var message: NSString?
                let sizeChanged = previousOptions?.width != options.width || previousOptions?.height != options.height
                let ready = v.displayID == 0 ? v.createWidth(UInt(options.width), height: UInt(options.height), error: &message) : (!sizeChanged || v.resizeWidth(UInt(options.width), height: UInt(options.height), error: &message))
                guard ready else {
                    self.queue.async { if self.generation == token { self.stopOnQueue(message as String? ?? "No se pudo crear la pantalla.") } }; return
                }
                display = v.displayID
            } else { v.destroy() }
            if display != 0 { _ = DisplayGeometry.shared.refresh(display) }
            self.queue.async {
                guard self.active, self.generation == token else { self.displayQueue.async { if existingVirtual == nil { v.destroy() } }; return }
                do {
                    self.virtual = options.extend ? v : nil
                    if options.extend {
                        let epoch = self.graphicsEpoch
                        let retirementQueue = self.displayQueue
                        self.graphicsMonitor.start { [weak self] in
                            // The input queue can itself be waiting on the
                            // display server. Retire our helper independently.
                            retirementQueue.async { v.destroy() }
                            self?.queue.async {
                                guard let self = self, self.active, self.graphicsEpoch == epoch, self.virtual != nil else { return }
                                self.failSession("macOS está saturando el sistema de color. La extensión se ha detenido para proteger el Mac. Espera a que se recupere; puedes usar Duplicar pantalla.")
                            }
                        }
                    } else { self.graphicsEpoch = UUID(); self.graphicsMonitor.stop() }
                    self.endDesktopControl(); self.pointer.displayID = display
                    self.appliedOptions = options
                    self.peer?.send(.cursorMode, Data([options.nativeCursor ? 1 : 0]))
                    self.startScreenEdges()
                    self.startCursor()
                    self.quality = AdaptiveQuality(ceiling: options.bitrate)
                    self.latest.clear()
                    let encoder: H264Encoder
                    func makeEncoder(compatible: Bool) throws -> H264Encoder {
                        try H264Encoder(width: options.videoWidth, height: options.videoHeight, fps: options.fps, bitrate: self.quality.bitrate, startingSequence: self.lastSequence, maxFrameQP: options.maxFrameQP, pipelined: self.window.availableSlots >= 2, compatibilityLowLatency: compatible)
                    }
                    if self.compatibilityEncoderEnabled {
                        do { encoder = try makeEncoder(compatible: true) }
                        catch { encoder = try makeEncoder(compatible: false) }
                    } else { encoder = try makeEncoder(compatible: false) }
                    self.encoder = encoder; self.encoderWarmed = false; self.encoderDrainRequested = false
                    encoder.onFrame = { [weak self] data in
                        self?.queue.async {
                            guard let self = self, self.active, self.generation == token else { return }
                            self.encoding = max(0, self.encoding-1)
                            do {
                                // The encoder produced and validated this frame; avoid re-parsing
                                // it on the queue that also handles input and acknowledgements.
                                let frame = try VideoFrame.header(data)
                                try self.window.sent(sequence: frame.sequence, timestamp: frame.timestamp)
                                self.lastSequence = frame.sequence
                                self.videoBytes += data.count
                                self.peer?.send(.video, data)
                                self.encodeLatest()
                            }
                            catch { self.stopOnQueue("\(error)") }
                        }
                    }
                    encoder.onDropped = { [weak self] in self?.queue.async {
                        guard let self = self, self.active, self.generation == token else { return }
                        self.encoding = max(0, self.encoding-1); self.encodeLatest(); self.applyWhenDrained()
                    }}
                    encoder.onError = { [weak self] error in self?.queue.async { if self?.generation == token { self?.failSession(error) } } }
                    let capture = Capture(); capture.showsCursor = options.nativeCursor; self.capture = capture; self.window.reset(); self.encoding = 0
                    self.frames = 0; self.videoBytes = 0; self.roundTripTotal = 0; self.metricStart = monotonicNS()
                    capture.onPixel = { [weak self, weak capture] pixel in
                        guard let self = self, let capture = capture, self.active, self.capture === capture, self.generation == token else { return }
                        // A damage-based stream can deliver its only image
                        // before start's completion reaches the engine queue.
                        // Retain that image while preparing; encoding remains
                        // blocked until the selected capture is ready.
                        self.latest.offer((pixel, monotonicNS())); self.encodeLatest()
                    }
                    capture.onStatus = { [weak self] status in if self?.generation == token { self?.onStatus?(status) } }
                    capture.onRecoverableError = { [weak self] reason in self?.queue.async {
                        guard let self = self, self.generation == token, self.active, self.authenticated, !self.rebuilding else { return }
                        let now = monotonicNS()
                        self.captureRecoveries = self.captureRecoveries.filter { now - $0 < 30_000_000_000 }
                        guard self.captureRecoveries.count < 3 else { self.suspendConnection("macOS no consigue mantener disponible la pantalla. Se retomará cuando esté disponible."); return }
                        self.captureRecoveries.append(now)
                        self.pointer.releaseButtons(); self.keyboard.releaseKeys(); self.latest.clear()
                        self.adjusting = true; self.onStatus?("La pantalla dejó de estar disponible. Recuperando captura…")
                        self.applyWhenDrained()
                    } }
                    capture.onError = { [weak self] error in self?.queue.async { if self?.generation == token { self?.failSession(error) } } }
                    capture.start(displayID: display, width: options.videoWidth, height: options.videoHeight, fps: options.fps, queue: self.queue) { [weak self, weak capture] error in
                        self?.queue.async {
                            guard let self = self, let capture = capture, self.active, self.capture === capture, self.generation == token else { return }
                            if let error = error {
                                if capture.startWasTransient { self.suspendConnection(error) }
                                else { self.failSession(error) }
                            }
                            else {
                                self.rebuilding = false
                                self.adjusting = self.requestedOptions != options
                                self.encodeLatest()
                                if self.adjusting { self.applyWhenDrained() }
                                self.onSessionActive?()
                                if !self.adjusting { self.onOptionsApplied?(options) }
                                if !self.imageConfirmed { self.onStatus?("Captura preparada. Esperando la primera imagen en el otro Mac…") }; self.confirmPresentedImage() }
                        }
                    }
                } catch { self.stopOnQueue("\(error)") }
            }
        }
    }
    func reportStartFailure(_ reason: String) { queue.async { self.stopOnQueue(reason) } }
    func releasePointerBeforeExit() {
        let finished = DispatchSemaphore(value: 0)
        queue.async { self.endDesktopControl(); self.pointer.releaseButtons(); self.keyboard.releaseKeys(); finished.signal() }
        _ = finished.wait(timeout: .now()+0.25)
    }
    private func startCursor() {
        let embedded = appliedOptions?.nativeCursor ?? false
        let displayID = pointer.displayID
        let permission = CursorPermission(read: pointer.trusted)
        let session = generation
        let location = cursorLocation
        let sampleCursor: () -> Data = {
            let point = location()
            // Reconfiguration notifications invalidate the cached global origin.
            let normalized = PointerMessage.normalized(point, in: DisplayGeometry.shared.bounds(displayID))
            var body = Data([normalized == nil || embedded ? 0 : 1, permission.value() ? 1 : 0])
            body.append(PointerMessage(action: .move, x: Double(normalized?.x ?? 0), y: Double(normalized?.y ?? 0)).serialize())
            return body
        }
        cursorChannel.sample(sampleCursor, fallback: { [weak self] _, complete in
            guard let self = self else { complete(); return }
            self.queue.async {
                guard self.active, self.authenticated, !self.adjusting, !self.rebuilding, self.generation == session, let peer = self.peer else { complete(); return }
                peer.sendCursor(sampleCursor, completion: complete)
            }
        })
    }
    private func suspendConnection(_ reason: String) {
        streamActivity.stop(); stopScreenEdges()
        inputDelivery?.cancel(); inputDelivery = nil
        generation = UUID(); authenticated = false; fastInputUsed = false
        listener?.service = advertisedService
        if let config = pairingConfiguration, let port = listener?.port?.rawValue {
            try? pairing.start(streamPort: port, streamKey: config.key, serviceName: config.service, displayLabel: discoveryLabel)
        }
        endDesktopControl(); cursorChannel.stop(); pointer.releaseButtons(); keyboard.releaseKeys(); pointer.displayID = 0
        let oldPeer = peer; peer = nil; oldPeer?.onEnd = nil; oldPeer?.end()
        latest.clear(); window.reset(); encoding = 0; adjusting = false; rebuilding = false
        encoder?.onFrame = nil; encoder?.onError = nil; encoder?.stop(); encoder = nil
        let oldCapture = capture; capture = nil
        oldCapture?.onPixel = nil; oldCapture?.onError = nil; oldCapture?.onRecoverableError = nil
        if let oldCapture = oldCapture {
            pendingCaptureStops += 1
            oldCapture.stop { [weak self] in
            self?.queue.async {
                guard let self = self else { return }
                self.pendingCaptureStops -= 1
                self.resumeAfterCaptureStop()
            }
        }}
        // Preserve the authenticated session listener and virtual display during a cut.
        // A remembered sender restores this listener identity after relaunch.
        imageConfirmed = false; setPhase(.reconnecting)
        onMetrics?(""); onStatus?("Conexión interrumpida. \(reason) Esperando reconexión del otro Mac…")
    }
    private func resumeAfterCaptureStop() {
        if pendingCaptureStops == 0, active, authenticated, !rebuilding, let options = requestedOptions { beginCapture(options) }
    }
    private func failSession(_ reason: String) {
        guard let peer = peer else { stopOnQueue(reason); return }
        let token = generation
        peer.send(.failure, Data(reason.prefix(512).utf8)) { [weak self] in
            guard let self = self, self.generation == token else { return }; self.stopOnQueue(reason)
        }
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in if self?.generation == token { self?.stopOnQueue(reason) } }
    }
    func stop() { queue.async { self.stopOnQueue("Detenido.", phase: .idle) } }
    private func stopOnQueue(_ reason: String, phase: StreamPhase = .failed) {
        setPhase(phase)
        streamActivity.stop(); stopScreenEdges()
        inputDelivery?.cancel(); inputDelivery = nil
        graphicsEpoch = UUID(); graphicsMonitor.stop()
        endDesktopControl(); cursorChannel.stop(); pointer.releaseButtons(); keyboard.releaseKeys(); pointer.displayID = 0
        active = false; generation = UUID(); authenticated = false; window.reset(); latest.clear(); encoding = 0; adjusting = false; rebuilding = false; appliedOptions = nil; requestedOptions = nil
        pairing.stop(); onLink?(nil)
        pairingConfiguration = nil
        listener?.newConnectionHandler = nil; listener?.stateUpdateHandler = nil; listener?.cancel(); listener = nil
        let oldPeer = peer; peer = nil; oldPeer?.onEnd = nil; oldPeer?.end()
        encoder?.onFrame = nil; encoder?.onError = nil; encoder?.stop(); encoder = nil
        let oldCapture = capture; capture = nil; let oldVirtual = virtual; virtual = nil
        // Retire the display even if ScreenCaptureKit never answers stopCapture.
        // This object is not reused by a new session; destroy is idempotent.
        if let oldVirtual = oldVirtual { displayQueue.asyncAfter(deadline: .now()+2) { oldVirtual.destroy() } }
        if let c = oldCapture {
            let cleanupQueue = displayQueue
            pendingCaptureStops += 1
            c.onPixel = nil; c.onError = nil; c.onRecoverableError = nil
            c.stop { [weak self] in cleanupQueue.async {
                oldVirtual?.destroy()
                self?.queue.async { self?.pendingCaptureStops -= 1; self?.resumeAfterCaptureStop() }
            } }
        }
        else { displayQueue.async { oldVirtual?.destroy() } }
        onMetrics?(""); onStatus?(reason)
    }
}
#endif
#if !SENDER || UNIFIED
final class ReceiverEngine {
    var onPeerConnected: ((String) -> Void)?
    // Brightness uses the existing authenticated connection, never a public service.
    var onBrightnessPacket: ((Wire.Kind, Data) -> Void)?
    var onFullscreenRequest: (() -> Void)?
    func sendBrightness(_ kind: Wire.Kind, _ data: Data) {
        guard kind == .brightnessCommand || kind == .brightnessResult || kind == .correctionShare, data.count <= 1024 else { return }
        queue.async { [weak self] in
            guard let self = self, self.hello else { return }
            self.peer?.send(kind, data)
        }
    }
    func requestFullscreen() {
        queue.async { [weak self] in
            guard let self = self, self.hello else { return }
            self.peer?.send(.fullscreenCommand)
        }
    }

    let queue = DispatchQueue(label: "AireDisplay.receiver", qos: .userInteractive)
    let streamActivity = StreamActivity()
    var onStatus: ((String) -> Void)?
    var onPhase: ((StreamPhase) -> Void)?
    private(set) var phase = StreamPhase.idle
    private func setPhase(_ value: StreamPhase) {
        guard phase != value else { return }; phase = value; onPhase?(value)
    }
    var onSessionActive: (() -> Void)?
    private var sessionReported = false
    var onMetrics: ((String) -> Void)?
    var onPixel: ((CVPixelBuffer, @escaping (PresentationResult) -> Void) -> Void)?
    private var presentationEpoch: UInt64 = 0
    private var presentationReported = false
    var onClear: (() -> Void)?
    private var peer: Peer?
    private var decoder = H264Decoder()
    private let decodeQueue = DispatchQueue(label: "PrisonDisplay.decode", qos: .userInteractive)
    private var pendingDecodes = 0
    var beforeDecode: (() -> Void)?
    private var hello = false
    private var sequence: UInt64 = 0
    private var generation = UUID()
    private var frames = 0
    private var metricStart = monotonicNS()
    private let cursorChannel = CursorChannel()
    private let cursorDelivery = CursorDeliveryGate()
    var onCursorMode: ((Bool) -> Void)?
    var onScreenEdges: ((UInt8) -> Void)?
    var onClipboard: ((Data) -> Void)?
    func sendClipboard(_ data: Data) { queue.async { if self.hello { self.peer?.send(.clipboard, data) } } }
    var onCursor: ((Double, Double, Bool, Bool) -> Void)?
    private var desktopInputToken: UInt64?
    private var requestedDesktopToken: UInt64?
    private var inputOnCursor: Bool?
    private var pendingInteractive: [(Wire.Kind, Data)] = []
    private var inputRouteTimeout: DispatchWorkItem?
    private let inputRouteGrace: TimeInterval = 0.12
    var onInteractiveReady: (() -> Void)?
    var onInteractiveStateChanged: ((Bool) -> Void)?
    var onInteractivePending: ((Bool) -> Void)?
    var onNetworkReady: ((NWPath?) -> Void)?
    private func sendInteractive(_ kind: Wire.Kind, _ body: Data) {
        if inputOnCursor == nil {
            if cursorChannel.isReady {
                chooseInteractiveRoute(fast: true)
            } else {
                pendingInteractive.append((kind, body))
                onInteractivePending?(true)
                if pendingInteractive.count == 1 {
                    let token = generation
                    let work = DispatchWorkItem { [weak self] in
                        guard let self = self, self.generation == token, self.inputOnCursor == nil else { return }
                        self.chooseInteractiveRoute(fast: self.cursorChannel.isReady)
                    }
                    inputRouteTimeout = work
                    queue.asyncAfter(deadline: .now() + inputRouteGrace, execute: work)
                } else if pendingInteractive.count >= 256 {
                    chooseInteractiveRoute(fast: false)
                }
                return
            }
        }
        sendInteractiveOnSelectedRoute(kind, body)
    }
    private func chooseInteractiveRoute(fast: Bool) {
        guard inputOnCursor == nil else { return }
        inputOnCursor = fast
        inputRouteTimeout?.cancel(); inputRouteTimeout = nil
        onInteractivePending?(false); onInteractiveStateChanged?(fast)
        let buffered = pendingInteractive; pendingInteractive.removeAll(keepingCapacity: true)
        for (kind, body) in buffered { sendInteractiveOnSelectedRoute(kind, body) }
    }
    private func sendInteractiveOnSelectedRoute(_ kind: Wire.Kind, _ body: Data) {
        if inputOnCursor == true { cursorChannel.sendInput(kind, body) }
        else { peer?.send(kind, body) }
    }
    private func sendInput(_ kind: Wire.Kind, _ body: Data) {
        guard peer != nil else { return }
        if let token = desktopInputToken {
            var tagged = Data(); tagged.u64(token); tagged.append(body)
            sendInteractive(kind == .pointer ? .desktopPointer : .desktopKeyboard, tagged)
        } else { sendInteractive(kind, body) }
    }
    var onDesktopControl: ((DesktopControlMessage) -> Void)?
    var onConnection: ((Bool) -> Void)?
    var onSearchNeeded: (() -> Void)?
    func sendDesktopControl(_ message: DesktopControlMessage) {
        queue.async {
            guard self.hello, self.peer != nil else { return }
            if let recent = self.pendingPointer { self.pendingPointer = nil; self.sendInput(.pointer, recent.serialize()) }
            if message.action == .begin || message.action == .beginGlobal { self.requestedDesktopToken = message.token }
            self.sendInteractive(.desktopControl, message.serialize())
            if message.action == .end, self.requestedDesktopToken == message.token { self.requestedDesktopToken = nil; self.desktopInputToken = nil }
        }
    }
    private func receiveDesktopControl(_ data: Data) throws {
        let message = try DesktopControlMessage(data)
        guard [.accepted, .rejected, .returned].contains(message.action) else { throw AireError("Control de escritorio inesperado.") }
        if message.action == .accepted {
            guard requestedDesktopToken == message.token else {
                sendInteractive(.desktopControl, DesktopControlMessage(action: .end, token: message.token).serialize()); return
            }
            desktopInputToken = message.token
        } else if requestedDesktopToken == message.token { desktopInputToken = nil; requestedDesktopToken = nil }
        onDesktopControl?(message)
    }
    private var pendingPointer: PointerMessage?
    private var pointerScheduled = false
    // Diagnostic A/B seam; production sends immediately.
    var pointerDelayMS = 0
    func sendKeyboard(_ message: KeyboardMessage) { queue.async { if self.hello { self.sendInput(.keyboard, message.serialize()) } } }
    func sendPointer(_ message: PointerMessage) {
        queue.async {
            guard self.hello, self.peer != nil else { return }
            if message.action == .move && self.pointerDelayMS > 0 {
                self.pendingPointer = message
                guard !self.pointerScheduled else { return }
                self.pointerScheduled = true
                let token = self.generation
                self.queue.asyncAfter(deadline: .now() + .milliseconds(self.pointerDelayMS)) {
                    guard self.generation == token else { return }
                    self.pointerScheduled = false
                    if let recent = self.pendingPointer { self.pendingPointer = nil; self.sendInput(.pointer, recent.serialize()) }
                }
            } else {
                if let recent = self.pendingPointer { self.pendingPointer = nil; self.sendInput(.pointer, recent.serialize()) }
                self.sendInput(.pointer, message.serialize())
            }
        }
    }
    private let routeResolver = VideoRouteResolver()
    private var retry: DispatchWorkItem?
    private var retryAttempt = 0
    private var reconnectTarget: (NWEndpoint, String, NWEndpoint?)?
    private var sessionApproved = false
    var retryDelay: (Int) -> Double = { min(10, pow(2, Double(min($0, 4)))) }
    func beginPairing() { queue.async {
        self.retry?.cancel(); self.retry = nil; self.reconnectTarget = nil; self.sessionApproved = false
        self.stopOnQueue("Solicitando conexión al otro Mac…", phase: .connecting)
    } }
    func reportStartFailure(_ reason: String) { queue.async {
        self.retry?.cancel(); self.retry = nil; self.reconnectTarget = nil; self.sessionApproved = false
        self.stopOnQueue(reason, phase: .failed)
    } }
    func connect(endpoint: NWEndpoint, key: String, fallback: NWEndpoint? = nil, previouslyApproved: Bool = false) throws {
        _ = try networkParameters(key: key)
        queue.async {
            self.retry?.cancel(); self.retry = nil; self.retryAttempt = 0; self.sessionApproved = previouslyApproved
            self.reconnectTarget = (endpoint, key, fallback)
            self.resolveConnection(endpoint: endpoint, key: key, fallback: fallback)
        }
    }
    private func resolveConnection(endpoint: NWEndpoint, key: String, fallback: NWEndpoint?) {
            self.stopOnQueue("Buscando conexión en la red…", phase: .connecting)
            self.routeResolver.resolve(endpoint, queue: self.queue) { [weak self] selected in
                do {
                    if case .service = selected, !prefersSharedLAN(selected), let local = fallback {
                        // Bonjour can expose AWDL before the shared LAN appears.
                        // Try the authenticated hostname on the LAN before AWDL.
                        try self?.connectResolved(endpoint: local, key: key, fallback: selected)
                    } else { try self?.connectResolved(endpoint: selected, key: key, fallback: fallback) }
                }
                catch { self?.onStatus?("\(error)") }
            }
    }
    private func connectResolved(endpoint: NWEndpoint, key: String, fallback: NWEndpoint?, preferIPv4: Bool = true) throws {
        let params = try networkParameters(key: key)
        let restrictedIPv4 = configureStreamRoute(params, endpoint: endpoint, preferIPv4: preferIPv4)
        do {
            self.stopOnQueue("Conectando…", phase: .connecting)
            let token = UUID(); self.generation = token; self.cursorDelivery.reset(token)
            self.cursorChannel.onUnavailable = { [weak self] _ in
                self?.cursorDelivery.fallback(token)
                self?.queue.async {
                    guard let self = self, self.generation == token else { return }
                    if self.inputOnCursor == nil && !self.pendingInteractive.isEmpty { self.chooseInteractiveRoute(fast: false) }
                    self.onInteractiveStateChanged?(false)
                    if self.inputOnCursor == true { self.peer?.end("El canal de ratón y teclado se interrumpió. Reconectando…") }
                }
            }
            self.cursorChannel.onReady = { [weak self] in self?.queue.async {
                guard let self = self, self.generation == token else { return }
                if self.inputOnCursor == nil && !self.pendingInteractive.isEmpty { self.chooseInteractiveRoute(fast: true) }
                self.onInteractiveStateChanged?(self.inputOnCursor != false); self.onInteractiveReady?()
            } }
            self.cursorChannel.onInput = { [weak self] kind, data in self?.queue.async {
                guard let self = self, self.generation == token, self.hello, kind == .desktopControl else { return }
                do { try self.receiveDesktopControl(data) } catch { self.peer?.end("\(error)") }
            } }
            let peer = Peer(NWConnection(to: endpoint, using: params), queue: self.queue); self.peer = peer
            let updates = UpdateSession(send: { [weak peer] kind, data in peer?.send(kind, data) }, status: { [weak self] in self?.onStatus?($0) })
            peer.onReady = { [weak self] in self?.onNetworkReady?(peer.connection.currentPath); peer.send(.hello, Wire.hello(role: "receiver")) }
            peer.onPacket = { [weak self, weak peer] kind, data in
                guard let self = self, let peer = peer, self.peer === peer else { return }
                do {
                    if UpdateSession.kinds.contains(kind) { try updates.handle(kind, data); return }
                    if kind == .hello {
                        guard !self.hello else { throw AireError("Saludo duplicado.") }
                        guard try acceptHello(data, expected: "sender", updates: updates) else { return }; self.onPeerConnected?(try Wire.peerName(data)); self.hello = true; self.streamActivity.start(); self.sessionApproved = true
                        self.setPhase(.preparing); self.onConnection?(true); self.onStatus?("Conectado al otro Mac. Esperando imagen…")
                    } else if kind == .brightnessCommand || kind == .brightnessResult || kind == .correctionShare {
                            guard self.hello, data.count <= 1024 else { throw AireError("Ajuste de brillo no autorizado o inválido.") }
                            self.onBrightnessPacket?(kind, data)
                    } else if kind == .fullscreenCommand {
                        guard self.hello else { throw AireError("Orden de pantalla completa no autorizada.") }
                        try Wire.validateFullscreenCommand(data)
                        self.onFullscreenRequest?()
                        } else if kind == .clipboard, self.hello {
                        _ = try ClipboardPayload(data); self.onClipboard?(data)
                        } else if kind == .failure, self.hello {
                        guard data.count <= 2048, let reason = String(data: data, encoding: .utf8), !reason.isEmpty else { throw AireError("Error remoto inválido.") }
                        self.sessionApproved = false
                        throw AireError("El otro Mac: " + reason)
                    } else if kind == .desktopControl, self.hello {
                        try self.receiveDesktopControl(data)
                    } else if kind == .screenEdges, self.hello {
                        guard data.count == 1, data[0] <= 15 else { throw AireError("Bordes de pantalla inválidos.") }
                        self.onScreenEdges?(data[0])
                    } else if kind == .cursorMode, self.hello {
                        guard data.count == 1, data[0] <= 1 else { throw AireError("Modo de cursor inválido.") }
                        self.presentationEpoch &+= 1; self.presentationReported = false
                        self.setPhase(self.sessionReported ? .applying : .preparing)
                        self.onCursorMode?(data[0] == 1)
                    } else if kind == .cursorOffer, self.hello {
                        let offer = try CursorOffer(data)
                        // Failure of this optional channel leaves the authenticated video fallback.
                        try? self.cursorChannel.startClient(offer: offer, video: peer.connection) { [weak self] data in
                            guard let position = try? PointerMessage(Data(data.dropFirst(2))) else { return }
                            self?.cursorDelivery.deliver(token, dedicated: true) { self?.onCursor?(position.x, position.y, data[0] == 1, data[1] == 1) }
                        }
                    } else if kind == .cursor, self.hello {
                        guard data.count == PointerMessage.encodedSize + 2, data[0] <= 1, data[1] <= 1 else { throw AireError("Cursor inválido.") }
                        let position = try PointerMessage(Data(data.dropFirst(2)))
                        guard position.action == .move else { throw AireError("Cursor inválido.") }
                        self.cursorDelivery.deliver(token, dedicated: false) { self.onCursor?(position.x, position.y, data[0] == 1, data[1] == 1) }
                    } else if kind == .video, self.hello {
                        let frame = try VideoFrame(data)
                        guard frame.sequence > self.sequence else { throw AireError("Fotograma fuera de orden.") }
                        guard self.pendingDecodes < VideoWindow.capacity else { throw AireError("Demasiadas imágenes pendientes.") }
                        self.sequence = frame.sequence; self.pendingDecodes += 1
                        let decoder = self.decoder; let hook = self.beforeDecode; let renderEpoch = self.presentationEpoch
                        self.decodeQueue.async { [weak self, weak peer] in
                            var pixel: CVPixelBuffer?
                            decoder.onPixel = { pixel = $0 }
                            let start = monotonicNS()
                            do {
                                hook?(); try decoder.decode(frame)
                                let decodeTime = monotonicNS() - start
                                let hardware = decoder.hardware
                                guard let image = pixel else { throw AireError("El decodificador no produjo una imagen.") }
                                self?.queue.async {
                                    guard let self = self, self.generation == token, let peer = peer, self.peer === peer else { return }
                                    self.pendingDecodes -= 1
                                    guard let present = self.onPixel else { peer.end("Visor cerrado."); return }
                                    var ack = Data(); ack.u64(frame.sequence); ack.u64(frame.timestamp); ack.u64(decodeTime); peer.send(.ack, ack)
                                    present(image) { [weak self, weak peer] result in self?.queue.async {
                                        guard let self = self, self.generation == token, self.presentationEpoch == renderEpoch else { return }
                                        if case .failed(let error) = result { peer?.end(error); return }
                                        guard case .accepted = result else { return }
                                        if !self.presentationReported {
                                            self.presentationReported = true
                                            var report = Data(); report.u64(frame.sequence); peer?.send(.presented, report)
                                        }
                                        self.setPhase(.streaming)
                                        if !self.sessionReported {
                                            self.sessionReported = true; self.retryAttempt = 0
                                            self.onSessionActive?()
                                        }
                                    } }
                                    self.frames += 1
                                    let elapsed = Double(monotonicNS() - self.metricStart) / 1e9
                                    if elapsed >= 1 {
                                        let hw = hardware ? "hardware" : "software"
                                        self.onMetrics?(String(format: "%d × %d · %.0f FPS · H.264 %@ · decod. %.1f ms · v%@", CVPixelBufferGetWidth(image), CVPixelBufferGetHeight(image), Double(self.frames) / elapsed, hw, Double(decodeTime) / 1e6, AppVersion.current))
                                        self.frames = 0; self.metricStart = monotonicNS()
                                        self.onStatus?("Recibiendo la pantalla del Mac que envía.")
                                    }
                                }
                            } catch { self?.queue.async { if self?.generation == token { peer?.end("\(error)") } } }
                            decoder.onPixel = nil
                        }
                    } else { throw AireError("Mensaje inesperado.") }
                } catch { peer.end("\(error)") }
            }
            peer.onEnd = { [weak self] reason in
                guard let self = self, self.generation == token else { return }
                let tryIPv6 = !self.hello && restrictedIPv4
                let shouldFallback = !self.hello && fallback != nil
                self.stopOnQueue(reason)
                if tryIPv6 {
                    do { try self.connectResolved(endpoint: endpoint, key: key, fallback: fallback, preferIPv4: false) } catch { self.scheduleReconnect() }
                } else if shouldFallback, let fallback = fallback {
                    do { try self.connectResolved(endpoint: fallback, key: key, fallback: nil) } catch { self.scheduleReconnect() }
                } else { self.scheduleReconnect(reason: reason) }
            }
            peer.start()
        }
    }
    private func scheduleReconnect(reason: String? = nil) {
        guard sessionApproved, let target = reconnectTarget else { onSearchNeeded?(); return }
        retry?.cancel()
        let delay = retryDelay(retryAttempt); retryAttempt += 1
        let token = generation
        setPhase(.reconnecting)
        onStatus?("Reintentando en \(Int(ceil(delay))) s. " + (reason ?? "El otro Mac todavía no está disponible.") + " No necesitas otro código.")
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == token, self.sessionApproved else { return }
            self.retry = nil
            self.resolveConnection(endpoint: target.0, key: target.1, fallback: target.2)
        }
        retry = work; queue.asyncAfter(deadline: .now() + delay, execute: work)
    }
    func stop() { queue.async {
        self.retry?.cancel(); self.retry = nil; self.reconnectTarget = nil; self.sessionApproved = false
        self.stopOnQueue("Desconectado.", phase: .idle)
    } }
    private func stopOnQueue(_ reason: String, phase: StreamPhase = .failed) {
        setPhase(phase)
        streamActivity.stop()
        routeResolver.cancel(); cursorChannel.stop()
        generation = UUID(); cursorDelivery.reset(generation); let p = peer; peer = nil; p?.onEnd = nil; p?.end()
        requestedDesktopToken = nil; desktopInputToken = nil; inputOnCursor = nil; inputRouteTimeout?.cancel(); inputRouteTimeout = nil
        pendingInteractive.removeAll(keepingCapacity: true); onInteractivePending?(false); pendingPointer = nil; pointerScheduled = false
        let oldDecoder = decoder; decoder = H264Decoder(); pendingDecodes = 0
        decodeQueue.async { oldDecoder.stop(); oldDecoder.onPixel = nil }
        hello = false; sequence = 0
        onInteractiveStateChanged?(false)
        presentationEpoch &+= 1; presentationReported = false
        sessionReported = false; frames = 0; metricStart = monotonicNS(); onConnection?(false); onClear?(); onStatus?(reason)
    }
}
#endif

// One picture of every screen and computer: the Mac's displays as macOS
// arranges them (built-in, PRISON DISPLAY screens shown on the Pro and the iMac,
// HDMI) and the Windows PC on the side the mouse crosses to it. Drag a screen
// to rearrange it (it snaps against its neighbours) or drag the PC to another
// side. Main thread only; the data source is replaceable for previews/tests.
final class DeviceMapView: NSView {
    struct Screen: Equatable { let id: CGDirectDisplayID; let bounds: CGRect; let title: String; let detail: String; let main: Bool; let virtual: Bool }
    var screens: () -> [Screen] = DeviceMapView.liveScreens
    var pcName: String? { didSet { needsDisplay = true } }
    var pcConnected = false { didSet { needsDisplay = true } }
    var pcEdge = DesktopEdge.right { didSet { needsDisplay = true } }
    // Screens that are not part of the desktop (the monitor under a corrected
    // desktop) and the name shown for that corrected desktop.
    static var hiddenDisplays: () -> Set<CGDirectDisplayID> = { [] }
    static var correctedTitle: () -> String = { "Escritorio corregido" }
    // The screens of the other Macs connected (each one sends how its own are
    // placed): drawn in grey beside these, only to see them; each Mac places its own.
    struct RemoteMac: Equatable { let name: String; let screens: [Screen] }
    static var remoteMacs: () -> [RemoteMac] = { [] }
    private var remote: [RemoteMac] = []
    var onMoveScreen: (CGDirectDisplayID, CGPoint) -> Void = DeviceMapView.applyOrigin
    var onPCEdge: (DesktopEdge) -> Void = { _ in }
    var screenNames: (Screen) -> String? = { _ in nil }
    private var current: [Screen] = []
    private var dragging: (index: Int?, pc: Bool, start: CGPoint, offset: CGPoint)?
    private var dragPoint: CGPoint?
    private var timer: Timer?
    override var isFlipped: Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); reload()
        timer?.invalidate()
        guard window != nil else { return }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in if self?.dragging == nil { self?.reload() } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func reload() {
        let next = screens(), others = DeviceMapView.remoteMacs()
        if next != current || others != remote { current = next; remote = others; needsDisplay = true }
    }

    static func screenLabel(_ slot: Int) -> String {
        let name = UserDefaults.standard.string(forKey: "PrisonDisplay.workspace.screenName.\(slot + 1)")?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (name?.isEmpty == false ? name! : "Pantalla \(slot + 1)")
    }
    static func liveScreens() -> [Screen] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        let hidden = hiddenDisplays()
        return ids.prefix(Int(count)).compactMap { id in
            // A mirroring screen shows another one and has no place of its own.
            guard !hidden.contains(id), CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else { return nil }
            let b = CGDisplayBounds(id); guard !b.isEmpty else { return nil }
            let virtual = CGDisplayVendorNumber(id) == 0xA1DE, product = CGDisplayModelNumber(id)
            let title: String
            if CGDisplayIsBuiltin(id) != 0 { title = "Este Mac" }
            else if virtual && product == 1 { title = DeviceMapView.screenLabel(0) }
            else if virtual && product == 2 { title = DeviceMapView.screenLabel(1) }
            else if virtual && product & 0xFF00 == 0x5300 { title = correctedTitle() }
            else if virtual { title = "HDMI ampliado" }
            else { title = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }.map { screen -> String in
                if #available(macOS 10.15, *) { return screen.localizedName }
                return "Monitor"
            } ?? "Monitor" }
            return Screen(id: id, bounds: b, title: title, detail: "\(Int(b.width)) × \(Int(b.height))", main: CGDisplayIsMain(id) != 0, virtual: virtual)
        }
    }
    static func applyOrigin(_ id: CGDirectDisplayID, _ origin: CGPoint) {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        guard CGConfigureDisplayOrigin(config, id, Int32(origin.x.rounded()), Int32(origin.y.rounded())) == .success else { CGCancelDisplayConfiguration(config); return }
        // PRISON DISPLAY screens remember their place themselves; real monitors keep it permanently.
        CGCompleteDisplayConfiguration(config, CGDisplayVendorNumber(id) == 0xA1DE ? .forSession : .permanently)
    }

    // Geometry: fit every screen plus a PC slot into the view.
    private var union: CGRect { current.reduce(CGRect.null) { $0.union($1.bounds) } }
    // Each other Mac's screens moved beside these (to the right, top-aligned), and the frame around them.
    private func placedRemote() -> [(mac: RemoteMac, rects: [CGRect], frame: CGRect)] {
        let local = union.isNull ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : union
        let gap = max(local.width, local.height) * 0.18
        var x = local.maxX + gap, result: [(mac: RemoteMac, rects: [CGRect], frame: CGRect)] = []
        for mac in remote {
            let u = mac.screens.reduce(CGRect.null) { $0.union($1.bounds) }
            guard !u.isNull else { continue }
            let dx = x - u.minX, dy = local.minY - u.minY
            result.append((mac, mac.screens.map { $0.bounds.offsetBy(dx: dx, dy: dy) }, u.offsetBy(dx: dx, dy: dy)))
            x += u.width + gap
        }
        return result
    }
    // For tests: where each other Mac's group is drawn (view points).
    var remoteFramesInView: [CGRect] { placedRemote().map { viewRect($0.frame) } }
    private func transform() -> (scale: CGFloat, origin: CGPoint) {
        let local = union.isNull ? CGRect(x: 0, y: 0, width: 1920, height: 1080) : union
        let u = placedRemote().reduce(local) { $0.union($1.frame) }
        // A small margin all round (room to drop a screen beside another) and
        // the PC's room only on its side: the screens fill as much as they can.
        let side = max(u.width, u.height), margin = side * 0.12, room = pcName == nil ? margin : side * 0.5
        let left = pcEdge == .left ? room : margin, right = pcEdge == .right ? room : margin
        let top = pcEdge == .above ? room : margin, bottom = pcEdge == .below ? room : margin
        let world = CGRect(x: u.minX - left, y: u.minY - top, width: u.width + left + right, height: u.height + top + bottom)
        let area = bounds.insetBy(dx: 16, dy: 16)
        let scale = min(area.width / world.width, area.height / world.height)
        let size = CGSize(width: world.width * scale, height: world.height * scale)
        return (scale, CGPoint(x: area.midX - size.width / 2 - world.minX * scale, y: area.midY - size.height / 2 - world.minY * scale))
    }
    private func viewRect(_ r: CGRect) -> CGRect {
        let t = transform(); return CGRect(x: t.origin.x + r.minX * t.scale, y: t.origin.y + r.minY * t.scale, width: r.width * t.scale, height: r.height * t.scale)
    }
    // Where a screen and the PC are drawn (view points), for tests and tools.
    func frameInView(_ id: CGDirectDisplayID) -> CGRect? { current.first { $0.id == id }.map { viewRect($0.bounds) } }
    var pcFrameInView: CGRect? { pcRect() }
    // In view points, never so small that its name cannot be read.
    private func pcRect() -> CGRect? {
        guard pcName != nil, !union.isNull else { return nil }
        let u = viewRect(union), w = max(110, max(u.width, u.height) * 0.3), h = max(54, w * 0.5), gap: CGFloat = 10
        switch pcEdge {
        case .right: return CGRect(x: u.maxX + gap, y: u.midY - h / 2, width: w, height: h)
        case .left: return CGRect(x: u.minX - gap - w, y: u.midY - h / 2, width: w, height: h)
        case .above: return CGRect(x: u.midX - w / 2, y: u.minY - gap - h, width: w, height: h)
        case .below: return CGRect(x: u.midX - w / 2, y: u.maxY + gap, width: w, height: h)
        }
    }
    // Place a moved screen against the nearest edge of another one.
    static func snap(_ moving: CGRect, against others: [CGRect]) -> CGPoint {
        var best = moving.origin, bestDistance = CGFloat.infinity
        for o in others {
            let candidates = [
                CGPoint(x: o.maxX, y: min(max(moving.minY, o.minY - moving.height + 1), o.maxY - 1)),
                CGPoint(x: o.minX - moving.width, y: min(max(moving.minY, o.minY - moving.height + 1), o.maxY - 1)),
                CGPoint(x: min(max(moving.minX, o.minX - moving.width + 1), o.maxX - 1), y: o.maxY),
                CGPoint(x: min(max(moving.minX, o.minX - moving.width + 1), o.maxX - 1), y: o.minY - moving.height)]
            for c in candidates {
                let r = CGRect(origin: c, size: moving.size)
                guard !others.contains(where: { $0.intersects(r.insetBy(dx: 1, dy: 1)) }) else { continue }
                let d = hypot(c.x - moving.minX, c.y - moving.minY)
                if d < bestDistance { bestDistance = d; best = c }
            }
        }
        return CGPoint(x: best.x.rounded(), y: best.y.rounded())
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.10, alpha: 1).setFill(); NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        for (index, screen) in current.enumerated() {
            var r = viewRect(screen.bounds)
            if let drag = dragging, drag.index == index, let p = dragPoint { r.origin = CGPoint(x: p.x - drag.offset.x, y: p.y - drag.offset.y) }
            drawBox(r.insetBy(dx: 2, dy: 2), title: screen.title, detail: screen.detail, accent: screen.main ? prisonAccent : (screen.virtual ? NSColor(calibratedRed: 0.35, green: 0.30, blue: 0.62, alpha: 1) : NSColor(calibratedWhite: 0.32, alpha: 1)), menuBar: screen.main)
        }
        for group in placedRemote() {
            let frame = viewRect(group.frame).insetBy(dx: -6, dy: -6)
            let outline = NSBezierPath(roundedRect: frame, xRadius: 8, yRadius: 8); outline.lineWidth = 1
            outline.setLineDash([4, 3], count: 2, phase: 0)
            NSColor.white.withAlphaComponent(0.3).setStroke(); outline.stroke()
            let label: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white.withAlphaComponent(0.6)]
            ("Otro Mac · \(group.mac.name)" as NSString).draw(at: CGPoint(x: frame.minX + 2, y: frame.minY - 16), withAttributes: label)
            for (screen, rect) in zip(group.mac.screens, group.rects) {
                drawBox(viewRect(rect).insetBy(dx: 2, dy: 2), title: screen.title, detail: screen.detail, accent: NSColor(calibratedWhite: 0.22, alpha: 1), menuBar: screen.main)
            }
        }
        if var r = pcRect(), let name = pcName {
            if let drag = dragging, drag.pc, let p = dragPoint { r.origin = CGPoint(x: p.x - drag.offset.x, y: p.y - drag.offset.y) }
            drawBox(r, title: name, detail: pcConnected ? "PC con Windows" : "PC · sin conectar", accent: NSColor(calibratedRed: 0.10, green: 0.45, blue: 0.75, alpha: 1), menuBar: false)
        }
    }
    private func drawBox(_ r: CGRect, title: String, detail: String, accent: NSColor, menuBar: Bool) {
        accent.withAlphaComponent(0.85).setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        NSColor.white.withAlphaComponent(0.35).setStroke(); let border = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6); border.lineWidth = 1; border.stroke()
        if menuBar { NSColor.white.withAlphaComponent(0.8).setFill(); NSBezierPath(rect: CGRect(x: r.minX + 6, y: r.minY + 5, width: r.width - 12, height: 3)).fill() }
        let size = max(9, min(13, r.height / 5))
        let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byTruncatingTail
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white, .paragraphStyle: p]
        let b: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size - 2), .foregroundColor: NSColor.white.withAlphaComponent(0.75), .paragraphStyle: p]
        (title as NSString).draw(in: CGRect(x: r.minX + 4, y: r.midY - size * 1.1, width: r.width - 8, height: size * 1.3), withAttributes: a)
        (detail as NSString).draw(in: CGRect(x: r.minX + 4, y: r.midY + 1, width: r.width - 8, height: size * 1.2), withAttributes: b)
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let r = pcRect(), r.contains(p) { dragging = (nil, true, p, CGPoint(x: p.x - r.minX, y: p.y - r.minY)); return }
        for (index, screen) in current.enumerated().reversed() where !screen.main {
            let r = viewRect(screen.bounds)
            if r.contains(p) { dragging = (index, false, p, CGPoint(x: p.x - r.minX, y: p.y - r.minY)); return }
        }
    }
    override func mouseDragged(with event: NSEvent) { guard dragging != nil else { return }; dragPoint = convert(event.locationInWindow, from: nil); needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        defer { dragging = nil; dragPoint = nil; needsDisplay = true }
        guard let drag = dragging, let p = dragPoint, hypot(p.x - drag.start.x, p.y - drag.start.y) > 4 else { return }
        let t = transform()
        if drag.pc {
            let world = CGPoint(x: (p.x - t.origin.x) / t.scale, y: (p.y - t.origin.y) / t.scale), u = union
            let dx = world.x < u.minX ? u.minX - world.x : (world.x > u.maxX ? world.x - u.maxX : 0)
            let dy = world.y < u.minY ? u.minY - world.y : (world.y > u.maxY ? world.y - u.maxY : 0)
            let edge: DesktopEdge = dx >= dy ? (world.x < u.midX ? .left : .right) : (world.y < u.midY ? .above : .below)
            pcEdge = edge; onPCEdge(edge); return
        }
        guard let index = drag.index else { return }
        let screen = current[index]
        let origin = CGPoint(x: (p.x - drag.offset.x - t.origin.x) / t.scale, y: (p.y - drag.offset.y - t.origin.y) / t.scale)
        let others = current.enumerated().filter { $0.offset != index }.map { $0.element.bounds }
        let snapped = DeviceMapView.snap(CGRect(origin: origin, size: screen.bounds.size), against: others)
        onMoveScreen(screen.id, snapped)
        current[index] = Screen(id: screen.id, bounds: CGRect(origin: snapped, size: screen.bounds.size), title: screen.title, detail: screen.detail, main: screen.main, virtual: screen.virtual)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.reload() }
    }
    deinit { timer?.invalidate() }
}

// Automatic updates between paired computers. When versions differ, the older
// app asks the newer one for its build, verifies that it is signed with the very
// same identity (designated requirement) and replaces itself. The sending Mac
// carries the iMac build and the Windows app inside Resources/Updates.
enum AppUpdater {
    static var enabled: Bool {
        get { !TestBuild.active && (UserDefaults.standard.object(forKey: "PrisonDisplay.autoUpdate") as? Bool ?? true) }
        set { UserDefaults.standard.set(newValue, forKey: "PrisonDisplay.autoUpdate") }
    }
    static var updatesFolder: URL? { Bundle.main.resourceURL?.appendingPathComponent("Updates") }
    static func sha256(_ url: URL) throws -> (hex: String, size: Int) {
        let handle = try FileHandle(forReadingFrom: url); defer { handle.closeFile() }
        var context = CC_SHA256_CTX(); CC_SHA256_Init(&context); var size = 0
        while true {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            size += chunk.count
            chunk.withUnsafeBytes { _ = CC_SHA256_Update(&context, $0.baseAddress, CC_LONG(chunk.count)) }
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH)); CC_SHA256_Final(&digest, &context)
        return (digest.map { String(format: "%02x", $0) }.joined(), size)
    }
    static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process(); process.executableURL = URL(fileURLWithPath: tool); process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw AireError("No se pudo preparar la actualización (\(URL(fileURLWithPath: tool).lastPathComponent)).") }
    }
    // A zip of the app for that bundle identifier, built by this Mac.
    static func package(for identifier: String) throws -> URL {
        if let embedded = updatesFolder?.appendingPathComponent(identifier + ".zip"), FileManager.default.fileExists(atPath: embedded.path) { return embedded }
        guard identifier == Bundle.main.bundleIdentifier else { throw AireError("Este Mac no lleva la actualización para ese equipo.") }
        let zip = FileManager.default.temporaryDirectory.appendingPathComponent("PrisonDisplay-\(identifier)-\(AppVersion.current).zip")
        if !FileManager.default.fileExists(atPath: zip.path) {
            let partial = zip.appendingPathExtension("partial"); try? FileManager.default.removeItem(at: partial)
            try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", Bundle.main.bundleURL.path, partial.path])
            try FileManager.default.moveItem(at: partial, to: zip)
        }
        return zip
    }
    static func stream(_ file: URL, version: String, send: (Wire.Kind, Data) -> Void) throws {
        let digest = try sha256(file)
        send(.updateOffer, try UpdateOffer(version: version, size: digest.size, sha256: digest.hex).data)
        let handle = try FileHandle(forReadingFrom: file); defer { handle.closeFile() }
        var sequence: UInt32 = 0
        while true {
            let chunk = handle.readData(ofLength: UpdateOffer.chunkSize)
            if chunk.isEmpty { break }
            send(.updateChunk, Wire.updateChunk(sequence: sequence, chunk)); sequence += 1
        }
        send(.updateDone, Data())
    }
    // Receiving side: written to disk while it arrives, checked at the end.
    final class Download {
        let offer: UpdateOffer
        let url: URL
        private let handle: FileHandle
        private var next: UInt32 = 0
        private(set) var received = 0
        init(_ offer: UpdateOffer) throws {
            self.offer = offer
            url = FileManager.default.temporaryDirectory.appendingPathComponent("PrisonDisplay-update-\(UUID().uuidString).bin")
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw AireError("No se pudo guardar la actualización.") }
            handle = try FileHandle(forWritingTo: url)
        }
        func append(_ data: Data) throws {
            var r = Reader(data); let sequence = try r.u32(); let body = try r.rest()
            guard sequence == next, !body.isEmpty, received + body.count <= offer.size else { throw AireError("Actualización incompleta.") }
            handle.write(body); received += body.count; next += 1
        }
        func finish() throws -> URL {
            handle.closeFile()
            let digest = try AppUpdater.sha256(url)
            guard digest.size == offer.size, digest.hex == offer.sha256 else { try? FileManager.default.removeItem(at: url); throw AireError("La actualización llegó dañada.") }
            return url
        }
        deinit { handle.closeFile() }
    }
    // Only an app with this app's identifier and signer, and a newer version.
    static func install(_ zip: URL, version: String) throws -> URL {
        let fm = FileManager.default
        let current = Bundle.main.bundleURL
        let staging = current.deletingLastPathComponent().appendingPathComponent(".PrisonDisplay-staging-\(UUID().uuidString)")
        let fallback = fm.temporaryDirectory.appendingPathComponent("PrisonDisplay-staging-\(UUID().uuidString)")
        let folder = (try? fm.createDirectory(at: staging, withIntermediateDirectories: false)) != nil ? staging : fallback
        if folder == fallback { try fm.createDirectory(at: fallback, withIntermediateDirectories: true) }
        defer { try? fm.removeItem(at: folder); try? fm.removeItem(at: zip) }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
        guard let app = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }),
              let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info["CFBundleShortVersionString"] as? String == version,
              AppVersion.compare(version, AppVersion.current) > 0 else { throw AireError("La actualización no corresponde a esta app.") }
        var me: SecCode?, requirement: SecRequirement?, staticCode: SecStaticCode?, ownStatic: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me = me,
              SecCodeCopyStaticCode(me, [], &ownStatic) == errSecSuccess, let ownStatic = ownStatic,
              SecCodeCopyDesignatedRequirement(ownStatic, [], &requirement) == errSecSuccess, let requirement = requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &staticCode) == errSecSuccess, let staticCode = staticCode,
              SecStaticCodeCheckValidity(staticCode, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), requirement) == errSecSuccess
        else { throw AireError("La actualización no está firmada por PRISON DISPLAY. No se instala.") }
        // Swap in place; the previous copy stays hidden beside it for recovery.
        func swap(into target: URL) throws {
            let previous = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).anterior")
            try? fm.removeItem(at: previous)
            guard fm.fileExists(atPath: target.path) else { try fm.moveItem(at: app, to: target); return }
            try fm.moveItem(at: target, to: previous)
            do { try fm.moveItem(at: app, to: target) }
            catch { try? fm.moveItem(at: previous, to: target); throw error }
        }
        if fm.isWritableFile(atPath: current.deletingLastPathComponent().path), (try? swap(into: current)) != nil { return current }
        // Applications installed by an administrator cannot be changed by this
        // user: the update goes to the user's own Applications folder, which is
        // always writable, and runs from there (the next launch offers to remove
        // the old copy and points «open at login» at this one).
        let personal = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let target = personal.appendingPathComponent(current.lastPathComponent)
        guard target.standardizedFileURL != current.standardizedFileURL else { throw AireError("No se pudo sustituir la app en \(personal.path).") }
        do {
            try fm.createDirectory(at: personal, withIntermediateDirectories: true)
            try swap(into: target)
        } catch { throw AireError("No se pudo instalar la actualización ni en Aplicaciones ni en \(personal.path): \(error.localizedDescription)") }
        return target
    }
    static func relaunch(_ app: URL) {
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1.5; /usr/bin/open -n \"$0\"", app.path]
        try? process.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
    }
}

// Strict hello, except that a version difference can start an update.
func acceptHello(_ data: Data, expected: String, updates: UpdateSession) throws -> Bool {
    do { _ = try Wire.checkHello(data, expected: expected); return true }
    catch let mismatch as VersionMismatch {
        if updates.mismatch(mismatch) { return false }
        throw AireError(mismatch.description + " Actualiza ambas apps o activa la actualización automática.")
    }
}

// One per connection, on the engine queue.
final class UpdateSession {
    static let kinds: Set<Wire.Kind> = [.updateRequest, .updateOffer, .updateChunk, .updateDone]
    private let send: (Wire.Kind, Data) -> Void
    private let status: (String) -> Void
    private var download: AppUpdater.Download?
    private var serving = false
    var install: (URL, String) throws -> URL = AppUpdater.install
    var relaunch: (URL) -> Void = { url in DispatchQueue.main.async { AppUpdater.relaunch(url) } }
    var package: (String) throws -> URL = AppUpdater.package
    var identifier = Bundle.main.bundleIdentifier ?? ""
    init(send: @escaping (Wire.Kind, Data) -> Void, status: @escaping (String) -> Void) { self.send = send; self.status = status }
    // True: keep the connection open for the update.
    func mismatch(_ m: VersionMismatch) -> Bool {
        if m.remoteIsNewer {
            guard AppUpdater.enabled, let request = try? UpdateRequest(identifier: identifier, version: AppVersion.current) else { return false }
            send(.updateRequest, request.data)
            status("El otro equipo tiene PRISON DISPLAY \(m.remote). Descargando la actualización…")
            return true
        }
        status("El otro equipo tiene la versión \(m.remote). Enviándole la \(AppVersion.current)…")
        return true
    }
    func handle(_ kind: Wire.Kind, _ data: Data) throws {
        switch kind {
        case .updateRequest:
            let request = try UpdateRequest(data)
            guard AppUpdater.enabled, !serving, AppVersion.compare(AppVersion.current, request.version) > 0 else { return }
            serving = true
            let send = self.send, status = self.status, package = self.package
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let file = try package(request.identifier)
                    try AppUpdater.stream(file, version: AppVersion.current, send: send)
                    status("Actualización \(AppVersion.current) enviada. El otro equipo se reiniciará solo.")
                } catch { send(.failure, Data("\(error)".prefix(400).utf8)); status("\(error)") }
            }
        case .updateOffer:
            let offer = try UpdateOffer(data)
            guard AppUpdater.enabled, download == nil, AppVersion.compare(offer.version, AppVersion.current) > 0 else { throw AireError("Actualización no solicitada.") }
            download = try AppUpdater.Download(offer)
        case .updateChunk:
            guard let download = download else { throw AireError("Actualización no solicitada.") }
            try download.append(data)
            let percent = download.received * 100 / max(1, download.offer.size)
            if percent % 10 == 0 { status("Descargando actualización \(download.offer.version)… \(percent) %") }
        case .updateDone:
            guard let download = download else { throw AireError("Actualización no solicitada.") }
            self.download = nil
            let zip = try download.finish(), version = download.offer.version
            let install = self.install, relaunch = self.relaunch, status = self.status
            status("Instalando PRISON DISPLAY \(version)…")
            DispatchQueue.global(qos: .userInitiated).async {
                do { let app = try install(zip, version); status("Actualizado a \(version). Reiniciando…"); relaunch(app) }
                catch { status("\(error)") }
            }
        default: break
        }
    }
}

// One clipboard across the connected computers. Each connection is a channel;
// a copy made here goes to every channel, and one received from a channel is
// pasted here and forwarded to the others (the sending Mac relays between the
// receivers and the PC). Password managers mark secrets as concealed or
// transient: those are never sent. Main thread only.
final class ClipboardSync {
    static let shared = ClipboardSync()
    var enabled: Bool {
        get { defaults.object(forKey: "PrisonDisplay.clipboard") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "PrisonDisplay.clipboard"); if newValue { lastChange = pasteboard.changeCount } }
    }
    var defaults = UserDefaults.standard
    var pasteboard = NSPasteboard.general
    private var channels: [UUID: (Data) -> Void] = [:]
    private var lastChange = NSPasteboard.general.changeCount
    private var last: ClipboardPayload?
    private var timer: Timer?
    func register(_ send: @escaping (Data) -> Void) -> UUID {
        let id = UUID()
        DispatchQueue.main.async {
            self.channels[id] = send
            if self.timer == nil {
                self.lastChange = self.pasteboard.changeCount
                let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
                RunLoop.main.add(timer, forMode: .common); self.timer = timer
            }
        }
        return id
    }
    func unregister(_ id: UUID) { DispatchQueue.main.async { self.channels[id] = nil } }
    // Local copy → every connected computer.
    func poll() {
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        guard enabled, !channels.isEmpty, let payload = read(), payload != last else { return }
        last = payload
        let wire = payload.serialized
        channels.values.forEach { $0(wire) }
    }
    // Remote copy → paste here and relay to the other channels.
    func receive(_ data: Data, from source: UUID) {
        DispatchQueue.main.async {
            guard self.enabled, let payload = try? ClipboardPayload(data), payload != self.last else { return }
            self.last = payload
            self.pasteboard.clearContents()
            switch payload.kind {
            case .text: self.pasteboard.setString(payload.text ?? "", forType: .string)
            case .png: self.pasteboard.setData(payload.data, forType: .png)
            }
            self.lastChange = self.pasteboard.changeCount
            for (id, send) in self.channels where id != source { send(data) }
        }
    }
    private static let secretTypes = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword"]
    func read() -> ClipboardPayload? {
        let types = (pasteboard.types ?? []).map { $0.rawValue }
        guard !types.contains(where: { Self.secretTypes.contains($0) }) else { return nil }
        if let text = pasteboard.string(forType: .string), !text.isEmpty { return try? ClipboardPayload(text: text) }
        if let png = pasteboard.data(forType: .png) { return try? ClipboardPayload(kind: .png, data: png) }
        if let tiff = pasteboard.data(forType: .tiff), let image = NSBitmapImageRep(data: tiff), let png = image.representation(using: .png, properties: [:]) {
            return try? ClipboardPayload(kind: .png, data: png)
        }
        return nil
    }
}

final class LatestCursorPresenter {
    private let lock = NSLock()
    private var latest: (Double, Double, Bool, Bool)?
    private var scheduled = false
    private var generation: UInt64 = 0
    private let render: (Double, Double, Bool, Bool) -> Void
    init(render: @escaping (Double, Double, Bool, Bool) -> Void) { self.render = render }
    func submit(x: Double, y: Double, visible: Bool, permitted: Bool) {
        lock.lock(); latest = (x, y, visible, permitted)
        let schedule = !scheduled; scheduled = true; let token = generation; lock.unlock()
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            guard self.generation == token else { self.lock.unlock(); return }
            let value = self.latest; self.latest = nil; self.scheduled = false; self.lock.unlock()
            if let v = value { self.render(v.0, v.1, v.2, v.3) }
        }
    }
    func clear() { lock.lock(); latest = nil; scheduled = false; generation &+= 1; lock.unlock() }
}

enum PresentationResult { case accepted, skipped, failed(String) }

final class LatestVideoPresenter {
    private let lock = NSLock()
    private var latest: (CVPixelBuffer, (PresentationResult) -> Void)?
    private var scheduled = false
    private var generation: UInt64 = 0
    private let render: (CVPixelBuffer) throws -> Bool
    init(render: @escaping (CVPixelBuffer) throws -> Bool) { self.render = render }
    func submit(_ pixel: CVPixelBuffer, completion: @escaping (PresentationResult) -> Void) {
        lock.lock()
        let replaced = latest
        latest = (pixel, completion)
        let shouldSchedule = !scheduled
        scheduled = true
        let token = generation
        lock.unlock()
        replaced?.1(.skipped)
        guard shouldSchedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            guard self.generation == token else { self.lock.unlock(); return }
            let frame = self.latest; self.latest = nil; self.scheduled = false
            self.lock.unlock()
            guard let frame = frame else { return }
            do { frame.1(try self.render(frame.0) ? .accepted : .skipped) } catch { frame.1(.failed("\(error)")) }
        }
    }
    func clear() {
        lock.lock()
        let frame = latest; latest = nil; scheduled = false; generation &+= 1
        lock.unlock()
        frame?.1(.skipped)
    }
}

#if !UNIFIED
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private(set) var expertMode = false
    private var advancedViews: [NSView] = []
    private var manualView: NSView?
    private var manualExpanded = false
    private var manualHelpButton: NSButton?
    func setExpertMode(_ enabled: Bool) {
        expertMode = enabled
        #if !SENDER
        primary.isHidden = !enabled
        #endif
        for view in advancedViews { view.isHidden = !enabled }
        metrics.isHidden = !enabled || metrics.stringValue.isEmpty
        manualView?.isHidden = !enabled && !manualExpanded
        manualHelpButton?.isHidden = enabled
        window?.contentView?.layoutSubtreeIfNeeded()
    }
    @objc private func toggleManualHelp() {
        manualExpanded.toggle(); manualView?.isHidden = !expertMode && !manualExpanded
        manualHelpButton?.title = manualExpanded ? "Ocultar conexión por enlace" : "¿No aparece el Mac? Conectar con enlace…"
    }

    let hosted: Bool
    private let trustAccount: String
    let screenSlot: Int
    private(set) var workspaceActive = false
    init(hosted: Bool = false, trustAccount: String? = nil, screenSlot: Int = 0) {
        self.screenSlot = screenSlot
        self.hosted = hosted
        self.trustAccount = trustAccount ?? Bundle.main.bundleIdentifier ?? "local.prisondisplay.tests"
        super.init()
    }
    var window: NSWindow!
    var viewer: NSWindow?
    let video = VideoView(frame: .zero)
    private lazy var cursorPresenter = LatestCursorPresenter { [weak self] x, y, visible, permitted in
        self?.video.remoteCursor(x: x, y: y, visible: visible)
        if self?.inputPermitted != permitted {
            self?.inputPermitted = permitted; self?.updateInputState()
        }
    }
    private lazy var presenter = LatestVideoPresenter { [weak self] pixel in
        guard let self = self else { throw AireError("Visor cerrado.") }
        return try self.video.present(pixel)
    }
    let connectionOverview = PrisonConnectionOverview()
    let connectionState = NSTextField(wrappingLabelWithString: StreamPhase.idle.title)
    let inputState = NSTextField(wrappingLabelWithString: "Ratón y teclado: esperando conexión")
    private var inputPermitted: Bool?
    private var fastInputReady = false
    private var fastInputPending = false
    private var currentPhase = StreamPhase.idle
    private var permissionTimer: Timer?
    let mouseSwitch = NSButton(checkboxWithTitle: "Compartir ratón", target: nil, action: nil)
    let keyboardSwitch = NSButton(checkboxWithTitle: "Compartir teclado", target: nil, action: nil)
    #if SENDER
    let settingsState = NSTextField(wrappingLabelWithString: "Ajustes guardados · se aplicarán al conectar")
    #endif
    let status = NSTextField(wrappingLabelWithString: "Listo.")
    let metrics = NSTextField(labelWithString: "")
    let key = NSTextField(string: "")
    private lazy var trustStore = TrustStore(account: trustAccount)
    private var rememberedProfile: TrustedProfile?
    private var trustReadError: String?
    private var trustRecovery: UUID?
    private var trustReadPending = false
    private var trustWritePending = false
    private let trustQueue = DispatchQueue(label: "PrisonDisplay.trust", qos: .userInitiated)
    var loadRememberedConnection: ((Bool) throws -> TrustedProfile?)?
    let recoverConnection = PrisonSecondaryButton(title: "Recuperar conexión guardada…", target: nil, action: nil)
    var recoverConnectionRow: NSView?
    let trustExplanation = NSTextField(wrappingLabelWithString: "")
    private var currentSessionLink: ConnectionLink?
    private var sessionHasImage = false
    private var connectedPeerName: String?
    let rememberConnection = NSButton(checkboxWithTitle: "Reconectar automáticamente", target: nil, action: nil)
    let primary = PrisonActionButton(title: "", target: nil, action: nil)
    let disconnect = PrisonSecondaryButton(title: "", target: nil, action: nil)
    #if SENDER
    let engine = SenderEngine()
    let mode = PrisonPopUpButton()
    let resolution = PrisonPopUpButton()
    let fps = PrisonPopUpButton()
    let quality = PrisonPopUpButton()
    let output = PrisonPopUpButton()
    let cursorStyle = PrisonPopUpButton()
    let deviceMap = DeviceMapView()
    let localDisplay = PrisonPopUpButton()
    let localResolution = PrisonPopUpButton()
    let localRefresh = PrisonSecondaryButton(title: "Actualizar", target: nil, action: nil)
    let localStart = PrisonActionButton(title: "Crear y mostrar", target: nil, action: nil)
    let localStop = PrisonSecondaryButton(title: "Detener", target: nil, action: nil)
    let localStatus = NSTextField(wrappingLabelWithString: "Conecta un monitor HDMI para crear un escritorio de mayor resolución.")
    private var localDisplayIDs: [CGDirectDisplayID] = []
    private var localProfiles: [DisplayResolutionProfile] = []
    private var localVirtual: ADVirtualScreen?
    var localVirtualActive: Bool { localVirtual != nil }
    var localPhysicalID: CGDirectDisplayID { localPhysicalDisplay }
    // Why a monitor cannot be used here now (another tool draws on it), or nil.
    var localBusy: (CGDirectDisplayID) -> String? = { _ in nil }
    private var localScreensObserver: NSObjectProtocol?
    private var localDisplayPending: DispatchWorkItem?
    private var localPhysicalDisplay: CGDirectDisplayID = 0
    private var localPhysicalOrigin = CGPoint.zero
    private var localPhysicalMode: CGDisplayMode?
    var connectionLink: ConnectionLink?
    let copyLink = PrisonSecondaryButton(title: "Copiar enlace de conexión", target: nil, action: nil)
    #if UNIFIED && !LEGACY
    let pcHost = NSTextField(string: "")
    let pcKey = NSTextField(string: "")
    let pcEdge = PrisonPopUpButton()
    let pcConnect = PrisonActionButton(title: "Conectar", target: nil, action: nil)
    let pcPair = PrisonActionButton(title: "Buscar y emparejar", target: nil, action: nil)
    private var pcPairing: PCPairing?
    let pcDisconnect = PrisonSecondaryButton(title: "Desconectar", target: nil, action: nil)
    let pcStatus = NSTextField(wrappingLabelWithString: "Abre PRISON DISPLAY en el PC: muestra su dirección y su clave.")
    #endif
    #else
    let engine = ReceiverEngine()
    let desktopBridge = DesktopBridge()
    let continuous = ContinuousPointer()
    let continuousSwitch = NSButton(checkboxWithTitle: "Ratón continuo entre pantallas", target: nil, action: nil)
    private var continuousMonitor: Any?
    private var continuousTimer: Timer?
    let desktopToggle = NSButton(checkboxWithTitle: "Cruzar al escritorio propio del otro Mac", target: nil, action: nil)
    let desktopEdge = PrisonPopUpButton()
    let desktopStatus = NSTextField(wrappingLabelWithString: "Desactivado. El ratón y teclado siguen en este Mac.")
    let devices = PrisonPopUpButton()
    let pairing = PairingClient(queue: DispatchQueue(label: "AireDisplay.pairing", qos: .userInitiated))
    var browser: NWBrowser?
    var endpoints: [NWEndpoint] = []
    let deviceList = PrisonStack()
    private var deviceActions: [NSButton] = []
    private var discoveryRetry: DispatchWorkItem?
    private var discoveryGeneration = UUID()
    private var searching = true
    private var awaitingPairing = false
    private var pairingAttempt = UUID()
    var requestDeviceConnection: ((NWEndpoint) -> Void)?
    var startDiscovery: ((NWBrowser) -> Void)?
    var discoveryRetryDelay: Double = 5
    private var discoveryMessage: String?
    private var savedDeviceName: String { connectedPeerName ?? rememberedProfile?.host.replacingOccurrences(of: ".local", with: "") ?? "Mac enlazado" }

    #endif
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let menu = NSMenu(); let appItem = NSMenuItem(); menu.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Acerca de PRISON DISPLAY v\(AppVersion.current)", action: #selector(about), keyEquivalent: "")
        appMenu.addItem(.separator()); appMenu.addItem(withTitle: "Salir", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem(); editItem.title = "Editar"; menu.addItem(editItem); let edit = NSMenu(title: "Editar"); editItem.submenu = edit
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Pegar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Seleccionar todo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        if !hosted { NSApp.mainMenu = menu }
        rememberConnection.state = ReconnectPreference.enabled(account: trustAccount) ? .on : .off
        rememberConnection.target = self; rememberConnection.action = #selector(toggleRemember)
        rememberConnection.toolTip = "Después de aprobar el primer enlace, conecta sin códigos al abrir las apps. Guarda la autorización solo en el Llavero de este Mac."
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: min(980, (NSScreen.main?.visibleFrame.height ?? 1060)-60)), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.delegate = self
        window.minSize = NSSize(width: 600, height: 540)
        #if SENDER
        window.title = "PRISON DISPLAY · Enviar · v\(AppVersion.current)"
        #else
        window.title = "PRISON DISPLAY · Recibir · v\(AppVersion.current)"
        #endif
        if #available(macOS 10.14, *) { window.appearance = NSAppearance(named: .darkAqua) } else { window.appearance = NSAppearance(named: .vibrantDark) }
        window.backgroundColor = NSColor(calibratedRed: 0.065, green: 0.075, blue: 0.09, alpha: 1)
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true; scroll.translatesAutoresizingMaskIntoConstraints = false
        window.contentView?.addSubview(scroll)
        let content = window.contentView!
        NSLayoutConstraint.activate([scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor), scroll.topAnchor.constraint(equalTo: content.topAnchor), scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        let root = PrisonStack(); root.orientation = .vertical; root.alignment = .leading; root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 12, left: 24, bottom: 24, right: 24)
        root.translatesAutoresizingMaskIntoConstraints = false
        let document = PrisonDocument(); document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document; document.addSubview(root)
        let fill = root.widthAnchor.constraint(equalTo: document.widthAnchor); fill.priority = .defaultHigh
        NSLayoutConstraint.activate([document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), root.centerXAnchor.constraint(equalTo: document.centerXAnchor), root.topAnchor.constraint(equalTo: document.topAnchor), root.bottomAnchor.constraint(equalTo: document.bottomAnchor), root.widthAnchor.constraint(lessThanOrEqualTo: document.widthAnchor), root.widthAnchor.constraint(lessThanOrEqualToConstant: 920), fill])
        let header = PrisonHeader(); header.wantsLayer = true; header.layer?.cornerRadius = 16; header.layer?.masksToBounds = true
        root.addArrangedSubview(header); header.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true
        header.heightAnchor.constraint(equalToConstant: hosted ? 0 : 100).isActive = true
        header.isHidden = hosted
        #if SENDER
        if !hosted { sectionLabel("ENVIAR PANTALLA", in: root) }
        #else
        if !hosted { sectionLabel("RECIBIR PANTALLA", in: root) }
        #endif
        #if SENDER
        if !hosted { addText("Más espacio. La misma libertad.", to: root) }
        // Desktop size and sent image are everyday choices: always visible.
        let settings = card("RESOLUCIÓN E IMAGEN", in: root)
        mode.addItems(withTitles: ["Extender escritorio", "Duplicar esta pantalla"])
        fillResolutionMenu()
        fps.addItems(withTitles: ["60 FPS", "30 FPS"])
        cursorStyle.addItems(withTitles: ["Rápido · mínimo retraso", "Original · formas exactas"])
        quality.addItems(withTitles: VideoQualityProfile.all.map { $0.title })
        output.addItems(withTitles: StreamOutputProfile.all.map { $0.title })
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let saved = DisplayPreferences(compatibilityDefaults: system.majorVersion == 10 && system.minorVersion == 13, screenSlot: screenSlot)
        mode.selectItem(at: saved.mode); resolution.selectItem(withTag: saved.resolution)
        fps.selectItem(at: saved.fps); quality.selectItem(at: saved.quality); cursorStyle.selectItem(at: saved.cursor); output.selectItem(at: saved.output)
        if !virtualDisplaySupported {
            mode.item(at: 0)?.isEnabled = false; mode.selectItem(at: 1)
            addText("Este macOS permite enviar una pantalla duplicada. Para extender desde este equipo necesita un sistema que admita pantallas virtuales. Puedes recibir aquí el escritorio extendido de otro Mac.", to: settings)
        }
        for control in [mode, resolution, output, fps, quality, cursorStyle] { control.target = self; control.action = #selector(settingsChanged) }
        row("Modo", mode, in: settings); row("Escritorio", resolution, in: settings); row("Imagen", output, in: settings); row("Fluidez", fps, in: settings); row("Calidad", quality, in: settings); row("Cursor", cursorStyle, in: settings)
        addText("Escritorio es el espacio para ventanas en el otro Mac; puede superar la resolución de su pantalla. Imagen es lo que viaja por el Wi-Fi: si es menor, el escritorio se reduce para mostrarlo entero. Para 4K nítido elige Máxima y una calidad de 20 Mb/s o más.", to: settings)
        addText("Rápido prioriza el movimiento. Original muestra los cursores de FL Studio y otras apps dentro del vídeo.", to: settings)
        addText("La calidad marca el máximo. 40 Mb/s aprovecha enlaces rápidos; la app adapta el vídeo si el Wi-Fi se satura. No depende de la velocidad de Internet.", to: settings)
        let connection = card("Conexión", in: root)
        connection.addArrangedSubview(connectionOverview)
        connectionOverview.widthAnchor.constraint(equalTo: connection.widthAnchor).isActive = true
        connectionOverview.heightAnchor.constraint(equalToConstant: 166).isActive = true
        key.stringValue = rememberedProfile?.key ?? ((try? newPairingKey()) ?? ""); key.isEditable = false; key.isSelectable = true
        copyLink.target = self; copyLink.action = #selector(copyConnectionLink); copyLink.isEnabled = false

        let clipboardChannel = ClipboardSync.shared.register { [weak self] data in self?.engine.sendClipboard(data) }
        engine.onClipboard = { data in ClipboardSync.shared.receive(data, from: clipboardChannel) }
        engine.onLink = { [weak self] link in DispatchQueue.main.async { self?.connectionLink = link; self?.currentSessionLink = link; self?.copyLink.isEnabled = link != nil; self?.updateConnectionActions() } }
        engine.onConfirm = { [weak self] name, code, done in self?.confirmConnection(name: name, code: code, done: done) }
        primary.title = "Hacer disponible este Mac"; primary.target = self; primary.action = #selector(start)
        disconnect.title = "Detener"; disconnect.target = self; disconnect.action = #selector(stop); buttons([primary, disconnect], in: connection)
        addText("Confirma el código en ambos Mac la primera vez. Después se reconectarán solos.", to: connection)
        let sharing = card("CONTROL DESDE EL OTRO MAC", in: root)
        let inputChoices = SenderInputPreferences(screenSlot: screenSlot)
        mouseSwitch.state = inputChoices.mouse ? .on : .off
        keyboardSwitch.state = inputChoices.keyboard ? .on : .off
        mouseSwitch.target = self; mouseSwitch.action = #selector(toggleSenderInput)
        keyboardSwitch.target = self; keyboardSwitch.action = #selector(toggleSenderInput)
        sharing.addArrangedSubview(mouseSwitch); sharing.addArrangedSubview(keyboardSwitch)
        addText("Permite o bloquea por separado el control que llega del otro Mac a esta pantalla. Solo afecta a PRISON DISPLAY; tu ratón y teclado locales siguen funcionando.", to: sharing)
        engine.setInputSharing(mouse: inputChoices.mouse, keyboard: inputChoices.keyboard)
        let tools = card("RATÓN Y COLOCACIÓN", in: root)
        let mousePermission = PrisonSecondaryButton(title: "Permitir ratón y teclado…", target: self, action: #selector(allowMouse))
        let displays = PrisonSecondaryButton(title: "Organizar pantallas", target: self, action: #selector(openDisplays))
        buttons([mousePermission, displays], in: tools)
        tools.addArrangedSubview(settingsState)
        advancedViews.append(settingsState)
        settingsState.font = .systemFont(ofSize: 12); settingsState.textColor = prisonSecondaryText
        settingsState.widthAnchor.constraint(equalTo: tools.widthAnchor).isActive = true
        if screenSlot == 0 {
            // In the main window each tool has its own page; standalone builds keep one list.
            let mapRoot = hosted ? makeToolPage(&mapPage) : root
            let hdmiRoot = hosted ? makeToolPage(&hdmiPage) : root
            let map = card("MAPA DE PANTALLAS Y EQUIPOS", in: mapRoot)
            map.addArrangedSubview(deviceMap)
            deviceMap.translatesAutoresizingMaskIntoConstraints = false
            deviceMap.widthAnchor.constraint(equalTo: map.widthAnchor).isActive = true
            deviceMap.heightAnchor.constraint(equalToConstant: 380).isActive = true
            addText("Así están colocadas tus pantallas y tu PC. Arrastra una pantalla para pegarla a otra: el ratón pasará por ese borde. Arrastra el PC al lado por el que quieres cruzar a él. En gris, las pantallas del otro Mac conectado: solo para verlas, cada Mac coloca las suyas.", to: map)
            let local = card("MONITOR HDMI CON MÁS ESPACIO", in: hdmiRoot)
            addText("1. Conecta el monitor (HDMI, Thunderbolt o USB-C).  2. Elige cuánto espacio quieres.  3. Crear y mostrar. Para volver a la normalidad, Detener.", to: local)
            localDisplay.target = self; localDisplay.action = #selector(localMonitorChanged)
            localResolution.target = self; localResolution.action = #selector(localResolutionChanged)
            row("Monitor", localDisplay, in: local)
            row("Escritorio", localResolution, in: local)
            localRefresh.target = self; localRefresh.action = #selector(refreshLocalDisplays)
            localStart.target = self; localStart.action = #selector(startLocalVirtualDisplay)
            localStop.target = self; localStop.action = #selector(stopLocalVirtualDisplay)
            buttons([localRefresh, localStart, localStop], in: local)
            localStatus.font = .systemFont(ofSize: 12); localStatus.textColor = prisonSecondaryText
            localStatus.setContentCompressionResistancePriority(.required, for: .vertical)
            local.addArrangedSubview(localStatus)
            localStatus.widthAnchor.constraint(equalTo: local.widthAnchor).isActive = true
            addText("El monitor muestra reducido un escritorio más grande que el que ves ahora. No añade píxeles: el texto se ve más pequeño, pero caben más ventanas. En los Mac con chip Apple se reduce por hardware y el ratón va fluido; en los Mac Intel, por software, y el ratón puede ir algo menos suave con los tamaños grandes. Si usas BetterDisplay u otra app parecida con ese monitor, desactívala antes.", to: local)
            if !CommandLine.arguments.contains("--layout-preview") { Self.restoreMonitorAfterCrash() }
            refreshLocalDisplays()
            // A monitor connected or switched on later appears by itself.
            localScreensObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self = self, self.localVirtual == nil else { return }
                self.localDisplayPending?.cancel()
                let work = DispatchWorkItem { [weak self] in if self?.localVirtual == nil { self?.refreshLocalDisplays() } }
                self.localDisplayPending = work; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
            }
            #if UNIFIED && !LEGACY
            buildPCCard(in: hosted ? makeToolPage(&pcPage) : root)
            #endif
        }
        #else
        if !hosted { addText("Convierte este Mac en la pantalla del otro.", to: root) }
        let connection = card("ELEGIR UN MAC", in: root)
        devices.addItem(withTitle: "Buscando Macs disponibles…")
        devices.controlSize = .regular; devices.font = .systemFont(ofSize: 14)
        devices.isHidden = true // Retain selection for keyboard and existing diagnostics.
        connection.addArrangedSubview(devices)
        deviceList.orientation = .vertical; deviceList.alignment = .leading; deviceList.spacing = 10
        connection.addArrangedSubview(deviceList)
        deviceList.widthAnchor.constraint(equalTo: connection.widthAnchor).isActive = true
        renderDevices()
        devices.widthAnchor.constraint(equalTo: connection.widthAnchor).isActive = true
        devices.heightAnchor.constraint(equalToConstant: 34).isActive = true
        addText("Pulsa Conectar junto al Mac que quieres usar. En ese equipo elige Enviar pantalla. La primera vez, confirma el código en ambos.", to: connection)
        configurePairingCallbacks()
        engine.onSearchNeeded = { [weak self] in DispatchQueue.main.async { if self?.hosted != true || self?.workspaceActive == true { self?.browse() } } }
        primary.title = "Conectar al otro Mac"; primary.target = self; primary.action = #selector(start)
        disconnect.title = "Desconectar"; disconnect.target = self; disconnect.action = #selector(stop); buttons([primary, disconnect], in: connection)
        let screen = card("VER PANTALLA", in: root)
        screen.superview?.isHidden = hosted
        let full = PrisonSecondaryButton(title: "Abrir pantalla completa", target: self, action: #selector(fullscreen))
        buttons([full], in: screen)
        addText("Pulsa Esc para salir de pantalla completa.", to: screen)
        let input = card("COMPARTIR RATÓN Y TECLADO", in: root)
        let savedInput = ReceiverPreferences()
        mouseSwitch.state = savedInput.mouse ? .on : .off; video.mouseEnabled = savedInput.mouse
        mouseSwitch.target = self; mouseSwitch.action = #selector(toggleMouse)
        desktopBridge.mouseEnabled = savedInput.mouse; desktopBridge.keyboardEnabled = savedInput.keyboard
        input.addArrangedSubview(mouseSwitch)
        keyboardSwitch.state = savedInput.keyboard ? .on : .off; video.keyboardEnabled = savedInput.keyboard
        keyboardSwitch.target = self; keyboardSwitch.action = #selector(toggleKeyboard)
        input.addArrangedSubview(keyboardSwitch)
        continuousSwitch.state = savedInput.continuous ? .on : .off
        continuous.enabled = savedInput.mouse && savedInput.continuous
        continuousSwitch.target = self; continuousSwitch.action = #selector(toggleContinuous)
        input.addArrangedSubview(continuousSwitch)
        addText("Ratón continuo: con el visor a pantalla completa, empuja el ratón contra el borde y seguirá por las demás pantallas del Mac que envía (su pantalla y la del otro Mac). El teclado escribe donde hagas clic. ⌃⌥Esc vuelve aquí al instante.", to: input)
        addText("Activa cada control por separado. Haz clic en la imagen para usar este teclado en el otro Mac. Al desactivar un control, PRISON DISPLAY deja de transmitirlo; no cambia ajustes del sistema. ⌘Q, ⌘H y ⌘Tab se quedan aquí.", to: input)
        let desktop = card("RATÓN Y TECLADO ENTRE EQUIPOS", in: root)
        if let box = desktop.superview { advancedViews.append(box) }
        desktopToggle.state = savedInput.crossing ? .on : .off
        if savedInput.crossing { desktopStatus.stringValue = "Cruce guardado · se activará cuando llegue la imagen del Mac que envía." }
        desktopToggle.target = self; desktopToggle.action = #selector(toggleDesktop)
        desktop.addArrangedSubview(desktopToggle)
        for edge in DesktopEdge.allCases { desktopEdge.addItem(withTitle: edge.title) }
        desktopEdge.selectItem(at: savedInput.edge)
        desktopBridge.edge = DesktopEdge(rawValue: desktopEdge.indexOfSelectedItem) ?? .right
        desktopEdge.target = self; desktopEdge.action = #selector(changeDesktopEdge)
        row("Posición", desktopEdge, in: desktop)
        addText("Cruza por ese borde para controlar el escritorio propio del Mac que envía. Vuelve por el mismo borde o pulsa ⌃⌥Esc. No mueve ventanas entre las apps propias de los dos equipos.", to: desktop)
        desktopStatus.font = .systemFont(ofSize: 12); desktopStatus.textColor = prisonSecondaryText
        desktop.addArrangedSubview(desktopStatus)
        desktopStatus.widthAnchor.constraint(equalTo: desktop.widthAnchor).isActive = true
        let desktopPermission = PrisonSecondaryButton(title: "Permitir control desde este Mac…", target: self, action: #selector(openDesktopPermission))
        buttons([desktopPermission], in: desktop)
        configureContinuousPointer()
        desktopBridge.sendControl = { [weak self] in self?.engine.sendDesktopControl($0) }
        desktopBridge.sendPointer = { [weak self] in self?.engine.sendPointer($0) }
        desktopBridge.sendKeyboard = { [weak self] in self?.engine.sendKeyboard($0) }
        desktopBridge.onControlChanged = { [weak self] in self?.video.desktopControlActive = $0 }
        desktopBridge.onStatus = { [weak self] in self?.desktopStatus.stringValue = $0 }
        desktopBridge.onDisabled = { [weak self] in
            self?.desktopToggle.state = .off
            self?.saveInputPreferences()
        }
        engine.onConnection = { [weak self] connected in DispatchQueue.main.async { if !connected { self?.desktopBridge.connected = false; self?.continuous.leave(); self?.continuous.edges = 0 } } }
        engine.onFullscreenRequest = { [weak self] in DispatchQueue.main.async { self?.enterViewerFullscreen() } }
        engine.onDesktopControl = { [weak self] message in DispatchQueue.main.async { self?.desktopBridge.reply(message); self?.continuous.reply(message) } }
        let clipboardChannel = ClipboardSync.shared.register { [weak self] data in self?.engine.sendClipboard(data) }
        engine.onClipboard = { data in ClipboardSync.shared.receive(data, from: clipboardChannel) }
        engine.onClear = { [weak self] in DispatchQueue.main.async { self?.presenter.clear(); self?.cursorPresenter.clear(); self?.video.clear() } }
        engine.onPixel = { [weak self] pixel, done in
            guard let self = self else { done(.failed("Visor cerrado.")); return }
            guard !self.hosted || self.workspaceActive else { done(.skipped); return }
            self.presenter.submit(pixel, completion: done)
        }
        engine.onCursorMode = { [weak self] embedded in DispatchQueue.main.async { self?.video.cursorInVideo = embedded } }
        video.onKeyboard = { [weak self] message in self?.engine.sendKeyboard(message) }
        video.onPointer = { [weak self] message in self?.engine.sendPointer(message) }
        _ = cursorPresenter
        engine.onCursor = { [weak self] x, y, visible, permitted in
            self?.cursorPresenter.submit(x: x, y: y, visible: visible, permitted: permitted)
        }
        engine.onInteractiveStateChanged = { [weak self] ready in DispatchQueue.main.async {
            self?.fastInputReady = ready; self?.updateInputState()
        } }
        engine.onInteractivePending = { [weak self] pending in DispatchQueue.main.async {
            self?.fastInputPending = pending; self?.updateInputState()
        } }
        addText("Para usar también el ratón de este Mac, permite su acceso desde la app del Mac que envía.", to: input)
        if !hosted && !CommandLine.arguments.contains("--layout-preview") { browse() }
        #endif
        connection.addArrangedSubview(rememberConnection)
        trustExplanation.stringValue = trustReadError ?? "Guarda este enlace en el Llavero para reconectar sin códigos."
        trustExplanation.font = .systemFont(ofSize: 13); trustExplanation.textColor = prisonSecondaryText
        trustExplanation.setContentCompressionResistancePriority(.required, for: .vertical)
        connection.addArrangedSubview(trustExplanation)
        trustExplanation.widthAnchor.constraint(equalTo: connection.widthAnchor).isActive = true
        recoverConnection.target = self; recoverConnection.action = #selector(restoreRememberedConnection)
        recoverConnection.isHidden = trustReadError == nil
        buttons([recoverConnection], in: connection)
        recoverConnectionRow = connection.arrangedSubviews.last
        recoverConnectionRow?.isHidden = trustReadError == nil
        #if SENDER
        engine.onFirstImage = { [weak self] in DispatchQueue.main.async {
            self?.sessionHasImage = true; self?.rememberCurrentSession()
        } }
        engine.onOptionsApplied = { [weak self] options in DispatchQueue.main.async {
            let image = options.videoWidth == options.width ? "" : " · imagen \(options.videoWidth) × \(options.videoHeight)"
            self?.settingsState.stringValue = "Aplicados · escritorio \(options.width) × \(options.height)\(image) · objetivo \(options.fps) FPS · hasta \(options.bitrate / 1_000_000) Mb/s"
        } }
        #else
        engine.onSessionActive = { [weak self] in DispatchQueue.main.async {
            self?.sessionHasImage = true; self?.rememberCurrentSession(); self?.renderDevices()
            if self?.showViewerWhenConnected == true { self?.showViewerWhenConnected = false; self?.showViewer() }
        } }
        #endif
        let stateCard = card("ESTADO", in: root)
        connectionState.font = .systemFont(ofSize: 16, weight: .semibold)
        inputState.font = .systemFont(ofSize: 13); inputState.textColor = prisonSecondaryText
        for label in [connectionState, inputState] {
            stateCard.addArrangedSubview(label)
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            label.widthAnchor.constraint(equalTo: stateCard.widthAnchor).isActive = true
        }
        engine.onPhase = { [weak self] phase in DispatchQueue.main.async { self?.displayPhase(phase) } }
        status.font = .systemFont(ofSize: 14, weight: .medium); status.textColor = .white; stateCard.addArrangedSubview(status)
        status.setContentCompressionResistancePriority(.required, for: .vertical)
        status.heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
        status.widthAnchor.constraint(equalTo: stateCard.widthAnchor).isActive = true
        metrics.isHidden = true
        metrics.font = .systemFont(ofSize: 11); metrics.textColor = prisonSecondaryText; stateCard.addArrangedSubview(metrics)
        metrics.setContentCompressionResistancePriority(.required, for: .vertical)
        metrics.lineBreakMode = .byWordWrapping; metrics.maximumNumberOfLines = 3; metrics.widthAnchor.constraint(equalTo: stateCard.widthAnchor).isActive = true
        primary.bezelStyle = .rounded; primary.bezelColor = prisonAccent; if #available(macOS 10.14, *) { primary.contentTintColor = .white }; primary.font = .systemFont(ofSize: 14, weight: .semibold)
        primary.keyEquivalent = "\r"
        let help = PrisonSecondaryButton(title: "¿No aparece el Mac? Conectar con enlace…", target: self, action: #selector(toggleManualHelp))
        manualHelpButton = help; root.addArrangedSubview(help)
        help.heightAnchor.constraint(equalToConstant: 38).isActive = true
        help.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true
        let manual = card("CONEXIÓN POR ENLACE", in: root)
        manualView = manual.superview
        #if SENDER
        addText("Si el otro Mac no encuentra este equipo, copia el enlace y pégalo en su app.", to: manual)
        buttons([copyLink], in: manual)
        #else
        addText("Si no aparece el otro Mac, copia allí el enlace y pégalo aquí.", to: manual)
        let pasteLink = PrisonSecondaryButton(title: "Pegar enlace de conexión", target: self, action: #selector(pasteConnectionLink))
        buttons([pasteLink], in: manual)
        #endif
        if !hosted { addText("PRISON DISPLAY  ·  v\(AppVersion.current)  ·  Conexión local cifrada", to: root) }
        if hosted, let box = connection.superview { root.removeArrangedSubview(box); root.insertArrangedSubview(box, at: 1) }
        // Keep the actionable computer list ahead of secondary diagnostics.
        if let box = stateCard.superview {
            root.removeArrangedSubview(box); root.insertArrangedSubview(box, at: hosted ? 2 : 1)
        }
        engine.onStatus = { [weak self] text in DispatchQueue.main.async {
            guard let self = self else { return }
            if self.currentPhase != .streaming && self.status.stringValue != text {
                os_log("%{public}@ · %{public}@", log: OSLog(subsystem: "local.prisondisplay", category: "detail"), type: .default, Host.current().localizedName ?? "Este Mac", text)
            }
            self.status.stringValue = text; self.video.updateStatus(text)
        } }
        #if !SENDER
        engine.onPeerConnected = { [weak self] name in DispatchQueue.main.async {
            self?.connectedPeerName = name; self?.updateConnectionActions()
        } }
        #endif
        engine.onMetrics = { [weak self] text in DispatchQueue.main.async { self?.metrics.stringValue = text; self?.metrics.isHidden = self?.expertMode != true || text.isEmpty } }
        updateConnectionActions()
        setExpertMode(false)
        window.center()
        if !hosted && !CommandLine.arguments.contains("--layout-preview") {
            window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
            #if SENDER
            start() // Advertise immediately; capture still requires an authenticated receiver.
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.updateInputState() }
            #endif
            // Only one read, after the window exists, off the main thread. A
            // cancelled authorization stays cancelled until an explicit retry.
            readRememberedConnection()
        }
    }
    func activateWorkspace() {
        guard !workspaceActive else { return }
        workspaceActive = true
        guard !CommandLine.arguments.contains("--layout-preview") else { return }
        #if SENDER
        if rememberedProfile == nil { start() }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.updateInputState() }
        #else
        browse()
        #endif
        readRememberedConnection()
    }
    func deactivateWorkspace() {
        workspaceActive = false
        cancelTrustRecovery(); permissionTimer?.invalidate(); permissionTimer = nil
        #if SENDER
        engine.releasePointerBeforeExit()
        if screenSlot == 0 { stopLocalVirtualDisplay() }
        #else
        awaitingPairing = false; pairingAttempt = UUID()
        desktopBridge.stop(); video.releaseLocalButtons(); video.releaseKeyboard(); presenter.clear(); cursorPresenter.clear(); video.clear()
        pairing.queue.async { self.pairing.stop() }
        discoveryRetry?.cancel(); discoveryRetry = nil; discoveryGeneration = UUID()
        browser?.cancel(); browser = nil
        viewer?.orderOut(nil)
        #endif
        engine.stop()
    }
    func displayPeerName(_ name: String) {
        connectedPeerName = name; updateConnectionActions()
    }
    func displayPhase(_ phase: StreamPhase) {
        // Connection metadata only: no images, credentials, keys or input content.
        // Enables verification of the receiver's actual UI state over the already
        // authorized diagnostic connection without automating its desktop.
        #if SENDER
        let role = "Enviar \(screenSlot + 1)"
        #else
        let role = "Recibir"
        #endif
        os_log("%{public}@ v%{public}@ · %{public}@", log: OSLog(subsystem: "local.prisondisplay", category: "connection"), type: .default, role, AppVersion.current, phase.title)
        if hosted && !workspaceActive && !CommandLine.arguments.contains("--layout-preview") { return }
        currentPhase = phase; connectionOverview.live = phase == .streaming; updateConnectionActions()
        connectionState.stringValue = phase.title; connectionState.textColor = phase.color
        #if !SENDER
        desktopBridge.connected = phase == .streaming
        if phase == .streaming, desktopToggle.state == .on, !desktopBridge.isActive, !CommandLine.arguments.contains("--layout-preview") {
            do { try desktopBridge.start() }
            catch { desktopToggle.state = .off; desktopStatus.stringValue = "\(error)" }
        }
        #endif
        if phase != .streaming && phase != .applying {
            inputPermitted = nil; sessionHasImage = false; fastInputReady = false; fastInputPending = false
        }
        updateInputState()
    }
    func updateConnectionActions() {
        connectionOverview.remoteName = connectedPeerName ?? rememberedProfile?.host.replacingOccurrences(of: ".local", with: "") ?? "Otra pantalla"
        let ready = currentPhase == .idle || currentPhase == .failed || currentPhase == .available
        let live = currentPhase == .streaming || currentPhase == .applying
        #if SENDER
        primary.isEnabled = ready && connectionLink == nil && currentPhase != .available
        primary.title = live ? "Conectado a \(connectedPeerName ?? "otro Mac")" : (currentPhase == .available ? "Este Mac está disponible" : (ready ? "Iniciar conexión" : "Conectando…"))
        disconnect.isEnabled = !ready || connectionLink != nil || currentPhase == .available
        #else
        primary.isEnabled = ready && !endpoints.isEmpty
        primary.title = live ? "Conectado a \(connectedPeerName ?? "otro Mac")" : (ready ? "Conectar al otro Mac" : "Conectando…")
        devices.isEnabled = ready
        renderDevices()
        disconnect.isEnabled = !ready
        #endif
    }
    func updateInputState() {
        #if SENDER
        inputState.stringValue = AXIsProcessTrusted() ? "Control desde el otro Mac · permiso concedido" : "Control desde el otro Mac · falta Accesibilidad en este Mac"
        #else
        guard currentPhase == .streaming else {
            inputState.stringValue = "Ratón y teclado · esperando imagen y permiso del Mac que envía"
            return
        }
        if inputPermitted == true {
            let transport = fastInputPending ? "preparando canal rápido" : (fastInputReady ? "canal rápido conectado" : "canal de vídeo")
            inputState.stringValue = "Ratón · \(video.mouseEnabled ? "activado" : "desactivado") · \(transport). Teclado · " + (video.keyboardEnabled ? "activado" : "desactivado")
        } else if inputPermitted == false {
            inputState.stringValue = "Ratón y teclado · falta Accesibilidad en el Mac que envía"
        } else { inputState.stringValue = "Ratón y teclado · comprobando permiso del Mac que envía…" }
        #endif
    }
    func sectionLabel(_ text: String, in stack: NSStackView) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .bold); label.textColor = prisonAccent
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        stack.addArrangedSubview(label)
        if stack.edgeInsets.top > 0 { stack.setCustomSpacing(6, after: label) }
    }
    // A separate scrolling page (map, HDMI, PC) shown from the main window's sidebar.
    private(set) var mapPage: NSView?, hdmiPage: NSView?, pcPage: NSView?
    private func makeToolPage(_ page: inout NSView?) -> NSStackView {
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        let root = PrisonStack(); root.orientation = .vertical; root.alignment = .leading; root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 12, left: 24, bottom: 24, right: 24); root.translatesAutoresizingMaskIntoConstraints = false
        let document = PrisonDocument(); document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document; document.addSubview(root)
        let fill = root.widthAnchor.constraint(equalTo: document.widthAnchor); fill.priority = .defaultHigh
        NSLayoutConstraint.activate([document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), root.centerXAnchor.constraint(equalTo: document.centerXAnchor), root.topAnchor.constraint(equalTo: document.topAnchor), root.bottomAnchor.constraint(equalTo: document.bottomAnchor), root.widthAnchor.constraint(lessThanOrEqualTo: document.widthAnchor), root.widthAnchor.constraint(lessThanOrEqualToConstant: 920), fill])
        page = scroll
        return root
    }
    func card(_ title: String, in stack: NSStackView) -> NSStackView {
        // Constrain the contents directly to the card. NSBox content geometry differs on Catalina.
        let box = NSView(); box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(calibratedRed: 0.105, green: 0.115, blue: 0.14, alpha: 1).cgColor
        box.layer?.borderColor = NSColor(calibratedRed: 0.19, green: 0.20, blue: 0.23, alpha: 1).cgColor
        box.layer?.borderWidth = 1; box.layer?.cornerRadius = 12
        box.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -(stack.edgeInsets.left + stack.edgeInsets.right)).isActive = true
        let inner = PrisonStack(); inner.orientation = .vertical; inner.alignment = .leading; inner.spacing = 10
        inner.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(inner)
        NSLayoutConstraint.activate([inner.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 18), inner.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -18), inner.topAnchor.constraint(equalTo: box.topAnchor, constant: 18), inner.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -18)])
        sectionLabel(title, in: inner)
        return inner
    }
    func addText(_ text: String, to stack: NSStackView) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 13); label.textColor = prisonSecondaryText
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        stack.addArrangedSubview(label)
        label.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -(stack.edgeInsets.left + stack.edgeInsets.right)).isActive = true
    }
    func row(_ text: String, _ control: NSView, in stack: NSStackView) {
        let row = NSStackView(); row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 16
        let label = NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 14, weight: .medium)
        label.widthAnchor.constraint(equalToConstant: 100).isActive = true
        row.addArrangedSubview(label); row.addArrangedSubview(control); stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.widthAnchor.constraint(equalTo: row.widthAnchor, constant: -116).isActive = true
        control.heightAnchor.constraint(equalToConstant: 34).isActive = true
        control.setContentCompressionResistancePriority(.required, for: .vertical)
        if let popup = control as? NSPopUpButton { popup.font = .systemFont(ofSize: 14); popup.controlSize = .regular }
    }
    func buttons(_ controls: [NSButton], in stack: NSStackView) {
        for button in controls {
            button.bezelStyle = .rounded; button.controlSize = .regular
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.heightAnchor.constraint(equalToConstant: 42).isActive = true
            button.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        let row = NSStackView(views: controls); row.orientation = .horizontal
        row.distribution = .fillEqually; row.spacing = 14; row.alignment = .centerY
        stack.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    func rememberCurrentSession() {
        guard !hosted || workspaceActive else { return }
        guard rememberConnection.state == .on, !trustWritePending else { return }
        guard sessionHasImage, let link = currentSessionLink else {
            trustExplanation.stringValue = "Se guardará cuando llegue la primera imagen del otro Mac."
            return
        }
        do {
            let profile = try TrustedProfile(link)
            if rememberedProfile == profile { trustExplanation.stringValue = "Conexión guardada · reconexión sin códigos al abrir las apps."; return }
            trustWritePending = true; rememberConnection.isEnabled = false; recoverConnection.isEnabled = false
            trustExplanation.stringValue = "Guardando la conexión en el Llavero…"
            trustQueue.async { [weak self] in
                guard let self = self else { return }
                let result = Result { try self.trustStore.save(profile) }
                DispatchQueue.main.async {
                    self.trustWritePending = false; self.rememberConnection.isEnabled = !self.trustReadPending; self.recoverConnection.isEnabled = !self.trustReadPending
                    do {
                        try result.get(); self.rememberedProfile = profile
                        #if !SENDER
                        self.renderDevices()
                        #endif
                        self.trustReadError = nil; self.recoverConnection.isHidden = true; self.recoverConnectionRow?.isHidden = true
                        self.trustExplanation.stringValue = "Conexión guardada · reconexión sin códigos al abrir las apps."
                        // A new authenticated session may have arrived while the
                        // write was pending; persist its latest endpoint too.
                        if self.sessionHasImage { self.rememberCurrentSession() }
                    }
                    catch { self.trustExplanation.stringValue = "No se guardó la conexión: \(error)"; self.rememberConnection.state = .off }
                }
            }
        } catch { trustExplanation.stringValue = "\(error)"; rememberConnection.state = .off }
    }
    @objc func restoreRememberedConnection() { readRememberedConnection(allowInteraction: true) }
    func readRememberedConnection(allowInteraction: Bool = false) {
        guard ReconnectPreference.enabled(account: trustAccount) else { return }
        // A role change can reuse a previously authorized in-memory profile.
        // Never expand access or change the Keychain item's policy.
        if let profile = rememberedProfile {
            guard !CommandLine.arguments.contains("--layout-preview") else { return }
            #if SENDER
            key.stringValue = profile.key; start()
            #else
            do { connect(try profile.link(), previouslyApproved: true, quiet: true) } catch { engine.reportStartFailure("\(error)") }
            #endif
            return
        }
        guard !trustReadPending, !trustWritePending else { return }
        let token = UUID(); trustRecovery = token; trustReadPending = true
        recoverConnection.isEnabled = false; rememberConnection.isEnabled = false
        trustExplanation.stringValue = allowInteraction ? "Esperando la autorización del Llavero. Completa la confirmación de macOS o cancélala." : "Recuperando la conexión guardada…"
        let request = loadRememberedConnection ?? { [trustStore] in try trustStore.load(allowInteraction: $0) }
        trustQueue.async { [weak self] in
            let result = Result { try request(allowInteraction) }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.trustReadPending = false; self.recoverConnection.isEnabled = true; self.rememberConnection.isEnabled = !self.trustWritePending
                guard self.trustRecovery == token else { return }
                self.trustRecovery = nil
                do {
                    guard let profile = try result.get() else {
                        self.trustExplanation.stringValue = "Primera conexión: pulsa el Mac disponible y confirma el código una sola vez."
                        self.recoverConnection.isHidden = true; self.recoverConnectionRow?.isHidden = true
                        return
                    }
                    let link = try profile.link()
                    self.rememberedProfile = profile; self.trustReadError = nil
                    #if !SENDER
                    self.renderDevices()
                    #endif
                    self.rememberConnection.state = .on
                    self.trustExplanation.stringValue = "Conexión recuperada. Se conserva en el Llavero de este Mac."
                    self.recoverConnection.isHidden = true
                    self.recoverConnectionRow?.isHidden = true
                    // Layout diagnostics inject the read and never start a stream.
                    if CommandLine.arguments.contains("--layout-preview") { return }
                    #if SENDER
                    self.key.stringValue = profile.key; self.start()
                    #else
                    self.connect(link, previouslyApproved: true, quiet: true)
                    #endif
                } catch {
                    let message = "\(error)"
                    // First try a silent Keychain read. Some macOS versions or
                    // renewed app signatures deny that read until the user has
                    // approved this app again. Retry once with normal Keychain
                    // interaction so a saved screen can reconnect on launch;
                    // if macOS still denies it, retain the explicit recovery UI.
                    if !allowInteraction && message.contains("El Llavero necesita autorización") {
                        self.trustRecovery = nil
                        self.readRememberedConnection(allowInteraction: true)
                        return
                    }
                    self.trustReadError = message; self.trustExplanation.stringValue = message
                    self.recoverConnection.isHidden = false; self.recoverConnectionRow?.isHidden = false
                }
            }
        }
    }
    func cancelTrustRecovery() {
        if trustRecovery != nil { trustExplanation.stringValue = "Recuperación cancelada. Puedes volver a intentarlo o conectar normalmente." }
        trustRecovery = nil
        recoverConnection.isEnabled = !trustReadPending && !trustWritePending; rememberConnection.isEnabled = !trustReadPending && !trustWritePending
    }
    @objc func toggleRemember() {
        if !CommandLine.arguments.contains("--layout-preview") { ReconnectPreference.save(rememberConnection.state == .on, account: trustAccount) }
        if rememberConnection.state == .on { rememberCurrentSession(); return }
        cancelTrustRecovery()
        guard !trustWritePending else { return }
        trustWritePending = true; rememberConnection.isEnabled = false; recoverConnection.isEnabled = false
        trustExplanation.stringValue = "Retirando la conexión guardada del Llavero…"
        sessionHasImage = false; currentSessionLink = nil
        stop()
        #if SENDER
        if let next = try? newPairingKey() { key.stringValue = next }
        #endif
        trustQueue.async { [weak self] in
            guard let self = self else { return }
            let result = Result { try self.trustStore.forget() }
            DispatchQueue.main.async {
                self.trustWritePending = false; self.rememberConnection.isEnabled = !self.trustReadPending; self.recoverConnection.isEnabled = !self.trustReadPending
                do {
                    try result.get(); self.rememberedProfile = nil
                    #if !SENDER
                    self.renderDevices()
                    #endif
                    self.trustReadError = nil; self.recoverConnection.isHidden = true; self.recoverConnectionRow?.isHidden = true
                    self.trustExplanation.stringValue = "Conexión olvidada. Para retirar el acceso, desmarca Recordar también en el otro Mac."
                } catch {
                    self.trustExplanation.stringValue = "No se pudo olvidar la conexión: \(error)"; self.rememberConnection.state = .on
                }
            }
        }
    }
    @objc func start() {
        cancelTrustRecovery()
        sessionHasImage = false
        do {
            #if SENDER
            engine.stop()
            engine.screenSlot = screenSlot
            engine.discoveryLabel = (Host.current().localizedName ?? "Este Mac") + " · Pantalla \(screenSlot + 1)"
            try engine.start(key: key.stringValue, options: selectedOptions(), rememberedService: rememberedProfile?.serviceName)
            #else
            guard endpoints.indices.contains(devices.indexOfSelectedItem) else { throw AireError("No aparece ningún Mac disponible. Abre la app del Mac que envía y comprueba que indica Disponible para conectar.") }
            let endpoint = endpoints[devices.indexOfSelectedItem]
            discoveryRetry?.cancel(); discoveryRetry = nil; discoveryGeneration = UUID()
            browser?.cancel(); browser = nil
            configurePairingCallbacks(); awaitingPairing = true
            engine.beginPairing(); displayPhase(.connecting); status.stringValue = "Solicitando conexión al otro Mac…"
            if let request = requestDeviceConnection { request(endpoint) }
            else { pairing.queue.async { self.pairing.start(endpoint: endpoint) } }
            #endif
        } catch { engine.reportStartFailure("\(error)") }
    }
    @objc func stop() {
        cancelTrustRecovery()
        #if !SENDER
        showViewerWhenConnected = false
        awaitingPairing = false; pairingAttempt = UUID()
        discoveryRetry?.cancel(); discoveryRetry = nil; discoveryGeneration = UUID()
        browser?.cancel(); browser = nil
        #endif
        engine.stop(); metrics.stringValue = ""; metrics.isHidden = true
        #if !SENDER
        pairing.queue.async { self.pairing.stop() }
        desktopBridge.stop(); video.releaseLocalButtons(); video.releaseKeyboard()
        presenter.clear(); cursorPresenter.clear(); video.clear(); viewer?.orderOut(nil)
        if !hosted || workspaceActive { browse() }
        #endif
    }
    @objc func about() {
        let alert = NSAlert(); alert.messageText = "PRISON DISPLAY v\(AppVersion.current)"; alert.informativeText = "La pantalla de un Mac, en otro Mac. Conexión local cifrada, pantalla ampliada o duplicada y ajustes en directo."; alert.runModal()
    }
    func confirmConnection(name: String, code: String, done: @escaping (Bool) -> Void) {
        DispatchQueue.main.async {
            guard !self.hosted || self.workspaceActive else { done(false); return }
            NSApp.activate(ignoringOtherApps: true)
            self.cancelTrustRecovery()
            let alert = NSAlert(); alert.messageText = "Conectar con \(name)"
            alert.informativeText = "Código: \(code)\n\nComprueba que los dos Mac muestran el mismo código antes de aceptar."
            alert.addButton(withTitle: "Coincide: conectar"); alert.addButton(withTitle: "Cancelar")
            done(alert.runModal() == .alertFirstButtonReturn)
        }
    }
    #if SENDER
    func selectedOptions() -> StreamOptions {
        let profile = DisplayResolutionProfile.all.indices.contains(resolution.selectedTag()) ? DisplayResolutionProfile.all[resolution.selectedTag()] : DisplayResolutionProfile.all[0]
        let video = StreamOutputProfile.all[max(0, output.indexOfSelectedItem)].size(forDesktopWidth: profile.width, height: profile.height)
        return StreamOptions(extend: mode.indexOfSelectedItem == 0, width: profile.width, height: profile.height,
            fps: fps.indexOfSelectedItem == 0 ? 60 : 30,
            bitrate: VideoQualityProfile.all[quality.indexOfSelectedItem].ceiling, nativeCursor: cursorStyle.indexOfSelectedItem == 1,
            outputWidth: video.width, outputHeight: video.height)
    }
    // Grouped by shape, ordered by size; each item's tag is its stable preference index.
    private func fillResolutionMenu() {
        resolution.removeAllItems(); resolution.autoenablesItems = false
        guard let menu = resolution.menu else { return }
        var group = ""
        for index in DisplayResolutionProfile.menuOrder {
            let profile = DisplayResolutionProfile.all[index]
            if profile.aspect != group {
                if !group.isEmpty { let separator = NSMenuItem.separator(); separator.tag = -1; menu.addItem(separator) }
                let header = NSMenuItem(title: profile.aspect == "16:9" ? "Panorámico 16:9 · monitores y TV" : "16:10 · pantallas de MacBook", action: nil, keyEquivalent: "")
                header.isEnabled = false; header.tag = -1; menu.addItem(header); group = profile.aspect
            }
            let item = NSMenuItem(title: profile.title, action: nil, keyEquivalent: ""); item.tag = index; item.indentationLevel = 1; menu.addItem(item)
        }
    }
    // Native pixel size of a physical monitor: its largest 1× mode.
    private func nativeSize(_ id: CGDirectDisplayID) -> (Int, Int)? {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        // 1× modes only: scaled duplicates (1024×576 drawn at 2048×1152) are not
        // the panel. Prefer the mode the monitor marks as native.
        let real = modes.filter { $0.isUsableForDesktopGUI() && $0.pixelWidth == $0.width && $0.pixelHeight == $0.height }
        let area: (CGDisplayMode, CGDisplayMode) -> Bool = { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }
        let native = real.filter { $0.ioFlags & 0x0200_0000 != 0 }
        guard let best = native.max(by: area) ?? real.max(by: area) else { return nil }
        return (best.pixelWidth, best.pixelHeight)
    }
    // The size the monitor shows now when it is a 1× mode chosen for it (a TV on
    // VGA announces 1920 × 1080 but only looks right at 1280 × 1024); otherwise
    // its native size (a Retina-style scaled mode is not the panel).
    // The size the monitor looks like now (macOS «parece …»): a 4K monitor used
    // as 1920 × 1080 starts from 1920 × 1080, not from its 3840 × 2160 pixels,
    // so «more space» stays readable. Its pixels only if nothing better is known.
    private func baseSize(_ id: CGDirectDisplayID) -> (Int, Int)? {
        if let mode = CGDisplayCopyDisplayMode(id), mode.width >= 640, mode.height >= 400 { return (mode.width, mode.height) }
        return nativeSize(id)
    }
    private func updateLocalResolutions() {
        let index = localDisplay.indexOfSelectedItem
        let native = localDisplayIDs.indices.contains(index) ? baseSize(localDisplayIDs[index]) : nil
        // Without a monitor there is nothing to offer (no oversized default).
        localProfiles = localDisplayIDs.indices.contains(index) ? (native.map { DisplayResolutionProfile.local(nativeWidth: $0.0, nativeHeight: $0.1) } ?? DisplayResolutionProfile.local) : []
        localResolution.removeAllItems()
        localResolution.addItems(withTitles: localProfiles.map { $0.title })
        if localProfiles.isEmpty { localResolution.addItem(withTitle: "Conecta un monitor") }
        // Keep the saved size if this monitor offers it; otherwise the smallest:
        // a little more space first, more only if the user asks for it.
        let saved = LocalVirtualDisplayPreferences().size
        let choice = localProfiles.firstIndex(where: { "\($0.width)x\($0.height)" == saved }) ?? 0
        localResolution.selectItem(at: choice)
        if let size = native, localVirtual == nil, !localProfiles.isEmpty {
            localStatus.stringValue = "Monitor de \(size.0) × \(size.1). Elige cuánto espacio quieres: ×1,1 es solo un poco más; ×2, el doble de ancho y alto."
        }
    }
    @objc func localMonitorChanged() { refreshLocalDisplays() }
    @objc func localResolutionChanged() {
        guard localProfiles.indices.contains(localResolution.indexOfSelectedItem) else { return }
        let profile = localProfiles[localResolution.indexOfSelectedItem]
        var saved = LocalVirtualDisplayPreferences(); saved.size = "\(profile.width)x\(profile.height)"; saved.save()
        // A new size takes effect now: running, the desktop is made again at it.
        if localVirtual != nil {
            stopLocalVirtualDisplay(); startLocalVirtualDisplay()
        } else {
            localStatus.stringValue = "\(profile.width) × \(profile.height) elegido. Pulsa Crear y mostrar para verlo en el monitor."
            localStatusHold = Date().addingTimeInterval(8)
        }
    }
    // Where a bigger desktop goes so it touches the Mac's screen by the same edge
    // as the monitor did: above keeps its bottom edge, left keeps its right edge.
    static func anchoredOrigin(monitor: CGRect, main: CGRect, size: CGSize) -> CGPoint {
        if monitor.maxY <= main.minY { return CGPoint(x: monitor.minX, y: monitor.maxY - size.height) }
        if monitor.maxX <= main.minX { return CGPoint(x: monitor.maxX - size.width, y: monitor.minY) }
        return monitor.origin
    }
    // The monitor's own size while the bigger desktop is on, so that a crash or
    // a forced quit cannot leave it changed: the next launch puts it back.
    static let monitorModeKey = "PrisonDisplay.localVirtual.monitorMode"
    private static func monitorKey(_ id: CGDirectDisplayID) -> String { String(format: "%x-%x-%x", CGDisplayVendorNumber(id), CGDisplayModelNumber(id), CGDisplaySerialNumber(id)) }
    static func rememberMonitorMode(_ id: CGDirectDisplayID, _ mode: CGDisplayMode?) {
        guard let mode = mode else { return }
        UserDefaults.standard.set(["monitor": monitorKey(id), "width": mode.width, "height": mode.height, "pixelWidth": mode.pixelWidth, "pixelHeight": mode.pixelHeight, "refresh": Int(mode.refreshRate.rounded())] as [String: Any], forKey: monitorModeKey)
    }
    static func restoreMonitorAfterCrash() {
        guard let saved = UserDefaults.standard.dictionary(forKey: monitorModeKey) else { return }
        UserDefaults.standard.removeObject(forKey: monitorModeKey)
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        guard CGGetOnlineDisplayList(32, &ids, &count) == .success,
              let id = ids.prefix(Int(count)).first(where: { monitorKey($0) == saved["monitor"] as? String && CGDisplayVendorNumber($0) != 0xA1DE }) else { return }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        if CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay { CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay) }
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        if let mode = modes.first(where: { $0.width == saved["width"] as? Int && $0.height == saved["height"] as? Int && $0.pixelWidth == saved["pixelWidth"] as? Int && $0.pixelHeight == saved["pixelHeight"] as? Int && Int($0.refreshRate.rounded()) == saved["refresh"] as? Int }) {
            CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
        }
        CGCompleteDisplayConfiguration(config, .forSession)
    }
    // A mirroring monitor is not an NSScreen: keep the name it had before.
    private var localNames: [CGDirectDisplayID: String] = [:]
    private var localStatusHold = Date.distantPast
    private func localDisplayName(_ id: CGDirectDisplayID, number: Int) -> String {
        if #available(macOS 10.15, *), let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }) { localNames[id] = screen.localizedName; return screen.localizedName }
        return localNames[id] ?? "Monitor externo \(number + 1)"
    }
    // One transaction: macOS takes a snapshot when it begins, so a second one
    // started while the monitor still mirrors would put the mirror back.
    private func configureLocalMonitor(_ target: CGDirectDisplayID, mirrorOf master: CGDirectDisplayID, restoreOrigin: CGPoint? = nil, mode: CGDisplayMode? = nil) -> Bool {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success else { return false }
        var valid = CGConfigureDisplayMirrorOfDisplay(configuration, target, master) == .success
        if valid, let origin = restoreOrigin {
            valid = CGConfigureDisplayOrigin(configuration, target, Int32(origin.x.rounded()), Int32(origin.y.rounded())) == .success
        }
        if valid, let mode = mode { CGConfigureDisplayWithDisplayMode(configuration, target, mode, nil) }
        guard valid else { CGCancelDisplayConfiguration(configuration); return false }
        return CGCompleteDisplayConfiguration(configuration, .forSession) == .success
    }
    private func waitForUnmirror(_ target: CGDirectDisplayID, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while CGDisplayMirrorsDisplay(target) != kCGNullDirectDisplay && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        return CGDisplayMirrorsDisplay(target) == kCGNullDirectDisplay
    }
    private func waitForLocalDisplay(_ id: CGDirectDisplayID, width: Int, height: Int, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        func ready() -> Bool {
            CGDisplayIsOnline(id) != 0 && CGDisplayPixelsWide(id) == width && CGDisplayPixelsHigh(id) == height
        }
        while !ready() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        return ready()
    }
    private func waitForMirror(_ target: CGDirectDisplayID, of master: CGDirectDisplayID, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while CGDisplayMirrorsDisplay(target) != master && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        return CGDisplayMirrorsDisplay(target) == master
    }
    private func waitForHardwareMirror(_ target: CGDirectDisplayID, of master: CGDirectDisplayID, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        func ready() -> Bool { CGDisplayMirrorsDisplay(target) == master && CGDisplayIsInHWMirrorSet(target) != 0 }
        while !ready() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        return ready()
    }
    // From the live list: CGDisplayIsOnline keeps answering yes for a while
    // after a virtual display is gone (the wait used to last its whole 15 s).
    private func inOnlineList(_ id: CGDirectDisplayID) -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32); var count: UInt32 = 0
        guard CGGetOnlineDisplayList(32, &ids, &count) == .success else { return CGDisplayIsOnline(id) != 0 }
        return ids.prefix(Int(count)).contains(id)
    }
    private func waitForLocalDisplayRemoval(_ id: CGDirectDisplayID, timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while inOnlineList(id) && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        return !inOnlineList(id)
    }
    #if UNIFIED && !LEGACY
    private func buildPCCard(in root: NSStackView) {
        let pc = card("PC CON WINDOWS · RATÓN Y TECLADO", in: root)
        let saved = PCLinkSettings.load(readKey: false)
        pcHost.stringValue = saved.host; pcHost.placeholderString = "Dirección que muestra el PC, p. ej. 10.0.0.13"
        pcKey.placeholderString = saved.enabled ? "Guardada en el Llavero" : "Clave de 32 caracteres que muestra el PC"
        for field in [pcHost, pcKey] { field.font = .systemFont(ofSize: 14); field.heightAnchor.constraint(equalToConstant: 30).isActive = true }
        for edge in DesktopEdge.allCases { pcEdge.addItem(withTitle: edge.title.replacingOccurrences(of: "este Mac", with: "mis pantallas")) }
        pcEdge.selectItem(at: saved.edge)
        pcEdge.target = self; pcEdge.action = #selector(changePCEdge)
        addText("1. Abre PRISON DISPLAY en el PC.  2. Pulsa Buscar y emparejar.  3. Comprueba que el código es el mismo en los dos y acepta.", to: pc)
        pcPair.target = self; pcPair.action = #selector(pairPC)
        buttons([pcPair], in: pc)
        row("El PC está", pcEdge, in: pc)
        sectionLabel("O A MANO, CON LA DIRECCIÓN Y LA CLAVE DEL PC", in: pc)
        row("Dirección", pcHost, in: pc); row("Clave", pcKey, in: pc)
        pcConnect.target = self; pcConnect.action = #selector(connectPC)
        pcDisconnect.target = self; pcDisconnect.action = #selector(disconnectPC); pcDisconnect.isEnabled = saved.enabled
        buttons([pcConnect, pcDisconnect], in: pc)
        pcStatus.font = .systemFont(ofSize: 12); pcStatus.textColor = prisonSecondaryText
        pc.addArrangedSubview(pcStatus); pcStatus.widthAnchor.constraint(equalTo: pc.widthAnchor).isActive = true
        addText("Lleva el ratón al borde elegido de tus pantallas y pasará al PC con el teclado: ⌘C/⌘V funcionan como Ctrl+C/Ctrl+V y ⌥2 escribe @. Vuelve por el mismo borde o pulsa ⌃⌥Esc. Necesita el permiso de Accesibilidad de este Mac.", to: pc)
        let link = WindowsLink.shared
        link.bridge.edge = DesktopEdge(rawValue: saved.edge) ?? .right
        let pcClipboard = ClipboardSync.shared.register { data in link.sendClipboard(data) }
        link.windowsUpdate = {
            guard AppUpdater.enabled, let folder = AppUpdater.updatesFolder,
                  let version = try? String(contentsOf: folder.appendingPathComponent("windows-version.txt"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
                  Wire.normalizedVersion(version) != nil else { return nil }
            let exe = folder.appendingPathComponent("PRISON-DISPLAY-PC-Windows.exe")
            return FileManager.default.fileExists(atPath: exe.path) ? (exe, version) : nil
        }
        link.streamUpdate = { file, version, send in try AppUpdater.stream(file, version: version, send: send) }
        link.onClipboard = { data in ClipboardSync.shared.receive(data, from: pcClipboard) }
        link.onStatus = { [weak self] text in self?.pcStatus.stringValue = text }
        link.onConnected = { [weak self] name in
            self?.deviceMap.pcConnected = name != nil
            self?.pcConnect.title = name == nil ? "Conectar" : "Conectado · \(name!)"
            if let name = name { self?.deviceMap.pcName = name; UserDefaults.standard.set(name, forKey: "PrisonDisplay.pc.name") }
        }
        deviceMap.pcName = saved.enabled ? (UserDefaults.standard.string(forKey: "PrisonDisplay.pc.name") ?? "PC") : nil
        deviceMap.pcEdge = DesktopEdge(rawValue: saved.edge) ?? .right
        deviceMap.onPCEdge = { [weak self] edge in self?.pcEdge.selectItem(at: edge.rawValue); self?.changePCEdge() }
        link.bridge.onDisabled = { [weak self] in self?.pcStatus.stringValue = "macOS pausó el control del PC. Pulsa Conectar para reanudarlo." }
        // Reconnect a saved PC after launch; reading the key may need the Keychain.
        if saved.enabled, !CommandLine.arguments.contains("--layout-preview") {
            DispatchQueue.global(qos: .userInitiated).async {
                let stored = PCLinkSettings.load()
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    // Without its key the PC cannot be reached: say so instead of waiting in silence.
                    guard !stored.key.isEmpty else {
                        self.pcKey.placeholderString = "Clave de 32 caracteres que muestra el PC"
                        self.pcStatus.stringValue = "Este Mac no tiene guardada la clave del PC. Abre PRISON DISPLAY en el PC y pulsa Buscar y emparejar."
                        return
                    }
                    guard let endpoint = try? PCLinkSettings.endpoint(stored.host) else { self.pcStatus.stringValue = "La dirección guardada del PC no es válida. Pulsa Buscar y emparejar."; return }
                    do { try link.connect(host: endpoint.0, port: endpoint.1, key: stored.key) } catch { self.pcStatus.stringValue = "\(error)" }
                }
            }
        }
    }
    // Find the PC on the network and pair with the 6-digit code: no key to type.
    @objc func pairPC() {
        pcPair.isEnabled = false; pcStatus.stringValue = "Buscando el PC en la red… (abre PRISON DISPLAY en Windows)"
        PCDiscovery.scan(seconds: 4) { [weak self] found in
            guard let self = self else { return }
            guard !found.isEmpty else {
                self.pcPair.isEnabled = true
                self.pcStatus.stringValue = "No encuentro ningún PC. Comprueba que PRISON DISPLAY está abierto en Windows, en la misma red, y que el firewall lo permite. También puedes escribir la dirección y la clave."
                return
            }
            var chosen = found[0]
            if found.count > 1 {
                let alert = NSAlert(); alert.messageText = "Elige el PC"
                let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
                menu.addItems(withTitles: found.map { "\($0.name) · \($0.host)" }); alert.accessoryView = menu
                alert.addButton(withTitle: "Emparejar"); alert.addButton(withTitle: "Cancelar")
                guard alert.runModal() == .alertFirstButtonReturn else { self.pcPair.isEnabled = true; self.pcStatus.stringValue = "Emparejamiento cancelado."; return }
                chosen = found[menu.indexOfSelectedItem]
            }
            self.pcStatus.stringValue = "Emparejando con \(chosen.name) (\(chosen.host))…"
            let pairing = PCPairing(); self.pcPairing = pairing
            pairing.start(host: chosen.host, port: chosen.pairingPort, confirm: { name, code, done in
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert(); alert.messageText = "Emparejar con \(name)"
                alert.informativeText = "Código: \(code.prefix(3)) \(code.suffix(3))\n\nAcepta en el PC si muestra el mismo código."
                alert.addButton(withTitle: "Coincide"); alert.addButton(withTitle: "Cancelar")
                done(alert.runModal() == .alertFirstButtonReturn)
            }) { [weak self] result in
                guard let self = self else { return }
                self.pcPair.isEnabled = true; self.pcPairing = nil
                switch result {
                case .success(let paired):
                    self.pcHost.stringValue = paired.port == pcInputPort ? chosen.host : "\(chosen.host):\(paired.port)"
                    self.pcKey.stringValue = paired.key
                    self.connectPC()
                    self.pcStatus.stringValue = "Emparejado con \(paired.name). Conectando…"
                case .failure(let error): self.pcStatus.stringValue = "\(error)"
                }
            }
        }
    }
    @objc func connectPC() {
        var settings = PCLinkSettings.load(readKey: pcKey.stringValue.isEmpty)
        settings.host = pcHost.stringValue
        if !pcKey.stringValue.isEmpty { settings.key = pcKey.stringValue }
        settings.edge = pcEdge.indexOfSelectedItem
        do {
            let endpoint = try PCLinkSettings.endpoint(settings.host)
            guard !settings.key.isEmpty else { throw AireError("Escribe la clave que muestra el PC.") }
            settings.key = try normalizedKey(settings.key)
            WindowsLink.shared.bridge.edge = DesktopEdge(rawValue: settings.edge) ?? .right
            try WindowsLink.shared.connect(host: endpoint.0, port: endpoint.1, key: settings.key)
            settings.enabled = true
            let kept = settings.save()
            pcKey.stringValue = ""; pcKey.placeholderString = kept ? "Guardada en el Llavero" : "No se pudo guardar: hay que emparejar de nuevo al reiniciar"; pcDisconnect.isEnabled = true
            if !kept { pcStatus.stringValue = "Conectando… Ojo: macOS no dejó guardar la clave en el Llavero; al reiniciar tendrás que emparejar otra vez." }
        } catch { pcStatus.stringValue = "\(error)" }
    }
    @objc func disconnectPC() {
        WindowsLink.shared.disconnect()
        var settings = PCLinkSettings.load(readKey: false); settings.enabled = false; settings.save()
        deviceMap.pcName = nil; deviceMap.pcConnected = false
        pcDisconnect.isEnabled = false; pcStatus.stringValue = "Desconectado del PC. El ratón y el teclado se quedan en este Mac."
    }
    @objc func changePCEdge() {
        WindowsLink.shared.bridge.leave(); WindowsLink.shared.bridge.edge = DesktopEdge(rawValue: pcEdge.indexOfSelectedItem) ?? .right
        deviceMap.pcEdge = WindowsLink.shared.bridge.edge
        var settings = PCLinkSettings.load(readKey: false); settings.edge = pcEdge.indexOfSelectedItem; settings.save()
    }
    #endif
    @objc func refreshLocalDisplays() {
        let previous = localDisplay.indexOfSelectedItem
        var count: UInt32 = 0
        var ids: [CGDirectDisplayID] = []
        if CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 {
            var online = [CGDirectDisplayID](repeating: 0, count: Int(count))
            if CGGetOnlineDisplayList(count, &online, &count) == .success {
                ids = Array(online.prefix(Int(count))).filter {
                    $0 != CGMainDisplayID() && CGDisplayIsBuiltin($0) == 0 && CGDisplayVendorNumber($0) != 0xA1DE && (CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay || $0 == localPhysicalDisplay)
                }
            }
        }
        localDisplayIDs = ids
        localDisplay.removeAllItems()
        for (index, id) in ids.enumerated() { localDisplay.addItem(withTitle: localDisplayName(id, number: index)) }
        if ids.isEmpty { localDisplay.addItem(withTitle: "Ningún monitor conectado") }
        if ids.indices.contains(previous) { localDisplay.selectItem(at: previous) }
        let active = localVirtual != nil
        if active, let index = ids.firstIndex(of: localPhysicalDisplay) { localDisplay.selectItem(at: index) }
        if !active { updateLocalResolutions() }
        let busy = !active && ids.indices.contains(localDisplay.indexOfSelectedItem) ? localBusy(ids[localDisplay.indexOfSelectedItem]) : nil
        localDisplay.isEnabled = !active && !ids.isEmpty
        localResolution.isEnabled = busy == nil && !localProfiles.isEmpty
        localRefresh.isEnabled = !active
        localStart.isEnabled = !active && !ids.isEmpty && virtualDisplaySupported && busy == nil
        localStop.isEnabled = active
        // A result just shown (Detener, an error) stays readable for a few seconds.
        if !active && Date() > localStatusHold {
            if !virtualDisplaySupported { localStatus.stringValue = "Este macOS no admite la pantalla virtual local." }
            else if ids.isEmpty { localStatus.stringValue = "No hay ningún monitor externo conectado (HDMI, Thunderbolt o USB-C). Al conectarlo aparecerá aquí solo." }
            else if let busy = busy { localStatus.stringValue = busy }
            else if let native = baseSize(ids[max(0, localDisplay.indexOfSelectedItem)]) { localStatus.stringValue = "Monitor de \(native.0) × \(native.1). Elige cuánto espacio quieres y pulsa Crear y mostrar." }
            else { localStatus.stringValue = "Preparado para crear el escritorio virtual en \(localDisplay.titleOfSelectedItem ?? "el monitor externo")." }
        }
    }
    @objc func startLocalVirtualDisplay() {
        refreshLocalDisplays()
        guard localVirtual == nil, localDisplayIDs.indices.contains(localDisplay.indexOfSelectedItem), localProfiles.indices.contains(localResolution.indexOfSelectedItem) else { return }
        let target = localDisplayIDs[localDisplay.indexOfSelectedItem]
        if let busy = localBusy(target) { localStatus.stringValue = busy; return }
        guard target != CGMainDisplayID(), CGDisplayIsOnline(target) != 0, CGDisplayMirrorsDisplay(target) == kCGNullDirectDisplay else {
            localStatus.stringValue = "El monitor debe estar conectado como pantalla ampliada y no puede ser la pantalla principal."
            localStatusHold = Date().addingTimeInterval(8); refreshLocalDisplays(); return
        }
        let profile = localProfiles[localResolution.indexOfSelectedItem]
        var saved = LocalVirtualDisplayPreferences(); saved.size = "\(profile.width)x\(profile.height)"; saved.save()
        localStart.isEnabled = false; localStatus.stringValue = "Creando escritorio virtual \(profile.width) × \(profile.height)…"
        let origin = CGDisplayBounds(target).origin, monitorRect = CGDisplayBounds(target)
        let monitorMode = CGDisplayCopyDisplayMode(target)
        localPhysicalMode = monitorMode
        var virtual: ADVirtualScreen?
        // Any step that fails leaves the monitor exactly as it was: its own
        // desktop, its place and its size (mirroring changes the size).
        func undo(_ message: String) {
            if let screen = virtual {
                _ = configureLocalMonitor(target, mirrorOf: CGMainDisplayID())
                let id = screen.displayID; screen.destroy(); _ = waitForLocalDisplayRemoval(id)
            }
            if !(configureLocalMonitor(target, mirrorOf: kCGNullDirectDisplay, restoreOrigin: origin, mode: monitorMode) && waitForUnmirror(target)) {
                _ = configureLocalMonitor(target, mirrorOf: kCGNullDirectDisplay, restoreOrigin: origin)
            }
            localPhysicalMode = nil
            localStatus.stringValue = message
            localStatusHold = Date().addingTimeInterval(10); refreshLocalDisplays()
        }
        // MacBook Air counts independent external desktops. Temporarily mirror
        // the HDMI to the built-in display to free the slot that will become
        // the high-resolution virtual desktop, then point the HDMI at it.
        guard configureLocalMonitor(target, mirrorOf: CGMainDisplayID()) else {
            undo("macOS no pudo preparar el monitor. No se ha cambiado nada."); return
        }
        let screen = ADVirtualScreen(); screen.screenSlot = 2
        var message: NSString?
        guard screen.createWidth(UInt(profile.width), height: UInt(profile.height), error: &message) else {
            undo(message as String? ?? "No se pudo crear la pantalla virtual. El monitor queda como estaba."); return
        }
        virtual = screen
        guard waitForLocalDisplay(screen.displayID, width: profile.width, height: profile.height) else {
            undo("macOS no encendió el escritorio virtual. Si estás enviando pantalla a dos Mac a la vez, detén una: este Mac solo admite dos pantallas externas a la vez (el monitor cuenta como una). Si no, prueba un tamaño menor."); return
        }
        guard configureLocalMonitor(target, mirrorOf: screen.displayID), waitForMirror(target, of: screen.displayID) else {
            undo("macOS no pudo mostrar el escritorio virtual en ese monitor. El monitor queda como estaba."); return
        }
        // Apple silicon shows it in hardware (smooth pointer). Intel Macs only
        // in software: it works, but the pointer may be less smooth.
        let hardware = waitForHardwareMirror(target, of: screen.displayID, timeout: 1.5)
        // The bigger desktop takes the monitor's place, so the pointer still
        // leaves the Mac's screen by the same edge.
        let spot = Self.anchoredOrigin(monitor: monitorRect, main: CGDisplayBounds(CGMainDisplayID()), size: CGSize(width: profile.width, height: profile.height))
        var place: CGDisplayConfigRef?
        if CGBeginDisplayConfiguration(&place) == .success {
            CGConfigureDisplayOrigin(place, screen.displayID, Int32(spot.x.rounded()), Int32(spot.y.rounded()))
            CGCompleteDisplayConfiguration(place, .forSession)
        }
        // macOS may accept the mirror and drop it a moment later (seen on an
        // Intel iMac): the bigger desktop would stay as an invisible extra
        // screen. Check that it holds; ask once more, else undo and say so.
        func holds() -> Bool {
            let until = Date().addingTimeInterval(2)
            while Date() < until {
                if CGDisplayMirrorsDisplay(target) != screen.displayID { return false }
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            }
            return CGDisplayMirrorsDisplay(target) == screen.displayID
        }
        if !holds() {
            guard configureLocalMonitor(target, mirrorOf: screen.displayID), waitForMirror(target, of: screen.displayID), holds() else {
                undo("macOS no deja mostrar en este monitor el escritorio de \(profile.width) × \(profile.height): lo acepta y lo deshace enseguida. El monitor queda como estaba. Para elegir la resolución y ajustar márgenes usa Corregir monitor, que no depende de esto."); return
            }
        }
        localVirtual = screen; localPhysicalDisplay = target; localPhysicalOrigin = origin
        Self.rememberMonitorMode(target, monitorMode)
        let name = localDisplay.titleOfSelectedItem ?? "monitor externo"
        refreshLocalDisplays()
        localStatus.stringValue = "Activo · \(profile.width) × \(profile.height) virtuales en \(name). Para volver a la normalidad, Detener."
            + (hardware ? "" : "\nEste Mac lo muestra por software: si el ratón va a saltos, elige un tamaño menor.")
    }
    @objc func stopLocalVirtualDisplay() {
        guard let virtual = localVirtual else { refreshLocalDisplays(); return }
        let target = localPhysicalDisplay, origin = localPhysicalOrigin
        localVirtual = nil; localPhysicalDisplay = 0
        var restored = true
        if target != 0 {
            restored = configureLocalMonitor(target, mirrorOf: CGMainDisplayID())
        }
        let virtualID = virtual.displayID
        virtual.destroy()
        restored = waitForLocalDisplayRemoval(virtualID) && restored
        if target != 0 {
            // Back to its own desktop, place and size (mirroring may have changed it), all at once.
            restored = configureLocalMonitor(target, mirrorOf: kCGNullDirectDisplay, restoreOrigin: origin, mode: localPhysicalMode) && restored
            if !waitForUnmirror(target) {
                restored = configureLocalMonitor(target, mirrorOf: kCGNullDirectDisplay, restoreOrigin: origin) && waitForUnmirror(target) && restored
            }
        }
        localPhysicalMode = nil
        UserDefaults.standard.removeObject(forKey: Self.monitorModeKey)
        refreshLocalDisplays()
        localStatus.stringValue = restored ? "Detenido: el monitor vuelve a ser una pantalla normal, en su sitio." : "La pantalla virtual se retiró, pero el monitor no volvió del todo: revisa su colocación en Ajustes del Sistema → Pantallas."
        localStatusHold = Date().addingTimeInterval(8)
    }
    @objc func allowMouse() {
        let allowed = AXIsProcessTrusted()
        updateInputState()
        if !allowed, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }
    @objc func settingsChanged() {
        var saved = DisplayPreferences(screenSlot: screenSlot); saved.mode = mode.indexOfSelectedItem
        saved.resolution = max(0, resolution.selectedTag()); saved.fps = fps.indexOfSelectedItem; saved.quality = quality.indexOfSelectedItem; saved.cursor = cursorStyle.indexOfSelectedItem; saved.output = output.indexOfSelectedItem
        saved.save(screenSlot: screenSlot)
        settingsState.stringValue = currentPhase == .streaming || currentPhase == .applying ? "Aplicando los ajustes seleccionados…" : "Ajustes guardados · se aplicarán al conectar"
        engine.update(options: selectedOptions())
    }
    @objc func copyConnectionLink() {
        guard let link = connectionLink else { status.stringValue = "Inicia la conexión para crear el enlace."; return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(link.url.absoluteString, forType: .string)
        status.stringValue = "Enlace copiado. Pégalo en PRISON DISPLAY del otro Mac. El enlace permite conectarse: compártelo solo con tu otro Mac."
    }
    @objc func openDisplays() { if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") { NSWorkspace.shared.open(url) } }
    @objc func toggleSenderInput(_ sender: NSButton) {
        var choices = SenderInputPreferences(screenSlot: screenSlot)
        choices.mouse = mouseSwitch.state == .on; choices.keyboard = keyboardSwitch.state == .on
        if !CommandLine.arguments.contains("--layout-preview") { choices.save(screenSlot: screenSlot) }
        engine.setInputSharing(mouse: choices.mouse, keyboard: choices.keyboard)
        updateInputState()
    }
    #else
    func saveInputPreferences() {
        guard !CommandLine.arguments.contains("--layout-preview") else { return }
        var saved = ReceiverPreferences()
        saved.mouse = mouseSwitch.state == .on; saved.keyboard = keyboardSwitch.state == .on; saved.crossing = desktopToggle.state == .on
        saved.continuous = continuousSwitch.state == .on
        saved.edge = desktopEdge.indexOfSelectedItem; saved.save()
    }
    @objc func toggleDesktop(_ sender: NSButton) {
        if sender.state == .off {
            desktopBridge.stop(); desktopStatus.stringValue = "Desactivado. Control en este Mac."
            saveInputPreferences(); return
        }
        do { try desktopBridge.start(); saveInputPreferences() }
        catch { sender.state = .off; desktopStatus.stringValue = "\(error)" }
    }
    @objc func changeDesktopEdge() {
        desktopBridge.leave(); desktopBridge.edge = DesktopEdge(rawValue: desktopEdge.indexOfSelectedItem) ?? .right
        saveInputPreferences()
    }
    @objc func openDesktopPermission() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }
    @objc func toggleContinuous(_ sender: NSButton) {
        continuous.enabled = video.mouseEnabled && sender.state == .on
        saveInputPreferences()
    }
    private func configureContinuousPointer() {
        continuous.sendControl = { [weak self] in self?.engine.sendDesktopControl($0) }
        continuous.sendPointer = { [weak self] in self?.engine.sendPointer($0) }
        continuous.sendKeyboard = { [weak self] in self?.engine.sendKeyboard($0) }
        continuous.onStatus = { [weak self] in self?.desktopStatus.stringValue = $0; self?.inputState.stringValue = $0 }
        continuous.warp = { [weak self] point in
            guard let point = point, let target = self?.video.globalPoint(normalized: point) else { return }
            CGWarpMouseCursorPosition(target)
        }
        continuous.onChanged = { [weak self] active in self?.continuousChanged(active) }
        engine.onScreenEdges = { [weak self] mask in DispatchQueue.main.async { self?.continuous.edges = mask } }
        video.onEdgePush = { [weak self] edge in
            guard let self = self, !self.desktopBridge.isActive || !self.desktopBridge.remote else { return false }
            return self.continuous.push(edgeIndex: edge)
        }
        continuousTimer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.continuous.tick() }
        RunLoop.main.add(timer, forMode: .common); continuousTimer = timer
    }
    private func continuousChanged(_ active: Bool) {
        if let monitor = continuousMonitor { NSEvent.removeMonitor(monitor); continuousMonitor = nil }
        guard active else { video.desktopControlActive = false; return }
        video.desktopControlActive = true; video.focusKeyboard()
        let types: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel, .keyDown]
        continuousMonitor = NSEvent.addLocalMonitorForEvents(matching: types) { [weak self] event in
            guard let self = self, self.continuous.isActive else { return event }
            let flags = self.video.keyboardEnabled ? UInt64(event.modifierFlags.rawValue) : 0
            switch event.type {
            case .keyDown:
                if event.keyCode == 53, event.modifierFlags.contains([.control, .option]) { self.continuous.leave(); return nil }
                return event
            case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: self.continuous.move(dx: Double(event.deltaX), dy: Double(event.deltaY))
            case .leftMouseDown: self.continuous.button(.leftDown, clicks: event.clickCount, flags: flags)
            case .leftMouseUp: self.continuous.button(.leftUp, clicks: event.clickCount, flags: flags)
            case .rightMouseDown: self.continuous.button(.rightDown, clicks: event.clickCount, flags: flags)
            case .rightMouseUp: self.continuous.button(.rightUp, clicks: event.clickCount, flags: flags)
            case .otherMouseDown: if event.buttonNumber == 2 { self.continuous.button(.middleDown, flags: flags) }
            case .otherMouseUp: if event.buttonNumber == 2 { self.continuous.button(.middleUp, flags: flags) }
            case .scrollWheel: self.continuous.scroll(dy: Double(event.scrollingDeltaY), dx: Double(event.scrollingDeltaX), flags: flags)
            default: return event
            }
            return nil
        }
    }
    @objc func toggleMouse(_ sender: NSButton) {
        video.mouseEnabled = sender.state == .on; desktopBridge.mouseEnabled = video.mouseEnabled
        continuous.enabled = video.mouseEnabled && continuousSwitch.state == .on
        if video.mouseEnabled, desktopToggle.state == .on, sessionHasImage {
            do { try desktopBridge.start() } catch { desktopStatus.stringValue = "\(error)" }
        }
        saveInputPreferences(); updateInputState()
    }
    @objc func toggleKeyboard(_ sender: NSButton) {
        video.keyboardEnabled = sender.state == .on; desktopBridge.keyboardEnabled = video.keyboardEnabled
        saveInputPreferences(); updateInputState()
    }
    private func configurePairingCallbacks() {
        let attempt = UUID(); pairingAttempt = attempt
        pairing.onConfirm = { [weak self] name, code, done in DispatchQueue.main.async {
            guard let self = self, self.pairingAttempt == attempt, self.awaitingPairing, !self.hosted || self.workspaceActive else { done(false); return }
            self.confirmConnection(name: name, code: code, done: done)
        } }
        pairing.onStatus = { [weak self] text in DispatchQueue.main.async {
            guard let self = self, self.pairingAttempt == attempt, self.awaitingPairing else { return }
            self.status.stringValue = text
        } }
        pairing.onConnected = { [weak self] link in DispatchQueue.main.async {
            guard let self = self, self.pairingAttempt == attempt, self.awaitingPairing, !self.hosted || self.workspaceActive else { return }
            self.awaitingPairing = false; self.connect(link)
        } }
        pairing.onEnded = { [weak self] in DispatchQueue.main.async {
            guard let self = self, self.pairingAttempt == attempt, self.awaitingPairing, !self.hosted || self.workspaceActive else { return }
            self.awaitingPairing = false; self.engine.reportStartFailure(self.status.stringValue)
            if !CommandLine.arguments.contains("--layout-preview") { self.browse() }
        } }
    }
    // Buttons resolve the current endpoint at click time: disappeared or reordered
    // Bonjour results can never send a request to a different computer.
    func renderDevices() {
        for view in deviceList.arrangedSubviews { deviceList.removeArrangedSubview(view); view.removeFromSuperview() }
        deviceActions.removeAll()
        let ready = currentPhase == .idle || currentPhase == .failed || currentPhase == .available
        if let profile = rememberedProfile {
            let label = NSTextField(wrappingLabelWithString: savedDeviceName + " · Enlazado")
            label.font = .systemFont(ofSize: 14, weight: .semibold)
            deviceList.addArrangedSubview(label); label.widthAnchor.constraint(equalTo: deviceList.widthAnchor).isActive = true
            let button = PrisonActionButton(title: ready ? "Reconectar" : (sessionHasImage ? "Conectado" : "Reconectando…"), target: self, action: #selector(connectSavedDevice))
            button.isEnabled = ready; button.toolTip = "Recupera la conexión ya autorizada con " + profile.host
            button.widthAnchor.constraint(equalToConstant: 150).isActive = true
            deviceList.addArrangedSubview(button); deviceActions.append(button)
        }
        for (index, endpoint) in endpoints.enumerated() {
            guard case .service(let name, _, _, _) = endpoint else { continue }
            let row = NSStackView(); row.orientation = .horizontal; row.spacing = 12; row.alignment = .centerY
            let label = NSTextField(wrappingLabelWithString: name + "\nDisponible en tu red")
            label.font = .systemFont(ofSize: 14); label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let button = PrisonActionButton(title: "Conectar", target: self, action: #selector(connectDevice(_:)))
            // Retired buttons are rejected after every discovery refresh.
            button.identifier = NSUserInterfaceItemIdentifier("device.\(index)")
            button.toolTip = name; button.tag = index; button.isEnabled = ready
            row.addArrangedSubview(label); row.addArrangedSubview(button)
            label.widthAnchor.constraint(equalTo: row.widthAnchor, constant: -122).isActive = true
            button.widthAnchor.constraint(equalToConstant: 110).isActive = true
            deviceList.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: deviceList.widthAnchor).isActive = true
            deviceActions.append(button)
        }
        if endpoints.isEmpty && (rememberedProfile == nil || ready) {
            let message = NSTextField(wrappingLabelWithString: sessionHasImage ? "La pantalla está conectada." : discoveryMessage ?? (searching ? "Buscando Mac en tu red…" : "No hay Mac disponibles. Abre PRISON DISPLAY en el otro equipo y elige Enviar pantalla."))
            message.font = .systemFont(ofSize: 13); message.textColor = prisonSecondaryText
            deviceList.addArrangedSubview(message); message.widthAnchor.constraint(equalTo: deviceList.widthAnchor).isActive = true
        }
        for button in deviceActions { button.bezelStyle = .rounded; button.heightAnchor.constraint(equalToConstant: 38).isActive = true }
    }
    @objc func connectDevice(_ button: NSButton) {
        guard deviceActions.contains(where: { $0 === button }), endpoints.indices.contains(button.tag), button.isEnabled else { return }
        devices.selectItem(at: button.tag); start()
    }
    @objc func connectSavedDevice() {
        guard let profile = rememberedProfile else { return }
        do { connect(try profile.link(), previouslyApproved: true) }
        catch { engine.reportStartFailure("\(error)") }
    }
    func updateDiscoveredDevices(_ results: [NWEndpoint]) {
        let selected = endpoints.indices.contains(devices.indexOfSelectedItem) ? endpoints[devices.indexOfSelectedItem] : nil
        endpoints = Array(Set(results)).filter { if case .service = $0 { return true }; return false }.sorted { "\($0)" < "\($1)" }
        devices.removeAllItems()
        for endpoint in endpoints { if case .service(let name, _, _, _) = endpoint { devices.addItem(withTitle: name) } }
        if endpoints.isEmpty { devices.addItem(withTitle: "Ningún Mac disponible") }
        else if let selected = selected, let index = endpoints.firstIndex(of: selected) { devices.selectItem(at: index) }
        searching = false; discoveryMessage = nil; updateConnectionActions()
    }
    func browse() {
        guard browser == nil, !hosted || workspaceActive, !CommandLine.arguments.contains("--layout-preview") || startDiscovery != nil else { return }
        discoveryRetry?.cancel(); discoveryRetry = nil
        let token = UUID(); discoveryGeneration = token; searching = true; discoveryMessage = nil; renderDevices()
        let b = NWBrowser(for: .bonjour(type: PairingServer.service, domain: nil), using: discoveryParameters()); browser = b
        b.browseResultsChangedHandler = { [weak self, weak b] results, _ in DispatchQueue.main.async {
            guard let self = self, self.browser === b else { return }
            self.updateDiscoveredDevices(results.map { $0.endpoint })
        }}
        b.stateUpdateHandler = { [weak self, weak b] state in DispatchQueue.main.async {
            guard let self = self, self.browser === b else { return }
            if #available(macOS 11.0, *), case .waiting = state {
                self.updateDiscoveredDevices([])
                self.discoveryMessage = "Esperando a la red. Comprueba Wi-Fi y el permiso Red local en este Mac."
                self.renderDevices()
            }
            if case .failed = state {
                b?.cancel(); self.browser = nil; self.updateDiscoveredDevices([])
                self.status.stringValue = "No se pudo buscar en la red. Comprueba Red local; volveremos a intentarlo."
                let retry = DispatchWorkItem { [weak self] in
                    guard let self = self, self.discoveryGeneration == token, !self.hosted || self.workspaceActive else { return }
                    self.browse()
                }
                self.discoveryRetry = retry; DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, self.discoveryRetryDelay), execute: retry)
            }
        }}
        if let start = startDiscovery { start(b) } else { b.start(queue: engine.queue) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self, weak b] in
            guard let self = self, self.browser === b, self.searching else { return }
            self.searching = false; self.renderDevices()
        }
    }
    @objc func pasteConnectionLink() {
        do {
            guard let text = NSPasteboard.general.string(forType: .string), let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { throw AireError("Copia el enlace en el Mac que envía antes de pegarlo.") }
            connect(try ConnectionLink(url))
        } catch { status.stringValue = "\(error)" }
    }
    // `quiet`: an automatic reconnection (app opened, saved connection). The
    // viewer opens when the image arrives, not before: an empty «Reconectando»
    // window invited closing it, and closing it stops the reconnection.
    private var showViewerWhenConnected = false
    func connect(_ link: ConnectionLink, previouslyApproved: Bool = false, quiet: Bool = false) {
        guard !hosted || workspaceActive else { return }
        showViewerWhenConnected = quiet
        awaitingPairing = false; pairingAttempt = UUID()
        cancelTrustRecovery()
        discoveryRetry?.cancel(); discoveryRetry = nil; discoveryGeneration = UUID()
        browser?.cancel(); browser = nil
        currentSessionLink = link; sessionHasImage = false; connectedPeerName = nil
        do { try engine.connect(endpoint: link.endpoint, key: link.key, fallback: previouslyApproved || link.serviceName == nil ? nil : link.hostEndpoint, previouslyApproved: previouslyApproved); if !quiet { showViewer() } }
        catch { status.stringValue = "\(error)" }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        do { connect(try ConnectionLink(url)) } catch { status.stringValue = "\(error)" }
    }
    func showViewer() {
        if viewer == nil {
            let w = PrisonViewerWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 540), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Pantalla recibida · PRISON DISPLAY v\(AppVersion.current)"; w.isReleasedWhenClosed = false
            w.contentView = video; w.collectionBehavior = [.fullScreenPrimary]; w.center(); w.setFrameAutosaveName("PrisonDisplay.viewer"); viewer = w; w.delegate = self
        }
        if let viewer = viewer { prisonKeepOnScreen(viewer) }
        viewer?.makeKeyAndOrderFront(nil)
    }
    @objc func fullscreen() {
        guard sessionHasImage else {
            status.stringValue = "Conecta un Mac para abrir su pantalla a pantalla completa."
            return
        }
        showViewer(); viewer?.toggleFullScreen(nil)
    }
    private func enterViewerFullscreen() {
        guard sessionHasImage, !hosted || workspaceActive else { return }
        showViewer()
        if viewer?.styleMask.contains(.fullScreen) != true { viewer?.toggleFullScreen(nil) }
        status.stringValue = "Pantalla completa activada desde el Mac principal."
    }
    #endif
    func windowDidEnterFullScreen(_ notification: Notification) {
        #if !SENDER
        if (notification.object as? NSWindow) === viewer { video.setFullscreenPresentation(true) }
        #endif
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        #if !SENDER
        if (notification.object as? NSWindow) === viewer { video.setFullscreenPresentation(false) }
        #endif
    }
    func windowDidResignKey(_ notification: Notification) {
        #if !SENDER
        if (notification.object as? NSWindow) === viewer { video.releaseLocalButtons(); video.releaseKeyboard() }
        #endif
    }
    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === window { engine.stop(); NSApp.terminate(nil) }
        #if !SENDER
        if (notification.object as? NSWindow) === viewer { stop() }
        #endif
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        #if !SENDER
        desktopBridge.applicationDidBecomeActive()
        #endif
    }
    // Restore Quartz association before the app loses foreground ownership.
    func applicationWillResignActive(_ notification: Notification) {
        #if !SENDER
        desktopBridge.applicationDidResignActive()
        if continuous.isActive { continuous.leave(); inputState.stringValue = "Ratón devuelto a esta pantalla al cambiar de aplicación." }
        #endif
    }
    func applicationWillTerminate(_ notification: Notification) {
        cancelTrustRecovery(); permissionTimer?.invalidate()
        #if SENDER
        engine.releasePointerBeforeExit()
        if screenSlot == 0 { stopLocalVirtualDisplay() }
        #else
        desktopBridge.stop()
        #endif
        engine.stop()
    }
}

#endif // !UNIFIED
