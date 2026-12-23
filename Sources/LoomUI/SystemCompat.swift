import AppKit
import LoomCore
import LoomNavigation
#if canImport(WebKit)
import WebKit
#endif

public extension NSColor {
    static var loomSeparator: NSColor {
        if #available(macOS 10.14, *) { return separatorColor }
        return gridColor
    }

    static var loomIndigo: NSColor {
        if #available(macOS 10.15, *) { return systemIndigo }
        return NSColor(srgbRed: 88 / 255, green: 86 / 255, blue: 214 / 255, alpha: 1)
    }

    static var loomAccent: NSColor {
        if #available(macOS 10.14, *) { return controlAccentColor }
        return selectedControlColor
    }
}

extension NSColor {
    public var loomSRGBHex: String {
        loomSRGBHex(uppercase: true)
    }

    public func loomHex(in colorSpace: NSColorSpace, uppercase: Bool = true) -> String? {
        guard colorSpace.colorSpaceModel == .rgb, let converted = usingColorSpace(colorSpace) else { return nil }
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        converted.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return loomFormatRGBAHex(red: red, green: green, blue: blue, alpha: alpha, uppercase: uppercase)
    }

    public func loomSRGBHex(uppercase: Bool = true, fallback: String = "#00000000") -> String {
        loomHex(in: .sRGB, uppercase: uppercase) ?? fallback
    }

    public func loomDeviceRGBHex(uppercase: Bool = true, fallback: String = "#00000000") -> String {
        loomHex(in: .deviceRGB, uppercase: uppercase) ?? fallback
    }
}

public extension MTLDevice {
    var loomUnifiedMemory: Bool {
        if #available(macOS 10.15, *) { return hasUnifiedMemory }
        return false
    }
}

public extension ProcessInfo {
    var loomLowPowerMode: Bool {
        if #available(macOS 12.0, *) { return isLowPowerModeEnabled }
        return false
    }
}

public extension NSScreen {
    var loomMaximumFramesPerSecond: Int {
        LoomFrameClock.benchRate ?? frameRate
    }
}

extension LoomView {
    static var mainScreenRate: Int { NSScreen.main?.loomMaximumFramesPerSecond ?? 60 }
}

public var uiLocalizationFunc: ((String) -> String)?

public func localizedString(_ key: String) -> String {
    uiLocalizationFunc?(key) ?? NSLocalizedString(key, comment: "")
}

public func delay(_ delay: Double, onQueue queue: DispatchQueue = .main, closure: @escaping () -> Void) {
    queue.asyncAfter(deadline: .now() + delay, execute: closure)
}

#if canImport(WebKit)
public final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private let f: (WKScriptMessage) -> Void

    public init(_ f: @escaping (WKScriptMessage) -> Void) {
        self.f = f
        super.init()
    }

    public func userContentController(_ controller: WKUserContentController, didReceive scriptMessage: WKScriptMessage) {
        f(scriptMessage)
    }
}
#endif

public extension NSTextField {
    func setCursorToEnd() {
        let end = NSRange(location: stringValue.utf16.count, length: 0)
        textView?.setSelectedRange(end)
    }

    var textView: NSTextView? {
        let textView = window?.fieldEditor(true, for: self) as? NSTextView
        textView?.backgroundColor = .clear
        textView?.drawsBackground = true
        return textView
    }
}

public class WindowSaver: NSObject, NSCoding {
    public var rect: NSRect
    public let requiredName: String
    public var isFullScreen: Bool
    private static let archivedClassName = "TGUIKit.WindowSaver"
    private var pendingSave: DispatchWorkItem?

    public init(name: String, rect: NSRect, isFullScreen: Bool) {
        self.rect = rect
        requiredName = name
        self.isFullScreen = isFullScreen
    }

    required public init?(coder aDecoder: NSCoder) {
        guard let name = aDecoder.decodeObject(forKey: "name") as? String else { return nil }
        rect = aDecoder.decodeRect(forKey: "rect")
        requiredName = name
        isFullScreen = aDecoder.decodeBool(forKey: "isFullScreen")
    }

    public func encode(with aCoder: NSCoder) {
        aCoder.encode(rect, forKey: "rect")
        aCoder.encode(requiredName, forKey: "name")
        aCoder.encode(isFullScreen, forKey: "isFullScreen")
    }

