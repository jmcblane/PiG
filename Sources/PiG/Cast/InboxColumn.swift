import SwiftUI
import AppKit
import QuartzCore
import UniformTypeIdentifiers

/// Open chats as a list on the left: icon, title, place, and status. Swipe or Delete
/// marks a chat done, drag reorders, and sub-chats sit under their parent.
struct InboxColumn: View {
    static let width: CGFloat = 280
    static let railWidth: CGFloat = 64
    /// True docks the full column; false shows the collapsed `InboxRail`.
    static let visibilityKey = "PiG.inbox.visible"

    @Environment(\.appTheme) private var appTheme
    @Environment(\.inboxCompact) private var compact
    @EnvironmentObject private var model: AppModel
    @State private var draggingItemID: String?
    @State private var dropTargetID: String?
    @State private var dropAfter = false
    @State private var revealedItemID: String?
    @AppStorage(InboxColumn.visibilityKey) private var pinned = true

    private var resolvedIDs: [String] { model.sessionInboxIDs.filter(model.isInboxItemResolvable) }

    /// Roots in inbox order; a child whose parent is not open is shown as a root.
    private var rootIDs: [String] {
        let open = Set(resolvedIDs)
        return resolvedIDs.filter { id in
            guard let parent = model.inboxParentID(for: id) else { return true }
            return !open.contains(parent)
        }
    }

    private func children(of parentID: String) -> [String] {
        resolvedIDs.filter { model.inboxParentID(for: $0) == parentID }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    // The sidebar header has a new-chat button; the list offers it when empty.
                    if rootIDs.isEmpty {
                        InboxLaunchRow()
                    }
                    ForEach(rootIDs, id: \.self) { itemID in
                        row(itemID, isChild: model.inboxParentID(for: itemID) != nil)
                        ForEach(children(of: itemID), id: \.self) { childID in
                            row(childID, isChild: true)
                        }
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, 8)
            }
            .scrollIndicators(compact ? .never : .automatic)
            if !compact { footer }
        }
        // Always laid out at full width; the rail clips it, so text never rewraps.
        .frame(width: Self.width)
    }

    private func row(_ itemID: String, isChild: Bool) -> some View {
        InboxSessionItemRow(
            itemID: itemID,
            isChild: isChild,
            draggingItemID: $draggingItemID,
            dropTargetID: $dropTargetID,
            dropAfter: $dropAfter,
            revealedItemID: $revealedItemID,
            reorderingEnabled: true
        )
    }

    private var footer: some View {
        HStack(spacing: 2) {
            SettingsLink {
                Image(systemName: "gearshape")
            }
            .buttonStyle(TitlebarIconButtonStyle())
            .help("Settings")
            .accessibilityLabel("Settings")
            Spacer(minLength: 4)
            if model.canUndoInboxDismissal {
                Button {
                    model.undoLastInboxDismissal()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(TitlebarIconButtonStyle())
                .accessibilityLabel("Reopen")
                .help("Reopen (⇧⌘T)")
            }
            Button {
                NotificationCenter.default.post(name: .pigOpenPalette, object: PaletteScope.sessions.rawValue)
            } label: {
                Image(systemName: "archivebox")
            }
            .buttonStyle(TitlebarIconButtonStyle())
            .help("All chats (⇧⌘F)")
            .accessibilityLabel("All chats")
            Button {
                withAnimation(.smooth(duration: 0.22)) { pinned.toggle() }
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
            }
            .buttonStyle(TitlebarIconButtonStyle(active: pinned))
            .help(pinned ? "Unpin sidebar (⌘S)" : "Pin sidebar (⌘S)")
            .accessibilityLabel(pinned ? "Unpin sidebar" : "Pin sidebar")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(appTheme.choice.isLight ? 0.4 : 0.04)).frame(height: 1)
        }
    }
}

extension EnvironmentValues {
    /// Draws open chats as icons with status badges and no text.
    @Entry var inboxCompact = false
}

