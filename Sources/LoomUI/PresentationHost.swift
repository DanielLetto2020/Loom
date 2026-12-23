import Foundation
import LoomCore
import LoomCoreAnimationCA
import LoomNavigation
@_exported import struct LoomNavigation.LoomSwipeTracker

final class LoomHostedPresentation {
    weak var element: Element?
    weak var host: LoomPresentationHost?
    weak var originalLayer: CALayer?
    var originalOffset: CGPoint = .zero

    init(element: Element, host: LoomPresentationHost) {
        self.element = element
        self.host = host
    }

    func originalFrame(in root: CALayer) -> CGRect? {
        guard let element, let originalLayer, Renderer.reaches(originalLayer, root) else { return nil }
        return originalLayer.convert(LoomPresentationHostPlan.originalFrame(elementFrame: element.frame, offset: originalOffset), to: root)
    }
}

extension LoomFlights {
    static var overlays: [ObjectIdentifier: LoomPresentationHost] = [:]
    static let dropKey = LoomPresentationHostPlan.dropKey

    static func unclippedHost(frame: CGRect) -> LoomPresentationHost {
        LoomPresentationHost.unclipped(frame: frame)
    }

    static func overlay(in window: LoomHostWindow) -> LoomPresentationHost? {
        let key = ObjectIdentifier(window)
        guard let created = LoomPresentationHost.overlay(in: window, existing: overlays[key]) else { return nil }
        overlays[key] = created
        return created
    }

    static func releaseOverlay(_ window: LoomHostWindow?) {
        guard let window else { return }
        let key = ObjectIdentifier(window)
        guard let overlay = overlays[key] else { return }
        guard LoomPresentationHostPlan.shouldReleaseOverlay(
            usesOverlay: registry.usesOverlay(of: window),
            hasDropAnimation: overlay.hostLayer?.sublayers?.contains(where: { $0.animation(forKey: dropKey) != nil }) == true
        ) else { return }
        overlay.removeFromSuperview()
        overlays[key] = nil
    }

    static func park(_ launch: LoomFlightLaunch, in window: LoomHostWindow) -> CALayer? {
        guard let snapshot = launch.snapshot, let overlay = overlay(in: window), let layer = overlay.hostLayer else { return nil }
        let parked = CALayer()
        parked.contents = snapshot
        parked.contentsGravity = .resize
        parked.cornerRadius = launch.cornerRadius
        parked.masksToBounds = LoomPresentationHostPlan.shouldMaskParked(cornerRadius: launch.cornerRadius)
        LoomLayerTransaction.still {
            parked.frame = overlay.convertFromWindow(LoomPresentationHostPlan.parkedFrame(snapshotFrame: launch.snapshotFrame, launchFrame: launch.frame))
            layer.addSublayer(parked)
        }
        return parked
    }

    static func fadeParked(_ parked: LoomHostLayer, _ drop: LoomFlightDrop, completion: @escaping () -> Void) {
        guard let parked = parked as? CALayer, parked.superlayer != nil else { return parked.removeFromSuperlayer() }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak parked] in
            parked?.removeFromSuperlayer()
            completion()
        }
        let group = CAAnimationGroup()
        group.animations = dropAnimations(drop)
        group.duration = drop.span
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        parked.add(group, forKey: dropKey)
        CATransaction.commit()
    }

    static func dropAnimations(_ drop: LoomFlightDrop) -> [CAAnimation] {
        drop.tracks.map { track in
            let animation = track.curve.animation(keyPath: track.keyPath, from: CGFloat(1), to: track.to)
            animation.fillMode = .forwards
            animation.isRemovedOnCompletion = false
            return animation
        }
    }
}

enum LoomFlightStandIns {
    static let fadeKey = LoomPresentationHostPlan.standInFadeKey
    static var queue = LoomFlightStandInQueue<CALayer, ImageLayer>()

    static func watch(_ poster: CALayer, image: ImageLayer, until: CFTimeInterval) {
        queue.add(poster, over: image, until: until)
        check()
    }