    public static func find(name: String, frame: NSRect, isFullScreen: Bool) -> WindowSaver {
        let key = "window_saver_".appending(name)
        if let data = UserDefaults.standard.data(forKey: key), let saved = decode(data) {
            return saved
        }
        return WindowSaver(name: name, rect: frame, isFullScreen: isFullScreen)
    }

    public static func decode(_ data: Data) -> WindowSaver? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = false
        unarchiver.decodingFailurePolicy = .setErrorAndReturn
        unarchiver.setClass(WindowSaver.self, forClassName: archivedClassName)
        unarchiver.setClass(WindowSaver.self, forClassName: "_TtC7TGUIKit11WindowSaver")
        defer { unarchiver.finishDecoding() }
        return unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? WindowSaver
    }

    public func archivedData() -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.setClassName(Self.archivedClassName, for: WindowSaver.self)
        archiver.encode(self, forKey: NSKeyedArchiveRootObjectKey)
        return archiver.encodedData
    }

    public func save() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let user = UserDefaults.standard
            user.set(self.archivedData(), forKey: "window_saver_".appending(self.requiredName))
            user.synchronize()
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    deinit {
        pendingSave?.cancel()
    }
}

extension MTLCommandBuffer {
    var loomGPUSeconds: Double {
        guard #available(macOS 10.15, *) else { return 0 }
        return gpuEndTime - gpuStartTime
    }
}


private struct IconTintKey: Hashable {
    let source: ObjectIdentifier
    let color: CGColor
    let width: CGFloat
    let height: CGFloat
    let scale: CGFloat
    let flipX: Bool
    let flipY: Bool
}

private let iconTintsLock = NSLock()
private let iconTintsCache = LoomImageCache<IconTintKey>(byteLimit: 1024 * 1024, countLimit: 64)

public extension WindowColorSpace {
    static func apply(to window: NSWindow) {
        if usesSRGB { window.colorSpace = .sRGB }
    }
}

public typealias UIImage = NSImage

public extension LoomImageTransform {
    static func undoOrientation(_ orientation: CGImagePropertyOrientation, of image: CGImage) -> CGImage? {
        undoOrientation(rawValue: orientation.rawValue, of: image)
    }
}

public extension NSImage {
    var _cgImage: CGImage? {
        cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    convenience init(cgImage: CGImage, scale: CGFloat, orientation: CGImagePropertyOrientation) {
        self.init(cgImage: cgImage, size: cgImage.systemSize)
    }
}

extension NSImage {
    func precomposed(_ color: CGColor? = nil, flipVertical: Bool = false, flipHorizontal: Bool = false, scale: CGFloat = System.backingScale, zoom: CGFloat = 1) -> CGImage {
        var rect = CGRect(x: 0, y: 0, width: size.width * zoom, height: size.height * zoom)
        let scale = scale.isZero ? System.backingScale : scale
        guard let image = cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return CGContext.bitmap(size: rect.size, scale: scale, clear: true).makeImage()!
        }
        let key = color.flatMap { color -> IconTintKey? in
            guard zoom == 1, size.width <= 64, size.height <= 64 else { return nil }
            return IconTintKey(source: ObjectIdentifier(image), color: color, width: size.width, height: size.height, scale: scale, flipX: flipHorizontal, flipY: flipVertical)
        }
        if let key {
            iconTintsLock.lock()
            let cached = iconTintsCache.get(key, owner: image) ?? nil
            iconTintsLock.unlock()
            if let cached { return cached }
        }
        let result: CGImage
        if let color, !flipVertical, !flipHorizontal, zoom == 1, CGFloat(image.width) == size.width * scale, CGFloat(image.height) == size.height * scale {
            result = LoomImageTransform.tinted(image, color: color, space: deviceColorSpace)
        } else {
            let context = CGContext.bitmap(size: rect.size, scale: scale, clear: true)
            context.withFlippedContext(horizontal: flipHorizontal, vertical: flipVertical) { ctx in
                ctx.interpolationQuality = .high
                guard let color else { ctx.draw(image, in: rect); return }
                let mask = CGRect(origin: .zero, size: ctx.size)
                ctx.clip(to: mask, mask: image)
                ctx.setFillColor(color)
                ctx.fill(mask)
            }
            result = context.makeImage()!
        }
        if let key, result.bytesPerRow * result.height <= 64 * 1024 {
            iconTintsLock.lock()
            iconTintsCache.set(key, result, owner: image)
            iconTintsLock.unlock()
        }
        return result
    }
}

final class LoomIconImageRep: NSImageRep {
    public let drawing: LoomIconDrawing

