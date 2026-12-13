import SwiftUI
import AppKit
import ImageIO

/// Target for interactive `<button data-pig-action="...">` clicks in `html_render` widgets.
@MainActor
protocol HTMLWidgetActionTarget: AnyObject {
    @discardableResult
    func sendHTMLWidgetMessage(_ text: String) async -> Bool
}

/// What the shared transcript reads. Pi (`SessionController`), Hermes
/// (`HermesChatController`), and ACP (`ACPChatController`) chats conform so all
/// render through `ChatScrollView`.
@MainActor
protocol ChatTranscriptSource: ObservableObject {
    var id: String { get }
    var messages: [ChatMessage] { get }
    var visibleMessages: [ChatMessage] { get }
    var hiddenMessageCount: Int { get }
    func loadEarlierMessages()
    func scrollToMessage(_ messageID: String)
    var isWorking: Bool { get }
    var isThinking: Bool { get }
    var isCompacting: Bool { get }
    /// Activity shown after the transcript when there is no streaming assistant row.
    var trailingActivityText: String? { get }
    var transcriptProjectPath: String? { get }
    var streamingFrameToken: Int { get }
    var messageScrollRequest: MessageScrollRequest? { get }
    var bottomScrollRequest: Int { get }
    /// Receives HTML widget actions; nil disables them.
    var htmlActionTarget: (any HTMLWidgetActionTarget)? { get }
    /// Live tools of running `background` jobs, keyed by the `background` call id.
    var backgroundJobTools: [String: ToolDisplay] { get }
    var nestedBackgroundCalls: [String: [ToolDisplay]] { get }
}

extension ChatTranscriptSource {
    var backgroundJobTools: [String: ToolDisplay] { [:] }
    var nestedBackgroundCalls: [String: [ToolDisplay]] { [:] }
    var trailingActivityText: String? { nil }
}

extension SessionController: HTMLWidgetActionTarget {}

extension SessionController: ChatTranscriptSource {
    var transcriptProjectPath: String? { projectPath }
    var htmlActionTarget: (any HTMLWidgetActionTarget)? { self }
}

private struct RevealMessageKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    /// Scrolls the transcript to a message and highlights it.
    var revealMessage: ((String) -> Void)? {
        get { self[RevealMessageKey.self] }
        set { self[RevealMessageKey.self] = newValue }
    }
}

struct ChatScrollView<Controller: ChatTranscriptSource>: View {
    @Environment(\.appTheme) private var appTheme
    @Environment(\.chatFindEnabled) private var findEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: Controller
    @StateObject private var find = ChatFindState()
    let theme: AppThemeChoice
    @State private var isAtBottom = true
    @State private var forceScrollToken = 0
    @State private var topAnchorToken = 0
    @State private var highlightedMessageID: String?
    @State private var highlightRequestID: UUID?

    private let bottomContentGap: CGFloat = 8

    private var activityText: String {
        if controller.isThinking { return "Thinking" }
        if controller.isCompacting { return "Compacting" }
        if controller.isWorking { return "Working" }
        return "Streaming"
    }

    private func reveal(_ messageID: String) {
        guard let session = controller as? SessionController else { return }
        Task { await session.revealMessage(entryID: messageID) }
    }

    private var showToolCalls: Bool {
        guard let hermes = controller as? HermesChatController else { return true }
        return model.agent(withID: hermes.agentID)?.showToolCalls ?? true
    }

    private var displayedMessages: [ChatMessage] {
        showToolCalls ? controller.messages : Self.hidingToolCalls(controller.messages)
    }

    private var displayedVisibleMessages: [ChatMessage] {
        showToolCalls ? controller.visibleMessages : Self.hidingToolCalls(controller.visibleMessages)
    }

    private static func hidingToolCalls(_ messages: [ChatMessage]) -> [ChatMessage] {
        messages.compactMap { message in
            if message.role == .assistant,
               message.stopReason == "toolUse" || (!message.tools.isEmpty && message.text.isEmpty) {
                return nil
            }
            guard !message.tools.isEmpty else { return message }
            var copy = message
            copy.tools = []
            return copy
        }
    }