/// Collapsed open chats: icons float on the window background and expand into the
/// full list, over the chat, after a short hover. Rows keep their positions when it
/// expands, so the icon under the pointer does not move.
struct InboxRail: View {
    /// Full window size, so the backdrop copy lines up with the real one.
    let windowSize: CGSize
    @State private var expanded = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        InboxColumn()
            .frame(width: expanded ? InboxColumn.width : InboxColumn.railWidth, alignment: .leading)
            .contentShape(Rectangle())
            .onHover { inside in
                updateExpanded(inside)
            }
        .environment(\.inboxCompact, !expanded)
        // Reveal the full-width layout instead of resizing it.
        .frame(width: expanded ? InboxColumn.width : InboxColumn.railWidth, alignment: .leading)
        .clipped()
        .background(alignment: .leading) {
            // Always mounted: inserting and removing the AppKit blur made it pop in
            // and out ahead of the SwiftUI fade, which read as a flash.
            InboxOverlayBackdrop(windowSize: windowSize, visible: expanded)
                .frame(width: InboxColumn.width + 48)
                .allowsHitTesting(false)
        }
    }

    private func updateExpanded(_ target: Bool) {
        hoverTask?.cancel()
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: Self.fadeDuration)) { expanded = target }
        }
    }

    static let fadeDuration = 0.14
}

/// Behind the expanded rail: a blur of the chat, then the window backdrop at 90%,
/// placed so its glow lines up with the real one. It reads as the docked sidebar
/// on the window background, with a feathered right edge.
private struct InboxOverlayBackdrop: View {
    let windowSize: CGSize
    let visible: Bool

    var body: some View {
        ZStack {
            BackdropBlur(radius: visible ? 24 : 0)
            GeometryReader { geometry in
                let origin = geometry.frame(in: .global).origin
                WindowBackdrop()
                    .frame(width: windowSize.width, height: windowSize.height)
                    .offset(x: -origin.x, y: -origin.y)
            }
            .clipped()
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0.84), .init(color: .clear, location: 1)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .opacity(visible ? 0.9 : 0)
        }
    }
}

/// Blurs what the window draws behind it, with no tint. SwiftUI materials blur
/// behind the window instead, which is a solid fill over an opaque window.
private struct BackdropBlur: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> BackdropBlurView {
        let view = BackdropBlurView()
        view.setRadius(radius, animated: false)
        return view
    }

    func updateNSView(_ view: BackdropBlurView, context: Context) {
        view.setRadius(radius, animated: true)
    }
}

/// Core Image background blur with a feathered right edge. The radius animates with
/// the SwiftUI fade; radius 0 is a no-op, so turning it on cannot flash.
private final class BackdropBlurView: NSView {
    private static let radiusKeyPath = "backgroundFilters.blur.inputRadius"
    private let fade = CAGradientLayer()
    private var radius: CGFloat = -1

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        // A background filter only renders where the layer has content.
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.001).cgColor
        layer?.masksToBounds = true
        if let blur = CIFilter(name: "CIGaussianBlur") {
            blur.name = "blur"
            backgroundFilters = [blur]
        }
        fade.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        fade.locations = [0, 0.84, 1]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = fade
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        CATransaction.commit()
    }

    func setRadius(_ target: CGFloat, animated: Bool) {
        guard target != radius, let layer else { return }
        let from = max(radius, 0)
        radius = target
        if target > 0 { isHidden = false }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            // Skip the filter entirely while collapsed.
            if self?.radius == 0 { self?.isHidden = true }
        }
        layer.setValue(target, forKeyPath: Self.radiusKeyPath)
        if animated {
            let animation = CABasicAnimation(keyPath: Self.radiusKeyPath)
            animation.fromValue = from
            animation.toValue = target
            animation.duration = InboxRail.fadeDuration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: "radius")
        }
        CATransaction.commit()
    }
}

