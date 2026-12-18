import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(\.appTheme) private var appTheme
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var model: AppModel
    @State private var paletteScope: PaletteScope?
    @AppStorage(InboxColumn.visibilityKey) private var inboxVisible = true

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size.sanitizedForLayout

            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    CastBar()
                    ZStack(alignment: .topLeading) {
                        HStack(spacing: 0) {
                            if inboxVisible {
                                InboxColumn()
                                    .transition(.move(edge: .leading))
                            }
                            ChatPaneView(controller: model.selectedController)
                                .padding(.leading, inboxVisible ? 0 : InboxColumn.railWidth)
                        }
                    }
                    .clipped()
                }
                .frame(width: size.width, height: size.height)

                if !inboxVisible {
                    InboxRail(windowSize: size)
                        .frame(height: size.height - CastBar.height)
                        .padding(.top, CastBar.height)
                        .transition(.opacity)
                }

                VStack(alignment: .trailing, spacing: 8) {
                    PiMaintenanceHost(controller: model.piMaintenance, theme: model.selectedTheme)
                    UnifiedGlobalToast()
                }
                .padding(.top, CastBar.height + 8)
                .padding(.trailing, 16)
                .frame(width: size.width, height: size.height, alignment: .topTrailing)
                .zIndex(10)

                if let scope = paletteScope {
                    CommandPalette(initialScope: scope) { paletteScope = nil }
                        .frame(width: size.width, height: size.height)
                        .zIndex(15)
                }

                if let promptController = model.extensionPromptController,
                   let prompt = promptController.extensionUIPrompt {
                    Color.black.opacity(0.36)
                        .contentShape(Rectangle())
                        .frame(width: size.width, height: size.height)
                        .zIndex(19)
                    ExtensionUIPromptView(controller: promptController, prompt: prompt)
                        .id("\(promptController.id):\(prompt.id)")
                        .padding(.horizontal, 24)
                        .padding(.bottom, 90)
                        .frame(width: size.width, height: size.height, alignment: .bottom)
                        .zIndex(20)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .glowDialog($model.dialog)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background { WindowBackdrop() }
        .onReceive(NotificationCenter.default.publisher(for: .pigOpenPalette)) { notification in
            let scope = (notification.object as? String).flatMap(PaletteScope.init(rawValue:)) ?? .all
            paletteScope = paletteScope == scope ? nil : scope
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigPresentDialog)) { notification in
            if let request = notification.object as? GlowDialogRequest { model.dialog = request }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigOpenSettings)) { _ in openSettings() }
        .background(appTheme.background)
        .font(AppFonts.ui(14))
        .sheet(item: Binding(
            get: { model.agentEditorInSettings ? nil : model.agentEditorRequest },
            set: { model.agentEditorRequest = $0 }
        )) { request in
            AgentEditorView(request: request)
                .environmentObject(model)
                .environment(\.appTheme, appTheme)
        }
    }
}

extension Notification.Name {
    /// Object: a `GlowDialogRequest`, for views that can't reach AppModel through the environment.
    static let pigPresentDialog = Notification.Name("pigPresentDialog")
}

struct WindowBackdrop: View {
    @Environment(\.appTheme) private var appTheme

    var body: some View {
        let glow = appTheme.choice.glow
        let topOpacity = appTheme.choice.isLight ? 0.09 : 0.13
        let cornerOpacity = appTheme.choice.isLight ? 0.05 : 0.06
        ZStack {
            appTheme.background
            GeometryReader { geometry in
                let size = geometry.size
                RadialGradient(
                    colors: [glow.top.color.opacity(topOpacity), .clear],
                    center: UnitPoint(x: 0.5, y: -0.1),
                    startRadius: 0,
                    endRadius: max(size.width, size.height) * 0.6
                )
                RadialGradient(
                    colors: [glow.corner.color.opacity(cornerOpacity), .clear],
                    center: .bottomTrailing,
                    startRadius: 0,
                    endRadius: max(size.width, size.height) * 0.55
                )
            }
        }
        .ignoresSafeArea()
    }
}

private extension CGSize {
    var sanitizedForLayout: CGSize {
        CGSize(width: max(1, width.isFinite ? width : 1), height: max(1, height.isFinite ? height : 1))
    }
}

/// Single arbitrated toast for the whole window: at most one of chat error,
/// extension notification, or status line is visible at a time (in that
/// priority order). A dismissed chat error falls through to the other sources.
/// Dismissing never clears the underlying errorText; full text stays available
/// via the 'Last error' affordance near the composer.
private struct UnifiedGlobalToast: View {
    @EnvironmentObject private var model: AppModel
    @State private var dismissedStatus: String?

    var body: some View {
        Group {
            if let controller = model.selectedController {
                ChatAwareToastBranch(controller: controller, dismissedStatus: $dismissedStatus)
                    .id(controller.id)
            } else if let acp = model.selectedACPController {
                ACPChatToastBranch(controller: acp, dismissedStatus: $dismissedStatus)
                    .id(acp.id)
            } else {
                ExtensionOrStatusToast(statusCenter: model.statusCenter, dismissedStatus: $dismissedStatus)
            }
        }
    }
}

