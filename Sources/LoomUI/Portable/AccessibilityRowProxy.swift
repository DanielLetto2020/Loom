import Foundation

struct LoomAccessibilityGroupContext: Equatable {
    let voiceOver: Bool
    let segmentParent: ObjectIdentifier?
}

struct LoomAccessibilityRowProxyBinding {
    private(set) var id: String?
    private weak var model: AnyObject?
    private(set) var isVirtual = false

    var hasModel: Bool { id != nil }

    mutating func bind(_ model: AnyObject, id: String, virtual: Bool) {
        self.id = id
        self.model = model
        self.isVirtual = virtual
    }

    func matches(_ model: AnyObject, id: String) -> Bool {
        self.id == id && self.model === model
    }

    func isCurrent(isTrustedApp: Bool, activeID: String?, activeModel: AnyObject?) -> Bool {
        guard id != nil else { return true }
        guard isTrustedApp, let activeID, let activeModel else { return false }
        return matches(activeModel, id: activeID)
    }

    func mountedState(
        isCurrent: Bool,
        hasLink: Bool,
        wantsProxy: @autoclosure () -> Bool,
        isMounted: @autoclosure () -> Bool
    ) -> Bool? {
        guard isCurrent else { return false }
        guard !hasLink, wantsProxy() else { return nil }
        return isMounted()
    }

    func isDetachedVisible(
        mountedState: @autoclosure () -> Bool?,
        isOffscreen: @autoclosure () -> Bool
    ) -> Bool {
        guard hasModel, !isVirtual, mountedState() == true else { return false }
        return isOffscreen()
    }

    func isActionlessGroup(
        mountedState: @autoclosure () -> Bool?,
        role: @autoclosure () -> String,
        hasInteractiveBehavior: @autoclosure () -> Bool
    ) -> Bool {
        guard hasModel, mountedState() == true, role() == "groupWithChildren" else { return false }
        return !hasInteractiveBehavior()
    }

    func exposesRowProxyActions(
        mountedState: @autoclosure () -> Bool?,
        hasLink: Bool,
        isOffscreen: @autoclosure () -> Bool
    ) -> Bool {
        guard !hasLink, mountedState() != false else { return false }
        return hasModel ? isVirtual : isOffscreen()
    }
}

enum LoomAccessibilityPressRoute: Equatable {
    case none
    case actionlessGroup
    case textAction
    case link
    case pressAction
    case singleLink
    case focusField
    case toggle
    case activate
}

enum LoomAccessibilityPressPolicy {
    static func route(
        isActionlessGroup: Bool,
        isDisabled: Bool,
        hasLink: Bool,
        hasTextAction: Bool,
        hasPressAction: Bool,
        hasSingleLink: Bool,
        canFocusField: Bool,
        isInteractive: Bool,
        isToggle: Bool
    ) -> LoomAccessibilityPressRoute {
        if isActionlessGroup { return .actionlessGroup }
        if isDisabled && (hasLink || hasSingleLink) { return .none }
        if hasTextAction { return .textAction }
        if hasLink { return .link }
        if hasPressAction { return .pressAction }
        if hasSingleLink { return .singleLink }
        if canFocusField { return .focusField }
        guard isInteractive else { return .none }
        return isToggle ? .toggle : .activate
    }
}

enum LoomAccessibilityMenuRoute: Equatable {
    case textAction
    case actionlessGroup(prepareVirtual: Bool, allowVisible: Bool)
    case openMenu
}

enum LoomAccessibilityMenuPolicy {
    static func route(
        hasTextAction: Bool,
        isActionlessGroup: @autoclosure () -> Bool,
        isVirtual: @autoclosure () -> Bool,
        isDetachedVisible: @autoclosure () -> Bool
    ) -> LoomAccessibilityMenuRoute {
        if hasTextAction { return .textAction }
        if isActionlessGroup() {
            let virtual = isVirtual()
            return .actionlessGroup(prepareVirtual: virtual, allowVisible: virtual ? false : !isDetachedVisible())
        }
        return .openMenu
    }
}

enum LoomAccessibilityMountPolicy {
    static func isMounted<Node: AnyObject>(
        _ element: Node,
        root: Node,
        hasWindow: Bool,
        hostHidden: Bool,
        isEmptyRect: @autoclosure () -> Bool,
        isHidden: (Node) -> Bool,
        role: (Node) -> String,
        parent: (Node) -> Node?,
        containsChild: (Node, Node) -> Bool
    ) -> Bool {
        guard hasWindow, !hostHidden, !isHidden(element),
              role(element) != "none", !isEmptyRect() else { return false }
        var node = element
        while let currentParent = parent(node) {
            guard !isHidden(currentParent), role(currentParent) != "none",
                  containsChild(currentParent, node) else { return false }
            node = currentParent
        }
        return node === root
    }
}

enum LoomAccessibilityAnnouncementPolicy {
    static func shouldAnnounceBusyDone(hasAttachedSheet: Bool, keyWindowMatches: Bool) -> Bool {
        !hasAttachedSheet && keyWindowMatches
    }
}