/// New chat entry shown as a list row when no chats are open.
private struct InboxLaunchRow: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    @Environment(\.inboxCompact) private var compact
    @State private var hovering = false

    private var active: Bool { model.isOnNewChatHome }

    var body: some View {
        Button {
            model.startNewChat()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(AppFonts.ui(11, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(appTheme.muted.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                    )
                if !compact {
                    Text("New chat")
                        .font(AppFonts.ui(13))
                    Spacer(minLength: 0)
                    Text("⌘N")
                        .font(AppFonts.ui(11))
                        .foregroundStyle(appTheme.muted)
                }
            }
            .foregroundStyle(hovering || active ? appTheme.text : appTheme.secondaryText)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? appTheme.panel2 : hovering ? appTheme.panel.opacity(0.7) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("New chat")
    }
}

private struct InboxDot: View {
    let color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .shadow(color: color.opacity(0.5), radius: 3)
    }
}

private struct InboxWorkingDots: View {
    @Environment(\.appTheme) private var appTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var occlusion = AppOcclusion.shared

    var body: some View {
        InboxWorkingDotsLayerView(
            color: appTheme.palette.secondaryText.nsColor,
            animating: !reduceMotion && occlusion.isVisible
        )
        .frame(width: 13, height: 3)
        .fixedSize()
    }
}

private struct InboxWorkingDotsLayerView: NSViewRepresentable {
    let color: NSColor
    let animating: Bool

    func makeNSView(context: Context) -> InboxWorkingDotsNSView {
        let view = InboxWorkingDotsNSView()
        view.configure(color: color, animating: animating)
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: InboxWorkingDotsNSView, context: Context) -> CGSize? {
        CGSize(width: 13, height: 3)
    }

    func updateNSView(_ nsView: InboxWorkingDotsNSView, context: Context) {
        nsView.configure(color: color, animating: animating)
    }
}

private final class InboxWorkingDotsNSView: NSView {
    private var dots: [CALayer] = []
    private var currentColor: NSColor?
    private var isAnimating = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for index in 0..<3 {
            let dot = CALayer()
            dot.bounds = CGRect(x: 0, y: 0, width: 3, height: 3)
            dot.cornerRadius = 1.5
            dot.position = CGPoint(x: CGFloat(index) * 5 + 1.5, y: 1.5)
            layer?.addSublayer(dot)
            dots.append(dot)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncAnimations()
    }

    func configure(color: NSColor, animating: Bool) {
        if currentColor != color {
            currentColor = color
            let cgColor = color.cgColor
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for dot in dots { dot.backgroundColor = cgColor }
            CATransaction.commit()
        }
        if isAnimating != animating {
            isAnimating = animating
            syncAnimations()
        }
    }

    private func syncAnimations() {
        guard isAnimating, window != nil else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for dot in dots {
                dot.removeAnimation(forKey: "inboxDotPulse")
                dot.opacity = 0.8
            }
            CATransaction.commit()
            return
        }

        let cycle: CFTimeInterval = .pi / 2
        let anim = CAKeyframeAnimation(keyPath: "opacity")
        anim.values = [0.25, 0.78, 1.0, 0.78, 0.25, 0.25]
        anim.keyTimes = [0.0, 0.125, 0.25, 0.375, 0.5, 1.0]
        anim.duration = cycle
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false

        let now = CACurrentMediaTime()
        for (index, dot) in dots.enumerated() {
            let copy = anim.copy() as! CAKeyframeAnimation
            copy.beginTime = now - cycle + Double(index) * 0.225
            dot.add(copy, forKey: "inboxDotPulse")
        }
    }
}