    private var transcriptPresentation: TranscriptToolPresentation {
        TranscriptToolPresentation(
            messages: displayedMessages,
            visibleMessages: displayedVisibleMessages,
            isAgentActive: controller.isWorking,
            showThinkingTraces: model.showThinkingTraces,
            backgroundJobTools: controller.backgroundJobTools,
            nestedBackgroundCalls: controller.nestedBackgroundCalls
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let presentation = transcriptPresentation
            ZStack(alignment: .bottomTrailing) {
                ReliableBottomScrollView(
                    isAtBottom: $isAtBottom,
                    forceScrollToken: forceScrollToken,
                    streamingFrameToken: controller.streamingFrameToken,
                    textStyle: model.textStyle,
                    topAnchorToken: topAnchorToken,
                    messageScrollRequest: controller.messageScrollRequest,
                    findMatch: find.currentMatch
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        if controller.hiddenMessageCount > 0 {
                            LoadEarlierMessagesRow(count: controller.hiddenMessageCount) {
                                topAnchorToken += 1
                                controller.loadEarlierMessages()
                            }
                        }
                        ForEach(presentation.items) { item in
                            switch item {
                            case .message(let message, let showsActivityIndicator):
                                messageRow(message, presentation: presentation, showsActivityIndicator: showsActivityIndicator)
                            case .toolGroup(let group):
                                toolGroup(group, presentation: presentation)
                            case .htmlArtifact(let artifact):
                                HTMLArtifactView(artifact: artifact, theme: theme, textStyle: model.textStyle,
                                                 onSendMessage: controller.htmlActionTarget == nil ? nil : sendHTMLMessage)
                                    .padding(.leading, 18)
                                    .padding(.trailing, 18)
                                    .padding(.vertical, 8)
                            case .activeTools(_, let tools):
                                ToolGroupView(tools: tools, projectPath: controller.transcriptProjectPath)
                                    .padding(.leading, 36)
                                    .padding(.trailing, 18)
                                    .padding(.vertical, 6)
                            case .activity:
                                InlineActivityIndicator(text: activityText)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 16)
                            case .userTools(let messageID, let tools):
                                ToolGroupView(tools: tools, projectPath: controller.transcriptProjectPath)
                                    .padding(.leading, 36)
                                    .padding(.trailing, 18)
                                    .padding(.vertical, 6)
                                    .background {
                                        ChatMessageScrollAnchor(messageID: messageID)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    }
                            case .backgroundJobResult(let message):
                                BackgroundJobResultView(
                                    message: message,
                                    projectPath: controller.transcriptProjectPath,
                                    isHighlighted: highlightedMessageID == message.id
                                )
                                .background {
                                    ChatMessageScrollAnchor(messageID: message.id)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            case .anchor(let messageID):
                                ChatMessageScrollAnchor(messageID: messageID)
                                    .frame(height: 0)
                            }
                        }
                        .environment(\.revealMessage, reveal)
                        if let text = controller.trailingActivityText {
                            InlineActivityIndicator(text: text)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        // controller.errorText surfaces via the arbitrated root toast
                        // plus the 'Last error' affordance near the composer.
                    }
                    // One readable column, centered like the composer below it.
                    .frame(maxWidth: 800)
                    .padding(.top, 6)
                    .padding(.bottom, bottomContentGap)
                    // Size the transcript to its ideal height before the
                    // minHeight floor below. Without this the floor's slack is
                    // proposed down into the stack and any vertically flexible
                    // child (a markdown table cell) swallows it, which is what
                    // produced the giant blank table rows.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: geometry.size.height, alignment: .bottom)
                    // Explicit width so NSHostingView's fittingSize measures the
                    // wrapped (width-constrained) height, not the ideal width.
                    .frame(width: geometry.size.width, alignment: .bottom)
                }
                .onAppear { forceScrollToken += 1 }
                .onChange(of: controller.id) { _, _ in forceScrollToken += 1 }
                .onChange(of: controller.bottomScrollRequest) { _, _ in forceScrollToken += 1 }
                .onChange(of: controller.messageScrollRequest) { _, request in
                    guard let request else { return }
                    if find.currentMatch?.messageID == request.messageID {
                        highlightedMessageID = nil
                        highlightRequestID = nil
                        return
                    }
                    highlightedMessageID = request.messageID
                    highlightRequestID = request.id
                    Task {
                        try? await Task.sleep(nanoseconds: 1_300_000_000)
                        guard highlightRequestID == request.id else { return }
                        withAnimation(.easeOut(duration: 0.22)) {
                            highlightedMessageID = nil
                        }
                    }
                }

                Button {
                    forceScrollToken += 1
                    isAtBottom = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down")
                        Text("Jump to Bottom")
                    }
                    .font(AppFonts.ui(13.5, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .buttonStyle(JumpToBottomButtonStyle())
                .padding(.trailing, 18)
                .padding(.bottom, 18)
                .opacity(isAtBottom ? 0 : 1)
                .offset(y: isAtBottom ? 64 : 0)
                .allowsHitTesting(!isAtBottom)
                .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isAtBottom)
            }
            .overlay(alignment: .topTrailing) {
                if find.isOpen {
                    ChatFindBar(state: find, close: closeFind)
                        .padding(.top, 12)
                        .padding(.trailing, 18)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
                        .onChange(of: find.query) { _, _ in scheduleFind(queryChanged: true) }
                        .onChange(of: controller.messages, initial: true) { _, _ in scheduleFind() }
                        .onChange(of: showToolCalls) { _, _ in scheduleFind() }
                        .onChange(of: theme) { _, _ in scheduleFind() }
                        .onChange(of: model.textStyle) { _, _ in scheduleFind() }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: find.isOpen)
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigFindInChat)) { _ in
            guard findEnabled else { return }
            find.open()
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigFindNext)) { _ in
            guard findEnabled, find.isOpen else { return }
            find.step(1)
        }
        .onReceive(NotificationCenter.default.publisher(for: .pigFindPrevious)) { _ in
            guard findEnabled, find.isOpen else { return }
            find.step(-1)
        }
        .onChange(of: find.navigationRequest) { _, _ in
            if let match = find.currentMatch { controller.scrollToMessage(match.messageID) }
        }
        .onChange(of: findEnabled) { _, enabled in
            if !enabled { find.close() }
        }
        .onChange(of: controller.id) { _, _ in find.close() }
        .onDisappear { find.close() }
    }
}

private extension ChatScrollView {
    func scheduleFind(queryChanged: Bool = false) {
        find.scheduleRefresh(queryChanged: queryChanged) {
            find.refresh(messages: displayedMessages, theme: theme, textStyle: model.textStyle,
                         projectPath: controller.transcriptProjectPath)
        }
    }

    func closeFind() {
        guard find.isOpen else { return }
        find.close()
        ChatFindComposerFocus.restore()
    }

    func messageRow(_ message: ChatMessage, presentation: TranscriptToolPresentation,
                    showsActivityIndicator: Bool = false) -> some View {
        ChatMessageRow(
            message: message,
            projectPath: controller.transcriptProjectPath,
            activityText: activityText,
            theme: theme,
            textStyle: model.textStyle,
            showThinkingTraces: model.showThinkingTraces,
            isHighlighted: highlightedMessageID == message.id,
            showsActivityIndicator: showsActivityIndicator,
            htmlArtifacts: presentation.widgets(for: message),
            htmlActionTarget: controller.htmlActionTarget,
            turnTiming: presentation.turnTimings[message.id],
            findHighlights: find.highlights[message.id],
            onFork: forkAction(for: message)
        )
        .equatable()
        .background {
            ChatMessageScrollAnchor(messageID: message.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func forkAction(for message: ChatMessage) -> (() -> Void)? {
        guard message.role == .user,
              let session = controller as? SessionController,
              model.agent(for: session) == nil else { return nil }
        return { Task { await session.forkFromMessage(id: message.id) } }
    }

    @ViewBuilder
    func toolGroup(_ group: ToolPresentationGroup, presentation: TranscriptToolPresentation) -> some View {
        if group.messageIDs.contains(where: { find.highlights[$0] != nil }) {
            ForEach(group.content) { content in
                switch content {
                case .message(let message):
                    messageRow(message, presentation: presentation)
                case .tools(_, let tools):
                    ToolGroupView(tools: tools, projectPath: controller.transcriptProjectPath)
                        .padding(.leading, 36)
                        .padding(.trailing, 18)
                        .padding(.vertical, 6)
                case .anchor(let messageID):
                    ChatMessageScrollAnchor(messageID: messageID).frame(height: 0)
                }
            }
        } else {
            ToolActivityView(
                group: group,
                projectPath: controller.transcriptProjectPath,
                activityText: activityText,
                theme: theme,
                textStyle: model.textStyle,
                showThinkingTraces: model.showThinkingTraces,
                highlightedMessageID: highlightedMessageID,
                htmlArtifacts: presentation.htmlArtifacts,
                htmlActionTarget: controller.htmlActionTarget
            )
        }
    }

    func sendHTMLMessage(_ text: String) {
        guard let target = controller.htmlActionTarget else { return }
        Task { await target.sendHTMLWidgetMessage(text) }
    }
}

struct JumpToBottomButtonStyle: ButtonStyle {
    @Environment(\.appTheme) private var appTheme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(appTheme.accentForeground)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(appTheme.brass.opacity(configuration.isPressed ? 0.78 : 0.96)))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .shadow(color: Color.black.opacity(0.28), radius: 14, y: 6)
    }
}

struct LoadEarlierMessagesRow: View {
    @Environment(\.appTheme) private var appTheme
    let count: Int
    let action: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(action: action) {
                Text("Load earlier messages (\(count) hidden)")
                    .font(AppFonts.ui(13.5, weight: .semibold))
                    .foregroundStyle(appTheme.brass)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(appTheme.panel2.opacity(0.8)))
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .padding(.vertical, 10)
    }
}

