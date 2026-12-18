import Foundation

extension SessionController {
    func clearStreamingAccumulator() {
        streamingAccumulator = nil
        streamingAccumulatorNeedsSnapshot = false
    }

    func resetStreamingState() {
        // Show what the reveal had not reached yet, including any paragraph
        // held back, so stopping never drops received text.
        materializeStreamingAccumulatorSnapshot(complete: true)
        if var target = streamingTargetMessage,
           let index = messages.firstIndex(where: { $0.id == target.id }) {
            target.isStreaming = false
            target.tools = mergeTools(existing: messages[index].tools, incoming: target.tools)
            messages[index] = target
            streamingFrameToken += 1
        }
        streamingRevealGeneration += 1
        streamingRevealScheduled = false
        if let id = streamingMessageID,
           let index = messages.firstIndex(where: { $0.id == id }),
           messages[index].isStreaming {
            messages[index].isStreaming = false
            streamingFrameToken += 1
        }
        streamingMessageID = nil
        streamingTargetMessage = nil
        clearStreamingAccumulator()
    }

    func ensureStreamingMessageExists(id: String) {
        if !messages.contains(where: { $0.id == id }) {
            messages.append(ChatMessage(id: id, role: .assistant, isStreaming: true))
            streamingFrameToken += 1
        }
    }

    func setStreamingTarget(_ target: ChatMessage, authoritativeTools: Bool = false) {
        updateStreamingTarget(target, authoritativeTools: authoritativeTools)
        scheduleStreamingReveal()
    }

    private func updateStreamingTarget(_ target: ChatMessage, authoritativeTools: Bool = false) {
        var merged = target
        if let current = messages.first(where: { $0.id == target.id }) {
            merged.tools = authoritativeTools
                ? reconcileToolExecution(existing: current.tools, authoritative: target.tools)
                : mergeTools(existing: current.tools, incoming: target.tools)
        }
        if let previous = streamingTargetMessage, previous.id == target.id {
            merged.tools = authoritativeTools
                ? reconcileToolExecution(existing: previous.tools, authoritative: merged.tools)
                : mergeTools(existing: previous.tools, incoming: merged.tools)
        }
        streamingTargetMessage = merged
    }

    private func materializeStreamingAccumulatorSnapshot(complete: Bool = false) {
        guard streamingAccumulatorNeedsSnapshot || complete,
              let accumulator = streamingAccumulator,
              let id = streamingMessageID else { return }
        streamingAccumulatorNeedsSnapshot = false
        updateStreamingTarget(accumulator.message(id: id, finishedParagraphsOnly: !complete))
    }

    func reconcileToolExecution(existing: [ToolDisplay], authoritative: [ToolDisplay]) -> [ToolDisplay] {
        authoritative.map { tool in
            guard let old = existing.first(where: { $0.id == tool.id }) else { return tool }
            var reconciled = tool
            if !old.result.isEmpty { reconciled.result = old.result }
            reconciled.details = old.details ?? tool.details
            if reconciled.images.isEmpty { reconciled.images = old.images }
            if old.status != .pending { reconciled.status = old.status }
            reconciled.isError = old.isError || tool.isError
            return reconciled
        }
    }

    func scheduleStreamingReveal() {
        guard !streamingRevealScheduled else { return }
        streamingRevealScheduled = true
        streamingRevealGeneration += 1
        let generation = streamingRevealGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + streamingRevealInterval) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.streamingRevealGeneration == generation else { return }
                self.streamingRevealScheduled = false
                self.runStreamingRevealFrame()
            }
        }
    }

    private func runStreamingRevealFrame() {
        materializeStreamingAccumulatorSnapshot()
        guard let target = streamingTargetMessage else { return }
        if paragraphRevealIsThrottled(toward: target) {
            // The snapshot is cumulative, so a later frame shows everything finished meanwhile.
            scheduleStreamingReveal()
            return
        }
        let complete = applyStreamingRevealFrame(toward: target)
        if complete {
            if !target.isStreaming {
                streamingTargetMessage = nil
                streamingMessageID = nil
            }
        } else {
            scheduleStreamingReveal()
        }
    }

    private func paragraphRevealIsThrottled(toward target: ChatMessage) -> Bool {
        guard Date().timeIntervalSince(lastTextRevealAt) < paragraphRevealInterval,
              let current = messages.first(where: { $0.id == target.id }) else { return false }
        return current.text != target.text || current.thinking != target.thinking
    }

    func finishStreamingReveal(immediate: Bool) {
        streamingRevealGeneration += 1
        streamingRevealScheduled = false
        materializeStreamingAccumulatorSnapshot(complete: true)
        guard let target = streamingTargetMessage else {
            if let id = streamingMessageID, let index = messages.firstIndex(where: { $0.id == id }), messages[index].isStreaming {
                messages[index].isStreaming = false
                streamingFrameToken += 1
            }
            streamingMessageID = nil
            return
        }
        var final = target
        final.isStreaming = false
        if immediate {
            applyStreamingMessage(final)
            streamingTargetMessage = nil
            streamingMessageID = nil
        } else {
            streamingTargetMessage = final
            scheduleStreamingReveal()
        }
    }

    @discardableResult
    private func applyStreamingRevealFrame(toward target: ChatMessage) -> Bool {
        ensureStreamingMessageExists(id: target.id)
        guard let index = messages.firstIndex(where: { $0.id == target.id }) else { return true }
        let current = messages[index]
        var next = current
        next.role = target.role
        next.timestamp = target.timestamp ?? current.timestamp
        next.stopReason = target.stopReason
        next.completedAt = target.completedAt ?? current.completedAt
        next.text = target.text
        next.thinking = target.thinking
        next.images = target.images
        next.tools = mergeTools(existing: current.tools, incoming: target.tools)
        let revealsText = next.text != current.text || next.thinking != current.thinking
        let complete = !revealsText
        next.isStreaming = target.isStreaming || !complete
        if revealsText { lastTextRevealAt = Date() }
        if next != current {
            messages[index] = next
            streamingFrameToken += 1
        }
        return complete
    }

    private func applyStreamingMessage(_ message: ChatMessage) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            var updated = message
            updated.tools = mergeTools(existing: messages[index].tools, incoming: message.tools)
            messages[index] = updated
        } else {
            messages.append(message)
        }
        streamingFrameToken += 1
    }

}
