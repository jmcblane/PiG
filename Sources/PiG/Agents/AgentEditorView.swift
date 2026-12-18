import SwiftUI
import AppKit

struct AgentEditorView: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var model: AppModel
    let isNew: Bool
    @State private var agent: Agent
    @State private var skillCatalog: [SkillOption] = []
    @State private var extensionCatalog: [PiResourceItem] = []
    @State private var extensionCatalogState: CatalogState = .loading
    @State private var stashedCustomExtensions: [String] = []

    private struct SkillOption: Identifiable, Hashable {
        var id: String { path }
        let name: String
        let path: String
    }

    private enum CatalogState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    init(request: AgentEditorRequest) {
        _agent = State(initialValue: request.agent)
        _stashedCustomExtensions = State(initialValue: request.agent.extensions ?? [])
        isNew = request.isNew
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            hairline
            ScrollView {
                sections
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
            }
            hairline
            footer
        }
        .frame(width: 580, height: 700)
        .background(GlowPanelFill())
        .glowPresentationBackground()
        .task {
            skillCatalog = Self.scanSkills()
            await loadExtensionCatalog()
        }
    }

    private var sections: some View {
        VStack(spacing: 18) {
            personaSection
            iconSection
            piWorkspaceSection
            skillsSection
            extensionsSection
        }
        .font(AppFonts.ui(13))
        .foregroundStyle(appTheme.text)
    }

    private var hairline: some View {
        Rectangle()
            .fill(appTheme.line.opacity(0.6))
            .frame(height: 1)
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(spacing: 12) {
            AgentAvatar(icon: agent.icon, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFonts.heading(18, weight: .semibold))
                    .foregroundStyle(appTheme.text)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var title: String {
        if isNew { return "New Agent" }
        return "Edit \(agent.name.nonEmptyTrimmed ?? "Agent")"
    }

    private var footer: some View {
        HStack {
            if let problem = validationProblem {
                Text(problem)
                    .font(AppFonts.ui(12))
                    .foregroundStyle(appTheme.muted)
            }
            Spacer()
            Button("Cancel") { model.agentEditorRequest = nil }
                .buttonStyle(GlowButtonStyle(kind: .secondary))
                .keyboardShortcut(.cancelAction)
            Button(isNew ? "Create Agent" : "Save") { save() }
                .buttonStyle(GlowButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(validationProblem != nil)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var validationProblem: String? {
        if agent.name.nonEmptyTrimmed == nil { return "Enter a name." }
        return nil
    }

    private func save() {
        var saved = agent
        saved.name = agent.name.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.role = agent.role.trimmingCharacters(in: .whitespacesAndNewlines)
        model.saveAgent(saved)
        model.agentEditorRequest = nil
    }

    // MARK: Persona and look

    private var personaSection: some View {
        GlowSection("Persona", footer: "Name, role, skills, and extensions take effect on the agent’s next /reload or /new.") {
            GlowRow("Name") {
                GlowTextField("Name", text: $agent.name)
                    .frame(width: 320)
            }
            GlowRow("Role") {
                GlowTextField("e.g. Code reviewer", text: $agent.role)
                    .frame(width: 320)
            }
        }
    }

    private var iconSection: some View {
        GlowSection("Mascot") {
            GlowBlockRow {
                HStack(spacing: 12) {
                    AgentAvatar(icon: agent.icon, size: 40)
                    HStack(spacing: 5) {
                        ForEach(AgentIcon.colors, id: \.self) { hex in
                            let selected = agent.icon.color.lowercased() == hex.lowercased()
                            Button {
                                agent.icon.color = hex
                            } label: {
                                Circle()
                                    .fill(Color(hexString: hex))
                                    .frame(width: 17, height: 17)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 1))
                                    .padding(2)
                                    .overlay(Circle().strokeBorder(selected ? appTheme.brass : Color.clear, lineWidth: 2))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Color \(hex)")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    Spacer(minLength: 8)
                    Button {
                        agent.icon = .random()
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .buttonStyle(GlowButtonStyle(kind: .secondary))
                }
            }
            GlowBlockRow {
                let tint = Color(hexString: agent.icon.color)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(AgentMascot.allCases) { mascot in
                        let selected = agent.icon.mascot == mascot
                        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                        Button {
                            agent.icon.mascot = mascot
                        } label: {
                            VStack(spacing: 4) {
                                AgentAvatar(icon: AgentIcon(mascot: mascot, color: agent.icon.color), size: 30)
                                Text(mascot.label)
                                    .font(AppFonts.ui(10.5, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? appTheme.text : appTheme.muted)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(shape.fill(selected ? tint.opacity(0.16) : appTheme.panel2.opacity(0.55)))
                            .overlay(shape.strokeBorder(selected ? tint.opacity(0.65) : appTheme.line.opacity(0.55), lineWidth: 1))
                            .contentShape(shape)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(mascot.label)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: Pi

    private var piWorkspaceSection: some View {
        GlowSection("Workspace") {
            GlowRow("Folder") {
                HStack(spacing: 8) {
                    Text(agent.projectPath?.abbreviatingHomeDirectory() ?? "Quick Chats (saved chats)")
                        .font(AppFonts.ui(12.5))
                        .foregroundStyle(agent.projectPath == nil ? appTheme.muted : appTheme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(agent.projectPath ?? agent.workingDirectory)
                    Button("Choose…", action: chooseFolder)
                        .buttonStyle(GlowButtonStyle(kind: .secondary))
                    if agent.projectPath != nil {
                        Button("Clear") { agent.projectPath = nil }
                            .buttonStyle(GlowButtonStyle(kind: .secondary))
                            .help("Use PiG’s Quick Chats folder (chats are saved)")
                    }
                }
            }
            GlowBlockRow {
                ModelSelectionControl(
                    title: "Default model",
                    selection: Binding(
                        get: { agent.modelID ?? "" },
                        set: { agent.modelID = $0.nonEmptyTrimmed }
                    ),
                    models: model.sessionNamingModels,
                    loadState: model.modelCatalogLoadState,
                    retry: model.reloadModelCatalog,
                    allowsEmptySelection: true,
                    emptyLabel: "PiG default",
                    clearLabel: "Use PiG default"
                )
            }
            GlowRow("Thinking") {
                GlowDropdown(
                    selection: $agent.thinking,
                    options: [String?.none] + SessionController.thinkingLevels.map { String?.some($0) },
                    label: { $0 ?? "PiG default" }
                )
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose the folder \(agent.name.nonEmptyTrimmed ?? "this agent") works in."
        if let path = agent.projectPath { panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true) }
        if panel.runModal() == .OK, let url = panel.url {
            agent.projectPath = url.standardizedFileURL.path
        }
    }

    private var skillsSection: some View {
        GlowSection("Skills", footer: "Checked skills are appended to the agent’s system prompt.") {
            let catalogPaths = Set(skillCatalog.map(\.path))
            let missing = agent.skills.filter { !catalogPaths.contains($0) }
            if skillCatalog.isEmpty && missing.isEmpty {
                GlowBlockRow {
                    Text("No skills found in \(PiPaths.agentDir.appendingPathComponent("skills").path.abbreviatingHomeDirectory()).")
                        .foregroundStyle(appTheme.muted)
                }
            }
            ForEach(skillCatalog) { skill in
                GlowBlockRow {
                    Toggle(isOn: membership(skill.path, in: $agent.skills)) {
                        Text(skill.name)
                    }
                    .toggleStyle(.glow)
                    .help(skill.path)
                }
            }
            ForEach(missing, id: \.self) { path in
                GlowBlockRow {
                    missingEntry(path, detail: "SKILL.md not found") {
                        agent.skills.removeAll { $0 == path }
                    }
                }
            }
        }
    }

    private var extensionsSection: some View {
        GlowSection("Extensions", footer: agent.extensions == nil
                    ? "Loads the same extensions as your other pi chats."
                    : "Launches with --no-extensions and loads only the checked extensions.") {
            GlowRow("Extensions") {
                GlowSegmented(
                    selection: customExtensionsBinding,
                    options: [false, true],
                    label: { $0 ? "Custom: only these" : "pi defaults" }
                )
            }
            if agent.extensions != nil {
                extensionCatalogStatus
                ForEach(extensionCatalog) { item in
                    GlowBlockRow {
                        Toggle(isOn: membership(item.path, in: customExtensionsList)) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.displayName)
                                if !item.groupLabel.isEmpty {
                                    Text(item.groupLabel)
                                        .font(AppFonts.ui(11))
                                        .foregroundStyle(appTheme.muted)
                                }
                            }
                        }
                        .toggleStyle(.glow)
                        .help(item.path)
                    }
                }
                if extensionCatalogState != .loading {
                    let catalogPaths = Set(extensionCatalog.map(\.path))
                    ForEach((agent.extensions ?? []).filter { !catalogPaths.contains($0) }, id: \.self) { entry in
                        GlowBlockRow {
                            missingEntry(entry, detail: "Not in the extension catalog") {
                                agent.extensions?.removeAll { $0 == entry }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var extensionCatalogStatus: some View {
        switch extensionCatalogState {
        case .loading:
            GlowBlockRow {
                SignalMarchLoadingLabel(text: "Loading extensions…")
            }
        case .failed(let message):
            GlowBlockRow {
                HStack {
                    Text(message)
                        .foregroundStyle(appTheme.muted)
                        .lineLimit(2)
                    Spacer()
                    Button("Retry") { Task { await loadExtensionCatalog() } }
                        .buttonStyle(GlowButtonStyle(kind: .secondary))
                }
            }
        case .loaded:
            if extensionCatalog.isEmpty {
                GlowBlockRow {
                    Text("No extensions found.")
                        .foregroundStyle(appTheme.muted)
                }
            }
        }
    }

    private var customExtensionsBinding: Binding<Bool> {
        Binding(
            get: { agent.extensions != nil },
            set: { custom in
                if custom {
                    agent.extensions = agent.extensions ?? stashedCustomExtensions
                } else {
                    stashedCustomExtensions = agent.extensions ?? []
                    agent.extensions = nil
                }
            }
        )
    }

    private var customExtensionsList: Binding<[String]> {
        Binding(get: { agent.extensions ?? [] }, set: { agent.extensions = $0 })
    }

    private func loadExtensionCatalog() async {
        extensionCatalogState = .loading
        do {
            var seen = Set<String>()
            extensionCatalog = try await PiResourceService.list()
                .filter { $0.type == "extensions" && seen.insert($0.path).inserted }
                .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
            extensionCatalogState = .loaded
        } catch {
            extensionCatalogState = .failed(error.localizedDescription)
        }
    }

    private static func scanSkills() -> [SkillOption] {
        let root = PiPaths.agentDir.appendingPathComponent("skills", isDirectory: true)
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        return entries.compactMap { dir in
            let file = dir.appendingPathComponent("SKILL.md")
            guard fm.fileExists(atPath: file.path) else { return nil }
            return SkillOption(name: dir.lastPathComponent, path: file.standardizedFileURL.path)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func missingEntry(_ value: String, detail: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(appTheme.warning)
            VStack(alignment: .leading, spacing: 1) {
                Text(value.abbreviatingHomeDirectory())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(AppFonts.ui(11))
                    .foregroundStyle(appTheme.muted)
            }
            .help(value)
            Spacer()
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(appTheme.muted)
            .help("Remove")
            .accessibilityLabel("Remove \(value)")
        }
    }

    private func membership(_ value: String, in list: Binding<[String]>) -> Binding<Bool> {
        Binding(
            get: { list.wrappedValue.contains(value) },
            set: { isOn in
                if isOn {
                    if !list.wrappedValue.contains(value) { list.wrappedValue.append(value) }
                } else {
                    list.wrappedValue.removeAll { $0 == value }
                }
            }
        )
    }
}