private struct InboxSessionItemRow: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    let itemID: String
    let isChild: Bool
    @Binding var draggingItemID: String?
    @Binding var dropTargetID: String?
    @Binding var dropAfter: Bool
    @Binding var revealedItemID: String?
    let reorderingEnabled: Bool

    var body: some View {
        Group {
            if let chat = model.inboxACPChat(for: itemID) {
                if let controller = model.acpControllers[chat.id] {
                    LoadedACPChatRow(chat: chat, controller: controller, revealedItemID: $revealedItemID)
                } else {
                    ACPChatRow(chat: chat, revealedItemID: $revealedItemID)
                }
            } else if let chat = model.inboxHermesChat(for: itemID) {
                if let controller = model.hermesControllers[chat.id] {
                    LoadedHermesChatRow(chat: chat, controller: controller, revealedItemID: $revealedItemID)
                } else {
                    HermesChatRow(chat: chat, revealedItemID: $revealedItemID)
                }
            } else if let controller = model.inboxController(for: itemID) {
                InboxControllerRow(
                    itemID: itemID,
                    controller: controller,
                    isChild: isChild,
                    revealedItemID: $revealedItemID
                )
            } else if let summary = model.inboxSummary(for: itemID) {
                InboxSummaryRow(
                    itemID: itemID,
                    summary: summary,
                    isChild: isChild,
                    revealedItemID: $revealedItemID
                )
            }
        }
        .opacity(draggingItemID == itemID ? 0.45 : 1)
        .overlay(alignment: dropAfter ? .bottom : .top) {
            if dropTargetID == itemID, draggingItemID != itemID {
                Rectangle()
                    .fill(appTheme.brass)
                    .frame(height: 2)
                    .padding(.leading, isChild ? 30 : 10)
                    .padding(.trailing, 10)
                    .shadow(color: appTheme.brass.opacity(0.35), radius: 3)
            }
        }
        .onDrag {
            guard reorderingEnabled else { return NSItemProvider() }
            draggingItemID = itemID
            dropTargetID = nil
            return NSItemProvider(object: itemID as NSString)
        }
        .onDrop(
            of: [UTType.plainText],
            delegate: InboxItemDropDelegate(
                targetID: itemID,
                draggingItemID: $draggingItemID,
                dropTargetID: $dropTargetID,
                dropAfter: $dropAfter,
                model: model,
                enabled: reorderingEnabled
            )
        )
    }
}

private struct InboxControllerRow: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: SessionController
    let itemID: String
    let isChild: Bool
    @Binding var revealedItemID: String?

    init(itemID: String, controller: SessionController, isChild: Bool, revealedItemID: Binding<String?>) {
        self.itemID = itemID
        self.controller = controller
        self.isChild = isChild
        self._revealedItemID = revealedItemID
    }

    var body: some View {
        InboxSessionListRow(
            title: controller.title.isEmpty ? (controller.isQuickChat ? "Quick chat" : "Untitled") : controller.title,
            projectName: model.agent(for: controller)?.name ?? (controller.isQuickChat ? "Quick chat" : controller.projectName),
            icon: model.chatIcon(for: controller),
            selected: model.selectedControllerID == controller.id,
            working: controller.showsActivityIndicator,
            loaded: controller.isProcessActive,
            finishedUnseen: model.finishedUnseen(controller),
            needsInput: controller.extensionUIPrompt != nil,
            isChild: isChild,
            itemID: itemID,
            revealedItemID: $revealedItemID,
            done: { model.markInboxItemDone(itemID) },
            action: { model.selectController(controller) }
        )
        .contextMenu {
            Button("Done", systemImage: "checkmark") {
                revealedItemID = nil
                model.markInboxItemDone(itemID)
            }
            .disabled(controller.showsActivityIndicator)
            Divider()
            if controller.isQuickChat {
                QuickChatContextMenu(controller: controller)
            } else {
                ControllerSessionContextMenu(controller: controller)
            }
        }
    }
}

private struct InboxSummaryRow: View {
    @EnvironmentObject private var model: AppModel
    let itemID: String
    let summary: SessionSummary
    let isChild: Bool
    @Binding var revealedItemID: String?