    public init(_ drawing: LoomIconDrawing) {
        self.drawing = drawing
        super.init()
        size = drawing.vector.size
        hasAlpha = true
        isOpaque = false
        pixelsWide = NSImageRepMatchesDevice
        pixelsHigh = NSImageRepMatchesDevice
    }

    public required init?(coder: NSCoder) {
        return nil
    }

    public override func draw() -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        drawing.draw(in: ctx, rect: CGRect(origin: .zero, size: size), flipped: false)
        return true
    }

    public override func copy(with zone: NSZone? = nil) -> Any {
        let copy = LoomIconImageRep(drawing)
        copy.size = size
        return copy
    }
}

public final class LoomIconMaskRep: NSImageRep, LoomIconPixels {
    public let bitmap: LoomIconBitmap
    private let memo = LoomWeakMemo<CGImage>()

    public init(_ bitmap: LoomIconBitmap, size: NSSize) {
        self.bitmap = bitmap
        super.init()
        self.size = size
        hasAlpha = true
        isOpaque = false
        pixelsWide = bitmap.image.width
        pixelsHigh = bitmap.image.height
    }

    public required init?(coder: NSCoder) {
        return nil
    }

    public var colored: CGImage? { memo.value { bitmap.colored() } }

    public var holdsColored: Bool { memo.isHeld }

    func bitmapRep() -> NSImageRep {
        guard let image = colored else { return self }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = size
        return rep
    }

    public override func draw() -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        bitmap.draw(in: ctx, rect: CGRect(origin: .zero, size: size))
        return true
    }

    public override func copy(with zone: NSZone? = nil) -> Any {
        LoomIconMaskRep(bitmap, size: size)
    }
}

final class LoomIconImage: NSImage, @unchecked Sendable {
    private let model = LoomIconImageModel<LoomIconMaskRep, LoomIconRaster>()

    public var vector: LoomVector? { model.source?.vector }
    public var scaling: LoomVectorTable.Scaling { model.source?.scaling ?? .vector }

    public static func make(_ vector: LoomVector, scaling: LoomVectorTable.Scaling, raster: LoomIconRaster = .shared) -> LoomIconImage? {
        guard LoomIconImagePlan.acceptsVectorSize(vector.size) else { return nil }
        let image = LoomIconImage(size: vector.size)
        image.model.start(.init(vector: vector, scaling: scaling, raster: raster))
        if scaling == .vector { image.addRepresentation(LoomIconImageRep(LoomIconDrawing(vector))) }
        return image
    }

    public var rasteredScales: [Int] { model.scales }

    public func prepare(scale: Int) {
        model.prepare(scale: scale) { source in
            guard let bitmap = source.raster.bitmap(source.vector, size: source.vector.size, scale: CGFloat(scale)) else { return nil }
            if bitmap.isMask {
                let rep = LoomIconMaskRep(bitmap, size: source.vector.size)
                addRepresentation(rep)
                return .mask(rep)
            }
            let rep = NSBitmapImageRep(cgImage: bitmap.image)
            rep.size = source.vector.size
            addRepresentation(rep)
            return .colored
        }
    }

    public override func bestRepresentation(for rect: NSRect, context: NSGraphicsContext?, hints: [NSImageRep.HintKey: Any]?) -> NSImageRep? {
        model.exclusively {
            for scale in LoomIconRasterPolicy.scales(density: LoomIconImage.density(rect: rect, size: size, context: context, hints: hints)) { prepare(scale: scale) }
            guard let best = super.bestRepresentation(for: rect, context: context, hints: hints) else { return nil }
            let mask = best as? LoomIconMaskRep ?? model.mask(width: best.pixelsWide, height: best.pixelsHigh)
            return mask?.bitmapRep() ?? best
        }
    }

    public override func copy(with zone: NSZone? = nil) -> Any {
        guard let source = model.source, let copy = LoomIconImage.make(source.vector, scaling: source.scaling, raster: source.raster) else { return super.copy(with: zone) }
        copy.size = size
        for scale in rasteredScales { copy.prepare(scale: scale) }
        return copy
    }