enum ToolPresentationContent: Identifiable, Hashable {
    case message(ChatMessage)
    case tools(id: String, tools: [ToolDisplay])
    case anchor(String)

    var id: String {
        switch self {
        case .message(let message): return "activity-message-\(message.id)"
        case .tools(let id, _): return id
        case .anchor(let messageID): return "activity-anchor-\(messageID)"
        }
    }
}

struct ToolPresentationGroup: Hashable {
    let id: String
    let tools: [ToolDisplay]
    let content: [ToolPresentationContent]
    let messageIDs: [String]
    let isActive: Bool
}

private enum TranscriptPresentationItem: Identifiable {
    case message(ChatMessage, showsActivityIndicator: Bool = true)
    case toolGroup(ToolPresentationGroup)
    /// A run of tools in the turn the agent is working on.
    case activeTools(id: String, tools: [ToolDisplay])
    /// The activity indicator that ends the turn the agent is working on.
    case activity(id: String)
    case htmlArtifact(HTMLArtifact)
    case userTools(messageID: String, tools: [ToolDisplay])
    case backgroundJobResult(ChatMessage)
    case anchor(String)

    var id: String {
        switch self {
        case .message(let message, _): return "message-\(message.id)"
        case .toolGroup(let group): return group.id
        case .activeTools(let id, _): return id
        case .activity(let id): return id
        case .htmlArtifact(let artifact): return "html-artifact-\(artifact.id)"
        case .userTools(let messageID, _): return "user-tools-\(messageID)"
        case .backgroundJobResult(let message): return "background-job-\(message.id)"
        case .anchor(let messageID): return "anchor-\(messageID)"
        }
    }
}

/// Shows each `background` call as the job it started: live while it runs (state from
/// `SessionController`), then finished, pointing at the message that delivered its result.
private struct BackgroundJobRows {
    private static let subagentJobIDOffset = 10_000

    private struct AsyncSubagentChild {
        let index: Int
        let id: Int
        let agent: String?
        let backend: String?
        let sessionPath: String?
    }

    private struct AsyncSubagentLaunch {
        let details: [String: Any]
        let children: [AsyncSubagentChild]
        var matched: [Int: ToolDisplay] = [:]
    }

    private struct PendingSubagentChild {
        let callID: String
        let child: AsyncSubagentChild
    }

    private let live: [String: ToolDisplay]
    private let nested: [String: [ToolDisplay]]
    private var finished: [String: (tool: ToolDisplay, messageID: String)] = [:]
    private var asyncSubagents: [String: AsyncSubagentLaunch] = [:]

    init(messages: [ChatMessage], live: [String: ToolDisplay], nested: [String: [ToolDisplay]]) {
        self.live = live
        self.nested = nested
        var pending: [Int: String] = [:]
        var pendingSubagents: [Int: PendingSubagentChild] = [:]
        var maxSubagentChildID = 0
        for message in withNested(messages) {
            if message.isBackgroundJobResult {
                for tool in message.tools {
                    guard let id = tool.backgroundJob?.id else { continue }
                    if let callID = pending.removeValue(forKey: id) {
                        finished[callID] = (tool, message.id)
                    } else if tool.shortName == "subagent",
                              let pendingChild = pendingSubagents[id],
                              Self.matches(pendingChild.child, resultTool: tool) {
                        pendingSubagents.removeValue(forKey: id)
                        asyncSubagents[pendingChild.callID]?.matched[pendingChild.child.index] = tool
                    }
                }
                continue
            }
            for tool in message.tools {
                if tool.name == "background" {
                    if let id = Self.jobID(of: tool) { pending[id] = tool.id }
                } else if tool.shortName == "subagent",
                          asyncSubagents[tool.id] == nil,
                          let launch = Self.asyncSubagentLaunch(of: tool) {
                    let minChildID = launch.children.map(\.id).min() ?? 0
                    if minChildID > 0, minChildID <= maxSubagentChildID {
                        pendingSubagents.removeAll()
                        maxSubagentChildID = 0
                    }
                    maxSubagentChildID = max(maxSubagentChildID, launch.children.map(\.id).max() ?? 0)
                    asyncSubagents[tool.id] = launch
                    for child in launch.children {
                        pendingSubagents[Self.subagentJobIDOffset + child.id] = PendingSubagentChild(callID: tool.id, child: child)
                    }
                }
            }
        }
        asyncSubagents = asyncSubagents.filter { !$0.value.matched.isEmpty }
    }

    func apply(_ messages: [ChatMessage]) -> [ChatMessage] {
        let messages = withNested(messages)
        guard !live.isEmpty || !finished.isEmpty || !asyncSubagents.isEmpty else { return messages }
        return messages.map { message in
            guard !message.isBackgroundJobResult,
                  message.tools.contains(where: { $0.name == "background" || asyncSubagents[$0.id] != nil }) else {
                return message
            }
            var message = message
            message.tools = message.tools.map { row(for: $0) }
            return message
        }
    }