private struct ChatErrorToastBranch: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    let toastID: String
    let error: String?
    let dismissedError: String?
    let onDismissError: (String) -> Void
    @Binding var dismissedStatus: String?

    private var visibleError: String? {
        guard let error, !error.isEmpty, dismissedError != error else { return nil }
        return error
    }

    var body: some View {
        Group {
            if let error = visibleError {
                AutoDismissToast(
                    id: "\(toastID)-\(error)",
                    accent: appTheme.danger,
                    duration: 5,
                    dismiss: { onDismissError(error) }
                ) {
                    Text(error)
                        .font(AppFonts.ui(13))
                        .foregroundStyle(appTheme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(error)
                        .contextMenu {
                            Button("Copy Error") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(error, forType: .string)
                            }
                        }
                }
            } else {
                ExtensionOrStatusToast(statusCenter: model.statusCenter, dismissedStatus: $dismissedStatus)
            }
        }
    }
}

private struct ACPChatToastBranch: View {
    @ObservedObject var controller: ACPChatController
    @Binding var dismissedStatus: String?

    var body: some View {
        ChatErrorToastBranch(
            toastID: "acp-error-\(controller.id)",
            error: controller.errorText,
            dismissedError: controller.dismissedErrorToast,
            onDismissError: { controller.dismissedErrorToast = $0 },
            dismissedStatus: $dismissedStatus
        )
    }
}

private struct ChatAwareToastBranch: View {
    @ObservedObject var controller: SessionController
    @Binding var dismissedStatus: String?

    var body: some View {
        ChatErrorToastBranch(
            toastID: "chat-error-\(controller.id)",
            error: controller.errorText,
            dismissedError: controller.dismissedErrorToast,
            onDismissError: { controller.dismissedErrorToast = $0 },
            dismissedStatus: $dismissedStatus
        )
    }
}

/// Extension notification first, status line only when no extension is pending.
private struct ExtensionOrStatusToast: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var statusCenter: StatusCenter
    @Binding var dismissedStatus: String?

    var body: some View {
        Group {
            if !model.extensionNotificationPresentations.isEmpty {
                ExtensionNotificationsView(items: model.extensionNotificationPresentations)
            } else {
                let text = statusCenter.line
                if !text.isEmpty, text != dismissedStatus {
                    AutoDismissToast(
                        id: "status-\(text)",
                        accent: appTheme.brass,
                        duration: 4,
                        dismiss: {
                            dismissedStatus = text
                            if statusCenter.line == text { statusCenter.line = "" }
                        }
                    ) {
                        Text(text)
                            .font(AppFonts.ui(13))
                            .foregroundStyle(appTheme.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .help(text)
                    }
                }
            }
        }
    }
}

/// Shown when a newer PiG release exists on GitHub; opens its release page.
struct AppUpdateButton: View {
    @Environment(\.appTheme) private var appTheme
    @ObservedObject var updates: AppUpdateChecker

    var body: some View {
        if let release = updates.notice {
            Button { updates.download() } label: {
                Image(systemName: "arrow.down.app.fill")
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(appTheme.brass)
            .help("PiG \(release.version) is available — click to download")
            .accessibilityLabel("Download PiG \(release.version)")
            .contextMenu {
                Button("Download PiG \(release.version)") { updates.download() }
                Divider()
                Button("Dismiss Notice") { updates.dismiss() }
            }
        }
    }
}

/// Small colorful affordance for Pi / extension updates in the top bar. Opens the Pi tab in Settings, where
/// the update actions live. When only the installed notice remains (nothing
/// to download), it shows an info icon that opens the changelog instead.
struct PiUpdateButton: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var maintenance: PiMaintenanceController

    private var hasPiRelease: Bool { maintenance.availableRelease != nil }
    private var hasPackageUpdates: Bool { !maintenance.visiblePackageUpdates.isEmpty }
    private var hasInstalledNotice: Bool { maintenance.installedUpdateNoticeVersion != nil }
    private var hasActionableUpdates: Bool { hasPiRelease || hasPackageUpdates }

