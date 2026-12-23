import Foundation
@testable import LoomUI
import XCTest

final class AccessibilityRowProxyTests: XCTestCase {
    private final class DummyModel {}

    private final class Node {
        var hidden: Bool
        var role: String
        var parent: Node?
        var children: [Node] = []

        init(hidden: Bool = false, role: String = "button") {
            self.hidden = hidden
            self.role = role
        }

        func add(_ child: Node) {
            child.parent = self
            children.append(child)
        }
    }

    func testBindingMatchesOnlySameModelAndIDAndChecksTrust() {
        var binding = LoomAccessibilityRowProxyBinding()
        XCTAssertFalse(binding.hasModel)
        XCTAssertTrue(binding.isCurrent(isTrustedApp: false, activeID: nil, activeModel: nil))

        let modelA = DummyModel()
        let modelB = DummyModel()
        binding.bind(modelA, id: "row-1", virtual: true)

        XCTAssertTrue(binding.hasModel)
        XCTAssertTrue(binding.isVirtual)
        XCTAssertTrue(binding.matches(modelA, id: "row-1"))
        XCTAssertFalse(binding.matches(modelB, id: "row-1"))
        XCTAssertFalse(binding.matches(modelA, id: "row-2"))
        XCTAssertTrue(binding.isCurrent(isTrustedApp: true, activeID: "row-1", activeModel: modelA))
        XCTAssertFalse(binding.isCurrent(isTrustedApp: false, activeID: "row-1", activeModel: modelA))
        XCTAssertFalse(binding.isCurrent(isTrustedApp: true, activeID: "row-2", activeModel: modelA))
        XCTAssertFalse(binding.isCurrent(isTrustedApp: true, activeID: "row-1", activeModel: modelB))
        XCTAssertFalse(binding.isCurrent(isTrustedApp: true, activeID: nil, activeModel: nil))
    }