    var body: some View {
        InboxSessionListRow(
            title: summary.title,
            projectName: model.agent(forSessionPath: summary.filePath)?.name
                ?? (model.isQuickChatInboxItem(itemID) ? "Quick chat" : model.projectDisplayName(for: summary.projectPath)),
            icon: model.chatIcon(for: summary),
            selected: model.selectedController?.sessionPath == summary.filePath,
            working: model.activeController(forSessionPath: summary.filePath) != nil,
            loaded: model.loadedController(forSessionPath: summary.filePath) != nil,
            finishedUnseen: model.finishedUnseen(forSessionPath: summary.filePath),
            isChild: isChild,
            itemID: itemID,
            revealedItemID: $revealedItemID,
            done: { model.markInboxItemDone(itemID) },
            action: { model.selectSession(summary) }
        )
        .contextMenu {
            Button("Done", systemImage: "checkmark") {
                revealedItemID = nil
                model.markInboxItemDone(itemID)
            }
            .disabled(model.activeController(forSessionPath: summary.filePath) != nil)
            Divider()
            SessionSummaryContextMenu(summary: summary)
        }
    }
}

private struct LoadedHermesChatRow: View {
    let chat: HermesChatRecord
    @ObservedObject var controller: HermesChatController
    @Binding var revealedItemID: String?

    var body: some View {
        HermesChatRow(chat: chat, revealedItemID: $revealedItemID,
                      working: controller.isWorking, loaded: controller.isLoaded,
                      needsInput: controller.approval != nil)
    }
}

private struct HermesChatRow: View {
    @EnvironmentObject private var model: AppModel
    let chat: HermesChatRecord
    @Binding var revealedItemID: String?
    var working = false
    var loaded = false
    var needsInput = false

    private var itemID: String { "hermes:\(chat.id)" }

    var body: some View {
        InboxSessionListRow(
            title: chat.title,
            projectName: model.hermesAgent(for: chat)?.name ?? "Hermes",
            icon: model.chatIcon(for: chat),
            selected: model.selectedHermesChatID == chat.id,
            working: working,
            loaded: loaded,
            finishedUnseen: model.hermesUnreadChatIDs.contains(chat.id),
            needsInput: needsInput,
            isChild: false,
            itemID: itemID,
            revealedItemID: $revealedItemID,
            done: { model.markInboxItemDone(itemID) },
            action: { model.selectHermesChat(agentID: chat.agentID, chatID: chat.id) }
        )
        .contextMenu {
            Button("Done", systemImage: "checkmark") {
                revealedItemID = nil
                model.markInboxItemDone(itemID)
            }
            .disabled(working)
            Divider()
            Button("Move Local Chat to Trash…", systemImage: "trash", role: .destructive) {
                let model = model
                let chatID = chat.id
                model.dialog = GlowDialogRequest(
                    title: "Move local Hermes chat to Trash?",
                    message: "\"\(chat.title)\" will be removed from PiG and its local journal moved to Trash. Remote server data is unchanged.",
                    confirmTitle: "Move to Trash",
                    role: .destructive,
                    onConfirm: { _ in model.deleteHermesChat(chatID) }
                )
            }
            .disabled(working)
        }
    }
}

private struct LoadedACPChatRow: View {
    let chat: ACPChatRecord
    @ObservedObject var controller: ACPChatController
    @Binding var revealedItemID: String?

    var body: some View {
        ACPChatRow(
            chat: chat,
            titleOverride: controller.title,
            revealedItemID: $revealedItemID,
            working: controller.isWorking,
            loaded: controller.isProcessActive,
            needsInput: controller.permissionPrompt != nil
        )
    }
}

private struct ACPChatRow: View {
    @EnvironmentObject private var model: AppModel
    let chat: ACPChatRecord
    var titleOverride: String? = nil
    @Binding var revealedItemID: String?
    var working = false
    var loaded = false
    var needsInput = false

    private var itemID: String { "acp:\(chat.id)" }

    private var resolvedTitle: String {
        if let titleOverride, !titleOverride.isEmpty { return titleOverride }
        return chat.title.isEmpty ? (chat.isQuickChat ? "Quick chat" : "Untitled") : chat.title
    }

    private var subtitle: String {
        let place = chat.isQuickChat ? "Quick chat" : model.projectDisplayName(for: chat.projectPath)
        return "\(place) · \(ACPProvider.antigravityDisplayName)"
    }