    private func row(for tool: ToolDisplay) -> ToolDisplay {
        if tool.name == "background" {
            guard let (result, messageID) = finished[tool.id] else { return live[tool.id] ?? tool }
            var row = result
            row.id = tool.id
            row.result = ""
            row.details = nil
            row.images = []
            row.backgroundJob?.resultMessageID = messageID
            return row
        }
        guard let launch = asyncSubagents[tool.id] else { return tool }
        return Self.mergedAsyncSubagentRow(tool, launch: launch)
    }

    private func withNested(_ messages: [ChatMessage]) -> [ChatMessage] {
        guard !nested.isEmpty else { return messages }
        return messages.map { message in
            guard message.tools.contains(where: { nested[$0.id] != nil }) else { return message }
            var message = message
            message.tools = message.tools.flatMap { [$0] + (nested[$0.id] ?? []) }
            return message
        }
    }

    private static func jsonObject(_ json: String?) -> [String: Any]? {
        guard let data = json?.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func jobID(of tool: ToolDisplay) -> Int? {
        jsonObject(tool.details)?["id"] as? Int
    }

    private static func asyncSubagentLaunch(of tool: ToolDisplay) -> AsyncSubagentLaunch? {
        guard let details = jsonObject(tool.details),
              details["async"] as? Bool == true,
              let rawChildren = details["children"] as? [[String: Any]],
              !rawChildren.isEmpty else { return nil }
        var children: [AsyncSubagentChild] = []
        children.reserveCapacity(rawChildren.count)
        for (index, raw) in rawChildren.enumerated() {
            guard let id = raw["id"] as? Int, id > 0 else { return nil }
            children.append(AsyncSubagentChild(
                index: index,
                id: id,
                agent: (raw["agent"] as? String)?.nonEmptyTrimmed,
                backend: (raw["backend"] as? String)?.nonEmptyTrimmed,
                sessionPath: (raw["sessionPath"] as? String)?.nonEmptyTrimmed
            ))
        }
        return AsyncSubagentLaunch(details: details, children: children)
    }

    private static func matches(_ child: AsyncSubagentChild, resultTool: ToolDisplay) -> Bool {
        let details = jsonObject(resultTool.details)
        let single = (details?["results"] as? [[String: Any]])?.first
        let args = resultTool.argumentsObject
        let resultAgent = (single?["agent"] as? String)?.nonEmptyTrimmed
            ?? (args?["agent"] as? String)?.nonEmptyTrimmed
        if let expected = child.agent, let actual = resultAgent, expected != actual {
            return false
        }
        let resultBackend = (single?["backend"] as? String)?.nonEmptyTrimmed
            ?? (args?["backend"] as? String)?.nonEmptyTrimmed
        if let expected = child.backend, let actual = resultBackend, expected != actual {
            return false
        }
        let resultSessionPath = (single?["sessionPath"] as? String)?.nonEmptyTrimmed
        if let expected = child.sessionPath, let actual = resultSessionPath, expected != actual {
            return false
        }
        return true
    }

    private static func mergedAsyncSubagentRow(_ tool: ToolDisplay, launch: AsyncSubagentLaunch) -> ToolDisplay {
        var updatedDetails = launch.details
        var results: [Any] = []
        results.reserveCapacity(launch.children.count)
        var failedEntries: [(child: AsyncSubagentChild, result: [String: Any])] = []
        var singleOutput: String?

        for child in launch.children {
            guard let jobTool = launch.matched[child.index] else {
                results.append(NSNull())
                continue
            }
            let (resultDict, failed) = subagentResult(for: child, from: jobTool)
            results.append(resultDict)
            if failed {
                failedEntries.append((child, resultDict))
            } else if launch.children.count == 1 {
                singleOutput = (resultDict["finalOutput"] as? String)?.nonEmptyTrimmed
            }
        }

        updatedDetails["results"] = results
        var row = tool
        row.details = jsonString(updatedDetails)

        if !failedEntries.isEmpty {
            row.status = .failed
            row.isError = true
            if launch.children.count == 1, let first = failedEntries.first {
                row.result = subagentFailureSummary(first.result) ?? "Subagent failed"
            } else if failedEntries.count == 1, let first = failedEntries.first {
                let name = (first.result["agent"] as? String)?.nonEmptyTrimmed ?? first.child.agent ?? "subagent"
                if let summary = subagentFailureSummary(first.result) {
                    row.result = "\(name): \(summary)"
                } else {
                    row.result = "\(name) failed"
                }
            } else {
                row.result = "\(failedEntries.count) of \(launch.children.count) subagents failed"
            }
        } else if let singleOutput {
            row.result = singleOutput
        }
        return row
    }

    private static func subagentResult(for child: AsyncSubagentChild, from jobTool: ToolDisplay) -> ([String: Any], Bool) {
        let jobDetails = jsonObject(jobTool.details)
        var dict = (jobDetails?["results"] as? [[String: Any]])?.first ?? [:]
        let args = jobTool.argumentsObject

        if (dict["agent"] as? String)?.nonEmptyTrimmed == nil,
           let agent = child.agent ?? (args?["agent"] as? String)?.nonEmptyTrimmed {
            dict["agent"] = agent
        }
        if (dict["backend"] as? String)?.nonEmptyTrimmed == nil,
           let backend = child.backend ?? (args?["backend"] as? String)?.nonEmptyTrimmed {
            dict["backend"] = backend
        }
        if dict["task"] == nil, let task = args?["task"] as? String {
            dict["task"] = task
        }
        if (dict["model"] as? String)?.nonEmptyTrimmed == nil,
           let model = (args?["model"] as? String)?.nonEmptyTrimmed {
            dict["model"] = model
        }
        if (dict["thinkingLevel"] as? String)?.nonEmptyTrimmed == nil,
           let thinkingLevel = (args?["thinkingLevel"] as? String)?.nonEmptyTrimmed {
            dict["thinkingLevel"] = thinkingLevel
        }

        let jobFailed = jobTool.status == .failed || jobTool.isError
        let resultFailed = isFailedSubagentResult(dict)
        let failed = jobFailed || resultFailed
        let outputText = jobTool.result.nonEmptyTrimmed.flatMap { $0 == "(no output)" ? nil : $0 }

        if failed {
            if !resultFailed {
                dict["exitCode"] = 1
                if dict["stopReason"] == nil { dict["stopReason"] = "error" }
            }
            if (dict["errorMessage"] as? String)?.nonEmptyTrimmed == nil,
               (dict["stderr"] as? String)?.nonEmptyTrimmed == nil,
               let outputText {
                dict["errorMessage"] = outputText
            }
        } else {
            if dict["exitCode"] == nil { dict["exitCode"] = 0 }
            if let outputText {
                dict["finalOutput"] = outputText
            }
        }
        return (dict, failed)
    }

    private static func isFailedSubagentResult(_ result: [String: Any]) -> Bool {
        if let exitCode = result["exitCode"] as? Int, exitCode != 0 && exitCode != -1 { return true }
        if let stopReason = result["stopReason"] as? String, ["error", "aborted"].contains(stopReason) { return true }
        return false
    }

    private static func subagentFailureSummary(_ result: [String: Any]) -> String? {
        if let text = (result["errorMessage"] as? String)?.nonEmptyTrimmed { return text }
        if let text = (result["stderr"] as? String)?.nonEmptyTrimmed { return text }
        if result["stopReason"] as? String == "aborted" { return "Subagent aborted" }
        if let exitCode = result["exitCode"] as? Int, exitCode != 0 && exitCode != -1 {
            return "Exited with code \(exitCode)"
        }
        return nil
    }
}

/// Runtime of a finished turn: from the user's prompt to the final assistant message.
struct TurnTiming: Hashable {
    let end: Date
    let duration: TimeInterval
    let isLatest: Bool

