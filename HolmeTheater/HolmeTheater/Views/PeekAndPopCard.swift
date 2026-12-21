// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// Everything a card needs to peek and pop, so a row or card can be given it without knowing about UIKit.
/// See `peekAndPop(_:passthrough:isAccessibilityElement:)`.
struct PeekAndPopSpec {
    /// The long-press menu's entries.
    let menu: [ItemMenuEntry]

    /// What VoiceOver reads for the card.
    let accessibilityLabel: String

    /// Called when the card itself is tapped (or activated with VoiceOver).
    let onTap: () -> Void

    /// Called when the preview is tapped: opens the item ("pop").
    let onOpen: () -> Void

    #if os(iOS)
    /// Builds the controller for the preview shown above the menu, given the app model to pass on to it. A closure
    /// over the preview, rather than the preview itself, so rows and cards can hold a spec without being generic over
    /// its type or erasing it into an `AnyView`: the preview is only ever shown in a `UIHostingController`.
    let makePeekController: @MainActor (AppModel?) -> UIViewController
    #endif

    init(menu: [ItemMenuEntry], accessibilityLabel: String, onTap: @escaping () -> Void, onOpen: @escaping () -> Void, peek: some View) {
        self.menu = menu
        self.accessibilityLabel = accessibilityLabel
        self.onTap = onTap
        self.onOpen = onOpen
        #if os(iOS)
        self.makePeekController = { appModel in PeekController.make(for: peek, appModel: appModel) }
        #endif
    }
}

/// A corner of a card that the peek and pop layer leaves alone, so a control there, like a "more" button,
/// still gets its own taps. Measured from the card's bottom trailing corner.
struct PeekPassthrough {
    var trailing: CGFloat = 0
    var bottom: CGFloat = 0

    static let none = PeekPassthrough()

    /// The whole trailing edge, top to bottom, for a button at the end of a row.
    static func trailingEdge(_ width: CGFloat) -> PeekPassthrough {
        PeekPassthrough(trailing: width, bottom: .greatestFiniteMagnitude)
    }
}

