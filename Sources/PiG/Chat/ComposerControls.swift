import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Model, thinking level, and subscription usage, shown under the composer.
struct ComposerToolbar: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: SessionController
    var leading: AnyView? = nil
    @State private var usageProvider: UsageLimitProvider?

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            if let leading { leading }
            ModelPickerMenu(controller: controller, value: selectedModelName, provider: selectedModelProviderLabel)
                .help(selectedModelProviderLabel.map { "\($0) · Model (⌘1–⌘9)" } ?? "Model (⌘1–⌘9)")
            ThinkingDial(
                levels: controller.availableThinkingLevels,
                selected: controller.thinkingLevel,
                onSelect: { controller.setThinkingLevel($0) }
            )
            if selectedModel?.isAntigravityACP == true {
                ACPModePicker(
                    modes: model.antigravityModes,
                    selectedModeID: model.landingACPModeID,
                    onSelect: { model.landingACPModeID = $0 }
                )
            }
            Spacer(minLength: 8)
            ContextRingButton(controller: controller)
            if let usageProvider {
                Group {
                    if usageProvider == .claudeBridge {
                        ClaudeBridgeUsageLimitIndicator(
                            store: model.usageLimitStore,
                            liveSnapshot: controller.claudeBridgeUsage
                        ) {
                            if PiEnvironment.executable(named: "claude") != nil {
                                model.refreshUsageLimit(for: .claude, force: true)
                            }
                        }
                    } else {
                        StoredUsageLimitIndicator(store: model.usageLimitStore, provider: usageProvider) { model.refreshUsageLimit(for: usageProvider, force: true) }
                    }
                }
                .frame(width: 84)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .task(id: selectedModel) {
            _ = await PiEnvironment.mergedAsync()
            let provider = UsageLimitProvider.from(model: selectedModel)
            guard !Task.isCancelled else { return }
            usageProvider = provider
            if provider != .claudeBridge { model.refreshUsageLimit(for: provider) }
        }
    }

    private var selectedModel: ModelInfo? {
        controller.models.first(where: { $0.id == controller.selectedModelID })
    }

    private var selectedModelProviderLabel: String? {
        guard let provider = selectedModel?.provider else { return nil }
        return provider == ACPProvider.antigravity ? ACPProvider.antigravityDisplayName : provider
    }

    private var selectedModelName: String {
        if controller.models.isEmpty { return "Loading…" }
        guard let selectedModel else { return controller.selectedModelID.nonEmptyTrimmed ?? "Select model" }
        return selectedModel.name.isEmpty ? selectedModel.modelId : selectedModel.name
    }
}

struct StoredUsageLimitIndicator: View {
    @ObservedObject var store: UsageLimitStore
    let provider: UsageLimitProvider
    let refresh: () -> Void

    var body: some View {
        UsageLimitIndicator(snapshot: store.limits[provider], refresh: refresh)
    }
}

private struct ClaudeBridgeUsageLimitIndicator: View {
    @ObservedObject var store: UsageLimitStore
    let liveSnapshot: UsageLimitSnapshot?
    let refresh: () -> Void

    var body: some View {
        UsageLimitIndicator(
            snapshot: liveSnapshot ?? store.limits[.claude] ?? UsageLimitSnapshot(serviceName: "Claude Code"),
            pendingText: "Waiting for Claude Code quota data…",
            refresh: refresh
        )
    }
}

struct ThinkingDial: View {
    @Environment(\.appTheme) private var appTheme
    let levels: [String]
    let selected: String
    let onSelect: (String) -> Void
    @State private var hovering = false

    private var index: Int { levels.firstIndex(of: selected) ?? 0 }

    var body: some View {
        Button {
            guard !levels.isEmpty else { return }
            onSelect(levels[(index + 1) % levels.count])
        } label: {
            HStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(1..<max(2, levels.count), id: \.self) { bar in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(bar <= index ? appTheme.brass : appTheme.muted.opacity(0.45))
                            .frame(width: 3, height: 3 + CGFloat(bar) * 9 / CGFloat(max(1, levels.count - 1)))
                    }
                }
                .frame(height: 12, alignment: .bottom)
                Text(Self.title(selected))
                    .font(AppFonts.ui(11.5, weight: .medium))
                    .foregroundStyle(hovering ? appTheme.text : appTheme.secondaryText)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Thinking level")
        .contextMenu {
            ForEach(levels, id: \.self) { level in
                Button {
                    onSelect(level)
                } label: {
                    if level == selected {
                        Label(Self.title(level), systemImage: "checkmark")
                    } else {
                        Text(Self.title(level))
                    }
                }
            }
        }
    }