    static func density(rect: NSRect, size: NSSize, context: NSGraphicsContext?, hints: [NSImageRep.HintKey: Any]?) -> CGFloat? {
        let device: CGAffineTransform
        if let ctm = hints?[.ctm] as? AffineTransform {
            device = CGAffineTransform(a: ctm.m11, b: ctm.m12, c: ctm.m21, d: ctm.m22, tx: 0, ty: 0)
        } else if let ctm = hints?[.ctm] as? NSAffineTransform {
            let t = ctm.transformStruct
            device = CGAffineTransform(a: t.m11, b: t.m12, c: t.m21, d: t.m22, tx: 0, ty: 0)
        } else if let cg = context?.cgContext {
            device = cg.userSpaceToDeviceSpaceTransform
        } else {
            return nil
        }
        return LoomIconRasterPolicy.density(device, drawing: size, in: rect)
    }
}

extension LoomSymbolStyle {
    private struct SizeKey: Hashable {
        let name: String
        let size: CGFloat
        let weight: String
    }

    private static let lock = NSLock()
    private static var naturalSizes: [SizeKey: CGSize] = [:]

    static func naturalSize(_ e: Element) -> CGSize? {
        guard #available(macOS 11.0, *), let style = of(e, name: e.style.image), style.size > 0, isAvailable(e.style.image) else { return nil }
        let key = SizeKey(name: e.style.image, size: style.size, weight: style.weight ?? e.effectiveFont.weight ?? "regular")
        lock.lock()
        let known = naturalSizes[key]
        lock.unlock()
        if let known { return known }
        let config = NSImage.SymbolConfiguration(pointSize: key.size, weight: LoomTheme.weight(key.weight).native)
        guard let size = NSImage(systemSymbolName: key.name, accessibilityDescription: nil)?.withSymbolConfiguration(config)?.size, size.width > 0, size.height > 0 else { return nil }
        lock.lock()
        if naturalSizes.count >= 256 { naturalSizes.removeAll() }
        naturalSizes[key] = size
        lock.unlock()
        return size
    }

}

extension LoomHapticKind {
    var feedbackPattern: NSHapticFeedbackManager.FeedbackPattern {
        switch self {
        case .generic: return .generic
        case .alignment: return .alignment
        case .levelChange: return .levelChange
        }
    }
}

extension LoomHapticTiming {
    var performanceTime: NSHapticFeedbackManager.PerformanceTime {
        switch self {
        case .now: return .now
        case .drawCompleted: return .drawCompleted
        }
    }
}

public final class LoomSystemHapticPerformer: LoomHapticPerformer {
    public init() {}

    public func perform(_ kind: LoomHapticKind, timing: LoomHapticTiming) {
        NSHapticFeedbackManager.defaultPerformer.perform(kind.feedbackPattern, performanceTime: timing.performanceTime)
    }
}

enum LoomApplicationActivity {
    static var isActive: Bool { NSApplication.shared.isActive }
}

private final class ScrollClipView: NSClipView {
    override var wantsUpdateLayer: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var backgroundColor: NSColor {
        get { .clear }
        set { super.backgroundColor = .clear }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func isAccessibilityElement() -> Bool { false }

    override func accessibilityParent() -> Any? {
        LoomView.accessibilityTreeEnabled() ? super.accessibilityParent() : nil
    }
}

open class ScrollView: NSScrollView {
    public var applyExternalScroll: ((NSEvent) -> Bool)? = nil
    public var onScroll: (() -> Void)?
    public var offset: CGPoint {
        get { contentView.bounds.origin }
        set {
            contentView.scroll(to: newValue)
            reflectScrolledClipView(contentView)
        }
    }
    public var clips = true {
        didSet {
            layer?.masksToBounds = clips
            contentView.layer?.masksToBounds = clips
        }
    }
    public var hitTestRedirect: ((NSView, NSPoint) -> NSView?)?

    override public static var isCompatibleWithResponsiveScrolling: Bool { true }
    open override var mouseDownCanMoveWindow: Bool { false }
    open override func isAccessibilityElement() -> Bool { false }
    open override func accessibilityParent() -> Any? {
        LoomView.accessibilityTreeEnabled() ? super.accessibilityParent() : nil
    }

    override public init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let clipView = ScrollClipView(frame: contentView.frame)
        contentView = clipView
        automaticallyAdjustsContentInsets = false
        if responds(to: NSSelectorFromString("setAllowedPocketEdges:")) {
            setValue(0, forKey: "allowedPocketEdges")
        }
        drawsBackground = false
        layerContentsRedrawPolicy = .never
        autoresizingMask = []
        wantsLayer = true
        layer?.backgroundColor = LoomView.defaultBackgroundColor()
        scrollerStyle = .overlay
    }

    open override var wantsUpdateLayer: Bool { true }
    open override func updateLayer() {}