extension View {
    /// Makes a card peek and pop, from a spec. Does nothing where that isn't supported (anything but iOS), or if
    /// `spec` is nil.
    ///
    /// - Parameters:
    ///   - spec: What to peek at, the menu, and what opening does.
    ///   - passthrough: A corner to leave alone, for a control inside the card.
    ///   - isAccessibilityElement: Whether the layer is the card's accessibility element. Turn it off when a
    ///     card is covered by more than one layer, so VoiceOver doesn't read it twice.
    @ViewBuilder
    func peekAndPop(_ spec: PeekAndPopSpec?, passthrough: PeekPassthrough = .none, isAccessibilityElement: Bool = true) -> some View {
        #if os(iOS)
        if let spec {
            peekAndPop(
                menu: spec.menu,
                accessibilityLabel: spec.accessibilityLabel,
                onTap: spec.onTap,
                onOpen: spec.onOpen,
                passthrough: passthrough,
                isAccessibilityElement: isAccessibilityElement,
                makePeekController: spec.makePeekController
            )
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
import UIKit

extension View {
    /// Makes a card tappable, and long-pressable for a peek and menu where tapping the peek opens the item
    /// ("peek and pop").
    ///
    /// SwiftUI's `contextMenu(menuItems:preview:)` can show a preview, but tapping it only dismisses it, with
    /// no way to run an action. UIKit's context menu interaction can commit ("pop") on a preview tap, so this
    /// lays a transparent UIKit view over the card to drive that interaction. The card itself stays plain
    /// SwiftUI, so its layout is unaffected; the owner acts in `onTap` and navigates in `onOpen`.
    ///
    /// - Parameters:
    ///   - menu: The long-press menu's entries.
    ///   - accessibilityLabel: What VoiceOver reads for the card.
    ///   - onTap: Called when the card is tapped. Defaults to `onOpen`.
    ///   - onOpen: Called when the preview is tapped.
    ///   - passthrough: A corner to leave alone, for a control inside the card.
    ///   - isAccessibilityElement: Whether the layer is the card's accessibility element.
    ///   - peek: The preview shown above the menu.
    func peekAndPop<Peek: View>(
        menu: [ItemMenuEntry],
        accessibilityLabel: String,
        onTap: (() -> Void)? = nil,
        onOpen: @escaping () -> Void,
        passthrough: PeekPassthrough = .none,
        isAccessibilityElement: Bool = true,
        @ViewBuilder peek: () -> Peek
    ) -> some View {
        let peek = peek()
        return peekAndPop(
            menu: menu,
            accessibilityLabel: accessibilityLabel,
            onTap: onTap,
            onOpen: onOpen,
            passthrough: passthrough,
            isAccessibilityElement: isAccessibilityElement,
            makePeekController: { appModel in PeekController.make(for: peek, appModel: appModel) }
        )
    }

    /// `peekAndPop(menu:accessibilityLabel:onTap:onOpen:passthrough:isAccessibilityElement:peek:)`, with the preview
    /// already wrapped in a closure that builds its controller.
    fileprivate func peekAndPop(
        menu: [ItemMenuEntry],
        accessibilityLabel: String,
        onTap: (() -> Void)?,
        onOpen: @escaping () -> Void,
        passthrough: PeekPassthrough,
        isAccessibilityElement: Bool,
        makePeekController: @escaping @MainActor (AppModel?) -> UIViewController
    ) -> some View {
        // The overlay is the one accessibility element, so VoiceOver doesn't read the card twice.
        accessibilityHidden(isAccessibilityElement)
            .overlay {
                PeekInteractionView(
                    menu: menu,
                    accessibilityLabel: accessibilityLabel,
                    onTap: onTap ?? onOpen,
                    onOpen: onOpen,
                    passthrough: passthrough,
                    isAccessibilityElement: isAccessibilityElement,
                    makePeekController: makePeekController
                )
            }
    }
}

/// Builds the controller a peek is shown in.
private enum PeekController {
    /// `peek` in a hosting controller sized to fit it, with the app model, which a hosting controller doesn't inherit.
    static func make(for peek: some View, appModel: AppModel?) -> UIViewController {
        let controller = UIHostingController(rootView: peek.environment(appModel))
        controller.view.backgroundColor = .systemBackground
        controller.preferredContentSize = controller.sizeThatFits(
            in: CGSize(width: ItemPeek.width, height: CGFloat.greatestFiniteMagnitude)
        )
        return controller
    }
}

/// The transparent UIKit layer behind `peekAndPop`.
private struct PeekInteractionView: UIViewRepresentable {
    let menu: [ItemMenuEntry]
    let accessibilityLabel: String
    let onTap: () -> Void
    let onOpen: () -> Void
    let passthrough: PeekPassthrough
    let isAccessibilityElement: Bool
    let makePeekController: @MainActor (AppModel?) -> UIViewController

    /// Passed on to the peek, whose hosting controller doesn't inherit the environment.
    @Environment(AppModel.self) private var appModel: AppModel?

    func makeUIView(context: Context) -> PeekUIView {
        PeekUIView(makePeekController: makePeekController)
    }

    func updateUIView(_ view: PeekUIView, context: Context) {
        view.update(
            makePeekController: makePeekController,
            appModel: appModel,
            menu: menu,
            accessibilityLabel: accessibilityLabel,
            onTap: onTap,
            onOpen: onOpen,
            passthrough: passthrough,
            isAccessibilityElement: isAccessibilityElement
        )
    }
}

/// A clear view with a tap and a context menu interaction. See `peekAndPop`.
private final class PeekUIView: UIView, UIContextMenuInteractionDelegate {
    private var makePeek: @MainActor (AppModel?) -> UIViewController
    private var appModel: AppModel?
    private var menu: [ItemMenuEntry] = []
    private var onTap: () -> Void = {}
    private var onOpen: () -> Void = {}
    private var passthrough = PeekPassthrough.none

    init(makePeekController: @escaping @MainActor (AppModel?) -> UIViewController) {
        self.makePeek = makePeekController
        super.init(frame: .zero)

        backgroundColor = .clear
        addInteraction(UIContextMenuInteraction(delegate: self))
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Takes the latest peek, menu and actions from SwiftUI, which rebuilds them on every state change.
    func update(
        makePeekController: @escaping @MainActor (AppModel?) -> UIViewController,
        appModel: AppModel?,
        menu: [ItemMenuEntry],
        accessibilityLabel: String,
        onTap: @escaping () -> Void,
        onOpen: @escaping () -> Void,
        passthrough: PeekPassthrough,
        isAccessibilityElement: Bool
    ) {
        self.makePeek = makePeekController
        self.appModel = appModel
        self.menu = menu
        self.onTap = onTap
        self.onOpen = onOpen
        self.passthrough = passthrough

        self.isAccessibilityElement = isAccessibilityElement
        self.accessibilityLabel = accessibilityLabel
    }

    /// Gives VoiceOver users the menu's actions too, since it has no long-press. Built when VoiceOver asks, not
    /// on every SwiftUI update, and always from the latest menu.
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            menu.flattened.map { entry, name in
                UIAccessibilityCustomAction(name: name) { _ in
                    entry.perform?()
                    return true
                }
            }
        }
        // The menu is the only source of these actions.
        set {}
    }

    /// Lets touches in the pass-through corner reach the SwiftUI control underneath, instead of this layer.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if passthrough.trailing > 0,
           point.x >= bounds.maxX - passthrough.trailing,
           point.y >= bounds.maxY - passthrough.bottom {
            return false
        }
        return super.point(inside: point, with: event)
    }

    override func accessibilityActivate() -> Bool {
        onTap()
        return true
    }

    @objc private func tapped() {
        onTap()
    }

    // MARK: UIContextMenuInteractionDelegate

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(
            identifier: nil,
            previewProvider: { [weak self] in self?.makePeekController() },
            actionProvider: { [weak self] _ in
                guard let self else { return nil }
                return UIMenu(children: self.menu.map(menuElement(for:)))
            }
        )
    }