    var body: some View {
        InboxSessionListRow(
            title: resolvedTitle,
            projectName: subtitle,
            icon: model.chatIcon(for: chat),
            selected: model.selectedACPChatID == chat.id,
            working: working,
            loaded: loaded,
            finishedUnseen: model.acpUnreadChatIDs.contains(chat.id),
            needsInput: needsInput,
            isChild: false,
            itemID: itemID,
            revealedItemID: $revealedItemID,
            done: { model.markInboxItemDone(itemID) },
            action: { model.selectACPChat(chat.id) }
        )
        .contextMenu {
            Button("Done", systemImage: "checkmark") {
                revealedItemID = nil
                model.markInboxItemDone(itemID)
            }
            .disabled(working)
            if loaded {
                Button("Unload Process", systemImage: "moon.zzz") {
                    model.unloadACPChat(chat.id)
                }
                .disabled(working)
            }
            Divider()
            Button("Remove from PiG…", systemImage: "trash", role: .destructive) {
                let model = model
                let chatID = chat.id
                let title = resolvedTitle
                model.dialog = GlowDialogRequest(
                    title: "Remove Antigravity chat from PiG?",
                    message: "\"\(title)\" will be removed from PiG's list. Antigravity's own session history is unchanged.",
                    confirmTitle: "Remove",
                    role: .destructive,
                    onConfirm: { _ in model.deleteACPChat(chatID) }
                )
            }
            .disabled(working)
        }
    }
}