    func testMountedDetachedActionlessAndExposedActionStates() {
        var binding = LoomAccessibilityRowProxyBinding()
        var evalCount = 0
        XCTAssertNil(binding.mountedState(isCurrent: true, hasLink: false, wantsProxy: false, isMounted: { evalCount += 1; return true }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertEqual(binding.mountedState(isCurrent: false, hasLink: true, wantsProxy: { evalCount += 1; return true }(), isMounted: { evalCount += 1; return true }()), false)
        XCTAssertEqual(evalCount, 0)
        XCTAssertNil(binding.mountedState(isCurrent: true, hasLink: true, wantsProxy: { evalCount += 1; return true }(), isMounted: { evalCount += 1; return true }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertEqual(binding.mountedState(isCurrent: true, hasLink: false, wantsProxy: true, isMounted: true), true)
        XCTAssertEqual(binding.mountedState(isCurrent: true, hasLink: false, wantsProxy: true, isMounted: false), false)
        XCTAssertFalse(binding.isDetachedVisible(mountedState: { evalCount += 1; return true }(), isOffscreen: { evalCount += 1; return true }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertFalse(binding.isActionlessGroup(mountedState: { evalCount += 1; return true }(), role: "groupWithChildren", hasInteractiveBehavior: { evalCount += 1; return false }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertFalse(binding.exposesRowProxyActions(mountedState: false, hasLink: false, isOffscreen: { evalCount += 1; return true }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertFalse(binding.exposesRowProxyActions(mountedState: true, hasLink: true, isOffscreen: { evalCount += 1; return true }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertTrue(binding.exposesRowProxyActions(mountedState: true, hasLink: false, isOffscreen: true))
        XCTAssertFalse(binding.exposesRowProxyActions(mountedState: true, hasLink: false, isOffscreen: false))

        let model = DummyModel()
        binding.bind(model, id: "row", virtual: false)
        XCTAssertTrue(binding.isDetachedVisible(mountedState: true, isOffscreen: true))
        XCTAssertFalse(binding.isDetachedVisible(mountedState: true, isOffscreen: false))
        XCTAssertFalse(binding.isDetachedVisible(mountedState: false, isOffscreen: { evalCount += 1; return true }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertTrue(binding.isActionlessGroup(mountedState: true, role: "groupWithChildren", hasInteractiveBehavior: false))
        XCTAssertFalse(binding.isActionlessGroup(mountedState: false, role: "groupWithChildren", hasInteractiveBehavior: { evalCount += 1; return false }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertFalse(binding.isActionlessGroup(mountedState: true, role: "groupWithChildren", hasInteractiveBehavior: true))
        XCTAssertFalse(binding.isActionlessGroup(mountedState: true, role: "button", hasInteractiveBehavior: { evalCount += 1; return false }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertFalse(binding.exposesRowProxyActions(mountedState: true, hasLink: false, isOffscreen: true))

        binding.bind(model, id: "row", virtual: true)
        XCTAssertFalse(binding.isDetachedVisible(mountedState: { evalCount += 1; return true }(), isOffscreen: { evalCount += 1; return true }()))
        XCTAssertEqual(evalCount, 0)
        XCTAssertTrue(binding.exposesRowProxyActions(mountedState: true, hasLink: false, isOffscreen: { evalCount += 1; return false }()))
        XCTAssertEqual(evalCount, 0)
    }

    func testPressAndMenuRoutingFollowExactPrecedence() {
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: true, isDisabled: false, hasLink: true, hasTextAction: true, hasPressAction: true, hasSingleLink: true, canFocusField: true, isInteractive: true, isToggle: true),
            .actionlessGroup
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: true, hasLink: true, hasTextAction: true, hasPressAction: true, hasSingleLink: false, canFocusField: true, isInteractive: true, isToggle: true),
            .none
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: true, hasLink: false, hasTextAction: true, hasPressAction: true, hasSingleLink: true, canFocusField: true, isInteractive: true, isToggle: true),
            .none
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: true, hasTextAction: true, hasPressAction: true, hasSingleLink: true, canFocusField: true, isInteractive: true, isToggle: true),
            .textAction
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: true, hasTextAction: false, hasPressAction: true, hasSingleLink: true, canFocusField: true, isInteractive: true, isToggle: true),
            .link
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: false, hasTextAction: false, hasPressAction: true, hasSingleLink: true, canFocusField: true, isInteractive: true, isToggle: true),
            .pressAction
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: false, hasTextAction: false, hasPressAction: false, hasSingleLink: true, canFocusField: true, isInteractive: true, isToggle: true),
            .singleLink
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: false, hasTextAction: false, hasPressAction: false, hasSingleLink: false, canFocusField: true, isInteractive: true, isToggle: true),
            .focusField
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: false, hasTextAction: false, hasPressAction: false, hasSingleLink: false, canFocusField: false, isInteractive: true, isToggle: true),
            .toggle
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: false, hasTextAction: false, hasPressAction: false, hasSingleLink: false, canFocusField: false, isInteractive: true, isToggle: false),
            .activate
        )
        XCTAssertEqual(
            LoomAccessibilityPressPolicy.route(isActionlessGroup: false, isDisabled: false, hasLink: false, hasTextAction: false, hasPressAction: false, hasSingleLink: false, canFocusField: false, isInteractive: false, isToggle: false),
            .none
        )

        var detachedEvalCount = 0
        XCTAssertEqual(
            LoomAccessibilityMenuPolicy.route(hasTextAction: true, isActionlessGroup: { detachedEvalCount += 1; return true }(), isVirtual: { detachedEvalCount += 1; return true }(), isDetachedVisible: { detachedEvalCount += 1; return true }()),
            .textAction
        )
        XCTAssertEqual(detachedEvalCount, 0)
        XCTAssertEqual(
            LoomAccessibilityMenuPolicy.route(hasTextAction: false, isActionlessGroup: true, isVirtual: true, isDetachedVisible: { detachedEvalCount += 1; return true }()),
            .actionlessGroup(prepareVirtual: true, allowVisible: false)
        )
        XCTAssertEqual(detachedEvalCount, 0)
        XCTAssertEqual(
            LoomAccessibilityMenuPolicy.route(hasTextAction: false, isActionlessGroup: true, isVirtual: false, isDetachedVisible: false),
            .actionlessGroup(prepareVirtual: false, allowVisible: true)
        )
        XCTAssertEqual(
            LoomAccessibilityMenuPolicy.route(hasTextAction: false, isActionlessGroup: false, isVirtual: false, isDetachedVisible: { detachedEvalCount += 1; return true }()),
            .openMenu
        )
        XCTAssertEqual(detachedEvalCount, 0)
    }

    func testMountPolicyRejectsHiddenNoneDetachedAndWrongRoot() {
        let root = Node(role: "group")
        let parent = Node(role: "group")
        let child = Node(role: "button")
        root.add(parent)
        parent.add(child)

        var rectEvalCount = 0
        func mounted(_ node: Node, root targetRoot: Node = root, hasWindow: Bool = true, hostHidden: Bool = false, empty: Bool = false) -> Bool {
            LoomAccessibilityMountPolicy.isMounted(
                node,
                root: targetRoot,
                hasWindow: hasWindow,
                hostHidden: hostHidden,
                isEmptyRect: { rectEvalCount += 1; return empty }(),
                isHidden: { $0.hidden },
                role: { $0.role },
                parent: { $0.parent },
                containsChild: { owner, item in owner.children.contains { $0 === item } }
            )
        }

        XCTAssertTrue(mounted(child))
        XCTAssertEqual(rectEvalCount, 1)
        XCTAssertFalse(mounted(child, hasWindow: false))
        XCTAssertEqual(rectEvalCount, 1)
        XCTAssertFalse(mounted(child, hostHidden: true))
        XCTAssertEqual(rectEvalCount, 1)
        child.hidden = true
        XCTAssertFalse(mounted(child))
        XCTAssertEqual(rectEvalCount, 1)
        child.hidden = false
        child.role = "none"
        XCTAssertFalse(mounted(child))
        XCTAssertEqual(rectEvalCount, 1)
        child.role = "button"
        XCTAssertFalse(mounted(child, empty: true))
        XCTAssertEqual(rectEvalCount, 2)
        XCTAssertFalse(mounted(child, root: Node(role: "group")))

        parent.hidden = true
        XCTAssertFalse(mounted(child))
        parent.hidden = false

        parent.role = "none"
        XCTAssertFalse(mounted(child))
        parent.role = "group"

        parent.children.removeAll()
        XCTAssertFalse(mounted(child))
    }

    func testBusyAnnouncementAndGroupContextRules() {
        XCTAssertTrue(LoomAccessibilityAnnouncementPolicy.shouldAnnounceBusyDone(hasAttachedSheet: false, keyWindowMatches: true))
        XCTAssertFalse(LoomAccessibilityAnnouncementPolicy.shouldAnnounceBusyDone(hasAttachedSheet: true, keyWindowMatches: true))
        XCTAssertFalse(LoomAccessibilityAnnouncementPolicy.shouldAnnounceBusyDone(hasAttachedSheet: false, keyWindowMatches: false))

        let a = DummyModel()
        let b = DummyModel()
        let first = LoomAccessibilityGroupContext(voiceOver: true, segmentParent: ObjectIdentifier(a))
        XCTAssertEqual(first, LoomAccessibilityGroupContext(voiceOver: true, segmentParent: ObjectIdentifier(a)))
        XCTAssertNotEqual(first, LoomAccessibilityGroupContext(voiceOver: false, segmentParent: ObjectIdentifier(a)))
        XCTAssertNotEqual(first, LoomAccessibilityGroupContext(voiceOver: true, segmentParent: ObjectIdentifier(b)))
    }
}