    /// Tapping the preview commits: it animates away and the item opens.
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration, animator: any UIContextMenuInteractionCommitAnimating) {
        animator.preferredCommitStyle = .pop
        animator.addCompletion { [weak self] in
            self?.onOpen()
        }
    }

    /// Lifts the card as it looks on screen. This view is clear, so the card is a snapshot of the window
    /// behind it; if that isn't available the system lifts this view, which just shows no lift.
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        guard let window, let snapshot = window.resizableSnapshotView(
            from: convert(bounds, to: window),
            afterScreenUpdates: false,
            withCapInsets: .zero
        ) else { return nil }

        snapshot.layer.cornerRadius = 8
        snapshot.layer.masksToBounds = true

        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        let center = window.convert(CGPoint(x: bounds.midX, y: bounds.midY), from: self)
        return UITargetedPreview(view: snapshot, parameters: parameters, target: UIPreviewTarget(container: window, center: center))
    }

    private func makePeekController() -> UIViewController {
        makePeek(appModel)
    }
}

/// A menu entry as UIKit's menu element: an action, or a submenu if it has children.
private func menuElement(for entry: ItemMenuEntry) -> UIMenuElement {
    let image = UIImage(systemName: entry.systemImage)
    if entry.children.isEmpty {
        return UIAction(title: entry.title, image: image) { _ in entry.perform?() }
    }
    return UIMenu(title: entry.title, image: image, children: entry.children.map(menuElement(for:)))
}

private extension Array where Element == ItemMenuEntry {
    /// The entries that do something, with submenus expanded into their items, each with the name VoiceOver
    /// reads for it. A submenu's items are prefixed with its title, so "Mark All Episodes as Watched" under
    /// "Remove from Up Next" isn't mistaken for a plain "Mark as Watched".
    var flattened: [(entry: ItemMenuEntry, name: String)] {
        flatMap { entry in
            guard !entry.children.isEmpty else { return [(entry: entry, name: entry.title)] }
            return entry.children.flattened.map { child in
                (
                    entry: child.entry,
                    name: String(
                        localized: "\(entry.title): \(child.name)",
                        comment: "VoiceOver action for an item in a submenu: the submenu's title, then the item's"
                    )
                )
            }
        }
    }
}
#endif
