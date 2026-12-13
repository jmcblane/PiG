import SwiftUI
import AppKit
import ImageIO

struct ChatTabContent: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    let controller: SessionController?
    let selectedProjectPath: String?
    let theme: AppThemeChoice
    let draftState: LandingDraft

    var body: some View {
        VStack(spacing: 0) {
            if let controller {
                chatContent(controller)
            } else if let acp = model.selectedACPController {
                ChatScrollView(controller: acp, theme: theme)
                    .id(acp.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                ACPComposerHost(controller: acp, draftState: acp.draftState)
                    .id(acp.id)
            } else if let chatID = model.selectedHermesChatID {
                if let hermes = model.selectedHermesController {
                    ChatScrollView(controller: hermes, theme: theme)
                        .id(hermes.id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    HermesComposerHost(controller: hermes, draftState: draftState)
                        .id(hermes.id)
                } else {
                    VStack(spacing: 12) {
                        Text(model.inboxHermesChat(for: "hermes:\(chatID)")?.title ?? "Hermes chat")
                            .font(AppFonts.heading(24, weight: .semibold))
                        Text("This Hermes agent was removed. The local chat is retained, but cannot reconnect. Right-click it in the sidebar to delete the local data.")
                            .font(AppFonts.ui(13.5))
                            .foregroundStyle(appTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                NewChatHomeView(landingDraft: model.landingDraft)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ExtensionWindowTitleView(
                title: controller?.extensionWindowTitle
                    ?? controller?.title
                    ?? model.selectedACPController?.title
                    ?? model.selectedAgent?.name
                    ?? "PiG"
            )
            .frame(width: 0, height: 0)
        }
    }

    @ViewBuilder private func chatContent(_ controller: SessionController) -> some View {
        ChatScrollView(controller: controller, theme: theme)
            .id(controller.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Chat errors surface via the single arbitrated toast in
        // RootView plus the 'Last error' affordance near the composer.
        VStack(spacing: 0) {
            ExtensionWidgetsView(widgets: widgets(for: controller, placement: .aboveEditor))
            ExtensionStatusView(statuses: controller.extensionUIStatuses)
            if !controller.chatResources.isEmpty {
                ChatResourceChips(items: controller.chatResources)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: 800)
        SessionComposerHost(controller: controller, draftState: draftState)
        ExtensionWidgetsView(widgets: widgets(for: controller, placement: .belowEditor))
            .padding(.top, -10)
    }

    private func widgets(for controller: SessionController, placement: ExtensionUIWidget.Placement) -> [ExtensionUIWidget] {
        controller.extensionUIWidgets.values
            .filter { $0.placement == placement }
            .sorted { $0.key < $1.key }
    }
}

private struct SessionComposerHost: View {
    let controller: SessionController
    @ObservedObject var draftState: LandingDraft

    var body: some View {
        ComposerView(controller: controller, draft: $draftState.text, imageAttachments: $draftState.images)
    }
}

private struct ACPComposerHost: View {
    let controller: ACPChatController
    @ObservedObject var draftState: LandingDraft

    var body: some View {
        ACPComposerView(controller: controller, draft: $draftState.text, imageAttachments: $draftState.images)
    }
}

private struct HermesComposerHost: View {
    let controller: HermesChatController
    @ObservedObject var draftState: LandingDraft

    var body: some View {
        HermesComposerView(controller: controller, draft: $draftState.text)
    }
}

private struct NewChatHomeView: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    let landingDraft: LandingDraft

    @State private var showsMoreRecent = false

    private var isQuickChatSelected: Bool {
        model.selectedAgent == nil && (model.composingQuickChat || model.selectedProjectPath.map(model.isQuickChatsProject) == true)
    }

    private var activeProjectPath: String? {
        guard model.selectedAgent == nil, !isQuickChatSelected, let path = model.selectedProjectPath else { return nil }
        return path
    }

    private var destinationKey: String {
        model.selectedAgent?.id ?? activeProjectPath ?? "quick"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)
            Text("Ready when you are.")
                .font(AppFonts.heading(22, weight: .semibold))
                .foregroundStyle(appTheme.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer(minLength: 16)
            recentStrip
                .padding(.horizontal, 16)
                .frame(maxWidth: 760)
            composerSection
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onAppear {
            if model.selectedAgent == nil && model.selectedProjectPath == nil {
                model.showNewChatHome(quickChat: true)
            } else if model.selectedAgent == nil {
                model.prepareLandingDraft()
                if let path = activeProjectPath {
                    model.refreshACPSessions(forProjectPath: path)
                }
            }
        }
        .onChange(of: activeProjectPath) { _, path in
            if let path {
                model.refreshACPSessions(forProjectPath: path)
            }
        }
        .onChange(of: destinationKey) { _, _ in
            showsMoreRecent = false
        }
    }

    // MARK: - Recent chats

    private var recentItems: [NewChatRecent] {
        if let agent = model.selectedAgent {
            if agent.backend == .pi {
                return model.recentSessions(forAgentID: agent.id, limit: 6).map(NewChatRecent.session)
            }
            return model.recentHermesChats(forAgentID: agent.id, limit: 6).map(NewChatRecent.hermes)
        }
        guard let path = activeProjectPath else { return [] }
        let items = model.recentSessions(forProjectPath: path, limit: 6).map(NewChatRecent.session)
            + model.recentACPSessions(forProjectPath: path, limit: 6).map(NewChatRecent.acp)
        return Array(items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }.prefix(6))
    }

    @ViewBuilder private var recentStrip: some View {
        let items = recentItems
        if let latest = items.first {
            let rest = Array(items.dropFirst())
            VStack(spacing: 1) {
                if showsMoreRecent {
                    ForEach(rest) { item in
                        recentRow(item)
                    }
                    Button {
                        NotificationCenter.default.post(name: .pigOpenPalette, object: PaletteScope.sessions.rawValue)
                    } label: {
                        Text("All chats ⇧⌘F")
                            .font(AppFonts.ui(11.5))
                            .foregroundStyle(appTheme.brass)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                ContinueRecentRow(
                    title: latest.title,
                    timestamp: latest.date?.sidebarLabel,
                    moreCount: rest.count,
                    showsMore: $showsMoreRecent,
                    open: { open(latest) }
                )
                .contextMenu {
                    if case .session(let summary) = latest {
                        SessionSummaryContextMenu(summary: summary)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    @ViewBuilder private func recentRow(_ item: NewChatRecent) -> some View {
        switch item {
        case .session(let summary):
            CompactSessionRow(summary: summary)
        case .hermes(let chat):
            CompactRecentRow(title: chat.title, timestamp: chat.lastActivity.sidebarLabel) {
                model.selectHermesChat(agentID: chat.agentID, chatID: chat.id)
            }
        case .acp(let summary):
            ACPRecentSessionRow(summary: summary) {
                model.openACPSession(summary)
            }
        }
    }

    private func open(_ item: NewChatRecent) {
        switch item {
        case .session(let summary): model.selectSession(summary)
        case .hermes(let chat): model.selectHermesChat(agentID: chat.agentID, chatID: chat.id)
        case .acp(let summary): model.openACPSession(summary)
        }
    }

    // MARK: - Composer

    private var destinationPicker: AnyView {
        AnyView(NewChatDestinationPicker(
            isQuickChatSelected: isQuickChatSelected,
            activeProjectPath: activeProjectPath
        ))
    }

    @ViewBuilder private var composerSection: some View {
        if let agent = model.selectedAgent, agent.backend == .hermes {
            if let controller = model.hermesLandingDraftController {
                NewChatHermesComposerHost(
                    controller: controller,
                    landingDraft: landingDraft,
                    beforeSubmit: { model.activateHermesLandingDraft(controller) },
                    toolbarLeading: destinationPicker
                )
                .frame(maxWidth: 760)
            } else {
                SignalMarchLoadingLabel(text: "Loading composer…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            }
        } else if let controller = model.landingDraftController {
            NewChatSessionComposerHost(
                controller: controller,
                landingDraft: landingDraft,
                beforeSubmit: { model.activateLandingDraft(controller) },
                showsLandingResources: isQuickChatSelected || activeProjectPath != nil,
                toolbarLeading: destinationPicker
            )
        } else {
            SignalMarchLoadingLabel(text: "Loading composer…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
        }
    }
}

private struct NewChatHermesComposerHost: View {
    let controller: HermesChatController
    @ObservedObject var landingDraft: LandingDraft
    let beforeSubmit: () -> Void
    let toolbarLeading: AnyView

    var body: some View {
        HermesComposerView(
            controller: controller,
            draft: $landingDraft.text,
            beforeSubmit: beforeSubmit,
            toolbarLeading: toolbarLeading
        )
    }
}

private struct NewChatSessionComposerHost: View {
    let controller: SessionController
    @ObservedObject var landingDraft: LandingDraft
    let beforeSubmit: () -> Void
    let showsLandingResources: Bool
    let toolbarLeading: AnyView

    var body: some View {
        ComposerView(
            controller: controller,
            draft: $landingDraft.text,
            imageAttachments: $landingDraft.images,
            beforeSubmit: beforeSubmit,
            focusOnAppear: true,
            showsLandingResources: showsLandingResources,
            toolbarLeading: toolbarLeading
        )
    }
}

private enum NewChatRecent: Identifiable {
    case session(SessionSummary)
    case hermes(HermesChatRecord)
    case acp(ACPSessionSummary)

    var id: String {
        switch self {
        case .session(let summary): "session:\(summary.id)"
        case .hermes(let chat): "hermes:\(chat.id)"
        case .acp(let summary): "acp:\(summary.id)"
        }
    }

    var title: String {
        switch self {
        case .session(let summary): summary.title
        case .hermes(let chat): chat.title
        case .acp(let summary): summary.title
        }
    }

    var date: Date? {
        switch self {
        case .session(let summary): summary.timestamp
        case .hermes(let chat): chat.lastActivity
        case .acp(let summary): summary.updatedAt
        }
    }
}

private struct ContinueRecentRow: View {
    @Environment(\.appTheme) private var appTheme
    let title: String
    let timestamp: String?
    let moreCount: Int
    @Binding var showsMore: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(AppFonts.ui(10.5, weight: .semibold))
                        .foregroundStyle(appTheme.muted)
                    (Text("Continue ").foregroundStyle(appTheme.muted)
                        + Text(title).foregroundStyle(hovering ? appTheme.text : appTheme.secondaryText).fontWeight(.medium))
                        .font(AppFonts.ui(12.5))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    if let timestamp {
                        Text(timestamp)
                            .font(AppFonts.ui(11.5))
                            .foregroundStyle(appTheme.muted)
                    }
                }
                .padding(.leading, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            if moreCount > 0 {
                Button {
                    withAnimation(.smooth(duration: 0.18)) { showsMore.toggle() }
                } label: {
                    Text(showsMore ? "Less" : "+\(moreCount)")
                        .font(AppFonts.ui(11.5, weight: .semibold))
                        .foregroundStyle(appTheme.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(appTheme.text.opacity(0.06)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(showsMore ? "Hide recent chats" : "Show recent chats")
            }
        }
        .padding(.trailing, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(appTheme.text.opacity(hovering ? 0.06 : 0.03))
        )
    }
}

// MARK: - Destination picker

/// Composer-toolbar chip for the new chat's destination: Quick Chat, an agent, or a project.
private struct NewChatDestinationPicker: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    let isQuickChatSelected: Bool
    let activeProjectPath: String?

    @State private var isOpen = false
    @State private var hovering = false
    @State private var searchText = ""
    @State private var hoveredHeader: String?
    @FocusState private var searchFocused: Bool

    private var normalizedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var menuAgents: [Agent] {
        model.agents.filter {
            normalizedSearch.isEmpty || "\($0.name) \($0.role)".lowercased().contains(normalizedSearch)
        }
    }

    private var menuProjects: [ProjectInfo] {
        model.projects.filter { !model.isQuickChatsProject($0.path) }
    }

    private var pinnedProjects: [ProjectInfo] { menuProjects.filter(\.isPinned) }
    private var recentProjects: [ProjectInfo] { Array(menuProjects.filter { !$0.isPinned }.prefix(10)) }

    private var searchedProjects: [ProjectInfo] {
        guard !normalizedSearch.isEmpty else { return [] }
        return menuProjects
            .filter {
                $0.displayName.lowercased().contains(normalizedSearch) ||
                $0.path.lowercased().contains(normalizedSearch)
            }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private var showQuickChatRow: Bool {
        normalizedSearch.isEmpty || "quick chat".contains(normalizedSearch)
    }

    var body: some View {
        Button {
            if !isOpen { searchText = "" }
            isOpen.toggle()
            if isOpen {
                DispatchQueue.main.async { searchFocused = true }
            }
        } label: {
            label
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("New chat destination")
        .popover(isPresented: $isOpen, arrowEdge: .top) {
            menuContent
                .glowPresentationBackground()
        }
    }

    private var label: some View {
        HStack(spacing: 6) {
            if let agent = model.selectedAgent {
                AgentAvatar(look: agent.look, size: 14)
                    .fixedSize()
                labelText(agent.name)
            } else if isQuickChatSelected {
                labelIcon("bolt.fill", color: appTheme.warning)
                labelText("Quick Chat")
            } else if let path = activeProjectPath {
                labelIcon("folder.fill", color: appTheme.brass)
                labelText(model.projectDisplayName(for: path))
            } else {
                labelText("Choose destination")
            }
            Image(systemName: "chevron.down")
                .font(AppFonts.ui(8.5, weight: .bold))
                .foregroundStyle(appTheme.muted)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(appTheme.brass.opacity(hovering || isOpen ? 0.2 : 0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(appTheme.brass.opacity(0.35), lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private func labelIcon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(AppFonts.ui(10.5, weight: .semibold))
            .foregroundStyle(color)
    }

    private func labelText(_ text: String) -> some View {
        Text(text)
            .font(AppFonts.ui(11.5, weight: .medium))
            .foregroundStyle(hovering || isOpen ? appTheme.text : appTheme.secondaryText)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: 180, alignment: .leading)
            .fixedSize()
    }

    private var menuContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(AppFonts.ui(11, weight: .semibold))
                    .foregroundStyle(appTheme.muted)
                TextField("Filter projects & agents", text: $searchText)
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
                destinationList
                    .padding(6)
            }
        }
        .frame(width: 270)
        .frame(maxHeight: 440)
    }

    private var destinationList: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showQuickChatRow {
                DestinationRow(
                    title: "Quick Chat",
                    icon: "bolt.fill",
                    iconColor: appTheme.warning,
                    isSelected: isQuickChatSelected
                ) {
                    choose { model.showNewChatHome(quickChat: true) }
                }
            }

            if !menuAgents.isEmpty || normalizedSearch.isEmpty {
                sectionHeader("Agents") {
                    headerButton("gearshape", help: "Agent settings") {
                        isOpen = false
                        SettingsTab.open(.agents)
                    }
                }
                if menuAgents.isEmpty {
                    emptyText("No agents yet")
                } else {
                    ForEach(menuAgents) { agent in
                        agentRow(agent)
                    }
                }
            }

            if !normalizedSearch.isEmpty && searchedProjects.isEmpty && menuAgents.isEmpty && !showQuickChatRow {
                Text("No matches")
                    .font(AppFonts.ui(12.5))
                    .foregroundStyle(appTheme.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else if normalizedSearch.isEmpty || !searchedProjects.isEmpty {
                sectionHeader("Projects") {
                    headerButton("folder.badge.plus", help: "Add existing project…") {
                        isOpen = false
                        model.addExistingProject()
                    }
                    headerButton("plus.square", help: "Create project directory…") {
                        isOpen = false
                        model.createProject()
                    }
                }
                if normalizedSearch.isEmpty {
                    ForEach(pinnedProjects) { project in projectRow(project) }
                    if !pinnedProjects.isEmpty && !recentProjects.isEmpty {
                        Rectangle()
                            .fill(appTheme.line.opacity(0.55))
                            .frame(height: 1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                    }
                    ForEach(recentProjects) { project in projectRow(project) }
                    if menuProjects.isEmpty {
                        emptyText("No projects yet")
                    }
                } else {
                    ForEach(searchedProjects) { project in projectRow(project) }
                }
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(AppFonts.ui(12))
            .foregroundStyle(appTheme.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }

    private func sectionHeader<Actions: View>(_ title: String, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 0) {
            Text(title)
                .font(AppFonts.ui(11, weight: .semibold))
                .foregroundStyle(appTheme.muted)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            actions()
                .opacity(hoveredHeader == title ? 1 : 0.45)
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { hoveredHeader = title } else if hoveredHeader == title { hoveredHeader = nil }
        }
    }

    private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .contentShape(Rectangle())
        }
        .buttonStyle(InlineIconButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    private func agentRow(_ agent: Agent) -> some View {
        DestinationAgentRow(agent: agent, isSelected: model.selectedAgent?.id == agent.id) {
            choose { model.selectAgent(agent.id) }
        }
        .contextMenu {
            Button("Edit…") {
                isOpen = false
                model.requestEditAgent(agent.id)
            }
            Button("Remove…", role: .destructive) {
                isOpen = false
                requestRemoval(agent)
            }
        }
    }

    private func projectRow(_ project: ProjectInfo) -> some View {
        DestinationRow(
            title: project.displayName,
            icon: project.isPinned ? "pin.fill" : "folder",
            iconColor: project.isPinned ? appTheme.brass : appTheme.muted,
            isSelected: activeProjectPath == project.path,
            action: {
                choose { model.showNewChatHome(projectPath: project.path) }
            },
            trailing: { hovering in
                Button {
                    model.toggleProjectPinned(project.path)
                } label: {
                    Image(systemName: project.isPinned ? "pin.fill" : "pin")
                        .font(AppFonts.ui(10.5, weight: .semibold))
                        .foregroundStyle(project.isPinned ? appTheme.brass : appTheme.secondaryText)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hovering ? 1 : 0)
                .allowsHitTesting(hovering)
                .help(project.isPinned ? "Unpin project" : "Pin project")
                .accessibilityLabel(project.isPinned ? "Unpin project" : "Pin project")
            }
        )
    }

    private func choose(_ action: () -> Void) {
        isOpen = false
        action()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .pigFocusComposer, object: nil)
        }
    }

    private func requestRemoval(_ agent: Agent) {
        let model = model
        model.dialog = GlowDialogRequest(
            title: "Remove \(agent.name)?",
            message: "The agent will be removed. Chats are kept.",
            confirmTitle: "Remove",
            role: .destructive,
            onConfirm: { _ in model.removeAgent(agent.id) }
        )
    }
}

// MARK: - Destination rows

private struct DestinationRow<Trailing: View>: View {
    @Environment(\.appTheme) private var appTheme
    let title: String
    let icon: String
    let iconColor: Color
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let trailing: (Bool) -> Trailing
    @State private var hovering = false

    init(
        title: String,
        icon: String,
        iconColor: Color,
        isSelected: Bool,
        action: @escaping () -> Void,
        @ViewBuilder trailing: @escaping (Bool) -> Trailing
    ) {
        self.title = title
        self.icon = icon
        self.iconColor = iconColor
        self.isSelected = isSelected
        self.action = action
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(AppFonts.ui(11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? iconColor : iconColor.opacity(0.85))
                        .frame(width: 18)
                    Text(title)
                        .font(AppFonts.ui(12.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected || hovering ? appTheme.text : appTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(AppFonts.ui(10, weight: .bold))
                            .foregroundStyle(appTheme.brass)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .padding(.vertical, 5.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            trailing(hovering)
                .padding(.trailing, 4)
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? appTheme.brass.opacity(0.14) : (hovering ? appTheme.panel2.opacity(0.75) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isSelected ? appTheme.brass.opacity(0.4) : Color.clear, lineWidth: 1)
        )
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension DestinationRow where Trailing == EmptyView {
    init(
        title: String,
        icon: String,
        iconColor: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.init(title: title, icon: icon, iconColor: iconColor, isSelected: isSelected, action: action) { _ in EmptyView() }
    }
}

private struct DestinationAgentRow: View {
    @Environment(\.appTheme) private var appTheme
    let agent: Agent
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AgentAvatar(look: agent.look, size: 20)
                    .fixedSize()
                Text(agent.name)
                    .font(AppFonts.ui(12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected || hovering ? appTheme.text : appTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(AppFonts.ui(10, weight: .bold))
                        .foregroundStyle(appTheme.brass)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? appTheme.brass.opacity(0.14) : (hovering ? appTheme.panel2.opacity(0.75) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? appTheme.brass.opacity(0.4) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(Text("\(agent.name), \(agent.role)"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Compact recent session rows

private struct CompactSessionRow: View {
    @EnvironmentObject private var model: AppModel
    let summary: SessionSummary

    var body: some View {
        CompactRecentRow(
            title: summary.title,
            timestamp: summary.timestamp.sidebarLabel
        ) {
            model.selectSession(summary)
        }
        .contextMenu { SessionSummaryContextMenu(summary: summary) }
    }
}

private struct CompactRecentRow: View {
    @Environment(\.appTheme) private var appTheme
    let title: String
    let timestamp: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .font(AppFonts.ui(12.5, weight: .medium))
                    .foregroundStyle(hovering ? appTheme.text : appTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(timestamp)
                    .font(AppFonts.ui(11.5))
                    .foregroundStyle(appTheme.muted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovering ? appTheme.panel2.opacity(0.75) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct ACPRecentSessionRow: View {
    @Environment(\.appTheme) private var appTheme
    let summary: ACPSessionSummary
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(AppFonts.ui(11, weight: .semibold))
                    .foregroundStyle(TabStripPickerLabel.color(for: ACPProvider.antigravityDisplayName))
                    .frame(width: 14)
                Text(summary.title)
                    .font(AppFonts.ui(12.5, weight: .medium))
                    .foregroundStyle(hovering ? appTheme.text : appTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if let updatedAt = summary.updatedAt {
                    Text(updatedAt.sidebarLabel)
                        .font(AppFonts.ui(11.5))
                        .foregroundStyle(appTheme.muted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovering ? appTheme.panel2.opacity(0.75) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
