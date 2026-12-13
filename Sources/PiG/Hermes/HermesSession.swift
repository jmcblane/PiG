import Foundation

/// Native API conversation. Polling is authoritative; SSE only improves tool/approval feedback.
@MainActor
final class HermesSession {
    enum Status { case idle, working, waiting }
    enum Event {
        case history([ChatMessage], reply: String?)
        case needsInput(HermesApprovalPrompt)
        case notice(String)
        case failed(String)
        case replyFinished
    }

    var onEvent: ((Event) -> Void)?
    var onState: ((Status, String?, HermesApprovalPrompt?, String?) -> Void)?
    private let api: HermesAPI
    private let chatID: String
    private var journal: HermesJournal
    private var cacheError: String?
    private var status: Status = .idle
    private var tool: String?
    private var prompt: HermesApprovalPrompt?
    private var approvalContext: [String] = []
    private var notice: String?
    private var monitor: Task<Void, Never>?
    private var stream: Task<Void, Never>?
    private var streamingRun: String?
    private var approvalTask: Task<Void, Never>?
    private var busy = false
    private var stopped = false
    private var name = "Conversation"

    init(connection: HermesConnection, chatID: String) {
        api = HermesAPI(connection: connection)
        self.chatID = chatID
        do { journal = try HermesCache.load(chatID) }
        catch { journal = HermesJournal(); cacheError = error.localizedDescription }
    }

    func resume(name: String) {
        self.name = name
        stopped = false
        onEvent?(.history(journal.messages, reply: nil))
        if let cacheError { notice = cacheError; publish(); return }
        status = journal.runID != nil || journal.pending != nil ? .working : .idle
        if let blocked = journal.pending?.recoveryNotice { status = .idle; notice = blocked }
        publish()
        startMonitoring()
    }

    func syncIfIdle() {
        guard !stopped, cacheError == nil, journal.runID == nil, journal.pending == nil else { return }
        startMonitoring()
    }