private struct InboxSessionListRow: View {
    @Environment(\.appTheme) private var appTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.inboxCompact) private var compact
    @EnvironmentObject private var model: AppModel
    let title: String
    let projectName: String
    let icon: ChatIcon
    let selected: Bool
    let working: Bool
    let loaded: Bool
    let finishedUnseen: Bool
    var needsInput: Bool = false
    let isChild: Bool
    let itemID: String
    @Binding var revealedItemID: String?
    let done: () -> Void
    let action: () -> Void
    @State private var revealAmount: CGFloat = 0
    @State private var interactionStartAmount: CGFloat = 0
    @State private var suppressSelection = false
    @FocusState private var doneFocused: Bool
    @State private var hovering = false

    private let actionWidth: CGFloat = 78

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let doneRevealed = revealedItemID == itemID && revealAmount > 0
            ZStack(alignment: .trailing) {
                Button(action: complete) {
                    HStack(spacing: 5) {
                        Spacer(minLength: 0)
                        Image(systemName: "checkmark")
                            .font(AppFonts.ui(10.5, weight: .semibold))
                        Text("Done")
                            .font(AppFonts.ui(11, weight: .medium))
                    }
                    .padding(.trailing, 15)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        revealAmount >= width * 0.6
                            ? appTheme.good
                            : appTheme.good.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .foregroundStyle(revealAmount >= width * 0.6 ? appTheme.panel : appTheme.good)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // The row face is transparent, so only show Done in the revealed strip.
                // Masking keeps it laid out at full width, so the label never rewraps.
                .mask(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .frame(width: revealAmount)
                }
                .disabled(working || !doneRevealed)
                .allowsHitTesting(doneRevealed && !working)
                .focused($doneFocused)
                .accessibilityLabel("Mark \(title) done")
                .accessibilityHidden(!doneRevealed)
                .onExitCommand(perform: closeReveal)

                Button {
                    guard !suppressSelection else { return }
                    if revealedItemID == itemID {
                        closeReveal()
                    } else {
                        action()
                    }
                } label: {
                    rowFace
                }
                .buttonStyle(.plain)
                .offset(x: -revealAmount)
                .accessibilityLabel("\(title), \(projectName)")
                .accessibilityValue("\(loaded ? "Loaded" : "Unloaded"), \(needsInput ? "needs input" : working ? "working" : finishedUnseen ? "new reply" : "idle")")
                .accessibilityHint(working ? "Working chats stay in open chats." : "Swipe left or press Delete to reveal Done.")
                .onKeyPress(.delete) {
                    revealForKeyboard()
                    return .handled
                }
                .onKeyPress(.leftArrow) {
                    revealForKeyboard()
                    return .handled
                }
                .onExitCommand(perform: closeReveal)
            }
            .background {
                if !compact {
                    SidebarSwipeEventView { event in
                        handleSwipe(event, rowWidth: width)
                    }
                }
            }
        }
        .frame(height: AppFonts.scaled(isChild ? 50 : 66))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .onChange(of: revealedItemID) { _, revealed in
            if revealed != itemID {
                doneFocused = false
                if revealAmount != 0 {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        revealAmount = 0
                    }
                }
            }
        }
    }

    private var rowFace: some View {
        HStack(spacing: 10) {
            ChatIconView(icon: icon, size: isChild ? 22 : 30)
                .opacity(loaded || selected ? 1 : 0.7)
                .saturation(loaded || selected ? 1 : 0.7)
                .overlay(alignment: .bottomTrailing) {
                    if compact && hasStatus {
                        statusIndicator
                            .padding(3)
                            .background(appTheme.background, in: Capsule())
                            .offset(x: 6, y: 5)
                    }
                }
            if !compact {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(AppFonts.ui(13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected || loaded ? appTheme.text : appTheme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !isChild {
                        Text(projectName)
                            .font(AppFonts.ui(11.5))
                            .foregroundStyle(appTheme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                statusIndicator
                    .frame(width: 22)
            }
        }
        // In the rail, child icons are centered rather than indented.
        .padding(.leading, isChild ? (compact ? 13 : 30) : 9)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            // The row stays full width in the rail, so size the highlight to the icon.
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? appTheme.panel2 : hovering ? appTheme.panel.opacity(0.7) : .clear)
                .frame(width: compact ? InboxColumn.railWidth - 16 : nil)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var hasStatus: Bool { needsInput || working || finishedUnseen }

    @ViewBuilder private var statusIndicator: some View {
        if needsInput {
            InboxDot(color: appTheme.brass).help("Needs input")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Needs input")
        } else if working {
            InboxWorkingDots().help("Working")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Working")
        } else if finishedUnseen {
            InboxDot(color: appTheme.good).help("New reply")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("New reply")
        }
    }

    private func revealForKeyboard() {
        guard !compact else { return }
        guard !working else {
            model.statusLine = "A working chat cannot be marked done."
            return
        }
        revealedItemID = itemID
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            revealAmount = actionWidth
        }
        DispatchQueue.main.async { doneFocused = true }
    }

    private func closeReveal() {
        doneFocused = false
        if revealedItemID == itemID { revealedItemID = nil }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            revealAmount = 0
        }
    }

    private func complete() {
        guard !working else {
            model.statusLine = "A working chat cannot be marked done."
            return
        }
        revealedItemID = nil
        done()
    }

    private func handleSwipe(_ event: SidebarSwipeEvent, rowWidth: CGFloat) {
        switch event {
        case .began:
            interactionStartAmount = revealedItemID == itemID ? revealAmount : 0
            suppressSelection = false
        case .changed(let translation):
            guard !working else {
                model.statusLine = "A working chat cannot be marked done."
                return
            }
            revealedItemID = itemID
            revealAmount = min(rowWidth, max(0, interactionStartAmount + translation))
        case .ended:
            suppressSelection = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { suppressSelection = false }
            guard !working else {
                closeReveal()
                return
            }
            if revealAmount >= rowWidth * 0.6 {
                complete()
            } else if revealAmount > 32 {
                revealedItemID = itemID
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    revealAmount = actionWidth
                }
            } else {
                closeReveal()
            }
        case .cancelled:
            closeReveal()
        }
    }
}

private enum SidebarSwipeEvent {
    case began
    case changed(CGFloat)
    case ended
    case cancelled
}