    static func check() {
        let pass = queue.check(at: CACurrentMediaTime(), covers: { $0.superlayer === $1 }, isDrawn: { hasVisiblePixels($0.contents) })
        for poster in pass.dropped { poster.removeFromSuperlayer() }
        for poster in pass.fading { fade(poster) }
        guard pass.schedulesNext else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + LoomPresentationHostPlan.standInPollInterval) {
            queue.pollFired()
            check()
        }
    }

    static func fade(_ poster: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak poster] in poster?.removeFromSuperlayer() }
        poster.opacity = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = LoomPresentationHostPlan.standInFadeDuration
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        poster.add(fade, forKey: fadeKey)
        CATransaction.commit()
    }

    static func hasVisiblePixels(_ contents: Any?) -> Bool {
        guard let contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return false }
        let image = contents as! CGImage
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return true
        default:
            let size = LoomPictureSample.side
            let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            guard let sample = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format) else { return false }
            sample.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return (sample.makeImage()?.dataProvider?.data as Data?).map(LoomPictureSample.isVisible(rgba:)) ?? false
        }
    }
}

extension LoomView {
    public func attachImagePlaceholder(_ layer: CALayer, to element: Element, clip options: LoomImageOptions) -> Bool {
        guard let image = element.renderObject as? ImageLayer, image.owner === element else { return false }
        image.sublayers?.first(where: { $0.name == ImageLayer.placeholderName })?.removeFromSuperlayer()
        if options.hasCorners {
            let mask = CAShapeLayer()
            mask.frame = layer.bounds
            mask.path = LoomCornerRadii(options).path(mask.bounds)
            layer.mask = mask
        }
        layer.name = ImageLayer.placeholderName
        image.addSublayer(layer)
        return true
    }

    func standIn(_ snapshot: LoomPixelImage, inside target: Element, of arrival: LoomFlightArrival, until: CFTimeInterval) {
        let placed = layoutFrame(of: target).origin
        let shown = rect(of: target).origin
        let shift = CGPoint(x: placed.x - shown.x, y: placed.y - shown.y)
        target.forEachDescendant { child in
            guard child.kind == .image, let image = child.renderObject as? ImageLayer, image.owner === child, image.isSourceBacked, image.superlayer != nil,
                  let crop = arrival.crop(rect(of: child).offsetBy(dx: shift.x, dy: shift.y)) else { return }
            let poster = CALayer()
            poster.contents = snapshot
            poster.contentsGravity = .resize
            poster.contentsRect = crop
            poster.frame = image.bounds
            guard attachImagePlaceholder(poster, to: child, clip: image.sourceKey?.options ?? LoomImageOptions()) else { return }
            LoomFlightStandIns.watch(poster, image: image, until: until)
        }
    }

    public func setPresentationHosts(_ hosts: [(element: Element, host: LoomPresentationHost)]) {
        for (element, host) in hosts {
            host.owner = self
            host.element = element
        }
        let (routes, changed) = LoomPresentationPlan.routes(hosts, previous: renderer.presentations, shown: { ($0.element, $0.host) }, make: LoomHostedPresentation.init)
        renderer.presentations = routes
        guard !changed.isEmpty else { return }
        renderer.presentationRoutesChanged = true
        LoomLayer.geometryGeneration &+= 1
        for value in changed {
            if let element = value.element { LoomPresentationPlan.markForRender(element) }
        }
        updateForReorder(animation: 0, curve: nil)
    }

    func syncPresentationHostFrames(animation: Double, curve: LoomCurve?) {
        for presentation in renderer.presentations.values {
            guard let element = presentation.element, let host = presentation.host, host.followsElementFrame, host.isMounted(in: self) else { continue }
            let frame = frameInRoot(element)
            switch LoomPresentationPlan.move(from: host.frame, to: frame, animation: host.hostLayer == nil ? 0 : animation, curve: curve) {
            case .none: continue
            case .jump: host.frame = frame
            case let .animate(curve):
                guard let layer = host.hostLayer else { continue }
                LoomCurve.update(layer, properties: [.position, .bounds], curve: curve) { host.frame = frame }
            }
        }
    }

    public func layoutFrame(of element: Element) -> CGRect {
        frameInRoot(element)
    }

