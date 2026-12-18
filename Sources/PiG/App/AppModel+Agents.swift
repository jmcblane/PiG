import Foundation
import AppKit
@preconcurrency import UserNotifications

struct AgentEditorRequest: Identifiable {
    let id = UUID()
    let agent: Agent
    let isNew: Bool
}

extension AppModel {
    /// Landing selection, or the identity of the ordinary thread being viewed.
    var selectedAgent: Agent? {
        if let controller = selectedController { return agent(for: controller) }
        return selectedAgentID.flatMap(agent(withID:))
    }

    func agent(withID id: String) -> Agent? { agents.first { $0.id == id } }

    func agent(forSessionPath path: String) -> Agent? {
        guard let id = agentSessionRecords[AgentSessionStore.standardizedPath(path)],
              let agent = agent(withID: id) else { return nil }
        return agent
    }

    func agent(for controller: SessionController) -> Agent? {
        if let id = controller.agentID { return agent(withID: id) }
        return controller.sessionPath.flatMap(agent(forSessionPath:))
    }

    func selectAgent(_ agentID: String) {
        guard let agent = agent(withID: agentID) else { return }
        prepareAgentSelection()
        selectedControllerID = nil
        selectedAgentID = agentID
        selectedProjectPath = agent.workingDirectory
        prepareLandingDraft()
        Task { [weak self] in
            let paths = self?.agentSessionRecords.filter { $0.value == agentID }.map(\.key) ?? []
            let grouped = await SessionScanner.cachedSummaries(forPaths: paths)
            guard let self else { return }
            self.agentRecentSessions[agentID] = grouped.values.flatMap { $0 }
        }
    }

    func recentSessions(forAgentID id: String, limit: Int = 5) -> [SessionSummary] {
        let sessions = sessionsByProject.values.flatMap { $0 } + archivedSessionsByProject.values.flatMap { $0 } + (agentRecentSessions[id] ?? [])
        return Array(Dictionary(sessions.filter { agentSessionRecords[AgentSessionStore.standardizedPath($0.filePath)] == id }
            .map { ($0.filePath, $0) }, uniquingKeysWith: { first, _ in first }).values
            .sorted { $0.timestamp > $1.timestamp }.prefix(limit))
    }

    /// Record only persisted files; pi can allocate a path before writing its first turn.
    func syncAgentSessionRecords() {
        var changed = false
        for controller in Array(controllers.values) + [landingDraftController].compactMap({ $0 }) {
            guard let id = controller.agentID, let path = controller.sessionPath,
                  FileManager.default.fileExists(atPath: path) else { continue }
            let key = AgentSessionStore.standardizedPath(path)
            if agentSessionRecords[key] == nil {
                agentSessionRecords[key] = id
                changed = true
            }
        }
        if changed {
            do { try AgentSessionStore.save(agentSessionRecords) }
            catch { statusLine = "Could not save agent chat records: \(error.localizedDescription)" }
        }
    }

    func requestNewAgent(fromSettings: Bool = false) {
        agentEditorInSettings = fromSettings
        agentEditorRequest = AgentEditorRequest(agent: .new(), isNew: true)
    }

    func requestEditAgent(_ agentID: String, fromSettings: Bool = false) {
        guard let agent = agent(withID: agentID) else { return }
        agentEditorInSettings = fromSettings
        agentEditorRequest = AgentEditorRequest(agent: agent, isNew: false)
    }

    func saveAgent(_ agent: Agent) {
        if let index = agents.firstIndex(where: { $0.id == agent.id }) { agents[index] = agent }
        else { agents.append(agent) }
        persistAgents()
        if selectedControllerID == nil, selectedAgentID == agent.id { selectAgent(agent.id) }
    }

    func removeAgent(_ agentID: String) {
        syncAgentSessionRecords()
        agents.removeAll { $0.id == agentID }
        if selectedAgentID == agentID { prepareAgentSelection() }
        for controller in controllers.values.filter({ $0.agentID == agentID }) {
            controller.removeAgentConfiguration()
        }
        persistAgents()
    }

    func moveAgent(_ draggedID: String, relativeTo targetID: String, after: Bool) {
        guard draggedID != targetID, let index = agents.firstIndex(where: { $0.id == draggedID }),
              agents.contains(where: { $0.id == targetID }) else { return }
        let agent = agents.remove(at: index)
        guard let target = agents.firstIndex(where: { $0.id == targetID }) else { return }
        agents.insert(agent, at: target + (after ? 1 : 0))
        persistAgents()
    }

    func clearAgentSelection() {
        selectedAgentID = nil
    }

    private func persistAgents() {
        do { try AgentStore.save(agents) }
        catch { statusLine = "Could not save agents: \(error.localizedDescription)" }
    }

    func openNotification(_ info: [AnyHashable: Any]) async {
        if let acpChatID = info["acpChatID"] as? String {
            selectACPChat(acpChatID)
        } else if let path = info["sessionPath"] as? String {
            let key = AgentSessionStore.standardizedPath(path)
            if let controller = controllers.values.first(where: { $0.sessionPath.map(AgentSessionStore.standardizedPath) == key }) {
                selectController(controller)
            } else {
                let grouped = await SessionScanner.cachedSummaries(forPaths: [path])
                if let summary = grouped.values.flatMap({ $0 }).first { selectSession(summary) }
            }
        } else if let id = info["controllerID"] as? String, let controller = controllers[id] {
            selectController(controller)
        }
    }
}