private struct SidebarSwipeEventView: NSViewRepresentable {
    let onEvent: (SidebarSwipeEvent) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onEvent: onEvent)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.view = nsView
        context.coordinator.onEvent = onEvent
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        weak var view: NSView?
        var onEvent: (SidebarSwipeEvent) -> Void
        private var monitor: Any?
        private var mouseOrigin: NSPoint?
        private var mouseSwiping = false
        private var trackpadTranslation: CGFloat = 0
        private var trackpadActive = false
        private var deferredEnd: DispatchWorkItem?

        init(onEvent: @escaping (SidebarSwipeEvent) -> Void) {
            self.onEvent = onEvent
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .scrollWheel]
            ) { [weak self] event in
                guard let self else { return event }
                return self.handle(event)
            }
        }

        deinit { stop() }

        func stop() {
            deferredEnd?.cancel()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func contains(_ event: NSEvent) -> Bool {
            guard let view, event.window === view.window else { return false }
            return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            switch event.type {
            case .leftMouseDown:
                guard contains(event) else { return event }
                mouseOrigin = event.locationInWindow
                mouseSwiping = false
            case .leftMouseDragged:
                guard let origin = mouseOrigin else { return event }
                let dx = event.locationInWindow.x - origin.x
                let dy = event.locationInWindow.y - origin.y
                if !mouseSwiping {
                    if abs(dy) > 8, abs(dy) > abs(dx) {
                        mouseOrigin = nil
                        return event
                    }
                    guard abs(dx) > 6, abs(dx) > abs(dy) else { return event }
                    mouseSwiping = true
                    onEvent(.began)
                }
                onEvent(.changed(-dx))
                return nil
            case .leftMouseUp:
                guard mouseOrigin != nil else { return event }
                mouseOrigin = nil
                if mouseSwiping {
                    mouseSwiping = false
                    onEvent(.ended)
                }
            case .scrollWheel:
                let phase = event.phase
                if trackpadActive, phase.contains(.ended) || phase.contains(.cancelled) {
                    endTrackpad(cancelled: phase.contains(.cancelled))
                    return nil
                }
                guard event.hasPreciseScrollingDeltas,
                      event.momentumPhase.isEmpty,
                      contains(event),
                      abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
                      abs(event.scrollingDeltaX) > 0.5 else { return event }
                if !trackpadActive {
                    trackpadActive = true
                    trackpadTranslation = 0
                    onEvent(.began)
                }
                trackpadTranslation -= event.scrollingDeltaX
                onEvent(.changed(trackpadTranslation))
                if phase.isEmpty { scheduleTrackpadEnd() }
                return nil
            default:
                break
            }
            return event
        }

        private func scheduleTrackpadEnd() {
            deferredEnd?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.endTrackpad(cancelled: false) }
            deferredEnd = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }

        private func endTrackpad(cancelled: Bool) {
            guard trackpadActive else { return }
            deferredEnd?.cancel()
            deferredEnd = nil
            trackpadActive = false
            onEvent(cancelled ? .cancelled : .ended)
        }
    }
}

private struct InboxItemDropDelegate: DropDelegate {
    let targetID: String
    @Binding var draggingItemID: String?
    @Binding var dropTargetID: String?
    @Binding var dropAfter: Bool
    let model: AppModel
    let enabled: Bool

    func dropEntered(info: DropInfo) {
        updateTarget(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        updateTarget(info)
        return enabled ? DropProposal(operation: .move) : nil
    }

    func dropExited(info: DropInfo) {
        if dropTargetID == targetID { dropTargetID = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard enabled, let draggingItemID, draggingItemID != targetID else {
            clearDrag()
            return false
        }
        model.moveInboxItem(draggingItemID, relativeTo: targetID, after: dropAfter)
        clearDrag()
        return true
    }

    private func updateTarget(_ info: DropInfo) {
        guard enabled, let draggingItemID, draggingItemID != targetID else { return }
        let draggedParent = model.inboxParentID(for: draggingItemID)
        let targetParent = model.inboxParentID(for: targetID)
        let valid = draggedParent == nil && targetParent == nil
            || draggedParent != nil && draggedParent == targetParent
        guard valid else {
            if dropTargetID == targetID { dropTargetID = nil }
            return
        }
        dropTargetID = targetID
        dropAfter = info.location.y > 24
    }

    private func clearDrag() {
        draggingItemID = nil
        dropTargetID = nil
        dropAfter = false
    }
}

