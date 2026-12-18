import Foundation

struct AgentIcon: Codable, Hashable {
    var symbol: String
    var color: String

    static let colors = [
        "#78a9ff", "#3a86ff", "#3ddbd9", "#2a9d8f",
        "#42be65", "#8ab17d", "#ffb703", "#f4a261",
        "#e76f51", "#ef476f", "#be95ff", "#9b5de5"
    ]

    static let symbols = [
        "sparkles", "wand.and.stars", "brain.head.profile", "cpu", "atom", "bolt.fill",
        "terminal.fill", "chevron.left.forwardslash.chevron.right", "hammer.fill", "wrench.and.screwdriver.fill",
        "gearshape.fill", "ladybug.fill", "ant.fill", "testtube.2", "shippingbox.fill", "cube.fill",
        "magnifyingglass", "book.fill", "books.vertical.fill", "doc.text.fill", "pencil.and.outline",
        "text.bubble.fill", "lightbulb.fill", "graduationcap.fill",
        "shield.fill", "lock.fill", "key.fill", "network", "globe", "server.rack",
        "cylinder.split.1x2.fill", "chart.bar.fill", "waveform.path.ecg", "gauge.with.dots.needle.67percent",
        "checklist", "calendar", "clock.fill", "paperplane.fill", "megaphone.fill",
        "paintbrush.fill", "eyedropper.halffull", "camera.fill", "music.note",
        "flame.fill", "leaf.fill", "star.fill", "crown.fill", "pawprint.fill"
    ]

    static func random() -> AgentIcon {
        AgentIcon(symbol: symbols.randomElement()!, color: colors.randomElement()!)
    }
}

private struct LegacyLook: Decodable {
    let shirt: String?
}

struct Agent: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var role: String
    var icon: AgentIcon
    var projectPath: String?
    var modelID: String?
    var thinking: String?
    var skills: [String]
    var extensions: [String]?

    init(
        id: String = String(UUID().uuidString.prefix(8)).lowercased(),
        name: String,
        role: String,
        icon: AgentIcon = .random(),
        projectPath: String? = nil,
        modelID: String? = nil,
        thinking: String? = nil,
        skills: [String] = [],
        extensions: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.icon = icon
        self.projectPath = projectPath
        self.modelID = modelID
        self.thinking = thinking
        self.skills = skills
        self.extensions = extensions
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, role, icon, look, projectPath, modelID, thinking, skills, extensions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? ""
        if let decoded = try c.decodeIfPresent(AgentIcon.self, forKey: .icon) {
            icon = decoded
        } else if let legacy = try? c.decodeIfPresent(LegacyLook.self, forKey: .look),
                  let color = legacy.shirt?.nonEmptyTrimmed {
            icon = AgentIcon(symbol: "sparkles", color: color)
        } else {
            icon = .random()
        }
        projectPath = try c.decodeIfPresent(String.self, forKey: .projectPath)
        modelID = try c.decodeIfPresent(String.self, forKey: .modelID)
        thinking = try c.decodeIfPresent(String.self, forKey: .thinking)
        skills = try c.decodeIfPresent([String].self, forKey: .skills) ?? []
        extensions = try c.decodeIfPresent([String].self, forKey: .extensions)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(role, forKey: .role)
        try c.encode(icon, forKey: .icon)
        try c.encodeIfPresent(projectPath, forKey: .projectPath)
        try c.encodeIfPresent(modelID, forKey: .modelID)
        try c.encodeIfPresent(thinking, forKey: .thinking)
        try c.encode(skills, forKey: .skills)
        try c.encodeIfPresent(extensions, forKey: .extensions)
    }

    var workingDirectory: String { projectPath ?? PiPaths.quickChatsProject.path }

    var placeLabel: String {
        guard let projectPath else { return "Quick Chats" }
        return URL(fileURLWithPath: projectPath).lastPathComponent
    }

    static let names = ["Ada", "Bea", "Cal", "Dex", "Eve", "Fitz", "Gus", "Ivy", "Jax", "Kit", "Lou", "Moe", "Nia", "Oli", "Pip", "Quinn", "Rex", "Sol", "Tess", "Uma",
                        "Vic", "Wes", "Yuki", "Zed", "Mabel", "Arlo", "Hazel", "Otto", "Ruby", "Iris", "Milo", "June", "Ezra", "Nora", "Bram", "Cleo", "Elsie", "Flo"]

    static func new() -> Agent {
        Agent(name: names.randomElement()!, role: "Assistant")
    }
}

extension PiPaths {
    static let agentsFile = appSupport.appendingPathComponent("agents.json")
    static let agentSessionsFile = appSupport.appendingPathComponent("agent-sessions.json")
}

private struct StoredAgentEntry: Decodable {
    let backend: String?
    let agent: Agent?

    private enum CodingKeys: String, CodingKey { case backend }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        backend = try c.decodeIfPresent(String.self, forKey: .backend)
        agent = backend == "hermes" ? nil : try Agent(from: decoder)
    }
}

enum AgentStore {
    static func load() -> [Agent] {
        guard let data = try? Data(contentsOf: PiPaths.agentsFile) else { return [] }
        let decoder = JSONDecoder()
        do {
            return try decoder.decode([StoredAgentEntry].self, from: data).compactMap(\.agent)
        } catch {
            NSLog("PiG: could not decode agents.json: \(error)")
            return []
        }
    }

    static func save(_ agents: [Agent]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(agents)
        try FileManager.default.createDirectory(at: PiPaths.appSupport, withIntermediateDirectories: true)
        try data.write(to: PiPaths.agentsFile, options: .atomic)
    }
}