    var body: some View {
        if hasActionableUpdates {
            Button(action: openReview) {
                Image(systemName: "arrow.down.circle.fill")
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(hasPiRelease ? appTheme.warning : appTheme.good)
            .help(helpText)
            .accessibilityLabel("Review available updates")
            .contextMenu {
                Button("Review Updates") { openReview() }
                if hasInstalledNotice {
                    Button("What’s New") { maintenance.openChangelog(showAll: false) }
                }
                Divider()
                Button("Dismiss Notices") { dismissAll() }
            }
        } else if let version = maintenance.installedUpdateNoticeVersion {
            Button { maintenance.openChangelog(showAll: false) } label: {
                Image(systemName: "info.circle.fill")
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(appTheme.good)
            .help("Updated to Pi \(version) — click to see what’s new")
            .accessibilityLabel("See what’s new in Pi \(version)")
            .contextMenu {
                Button("What’s New") { maintenance.openChangelog(showAll: false) }
                Divider()
                Button("Dismiss Notice") { maintenance.dismissInstalledUpdateNotice() }
            }
        }
    }

    private var helpText: String {
        var parts: [String] = []
        if let release = maintenance.availableRelease {
            parts.append("Pi \(release.version) is available")
        }
        if hasPackageUpdates {
            parts.append("\(maintenance.visiblePackageUpdates.count) extension update\(maintenance.visiblePackageUpdates.count == 1 ? "" : "s")")
        }
        if let version = maintenance.installedUpdateNoticeVersion {
            parts.append("Updated to Pi \(version)")
        }
        return (parts.isEmpty ? ["Updates"] : parts).joined(separator: "; ") + " — click to review"
    }

    private func openReview() {
        let cwd = model.selectedController?.projectPath
            ?? model.selectedProjectPath
            ?? maintenance.contextPath
        let projectName = model.projects.first(where: { $0.path == cwd })?.displayName
        maintenance.presentUpdates(cwd: cwd, projectName: projectName)
    }

    private func dismissAll() {
        if hasPiRelease { maintenance.dismissReleaseNotice() }
        if hasPackageUpdates { maintenance.dismissPackageNotice() }
        if hasInstalledNotice { maintenance.dismissInstalledUpdateNotice() }
    }
}

struct QuickChatContextMenu: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: SessionController

    var body: some View {
        if controller.sessionPath != nil {
            Button("Rename…", systemImage: "pencil") { model.requestSessionRename(controller) }
                .disabled(controller.showsActivityIndicator)
            RegenerateSessionTitleButton(path: controller.sessionPath, working: controller.showsActivityIndicator)
        }
        Button("Close Quick Chat") { model.closeQuickChat(controller) }
            .disabled(controller.showsActivityIndicator)
        Divider()
        Button("Close Other Quick Chats") { model.closeOtherQuickChats(keeping: controller) }
        Button("Close All Quick Chats") { model.closeAllQuickChats() }
    }
}

struct ControllerSessionContextMenu: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: SessionController

    var body: some View {
        Button("Rename…", systemImage: "pencil") { model.requestSessionRename(controller) }
            .disabled(controller.sessionPath == nil || controller.showsActivityIndicator)
            .help(controller.sessionPath == nil ? "Save this chat before renaming it." : "Rename chat")
        RegenerateSessionTitleButton(path: controller.sessionPath, working: controller.showsActivityIndicator)
        Button("Reload Chat Runtime") { model.reloadSessionRuntime(controller) }
            .disabled(!model.canReloadSessionRuntime(controller))
        if controller.sessionPath != nil {
            Divider()
            Button("Move to Trash…", role: .destructive) { model.requestSessionDeletion(controller) }
                .disabled(controller.showsActivityIndicator)
        }
    }
}

struct SessionSummaryContextMenu: View {
    @EnvironmentObject private var model: AppModel
    let summary: SessionSummary

    var body: some View {
        let loadedController = model.loadedController(forSessionPath: summary.filePath)
        Button("Open") { model.selectSession(summary) }
        Button("Rename…", systemImage: "pencil") { model.requestSessionRename(summary) }
            .disabled(model.activeController(forSessionPath: summary.filePath) != nil)
        RegenerateSessionTitleButton(path: summary.filePath, working: model.activeController(forSessionPath: summary.filePath) != nil)
        Button("Reload Chat Runtime") { model.reloadSessionRuntime(path: summary.filePath) }
            .disabled(!model.canReloadSessionRuntime(loadedController))
        Divider()
        Button("Move to Trash…", role: .destructive) { model.requestSessionDeletion(summary) }
            .disabled(model.activeController(forSessionPath: summary.filePath) != nil)
    }
}

private struct RegenerateSessionTitleButton: View {
    @EnvironmentObject private var model: AppModel
    let path: String?
    let working: Bool

    var body: some View {
        let generating = path.map { model.sessionsGeneratingTitles.contains($0) } ?? false
        Button(generating ? "Generating Title…" : "Rename with AI", systemImage: "sparkles") {
            if let path { model.regenerateSessionTitle(path: path) }
        }
        .disabled(path == nil || working || generating)
        .help("Generate a new title from the first few chat turns using the naming model settings.")
    }
}

extension String {
    func abbreviatingHomeDirectory() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if self == home { return "~" }
        if hasPrefix(home + "/") { return "~" + String(dropFirst(home.count)) }
        return self
    }
}

struct EmptyState: View {
    @Environment(\.appTheme) private var appTheme
    let text: String
    let icon: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(AppFonts.ui(26)).foregroundStyle(appTheme.muted)
            Text(text).foregroundStyle(appTheme.muted).font(AppFonts.ui(14))
        }
    }
}

struct InlineIconButtonStyle: ButtonStyle {
    @Environment(\.appTheme) private var appTheme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFonts.ui(12, weight: .semibold))
            .foregroundStyle(configuration.isPressed ? appTheme.brass : appTheme.muted)
            .frame(width: 24, height: 22)
    }
}