    open override func hitTest(_ point: NSPoint) -> NSView? {
        LoomMediaScrollInputPolicy.hitTarget(super.hitTest(point)) { hitTestRedirect?($0, point) }
    }

    open override func reflectScrolledClipView(_ clip: NSClipView) {
        super.reflectScrolledClipView(clip)
        onScroll?()
    }

    open override func scrollWheel(with event: NSEvent) {
        guard LoomMediaScrollInputPolicy.forwardsWheel(
            in: window,
            applyExternalScroll: { applyExternalScroll?(event) == true },
            isLiveSwiping: { LoomView.isWindowLiveSwiping($0) }
        ) else { return }
        super.scrollWheel(with: event)
    }

    open override var scrollerStyle: NSScroller.Style {
        set { super.scrollerStyle = .overlay }
        get { .overlay }
    }

    required public convenience init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        assert(Thread.isMainThread)
    }
}

public final class LoomPresentationHost: NSView {
    public var followsElementFrame = false
    private(set) var loadedForeground: CALayer?
    weak var owner: LoomView?
    weak var element: Element?

    var foreground: CALayer {
        if let loadedForeground { return loadedForeground }
        let created = CALayer()
        created.zPosition = 1
        layer?.addSublayer(created)
        loadedForeground = created
        return created
    }

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    public required init?(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }
    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() {}
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let owner, let element, element.rendered else { return nil }
        let local = convert(point, from: superview)
        guard let inParent = LoomPresentationHostPlan.hitTestParentPoint(local: local, bounds: bounds, elementFrame: element.frame, isHidden: isHidden, rendered: element.rendered) else { return nil }
        if LoomView.foregroundHit(element, inParent) { return owner }
        if let hit = owner.resolveNativeHit(super.hitTest(point), point: point, root: self, rootHit: nil), hit !== self { return hit.appKitView }
        return nil
    }
    public override func isAccessibilityElement() -> Bool { false }

    static func unclipped(frame: CGRect) -> LoomPresentationHost {
        let host = LoomPresentationHost(frame: frame)
        host.layer?.masksToBounds = false
        return host
    }

    static func overlay(in window: LoomHostWindow, existing: LoomPresentationHost?) -> LoomPresentationHost? {
        guard let content = (window as? NSWindow)?.contentView else { return nil }
        if let existing, existing.superview === content {
            if content.subviews.last !== existing { content.addSubview(existing, positioned: .above, relativeTo: nil) }
            return existing
        }
        existing?.removeFromSuperview()
        let created = unclipped(frame: content.bounds)
        created.autoresizingMask = [.width, .height]
        content.addSubview(created, positioned: .above, relativeTo: nil)
        return created
    }

    func isMounted(in host: LoomHost) -> Bool {
        superview === host
    }

    func convertFromWindow(_ rect: CGRect) -> CGRect {
        convert(rect, from: nil)
    }
}

public extension LoomLayerSlot {
    convenience init(_ control: LoomNativeControl, flipped: Bool = true) {
        self.init(content: control.view, flipped: flipped, interactive: control.hitPolicy != .none)
    }
}

extension LoomNativeControl {
    var controlHostLayer: CALayer? { view.layer }
}

public final class LoomPreviewWindow {
    private static var open: [NSWindow] = []

    @discardableResult
    public static func present(_ bytes: Data, fileName: String, dark: Bool, onEmit: ((String, [Value]) -> Void)? = nil) -> NSWindow {
        present(bytes, fileName: fileName, context: LoomUIContext(theme: dark ? .dark : .light, localize: { $0 }), prelude: nil, onEmit: onEmit)
    }