    static func title(_ level: String) -> String {
        level == "xhigh" ? "Extra high" : level.capitalized
    }
}

struct ModelPickerMenu: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var appModel: AppModel
    @ObservedObject var controller: SessionController
    let value: String
    var provider: String?
    @State private var isOpen = false
    @State private var hovering = false
    @State private var searchText = ""
    @State private var draggingID: String?
    @State private var dropTargetID: String?
    @State private var dropAfter = false
    @FocusState private var searchFocused: Bool

    private var normalizedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func matchesSearch(_ model: ModelInfo) -> Bool {
        model.displayName.lowercased().contains(normalizedSearch) ||
        model.id.lowercased().contains(normalizedSearch)
    }

    var body: some View {
        Button {
            if !isOpen { searchText = "" }
            isOpen.toggle()
            if isOpen {
                DispatchQueue.main.async { searchFocused = true }
            }
        } label: {
            TabStripPickerLabel(value: value, hovering: hovering, provider: provider)
        }
        .buttonStyle(.plain)
        .background(hovering ? Color.white.opacity(0.03) : Color.clear)
        .onHover { hovering = $0 }
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            menuContent
                .glowPresentationBackground()
        }
        .onChange(of: isOpen) { _, open in
            if !open {
                draggingID = nil
                dropTargetID = nil
                dropAfter = false
            }
        }
    }

    private var pinnedModels: [ModelInfo] {
        let byID = Dictionary(uniqueKeysWithValues: controller.models.map { ($0.id, $0) })
        let base = appModel.pinnedModelIDs.compactMap { byID[$0] }
        guard !normalizedSearch.isEmpty else { return base }
        return base.filter { matchesSearch($0) }
    }
    private var unpinnedModels: [ModelInfo] {
        let base = controller.models.filter { !appModel.isModelPinned($0.id) }
        guard !normalizedSearch.isEmpty else { return base }
        return base.filter { matchesSearch($0) }
    }

    private var menuContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(AppFonts.ui(11, weight: .semibold))
                    .foregroundStyle(appTheme.muted)
                TextField("Search models", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(AppFonts.ui(12.5))
                    .focused($searchFocused)
                    .foregroundStyle(appTheme.text)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(appTheme.muted)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(appTheme.panel2.opacity(0.65))

            PopoverMenuDivider()

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !controller.hasCompleteModelCatalog {
                    Text(controller.isDiscoveringModels ? "Loading all available models…" : "Available models may be incomplete")
                        .font(AppFonts.ui(12.5))
                        .foregroundStyle(appTheme.muted)
                        .padding(10)
                    if !controller.models.isEmpty {
                        PopoverMenuDivider()
                    }
                }
                if pinnedModels.isEmpty && unpinnedModels.isEmpty {
                    if !controller.models.isEmpty {
                        Text("No matching models")
                            .font(AppFonts.ui(12.5))
                            .foregroundStyle(appTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                    }
                } else {
                ForEach(pinnedModels) { model in
                    pinnedModelRow(model)
                }
                if !pinnedModels.isEmpty && !unpinnedModels.isEmpty {
                    PopoverMenuDivider()
                }
                ForEach(unpinnedModels) { model in
                    modelRow(model)
                }
                }
            }
            .padding(.vertical, 5)
            .padding(.trailing, 12)
            }
        }
        .frame(width: 320)
        .frame(maxHeight: 420)
    }

    @ViewBuilder
    private func pinnedModelRow(_ model: ModelInfo) -> some View {
        if normalizedSearch.isEmpty {
            modelRow(model)
                .opacity(draggingID == model.id ? 0.5 : 1)
                .overlay(alignment: dropAfter ? .bottom : .top) {
                    if dropTargetID == model.id, draggingID != model.id {
                        Rectangle()
                            .fill(appTheme.brass)
                            .frame(height: 2)
                            .padding(.horizontal, 8)
                    }
                }
                .onDrag {
                    draggingID = model.id
                    dropTargetID = nil
                    let dragged = model.id
                    return PinnedModelDragProvider(id: dragged) {
                        Task { @MainActor in
                            if draggingID == dragged {
                                draggingID = nil
                                dropTargetID = nil
                                dropAfter = false
                            }
                        }
                    }
                }
                .onDrop(
                    of: [UTType.plainText],
                    delegate: PinnedModelDropDelegate(
                        targetID: model.id,
                        draggingID: $draggingID,
                        dropTargetID: $dropTargetID,
                        dropAfter: $dropAfter,
                        model: appModel
                    )
                )
        } else {
            modelRow(model)
        }
    }

    private func modelRow(_ model: ModelInfo) -> some View {
        let pinned = appModel.isModelPinned(model.id)
        return ModelPickerRow(
            model: model,
            isSelected: model.id == controller.selectedModelID,
            isPinned: pinned,
            shortcut: pinned ? appModel.favoriteShortcutLabel(for: model.id) : nil,
            select: {
                controller.setModel(model.id)
                isOpen = false
            },
            togglePin: {
                appModel.togglePinnedModel(model.id)
            }
        )
    }
}