    public func unprojectedFrame(of element: Element) -> CGRect? {
        renderer.presentations[ObjectIdentifier(element)]?.originalFrame(in: renderer.root)
    }
}

public class LoomNativeContainer: LoomNativeMotionControl, LoomNativeHostProvider {
    public let control: LoomNativeControl
    private let slot: LoomLayerSlot
    private var container: LoomNativeContainerView { slot.slotView }

    public static func wrapping(_ control: LoomNativeControl) -> LoomNativeContainer {
        control is LoomNativePlaybackControl ? LoomNativePlaybackContainer(control) : LoomNativeContainer(control)
    }

    fileprivate init(_ control: LoomNativeControl) {
        self.control = control
        slot = LoomLayerSlot(control)
    }

    public var nativeHost: LoomHost { container }
    public var hitPolicy: LoomNativeHitPolicy { control.hitPolicy }
    public var followsAncestorOpacity: Bool { control.followsAncestorOpacity }
    public var followsAncestorMotion: Bool { control.followsAncestorMotion }
    public var clipsToScrollViewport: Bool { control.clipsToScrollViewport }
    public func frame(for rect: CGRect) -> CGRect { control.frame(for: rect) }

    public func update(_ element: Element, theme: LoomTheme, animated: Bool) {
        control.update(element, theme: theme, animated: animated)
        let style = element.style
        container.setMirror(LoomNativeContainerPlan.mirrorScale(scaleX: style.scaleX, scaleY: style.scaleY))
        round(style, animated: animated)
    }

    public func move(to frame: CGRect, curve: LoomCurve?) {
        guard let layer = container.hostLayer else {
            container.frame = frame
            return
        }
        var targets: [(CALayer, [LoomLayerProperty])] = [(layer, [.position, .bounds, .sublayerTransform])]
        if let inner = control.controlHostLayer { targets.append((inner, [.position, .bounds])) }
        LoomCurve.update(targets, curve: curve) { container.frame = frame }
    }

    private func round(_ style: ElementStyle, animated: Bool) {
        guard let layer = container.hostLayer else { return }
        let corners = LoomCornerRadii(style.corners, fallback: style.cornerRadius)
        let maxCorner = corners.map { max($0.topLeading, $0.topTrailing, $0.bottomLeading, $0.bottomTrailing) }
        let radius = LoomNativeContainerPlan.resolvedCornerRadius(maxCornerRadius: maxCorner, fallback: style.cornerRadius)
        let mask = corners?.maskedCorners ?? LoomCornerRadii.all
        if layer.maskedCorners != mask { layer.maskedCorners = mask }
        layer.loomContinuousCorners = corners?.continuous ?? false
        let current = layer.cornerRadius
        guard current != radius else { return }
        let from = (layer.presentation() ?? layer).cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.cornerRadius = radius
        CATransaction.commit()
        guard LoomNativeContainerPlan.shouldAnimateCornerRadius(current: current, next: radius, animated: animated, animationDuration: style.animation) else { return }
        let curve = style.animationCurve ?? LoomCurve(kind: .timing("default"), duration: style.animation, delay: 0)
        layer.add(curve.animation(keyPath: "cornerRadius", from: from, to: radius), forKey: "cornerRadius")
    }
}

final class LoomNativePlaybackContainer: LoomNativeContainer, LoomNativePlaybackControl {
    var playsInBackgroundWindow: Bool { (control as? LoomNativePlaybackControl)?.playsInBackgroundWindow ?? false }
    func setPlayable(_ playable: Bool) { (control as? LoomNativePlaybackControl)?.setPlayable(playable) }
}

public protocol LoomEventTransparentView: AnyObject {
    var isEventLess: Bool { get }
}

public extension LoomView {
    static var accessibilityTreeEnabled: () -> Bool = { true }
    static var readingOrder: ([Any], (items: [Any], frame: CGRect)?) -> [Any] = { items, header in (header?.items ?? []) + items }
    static var defaultBackgroundColor: () -> CGColor = { CGColor(gray: 0, alpha: 0) }
    static var defaultListBackgroundColor: () -> CGColor = { CGColor(gray: 0, alpha: 0) }
}