    func send(_ text: String, model: String?) async {
        guard cacheError == nil else { onEvent?(.failed(cacheError!)); return }
        // Serialize with polling/admission instead of dropping a send while a GET is in flight.
        while busy && !stopped {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
        guard !stopped, !Task.isCancelled, cacheError == nil else { return }
        guard journal.pending == nil else {
            onEvent?(.notice(journal.pending?.recoveryNotice ?? "The previous Hermes admission is still being recovered with its original idempotency key; it has not been sent again as new work."))
            startMonitoring()
            return
        }
        busy = true
        defer {
            busy = false
            if !stopped {
                if journal.runID != nil || journal.pending != nil {
                    wakeMonitor()
                } else {
                    startMonitoring()
                }
            }
        }
        do {
            if let runID = journal.runID {
                guard journal.terminalStatus == nil else {
                    onEvent?(.notice("Hermes is recovering the completed reply. Wait before sending again."))
                    return
                }
                // Steering has no documented idempotency guarantee. Cache the attempt first,
                // but never automatically retry it after an ambiguous transport result.
                journal.messages.append(ChatMessage(role: .user, text: text, timestamp: .now))
                try persist()
                onEvent?(.history(journal.messages, reply: nil))
                _ = try await api.request("POST", runPath(runID) + "/steer", body: ["input": text])
            } else {
                // Identify route aliases before freezing the admission body for all retries.
                let aliases = model?.contains("/") == true
                    ? HermesJSON.models(try await api.request("GET", "/v1/models")) : []
                try Task.checkCancellation()
                guard !stopped else { return }
                let fields = HermesJSON.modelFields(model, aliases: aliases)
                journal.pending = HermesAdmission(key: UUID().uuidString, input: text, sessionID: journal.sessionID,
                                                  model: fields["model"] as? String,
                                                  provider: fields["provider"] as? String,
                                                  createdAt: .now)
                journal.messages.append(ChatMessage(role: .user, text: text, timestamp: .now))
                // This must succeed BEFORE any POST. Do not allocate another key after an ambiguous result.
                try persist()
                status = .working
                onEvent?(.history(journal.messages, reply: nil))
                publish()
                try await admit()
            }
            notice = nil
        } catch {
            notice = "Disconnected from Hermes: \(error.localizedDescription) " +
                (journal.pending != nil ? "Admission is saved; recovery uses the same key only within its 24-hour retention window." :
                    journal.runID != nil ? "A steering request may have arrived; it will not be automatically retried." : "No run admission was submitted.")
            onEvent?(.failed(error.localizedDescription))
        }
        publish()
    }

    func abort() async {
        guard !stopped, cacheError == nil else { return }
        guard let runID = journal.runID else {
            if journal.pending != nil {
                notice = journal.pending?.recoveryNotice ?? "Admission is unresolved. Reconnect to recover the run before stopping it."
                publish()
            }
            return
        }
        do { _ = try await api.request("POST", runPath(runID) + "/stop", body: [:]) }
        catch { notice = "Could not confirm Hermes stop: \(error.localizedDescription). Check run status after reconnecting."; publish() }
    }

    func respond(_ id: String, value: String?) {
        guard !stopped, cacheError == nil, approvalTask == nil,
              let runID = journal.runID, prompt?.id == id else { return }
        let choice: String
        switch value {
        case "Allow once", "once": choice = "once"
        case "Deny", "deny": choice = "deny"
        default: return
        }
        approvalTask = Task {
            defer { approvalTask = nil }
            do {
                _ = try await api.request("POST", runPath(runID) + "/approval", body: ["request_id": id, "choice": choice])
                // Only clear the same request; a newer approval may arrive while POST is in flight.
                if prompt?.id == id { prompt = nil; status = .working }
                notice = nil
            } catch { notice = "Hermes approval was not confirmed: \(error.localizedDescription). Reconnect to check whether it is still pending." }
            publish()
        }
    }

    func stop() {
        stopped = true
        monitor?.cancel(); monitor = nil
        stream?.cancel(); stream = nil; streamingRun = nil
        approvalTask?.cancel(); approvalTask = nil
        // Never send /stop on app exit, thread deletion, or transport loss.
    }

    private func persist() throws { try persist(journal) }
    private func persist(_ next: HermesJournal) throws {
        do {
            try HermesCache.save(next, for: chatID)
            journal = next
        }
        catch {
            cacheError = error.localizedDescription
            notice = cacheError
            throw error
        }
    }
    private func publish() {
        guard !stopped else { return }
        onState?(status, tool, prompt, notice)
    }
    private func runPath(_ id: String) -> String { "/v1/runs/" + HermesJSON.identifier(id) }

    private func wakeMonitor() {
        monitor?.cancel()
        monitor = nil
        startMonitoring()
    }

    private func startMonitoring() {
        guard monitor == nil, !stopped, cacheError == nil else { return }
        monitor = Task { [weak self] in
            defer { self?.monitor = nil }
            var failures = 0
            while !Task.isCancelled {
                guard let self, !self.stopped, self.cacheError == nil else { break }
                if self.busy {
                    try? await Task.sleep(for: .milliseconds(500))
                    continue
                }
                if let blocked = self.journal.pending?.recoveryNotice {
                    self.status = .idle
                    self.notice = blocked
                    self.publish()
                    break
                }
                self.busy = true
                let wasIdle = self.journal.runID == nil && self.journal.pending == nil
                do {
                    if self.journal.pending != nil { try await self.admit() }
                    if let runID = self.journal.runID {
                        if let terminal = self.journal.terminalStatus {
                            try await self.finishRun(state: terminal)
                        } else {
                            self.startEvents(runID)
                            try await self.poll(runID)
                        }
                    } else {
                        try await self.recoverHistory(reply: false)
                    }
                    failures = 0
                    self.notice = self.status == .waiting && self.prompt == nil
                        ? "Hermes is waiting for approval, but the API has not supplied a request ID. Check the remote chat; no approval was sent."
                        : nil
                } catch {
                    if Task.isCancelled { self.busy = false; break }
                    failures += 1
                    self.notice = "Disconnected from Hermes. Reconnecting: \(error.localizedDescription) Cached messages remain available; accepted work is not resent."
                }
                self.busy = false
                self.publish()
                if self.journal.runID == nil && self.journal.pending == nil {
                    if wasIdle || failures == 0 { break }
                }
                let seconds = failures > 0 ? min(30, 1 << min(failures, 5)) : 2
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    private func admit() async throws {
        guard let pending = journal.pending else { return }
        if let blocked = pending.recoveryNotice { throw HermesError.message(blocked) }
        if !journal.sessionReady {
            do {
                _ = try await api.request("POST", "/api/sessions", body: ["id": pending.sessionID,
                    "session_id": pending.sessionID, "title": String(name.prefix(60)) + " · " + pending.sessionID.prefix(8), "source": "api_server"])
            } catch HermesError.http(409) {
                // A lost create response may leave the requested ID already present.
                _ = try await api.request("GET", "/api/sessions/" + HermesJSON.identifier(pending.sessionID) + "/messages?limit=1&offset=0&order=oldest")
            }
            journal.sessionReady = true
            try persist()
        }
        var body: [String: Any] = ["input": pending.input, "session_id": pending.sessionID]
        if let model = pending.model, model != "hermes-agent" { body["model"] = model }
        if let provider = pending.provider { body["provider"] = provider }
        // Session creation and tunnel setup may have consumed the remaining retention time.
        if let blocked = pending.recoveryNotice { throw HermesError.message(blocked) }
        let response = HermesJSON.object(try await api.request("POST", "/v1/runs", body: body, idempotencyKey: pending.key,
                                                              expiresAt: pending.createdAt?.addingTimeInterval(86_400)))
        let run = response["run"] as? [String: Any] ?? response
        guard let id = run["run_id"] as? String ?? run["id"] as? String, !id.isEmpty else {
            throw HermesError.message("Hermes admission returned no run ID. The original admission key is retained for safe recovery.")
        }
        journal.runID = id
        if let sessionID = run["session_id"] as? String { rotateSession(to: sessionID) }
        journal.pending = nil
        journal.terminalStatus = nil
        try persist()
        status = .working
        startEvents(id)
    }

    private func poll(_ runID: String) async throws {
        let response = HermesJSON.object(try await api.request("GET", runPath(runID)))
        let run = response["run"] as? [String: Any] ?? response
        if let sessionID = run["session_id"] as? String, !sessionID.isEmpty, sessionID != journal.sessionID {
            rotateSession(to: sessionID)
            try persist()
        }
        let state = (run["status"] as? String ?? "").lowercased()
        processFeedback(run)
        if ["running", "working", "queued", "in_progress"].contains(state), approval(in: run) == nil {
            // The native API removes approval entirely once the run is running again.
            prompt = nil
        }
        let terminal = ["completed", "complete", "succeeded", "success", "done", "failed", "error", "cancelled", "canceled", "stopped", "aborted"].contains(state)
        if terminal {
            journal.terminalStatus = state
            try persist()
            try await finishRun(state: state)
        } else if prompt == nil {
            status = ["waiting", "waiting_for_approval", "awaiting_approval", "needs_approval"].contains(state) ? .waiting : .working
        }
    }

    private func finishRun(state: String) async throws {
        stream?.cancel(); stream = nil; streamingRun = nil
        prompt = nil; tool = nil; status = .working
        let reply = try await recoverHistory(reply: true)
        journal.runID = nil
        journal.terminalStatus = nil
        try persist()
        status = .idle
        publish()
        if reply != nil { onEvent?(.replyFinished) }
        if ["failed", "error"].contains(state) { onEvent?(.notice("Hermes run failed. Its available history has been recovered.")) }
        if ["stopped", "aborted", "cancelled", "canceled"].contains(state) { onEvent?(.notice("Hermes run stopped. Its available history has been recovered.")) }
    }

    private func startEvents(_ runID: String) {
        guard streamingRun != runID, !stopped else { return }
        stream?.cancel()
        streamingRun = runID
        stream = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self.journal.runID == runID {
                do {
                    try await self.api.events(self.runPath(runID) + "/events") { [weak self] event in
                        guard let self, !self.stopped, self.journal.runID == runID else { return }
                        self.processFeedback(event)
                        self.publish()
                    }
                } catch { /* Polling remains authoritative on older servers and stream loss. */ }
                if Task.isCancelled { break }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func processFeedback(_ event: [String: Any]) {
        let payload = event["data"] as? [String: Any] ?? event
        let type = (event["type"] as? String
            ?? event["event"] as? String
            ?? event["event_type"] as? String
            ?? payload["type"] as? String
            ?? payload["event_type"] as? String
            ?? "").lowercased()
        if type.contains("tool") && (type.contains("start") || type.contains("call")) {
            tool = payload["tool"] as? String
                ?? (payload["tool"] as? [String: Any])?["name"] as? String
                ?? payload["tool_name"] as? String
                ?? payload["toolName"] as? String
                ?? payload["name"] as? String
        }
        if type.contains("tool") && (type.contains("end") || type.contains("result") || type.contains("complete")) { tool = nil }
        if let current = payload["current_tool"] as? String { tool = current.nonEmptyTrimmed }
        if type.contains("approval") && ["resolved", "response", "decision", "granted", "denied"].contains(where: { type.contains($0) }) {
            let id = payload["request_id"] as? String
            if id == nil || id == prompt?.id { prompt = nil; status = .working }
            return
        }
        let approval = approval(in: payload)
            ?? (type.contains("approval") && !type.contains("resolved") ? payload : nil)
        guard let approval,
              let id = approval["request_id"] as? String ?? approval["id"] as? String,
              !id.isEmpty else { return }
        // A status envelope may contain less context than the preceding SSE request.
        var context = prompt?.id == id ? approvalContext : []
        for key in ["title", "description", "message", "reason"] {
            if let text = approval[key] as? String, !text.isEmpty, !context.contains(text) { context.append(text) }
        }
        if let command = approval["command"] as? String, !command.isEmpty {
            let detail = "Command: " + command
            if !context.contains(detail) { context.append(detail) }
        }
        approvalContext = context
        let title = context.isEmpty ? "Hermes requests approval (no command or reason supplied)." : context.joined(separator: "\n")
        let p = HermesApprovalPrompt(id: id, title: title)
        let changed = prompt?.id != id || prompt?.title != title
        prompt = p; status = .waiting; notice = nil
        if changed { onEvent?(.needsInput(p)) }
    }

    private func approval(in payload: [String: Any]) -> [String: Any]? {
        payload["pending_approval"] as? [String: Any]
            ?? payload["approval_request"] as? [String: Any]
            ?? payload["approval"] as? [String: Any]
            ?? (payload["pending_approvals"] as? [[String: Any]])?.first
    }

    @discardableResult
    private func recoverHistory(reply: Bool) async throws -> String? {
        guard journal.sessionReady else { return nil }
        let history = try await api.history(journal.sessionID)
        var next = journal
        if history.sessionID != next.sessionID {
            next.historyPrefix = next.messages
            next.historyKeys = []
            next.sessionID = history.sessionID
        }
        let oldMessages = next.messages.dropFirst(next.historyPrefix?.count ?? 0)
        let oldByKey = Dictionary(zip(next.historyKeys, oldMessages), uniquingKeysWith: { first, _ in first })
        var previousKeys = Set(next.historyKeys)
        var recovered: [ChatMessage] = []
        var keys: [String] = []

        struct PendingEntry {
            var key: String
            var message: ChatMessage
        }

        var turnTools: [PendingEntry] = []
        var lastAssistant: (key: String, legacyKey: String, text: String, timestamp: Date?)?

        func resolveOld(key: String, legacyKey: String?) -> ChatMessage? {
            let old = oldByKey[key] ?? legacyKey.flatMap { oldByKey[$0] }
            if old != nil { previousKeys.insert(key) }
            return old
        }

        func demoteLastAssistant() {
            guard let earlier = lastAssistant else { return }
            lastAssistant = nil
            let old = resolveOld(key: earlier.key, legacyKey: earlier.legacyKey)
            let time = earlier.timestamp ?? old?.timestamp ?? .now
            turnTools.append(PendingEntry(
                key: earlier.key,
                message: ChatMessage(id: old?.id ?? UUID().uuidString, role: .assistant, text: earlier.text, timestamp: time, stopReason: "toolUse")
            ))
        }

        func applyToolResult(_ res: (callID: String?, name: String?, output: String, isError: Bool),
                             key: String, timestamp: Date?) {
            let status: ToolStatus = res.isError ? .failed : .succeeded
            if let callID = res.callID {
                for i in turnTools.indices.reversed() {
                    if let j = turnTools[i].message.tools.lastIndex(where: { $0.id == callID }) {
                        turnTools[i].message.tools[j].result = res.output
                        turnTools[i].message.tools[j].status = status
                        turnTools[i].message.tools[j].isError = res.isError
                        return
                    }
                }
            }
            if let name = res.name {
                for i in turnTools.indices {
                    if let j = turnTools[i].message.tools.firstIndex(where: { $0.status == .pending && $0.name == name }) {
                        turnTools[i].message.tools[j].result = res.output
                        turnTools[i].message.tools[j].status = status
                        turnTools[i].message.tools[j].isError = res.isError
                        return
                    }
                }
            }
            for i in turnTools.indices {
                if let j = turnTools[i].message.tools.firstIndex(where: { $0.status == .pending }) {
                    turnTools[i].message.tools[j].result = res.output
                    turnTools[i].message.tools[j].status = status
                    turnTools[i].message.tools[j].isError = res.isError
                    return
                }
            }
            let old = resolveOld(key: key, legacyKey: nil)
            let time = timestamp ?? old?.timestamp ?? .now
            let tool = ToolDisplay(
                id: res.callID ?? "\(key):result",
                name: res.name ?? "tool",
                arguments: "",
                result: res.output,
                status: status,
                isError: res.isError
            )
            turnTools.append(PendingEntry(
                key: key,
                message: ChatMessage(id: old?.id ?? UUID().uuidString, role: .assistant, text: "", tools: [tool], timestamp: time, stopReason: "toolUse")
            ))
        }

        func flushTurn() {
            if lastAssistant != nil {
                for i in turnTools.indices {
                    for j in turnTools[i].message.tools.indices where turnTools[i].message.tools[j].status == .pending {
                        turnTools[i].message.tools[j].status = .succeeded
                    }
                }
            }
            for entry in turnTools {
                recovered.append(entry.message)
                keys.append(entry.key)
            }
            if let final = lastAssistant {
                let old = resolveOld(key: final.key, legacyKey: final.legacyKey)
                let time = final.timestamp ?? old?.timestamp ?? .now
                recovered.append(ChatMessage(id: old?.id ?? UUID().uuidString, role: .assistant, text: final.text, timestamp: time, stopReason: "stop"))
                keys.append(final.key)
            }
            turnTools.removeAll()
            lastAssistant = nil
        }

        for (index, row) in history.rows.enumerated() {
            let role = row["role"] as? String ?? ""
            guard let key = HermesJSON.messageID(row["id"]) else { continue }
            let rowTimestamp = Self.timestamp(row["timestamp"] ?? row["created_at"])
            if role == "user" {
                flushTurn()
                let text = HermesJSON.text(row["content"] ?? row["text"])
                guard !text.isEmpty else { continue }
                // Migrate earlier caches that used a content/index fallback for integer IDs.
                let legacyKey = "\(index):\(role):\(text)"
                let old = resolveOld(key: key, legacyKey: legacyKey)
                let time = rowTimestamp ?? old?.timestamp ?? .now
                recovered.append(ChatMessage(id: old?.id ?? UUID().uuidString, role: .user, text: text, timestamp: time))
                keys.append(key)
            } else if role == "assistant" {
                let calls = HermesJSON.toolCalls(in: row, rowKey: key)
                let hasFunction = row["function_call"] != nil && !(row["function_call"] is NSNull)
                let isToolStep = !calls.isEmpty || hasFunction || row["finish_reason"] as? String == "tool_calls"
                let text = HermesJSON.text(row["content"] ?? row["text"])
                if isToolStep {
                    demoteLastAssistant()
                    if !calls.isEmpty || !text.isEmpty {
                        let old = resolveOld(key: key, legacyKey: nil)
                        let time = rowTimestamp ?? old?.timestamp ?? .now
                        turnTools.append(PendingEntry(
                            key: key,
                            message: ChatMessage(id: old?.id ?? UUID().uuidString, role: .assistant, text: text, tools: calls, timestamp: time, stopReason: "toolUse")
                        ))
                    }
                } else if !text.isEmpty {
                    lastAssistant = (key, "\(index):\(role):\(text)", text, rowTimestamp)
                }
            } else if role == "tool" || role == "function" {
                demoteLastAssistant()
                applyToolResult(HermesJSON.toolResult(in: row), key: key, timestamp: rowTimestamp)
            }
        }
        flushTurn()

        // Never erase the offline cache when a fresh endpoint returns an unexpectedly empty history.
        let succeeded = ["completed", "complete", "succeeded", "success", "done"].contains(journal.terminalStatus ?? "")
        if recovered.isEmpty && !journal.messages.isEmpty {
            if reply && succeeded { throw HermesError.message("Hermes final history is not available yet; the completed run is retained for recovery.") }
            return nil
        }
        if reply, succeeded,
           recovered.last.map(Self.isFinalAssistantReply) != true {
            throw HermesError.message("Hermes final reply has not appeared in history yet. The run ID is retained for recovery.")
        }
        var prefix = next.historyPrefix ?? []
        var overlap = 0
        if next.historyKeys.isEmpty && !prefix.isEmpty {
            // Rotated sessions can carry a suffix of the old transcript. Keep it once.
            for count in stride(from: min(prefix.count, recovered.count), through: 1, by: -1) {
                if zip(prefix.suffix(count), recovered.prefix(count)).allSatisfy({
                    $0.role == $1.role && $0.text == $1.text && $0.tools.map(\.id) == $1.tools.map(\.id)
                }) {
                    overlap = count
                    prefix.removeLast(count)
                    break
                }
            }
        }
        let newReply = reply
            ? Array(zip(keys, recovered)).dropFirst(overlap)
                .last(where: { !previousKeys.contains($0.0) && Self.isFinalAssistantReply($0.1) })?.1.text
            : nil
        if reply && succeeded && newReply == nil && journal.recoveredRunID != journal.runID {
            throw HermesError.message("Hermes has completed, but its new reply is not in history yet. Recovery will retry without resending the run.")
        }
        if reply { next.recoveredRunID = next.runID }
        next.historyPrefix = prefix.isEmpty ? nil : prefix
        next.messages = prefix + recovered
        next.historyKeys = keys
        try Task.checkCancellation()
        let unchanged = !reply
            && next.sessionID == journal.sessionID
            && next.historyKeys == journal.historyKeys
            && next.messages == journal.messages
            && next.historyPrefix == journal.historyPrefix
        guard !unchanged else { return newReply }
        try persist(next)
        onEvent?(.history(journal.messages, reply: newReply))
        return newReply
    }

    private func rotateSession(to id: String) {
        guard !id.isEmpty, id != journal.sessionID else { return }
        journal.historyPrefix = journal.messages
        journal.historyKeys = []
        journal.sessionID = id
    }

    private static func isFinalAssistantReply(_ message: ChatMessage) -> Bool {
        message.role == .assistant && message.stopReason != "toolUse" && !message.text.isEmpty
    }

    private static let isoFormatter = ISO8601DateFormatter()
    private static let isoFractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter
    }()

    private static func timestamp(_ value: Any?) -> Date? {
        if let string = value as? String {
            if let date = isoFormatter.date(from: string) { return date }
            return isoFractionalFormatter.date(from: string)
        }
        if let seconds = value as? Double { return Date(timeIntervalSince1970: seconds > 10_000_000_000 ? seconds / 1000 : seconds) }
        return nil
    }
}