    var durationText: String { Self.format(duration) }

    static func format(_ duration: TimeInterval) -> String {
        let seconds = max(1, Int(duration.rounded()))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }

    var endText: String {
        end.formatted(date: Calendar.current.isDateInToday(end) ? .omitted : .abbreviated, time: .shortened)
    }
}

private struct TranscriptToolPresentation {
    var items: [TranscriptPresentationItem] = []
    var htmlArtifacts: [String: HTMLArtifact] = [:]
    /// Keyed by the last rendered assistant message of each finished turn.
    var turnTimings: [String: TurnTiming] = [:]

    func widgets(for message: ChatMessage) -> [String: HTMLArtifact] {
        guard message.role == .assistant else { return [:] }
        return HTMLArtifact.selected(from: htmlArtifacts, in: message.text)
    }

    private struct AccumulatedGroup {
        var id: String
        var messages: [ChatMessage] = []
        var tools: [ToolDisplay] = []
    }

    init(messages: [ChatMessage], visibleMessages: [ChatMessage], isAgentActive: Bool, showThinkingTraces: Bool,
         backgroundJobTools: [String: ToolDisplay] = [:], nestedBackgroundCalls: [String: [ToolDisplay]] = [:]) {
        let jobs = BackgroundJobRows(messages: messages, live: backgroundJobTools, nested: nestedBackgroundCalls)
        let messages = jobs.apply(messages)
        let visibleMessages = jobs.apply(visibleMessages)
        let visibleMessageIDs = Set(visibleMessages.map(\.id))
        var groups: [String: AccumulatedGroup] = [:]
        var order: [String] = []
        var segmentByMessageID: [String: String] = [:]
        var currentSegment = "tools-before-first-user"

        for message in messages {
            // A finished background job wakes the agent like a prompt, so it starts
            // a new turn. Otherwise the reply it triggers would fold the previous
            // turn's answer into that turn's tool activity.
            if message.role == .user || message.isBackgroundJobResult {
                currentSegment = "tools-after-\(message.id)"
            }
            segmentByMessageID[message.id] = currentSegment
            if groups[currentSegment] == nil {
                groups[currentSegment] = AccumulatedGroup(id: currentSegment)
                order.append(currentSegment)
            }
            groups[currentSegment]?.messages.append(message)

            let automaticTools = message.isBackgroundJobResult ? [] : message.tools.filter { $0.userLabel == nil }
            guard message.role != .user, !automaticTools.isEmpty else { continue }
            for tool in automaticTools {
                if let index = groups[currentSegment]?.tools.firstIndex(where: { $0.id == tool.id }) {
                    let old = groups[currentSegment]!.tools[index]
                    groups[currentSegment]!.tools[index] = Self.mergedTool(old, tool)
                } else {
                    groups[currentSegment]?.tools.append(tool)
                }
            }
        }

        for group in groups.values {
            for tool in group.tools {
                if let artifact = HTMLArtifact(tool: tool) {
                    htmlArtifacts[artifact.reference] = artifact
                }
            }
        }
        let activeSegment = messages.last.map { segmentByMessageID[$0.id] } ?? nil
        var groupByHostMessageID: [String: ToolPresentationGroup] = [:]
        var groupedMessageIDs = Set<String>()

        for key in order {
            guard let group = groups[key], !group.tools.isEmpty else { continue }
            let isActive = isAgentActive && key == activeSegment
            let lastAssistant = group.messages.last(where: { $0.role == .assistant })
            let successfulFinalID = lastAssistant.flatMap {
                $0.stopReason == "stop" && Self.hasAnswerContent($0) ? $0.id : nil
            }
            let fallbackID = successfulFinalID == nil && !isActive
                ? (group.messages.last(where: {
                    $0.role == .assistant && Self.hasAnswerContent($0)
                }) ?? group.messages.last(where: {
                    $0.role == .assistant && Self.hasVisibleContent($0, showThinkingTraces: showThinkingTraces)
                }))?.id
                : nil
            let visibleOutputID = successfulFinalID ?? fallbackID
            let mergedTools = Dictionary(uniqueKeysWithValues: group.tools.map { ($0.id, $0) })
            var emittedToolIDs = Set<String>()
            var content: [ToolPresentationContent] = []
            var lastToolContentIndex: Int?
            var activityMessageIDs: [String] = []

            for message in group.messages where message.role != .user {
                let automaticTools = message.isBackgroundJobResult ? [] : message.tools.filter { $0.userLabel == nil }
                let containsWidget = message.role == .assistant && !widgets(for: message).isEmpty
                let isVisibleOutput = message.role == .assistant && (message.id == visibleOutputID || containsWidget)
                let isIntermediateAssistant = message.role == .assistant && !isVisibleOutput
                let belongsToActivity = !isVisibleOutput && (isIntermediateAssistant
                    || (!automaticTools.isEmpty && !Self.hasVisibleContent(message, showThinkingTraces: showThinkingTraces)))

                if belongsToActivity, visibleMessageIDs.contains(message.id) {
                    activityMessageIDs.append(message.id)
                    if isIntermediateAssistant && (Self.hasAnswerContent(message)
                        || (showThinkingTraces && !message.thinking.isEmpty)) {
                        content.append(.message(message))
                        lastToolContentIndex = nil
                    } else {
                        content.append(.anchor(message.id))
                    }
                }

                let newTools = automaticTools.compactMap { tool -> ToolDisplay? in
                    guard emittedToolIDs.insert(tool.id).inserted else { return nil }
                    return mergedTools[tool.id]
                }
                if !newTools.isEmpty {
                    // Zero-height anchors must not split consecutive tools into
                    // separate padded blocks (or reintroduce thinking gaps).
                    if let index = lastToolContentIndex, case .tools(let id, let tools) = content[index] {
                        content[index] = .tools(id: id, tools: tools + newTools)
                    } else {
                        lastToolContentIndex = content.count
                        content.append(.tools(id: "activity-tools-\(key)-\(message.id)", tools: newTools))
                    }
                }
            }

            guard let hostID = visibleMessages.first(where: {
                segmentByMessageID[$0.id] == key && $0.role != .user && !$0.isBackgroundJobResult
            })?.id else { continue }
            groupedMessageIDs.formUnion(activityMessageIDs)
            groupByHostMessageID[hostID] = ToolPresentationGroup(
                id: group.id,
                tools: group.tools,
                content: content,
                messageIDs: activityMessageIDs,
                isActive: isActive
            )
        }

        for message in visibleMessages {
            if let group = groupByHostMessageID[message.id], group.isActive {
                // The working turn renders as transcript rows, not inside a
                // tool group, so its reply keeps the same view when the turn
                // ends and the rows before it fold into the group.
                for content in group.content {
                    switch content {
                    case .message(let message): items.append(.message(message, showsActivityIndicator: false))
                    case .tools(let id, let tools): items.append(.activeTools(id: id, tools: tools))
                    case .anchor(let messageID): items.append(.anchor(messageID))
                    }
                }
                items.append(.activity(id: "activity-\(group.id)"))
            } else if let group = groupByHostMessageID[message.id] {
                items.append(.toolGroup(group))
                if !group.isActive {
                    let htmlTools = group.tools.filter { $0.shortName == "html_render" && $0.status == .succeeded && !$0.isError }
                    if !htmlTools.isEmpty {
                        let groupMessages = groups[group.id]?.messages ?? []
                        if !groupMessages.contains(where: { $0.isStreaming }) {
                            let references = groupMessages.filter { $0.role == .assistant }
                                .reduce(into: Set<String>()) { $0.formUnion(HTMLArtifact.references(in: $1.text)) }
                            for tool in htmlTools {
                                if let artifact = HTMLArtifact(tool: tool), !references.contains(artifact.reference) {
                                    items.append(.htmlArtifact(artifact))
                                }
                            }
                        }
                    }
                }
            }
            if message.isBackgroundJobResult {
                items.append(.backgroundJobResult(message))
                continue
            }
            let userTools = message.tools.filter { $0.userLabel != nil }
            if !userTools.isEmpty {
                items.append(.userTools(messageID: message.id, tools: userTools))
            }
            if groupedMessageIDs.contains(message.id) { continue }
            if Self.hasVisibleContent(message, showThinkingTraces: showThinkingTraces) {
                items.append(.message(message, showsActivityIndicator: segmentByMessageID[message.id] == activeSegment))
            } else if userTools.isEmpty {
                items.append(.anchor(message.id))
            }
        }

        var footerHostBySegment: [String: String] = [:]
        for item in items {
            if case .message(let message, _) = item, message.role == .assistant,
               let segment = segmentByMessageID[message.id] {
                footerHostBySegment[segment] = message.id
            }
        }
        for (key, hostID) in footerHostBySegment {
            guard !(isAgentActive && key == activeSegment),
                  let group = groups[key],
                  let prompt = group.messages.first, prompt.role == .user,
                  let start = prompt.timestamp,
                  let final = group.messages.last(where: { $0.role == .assistant }),
                  !final.isStreaming,
                  let end = final.completedAt, end >= start else { continue }
            turnTimings[hostID] = TurnTiming(end: end, duration: end.timeIntervalSince(start), isLatest: key == order.last)
        }
    }