    @discardableResult
    public static func present(_ bytes: Data, fileName: String, context: LoomUIContext, prelude: String?, onEmit: ((String, [Value]) -> Void)? = nil) -> NSWindow {
        let content: NSView
        let title: String
        do {
            let doc = try LoomFile.load(bytes, fileName: fileName, prelude: prelude)
            let view = LoomView(document: doc, theme: context.theme, frame: NSRect(x: 0, y: 0, width: 440, height: 720))
            view.onEmit = { name, args in onEmit?(name, args) }
            view.onUpdate = { [weak view] _ in
                guard let view = view, let limit = view.runtime.exceeded else { return }
                view.onUpdate = nil
                DispatchQueue.main.async { [weak view] in
                    guard let window = view?.window else { return }
                    let label = NSTextField(wrappingLabelWithString: "\(fileName)\n\n\(limit)")
                    label.frame = view?.frame ?? .zero
                    label.autoresizingMask = [.width, .height]
                    window.contentView = label
                }
            }
            content = view
            title = doc.title.isEmpty ? fileName : doc.title
        } catch {
            let label = NSTextField(wrappingLabelWithString: "\(fileName)\n\n\(error)")
            label.frame = NSRect(x: 0, y: 0, width: 440, height: 200)
            content = label
            title = fileName
        }
        let window = NSWindow(contentRect: content.frame, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Loom · \(title)"
        window.isReleasedWhenClosed = false
        content.autoresizingMask = [.width, .height]
        window.contentView = content
        window.center()
        window.makeKeyAndOrderFront(nil)
        if let v = content as? LoomView { window.makeFirstResponder(v) }
        open.removeAll { !$0.isVisible }
        open.append(window)
        return window
    }
}

public struct LoomWindowBridge {
    public var inLiveSwiping: (NSWindow) -> Bool = { _ in false }
    public var navigationSwipeBlocked: (NSWindow) -> Bool = { _ in false }
    public var blocksNavigationSwipe: (NSWindow) -> Bool = { _ in false }
    public var abortSwiping: (NSWindow) -> Void = { _ in }
    public var ensureSwipeBlocker: (NSWindow, @escaping (NSWindow) -> Bool) -> Void = { _, _ in }
    public var setScrollWheelHandler: (NSWindow, AnyObject, @escaping (NSEvent) -> Bool) -> Void = { _, _, _ in }
    public var trackSwipe: (NSWindow, NSView, @escaping (NSEvent?) -> Void) -> Void = { _, _, _ in }
    public var acceptsFirstMouse: (NSWindow) -> Bool = { _ in true }
    public var removeAllHandlers: (NSWindow, AnyObject) -> Void = { _, _ in }
    public var removeObserver: (NSWindow, AnyObject) -> Void = { _, _ in }
    public var removeKeyHandler: (NSWindow, AnyObject, UInt16) -> Void = { _, _, _ in }
    public var setKeyHandler: (NSWindow, AnyObject, UInt16, HandlerPriority, NSEvent.ModifierFlags?, @escaping (NSEvent) -> KeyHandlerResult) -> Void = { _, _, _, _, _, _ in }
    public var setResponder: (NSWindow, AnyObject, HandlerPriority, @escaping () -> NSResponder?) -> Void = { _, _, _, _ in }
    public var applyResponderIfNeeded: (NSWindow) -> Void = { _ in }

    public init() {}
}

public extension LoomView {
    static var windowBridge = LoomWindowBridge()
    static var isWindowLiveSwiping: (NSWindow) -> Bool { { windowBridge.inLiveSwiping($0) } }
}

public extension NSView {
    func _mouseInside() -> Bool {
        guard let window else { return false }
        let point = window.mouseLocationOutsideOfEventStream
        guard let hit = window.contentView?.hitTest(point) else { return false }
        let transparent = (hit as? LoomEventTransparentView)?.isEventLess == true
        return (transparent || hit === self || hit.isDescendant(of: self)) && NSPointInRect(convert(point, from: nil), bounds)
    }

    func onHorizontalSwipe(in window: NSWindow?, _ handler: @escaping (inout LoomSwipeTracker, Bool) -> Bool) {
        guard let window else { return }
        let bridge = LoomView.windowBridge
        bridge.ensureSwipeBlocker(window) { !$0.sheets.isEmpty || LoomMenuPresenter.isShown }
        bridge.setScrollWheelHandler(window, self) { [weak self, weak window] event in
            guard event.phase == .began, let self, let window, !bridge.inLiveSwiping(window),
                  !(self is LoomNavigationStage && bridge.navigationSwipeBlocked(window)),
                  var tracker = LoomSwipeTracker(event, inverted: System.isScrollInverted), self._mouseInside(),
                  handler(&tracker, true) else { return false }
            bridge.trackSwipe(window, self) { [weak self] event in
                guard let self else { return }
                if let event, event.type == .scrollWheel, event.phase == .changed, !self._mouseInside() { return }
                let flings = (self as? LoomNavigationStage)?.swipeBackUsesDistanceThreshold == false
                guard var next = tracker.advanced(by: event, inverted: System.isScrollInverted, width: self.bounds.width, flings: flings) else { return }
                _ = handler(&next, event != nil)
                tracker = next
            }
            return false
        }
    }
}