struct TabStripPickerLabel: View {
    @Environment(\.appTheme) private var appTheme
    let value: String
    let hovering: Bool
    /// When set, shows a provider color dot.
    var provider: String?

    var body: some View {
        HStack(spacing: 6) {
            if let provider {
                Circle()
                    .fill(Self.color(for: provider))
                    .frame(width: 7, height: 7)
            }
            Text(value)
                .foregroundStyle(hovering ? appTheme.text : appTheme.secondaryText)
                .font(AppFonts.ui(11.5, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    /// Stable per-provider hue. `hashValue` is seeded per launch, so hash the scalars directly.
    static func color(for provider: String) -> Color {
        let hash = provider.unicodeScalars.reduce(UInt32(2166136261)) { ($0 ^ $1.value) &* 16777619 }
        return Color(hue: Double(hash % 360) / 360, saturation: 0.55, brightness: 0.85)
    }
}

struct ModelPickerRow: View {
    @Environment(\.appTheme) private var appTheme
    let model: ModelInfo
    let isSelected: Bool
    let isPinned: Bool
    var shortcut: String? = nil
    let select: () -> Void
    let togglePin: () -> Void
    @State private var hoveringStar = false

    var body: some View {
        PopoverPickerRow(title: model.displayName, isSelected: isSelected, action: select) { rowHovering in
            HStack(spacing: 6) {
                if let shortcut {
                    Text(shortcut)
                        .font(AppFonts.ui(11))
                        .monospacedDigit()
                        .foregroundStyle(appTheme.muted)
                }
                Button(action: togglePin) {
                    Image(systemName: isPinned ? "star.fill" : "star")
                        .font(AppFonts.ui(11))
                        .foregroundStyle(isPinned || hoveringStar ? appTheme.brass : appTheme.muted)
                        .opacity(isPinned || hoveringStar ? 1 : (rowHovering ? 0.9 : 0.35))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoveringStar = $0 }
                .help(isPinned ? "Unpin" : "Pin to top")
                .accessibilityLabel(isPinned ? "Unpin" : "Pin to top")
            }
        }
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin to Top", action: togglePin)
        }
    }
}

struct PinnedModelDropDelegate: DropDelegate {
    let targetID: String
    @Binding var draggingID: String?
    @Binding var dropTargetID: String?
    @Binding var dropAfter: Bool
    let model: AppModel

    func dropEntered(info: DropInfo) { update(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if dropTargetID == targetID { dropTargetID = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let draggingID, draggingID != targetID else {
            clear()
            return false
        }
        model.movePinnedModel(draggingID, relativeTo: targetID, after: dropAfter)
        clear()
        return true
    }

    private func update(_ info: DropInfo) {
        guard let draggingID, draggingID != targetID else { return }
        dropTargetID = targetID
        dropAfter = info.location.y > 14
    }

    private func clear() {
        draggingID = nil
        dropTargetID = nil
        dropAfter = false
    }
}

final class PinnedModelDragProvider: NSItemProvider {
    private let onEnd: @Sendable () -> Void

    init(id: String, onEnd: @escaping @Sendable () -> Void) {
        self.onEnd = onEnd
        super.init()
        registerObject(id as NSString, visibility: .all)
    }

    deinit { onEnd() }
}