    private static func hasAnswerContent(_ message: ChatMessage) -> Bool {
        !message.text.isEmpty
            || message.canonicalText?.isEmpty == false
            || !message.references.isEmpty
            || !message.images.isEmpty
    }

    private static func hasVisibleContent(_ message: ChatMessage, showThinkingTraces: Bool) -> Bool {
        message.role == .user
            || hasAnswerContent(message)
            || (showThinkingTraces && !message.thinking.isEmpty)
            || message.isStreaming
    }

    private static func mergedTool(_ old: ToolDisplay, _ new: ToolDisplay) -> ToolDisplay {
        ToolDisplay(
            id: old.id,
            name: new.name.isEmpty ? old.name : new.name,
            arguments: new.arguments.isEmpty ? old.arguments : new.arguments,
            result: new.result.isEmpty ? old.result : new.result,
            details: new.details ?? old.details,
            images: new.images.isEmpty ? old.images : new.images,
            status: new.status,
            isError: old.isError || new.isError,
            userLabel: new.userLabel ?? old.userLabel,
            backgroundJob: new.backgroundJob ?? old.backgroundJob,
            acpTitle: new.acpTitle ?? old.acpTitle,
            acpKind: new.acpKind ?? old.acpKind
        )
    }
}

// Equatable so the hosted transcript can skip re-rendering unchanged rows
// on every streaming frame; only the streaming message's row changes.
struct ChatMessageRow: View, Equatable {
    @Environment(\.appTheme) private var appTheme
    let message: ChatMessage
    let projectPath: String?
    let activityText: String
    let theme: AppThemeChoice
    var textStyle: TextStyle = .current
    let showThinkingTraces: Bool
    let isHighlighted: Bool
    var showsActivityIndicator = true
    var htmlArtifacts: [String: HTMLArtifact] = [:]
    var htmlActionTarget: (any HTMLWidgetActionTarget)? = nil
    var turnTiming: TurnTiming? = nil
    var findHighlights: ChatFindMessageHighlights? = nil
    var onFork: (() -> Void)? = nil
    @State private var hovering = false
    @State private var copied = false

    static func == (lhs: ChatMessageRow, rhs: ChatMessageRow) -> Bool {
        lhs.message == rhs.message &&
        lhs.projectPath == rhs.projectPath &&
        lhs.activityText == rhs.activityText &&
        lhs.theme == rhs.theme &&
        lhs.textStyle == rhs.textStyle &&
        lhs.showThinkingTraces == rhs.showThinkingTraces &&
        lhs.isHighlighted == rhs.isHighlighted &&
        lhs.showsActivityIndicator == rhs.showsActivityIndicator &&
        lhs.htmlArtifacts == rhs.htmlArtifacts &&
        lhs.htmlActionTarget === rhs.htmlActionTarget &&
        lhs.turnTiming == rhs.turnTiming &&
        lhs.findHighlights == rhs.findHighlights &&
        (lhs.onFork == nil) == (rhs.onFork == nil)
    }

    var body: some View {
        if message.role == .user {
            userBubbleRow
        } else {
            standardRow
        }
    }

    /// Right-aligned bubble. Attachments sit above it, and the copy button
    /// appears to its left so it never covers the text.
    private var userBubbleRow: some View {
        VStack(alignment: .trailing, spacing: 8) {
            detachedReferences
            if !message.images.isEmpty {
                FlowLayout(spacing: 8, alignment: .trailing) {
                    ForEach(message.images) { attachment in
                        ImageAttachmentThumbnail(attachment: attachment, maxDimension: 1024, style: .message)
                    }
                }
            }
            if message.canonicalText?.isEmpty == false || !message.text.isEmpty {
                HStack(alignment: .bottom, spacing: 6) {
                    Spacer(minLength: 72)
                    if onFork != nil, !message.isStreaming { forkButton }
                    copyButton
                    messageText
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(appTheme.userRow)
                        )
                        .overlay {
                            if isHighlighted {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(appTheme.brass.opacity(0.10))
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(appTheme.brass, lineWidth: 1.5)
                                }
                                .allowsHitTesting(false)
                            }
                        }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var standardRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showThinkingTraces, !message.thinking.isEmpty {
                NativeMarkdownView(markdown: message.thinking, role: .system, theme: theme, isStreaming: message.isStreaming, projectPath: projectPath, textStyle: textStyle, fadeID: "\(message.id)#thinking")
            }
            detachedReferences
            messageImages
            messageText
            if message.isStreaming && showsActivityIndicator {
                InlineActivityIndicator(text: activityText)
            }
            if let turnTiming {
                turnTimingFooter(turnTiming)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowBackground)
        .overlay {
            if isHighlighted {
                Rectangle()
                    .fill(appTheme.brass.opacity(0.10))
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .leading) {
            if isHighlighted {
                Rectangle()
                    .fill(appTheme.brass)
                    .frame(width: 3)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !message.text.isEmpty || !message.references.isEmpty {
                copyButton.padding(8)
            }
        }
        .onHover { hovering = $0 }
    }

    private func hoverActionIcon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(AppFonts.ui(11, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(appTheme.panel.opacity(0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(appTheme.line.opacity(0.7), lineWidth: 1)
            )
            .contentShape(Rectangle())
    }

    private var forkButton: some View {
        Button { onFork?() } label: {
            hoverActionIcon("arrow.triangle.branch", color: appTheme.muted)
        }
        .buttonStyle(.plain)
        .opacity(hovering ? 1 : 0)
        .allowsHitTesting(hovering)
        .animation(.easeInOut(duration: 0.12), value: hovering)
        .help("Fork a new chat from this message")
        .accessibilityLabel("Fork from this message")
    }

    private var copyButton: some View {
        Button { copyMessage() } label: {
            hoverActionIcon(copied ? "checkmark" : "doc.on.doc", color: copied ? appTheme.good : appTheme.muted)
        }
        .buttonStyle(.plain)
        .opacity(hovering || copied ? 1 : 0)
        .allowsHitTesting(hovering || copied)
        .animation(.easeInOut(duration: 0.12), value: hovering)
        .help(copied ? "Copied" : (message.role == .assistant ? "Copy plain text — right-click for Markdown" : "Copy message"))
        .accessibilityLabel(message.role == .assistant ? "Copy plain text" : "Copy message")
        .accessibilityValue(copied ? "Copied" : "")
        .contextMenu {
            if message.role == .assistant {
                Button("Copy Plain Text") { copyMessage() }
                Button("Copy Markdown") { copyMessage(asMarkdown: true) }
            }
        }
    }

    /// Faint duration on the latest turn; older turns show it on hover.
    /// Hovering also reveals the completion time.
    private func turnTimingFooter(_ timing: TurnTiming) -> some View {
        HStack(spacing: 0) {
            Text(timing.durationText)
            if hovering {
                Text(" · \(timing.endText)")
                    .transition(.opacity)
            }
        }
        .font(AppFonts.ui(11, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(appTheme.muted)
        .opacity(hovering ? 0.9 : (timing.isLatest ? 0.55 : 0))
        .animation(.easeInOut(duration: 0.12), value: hovering)
        .padding(.top, -4)
        .accessibilityLabel("Worked for \(timing.durationText), finished \(timing.endText)")
    }

    @ViewBuilder
    private var detachedReferences: some View {
        // Older envelopes did not retain reference positions, so only
        // those messages use the detached reference row.
        if message.canonicalText == nil, !message.references.isEmpty {
            MessageReferencesView(
                references: message.references,
                projectPath: projectPath,
                alignment: message.role == .user ? .trailing : .leading
            )
        }
    }

    @ViewBuilder
    private var messageImages: some View {
        if !message.images.isEmpty {
            MessageImagesView(images: message.images)
        }
    }

    @ViewBuilder
    private var messageText: some View {
        if let canonicalText = message.canonicalText {
            NativeMarkdownView(
                findHighlights: findHighlights,
                markdown: canonicalText,
                role: message.role,
                theme: theme,
                isStreaming: message.isStreaming,
                projectPath: projectPath,
                textStyle: textStyle,
                hugsWidth: message.role == .user
            )
        } else if !message.text.isEmpty {
            NativeMarkdownView(
                findHighlights: findHighlights,
                markdown: message.text, role: message.role, theme: theme,
                isStreaming: message.isStreaming, projectPath: projectPath, textStyle: textStyle,
                htmlArtifacts: htmlArtifacts,
                onSendHTMLMessage: htmlActionTarget == nil ? nil : sendHTMLMessage,
                hugsWidth: message.role == .user,
                fadeID: message.id
            )
        }
    }

    private func sendHTMLMessage(_ text: String) {
        guard let target = htmlActionTarget else { return }
        Task { await target.sendHTMLWidgetMessage(text) }
    }

    private func copyMessage(asMarkdown: Bool = false) {
        NSPasteboard.general.clearContents()
        var copiedText: String
        if let canonicalText = message.canonicalText {
            copiedText = ComposerTokenCodec.plainText(from: canonicalText)
        } else {
            let references = message.references.map(\.plainText).joined(separator: " ")
            copiedText = [references, message.text].filter { !$0.isEmpty }.joined(separator: references.isEmpty ? "" : "\n")
        }
        if message.role == .assistant && !asMarkdown {
            copiedText = MarkdownPlainText.render(copiedText)
            for artifact in htmlArtifacts.values {
                copiedText = copiedText.replacingOccurrences(of: artifact.marker, with: artifact.title)
            }
            copiedText = copiedText.replacingOccurrences(
                of: #"\[\[pig-ui:[a-f0-9]{16}\]\]"#,
                with: "Interactive controls", options: .regularExpression
            )
        } else {
            for artifact in htmlArtifacts.values {
                copiedText = copiedText.replacingOccurrences(of: artifact.marker, with: "[\(artifact.title)]")
            }
        }
        NSPasteboard.general.setString(copiedText, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            copied = false
        }
    }

    private var rowBackground: Color {
        switch message.role {
        case .user:
            return appTheme.userRow
        case .assistant:
            return Color.clear
        case .system, .custom:
            // User-run commands (!, !!, custom actions) render as tool rows and
            // sit flush like agent tool calls; textual notices keep the panel tint.
            if message.text.isEmpty && !message.tools.isEmpty { return Color.clear }
            return appTheme.panel.opacity(0.35)
        }
    }
}

struct MessageReferencesView: View {
    @Environment(\.appTheme) private var appTheme
    let references: [MessageReference]
    let projectPath: String?
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        FlowLayout(spacing: 7, alignment: alignment) {
            ForEach(references) { reference in
                referenceView(reference)
            }
        }
    }

    @ViewBuilder private func referenceView(_ reference: MessageReference) -> some View {
        let available = isAvailable(reference)
        HStack(spacing: 7) {
            if reference.kind == .skill {
                Text("$")
                    .font(AppFonts.ui(13.5, weight: .bold))
                    .foregroundStyle(appTheme.brass)
            } else {
                Image(systemName: "doc.text")
                    .font(AppFonts.ui(12, weight: .semibold))
                    .foregroundStyle(appTheme.brass)
            }
            Text(reference.label)
                .font(AppFonts.ui(13.5, weight: .semibold))
                .lineLimit(1)
            if !available {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(AppFonts.ui(10, weight: .semibold))
            }
        }
        .foregroundStyle(available ? appTheme.text : appTheme.danger)
        .padding(.horizontal, 9)
        .frame(height: max(25, AppFonts.scaled(25)))
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(appTheme.codeBackground.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(available ? appTheme.line : appTheme.danger.opacity(0.7), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { open(reference) }
        .help(referenceHelp(reference, available: available))
        .contextMenu {
            if reference.kind == .file {
                Button("Open") { open(reference) }
                Button("Reveal in Finder") { reveal(reference) }
                Divider()
            } else if reference.resourcePath != nil {
                Button("Open Skill") { open(reference) }
                Divider()
            }
            Button("Copy Reference") { copy(reference.plainText) }
            if let path = resolvedPath(reference) {
                Button("Copy Path") { copy(path) }
            }
        }
    }

    private func resolvedPath(_ reference: MessageReference) -> String? {
        switch reference.kind {
        case .skill:
            return reference.resourcePath.map { ($0 as NSString).expandingTildeInPath }
        case .file:
            if reference.value.hasPrefix("/") { return URL(fileURLWithPath: reference.value).standardizedFileURL.path }
            guard let projectPath else { return nil }
            let root = URL(fileURLWithPath: projectPath, isDirectory: true).standardizedFileURL
            let url = root.appendingPathComponent(reference.value).standardizedFileURL
            guard url.path.hasPrefix(root.path + "/") else { return nil }
            return url.path
        }
    }

    private func isAvailable(_ reference: MessageReference) -> Bool {
        guard let path = resolvedPath(reference) else { return reference.isAvailable }
        return FileManager.default.fileExists(atPath: path)
    }

    private func open(_ reference: MessageReference) {
        guard let path = resolvedPath(reference), FileManager.default.fileExists(atPath: path) else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    private func reveal(_ reference: MessageReference) {
        guard let path = resolvedPath(reference), FileManager.default.fileExists(atPath: path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private func referenceHelp(_ reference: MessageReference, available: Bool) -> String {
        if !available { return "Unavailable: \(reference.detail ?? reference.value)" }
        return reference.detail ?? resolvedPath(reference) ?? reference.value
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat
    var alignment: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(proposal: ProposedViewSize(width: bounds.width, height: proposal.height), subviews: subviews)
        for (index, point) in arrangement.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        let proposedWidth = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let maxWidth = proposedWidth ?? .greatestFiniteMagnitude
        var points: [CGPoint] = []
        var lineOfPoint: [Int] = []
        var lineWidths: [CGFloat] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                lineWidths.append(x - spacing)
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            lineOfPoint.append(lineWidths.count)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        lineWidths.append(max(0, x - spacing))
        let width = proposedWidth ?? lineWidths.max() ?? 0
        if alignment == .trailing {
            for index in points.indices {
                points[index].x += max(0, width - lineWidths[lineOfPoint[index]])
            }
        }
        return (CGSize(width: width, height: y + lineHeight), points)
    }
}
