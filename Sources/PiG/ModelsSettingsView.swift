import SwiftUI
import AppKit

struct ModelsSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.appTheme) private var appTheme
    @AppStorage(TitleGenerationExtensionsPreference.key) private var titleExtensions = ""
    @State private var agyExecutablePath = AntigravityExecutablePreference.path ?? ""
    @State private var detectedAgyPath = ACPPaths.detectedAntigravityExecutable.path
    @FocusState private var titleExtensionsFocused: Bool

    private let weekdays = [
        (2, "Mon"), (3, "Tue"), (4, "Wed"), (5, "Thu"),
        (6, "Fri"), (7, "Sat"), (1, "Sun")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                newSessionsSection
                antigravitySection
                sessionNamingSection
            }
            .padding(20)
        }
        .task {
            _ = await PiEnvironment.mergedAsync()
            detectedAgyPath = ACPPaths.detectedAntigravityExecutable.path
        }
    }

    private var newSessionsSection: some View {
        GlowSection("New Chats") {
            GlowRow("Default") {
                GlowSegmented(selection: $model.newSessionModelMode, options: NewSessionModelMode.allCases, label: { $0.title })
            }

            if model.newSessionModelMode == .single {
                GlowBlockRow {
                    ModelSelectionControl(
                        title: "Model",
                        selection: $model.singleSessionModelID,
                        models: model.selectableNewChatModels,
                        loadState: model.modelCatalogLoadState,
                        retry: {
                            model.reloadModelCatalog()
                            model.refreshAntigravityCatalog()
                        },
                        allowsEmptySelection: true,
                        emptyLabel: "Pi default",
                        clearLabel: "Use pi default",
                        thinking: $model.defaultThinkingLevel
                    )
                }
            } else {
                scheduleRows
            }
        }
    }

    @ViewBuilder
    private var scheduleRows: some View {
        GlowRow("Work days") {
            HStack(spacing: 4) {
                ForEach(weekdays, id: \.0) { day, name in
                    Toggle(name, isOn: weekdayBinding(day))
                        .toggleStyle(WeekdayChipToggleStyle())
                }
            }
        }

        GlowRow("Starts") {
            DatePicker("Starts", selection: minutesBinding($model.scheduledStartMinutes), displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
        GlowRow("Ends") {
            DatePicker("Ends", selection: minutesBinding($model.scheduledEndMinutes), displayedComponents: .hourAndMinute)
                .labelsHidden()
        }

        TimeZoneSelectionControl(selection: $model.scheduledTimeZoneID)

        GlowBlockRow {
            ModelSelectionControl(
                title: "Work model",
                selection: $model.scheduledWorkModelID,
                models: model.selectableNewChatModels,
                loadState: model.modelCatalogLoadState,
                retry: {
                    model.reloadModelCatalog()
                    model.refreshAntigravityCatalog()
                },
                allowsEmptySelection: true,
                emptyLabel: "Pi default",
                clearLabel: "Use pi default",
                thinking: $model.scheduledWorkThinkingLevel
            )
        }
        GlowBlockRow {
            ModelSelectionControl(
                title: "Off-hours model",
                selection: $model.scheduledOffHoursModelID,
                models: model.selectableNewChatModels,
                loadState: model.modelCatalogLoadState,
                retry: {
                    model.reloadModelCatalog()
                    model.refreshAntigravityCatalog()
                },
                allowsEmptySelection: true,
                emptyLabel: "Pi default",
                clearLabel: "Use pi default",
                thinking: $model.scheduledOffHoursThinkingLevel
            )
        }

        if !DefaultModelSchedule.isValid {
            GlowBlockRow {
                Label("Choose at least one work day and an end time after the start time.", systemImage: "exclamationmark.triangle.fill")
                    .font(AppFonts.ui(12))
                    .foregroundStyle(appTheme.warning)
            }
        } else {
            ScheduleStatus(models: model.selectableNewChatModels)
        }
    }

    private var antigravitySection: some View {
        GlowSection(
            "Antigravity (ACP)",
            footer: "Uses the official unmodified `agy acp` protocol server. Selecting an Antigravity model on a new chat routes that chat directly to Antigravity."
        ) {
            GlowBlockRow {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(antigravityTitle)
                            .font(AppFonts.ui(13))
                            .foregroundStyle(appTheme.text)
                        Text(antigravityStatusLine)
                            .font(AppFonts.ui(11.5))
                            .foregroundStyle(antigravityStatusColor)
                    }
                    Spacer(minLength: 8)
                    Button("Log in…") {
                        model.openAntigravityLoginInTerminal()
                    }
                    .buttonStyle(GlowButtonStyle())
                    .disabled(!ACPPaths.isAntigravityInstalled)
                    Button {
                        model.refreshAntigravityCatalog()
                    } label: {
                        if model.isDiscoveringAntigravityModels {
                            Text("Refreshing…")
                        } else {
                            Text("Refresh Models")
                        }
                    }
                    .buttonStyle(GlowButtonStyle())
                    .disabled(model.isDiscoveringAntigravityModels || !ACPPaths.isAntigravityInstalled)
                }
            }

            if !model.antigravityModes.isEmpty {
                GlowRow("Default mode", subtitle: "Approval behavior for newly started Antigravity chats.") {
                    GlowDropdown(
                        selection: $model.landingACPModeID,
                        options: model.antigravityModes.map(\.id),
                        label: { id in model.antigravityModes.first(where: { $0.id == id })?.name ?? id }
                    )
                }
            }

            GlowBlockRow {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Executable override")
                        .font(AppFonts.ui(13))
                        .foregroundStyle(appTheme.text)
                    GlowTextField(detectedAgyPathLabel, text: $agyExecutablePath, monospaced: true)
                        .onChange(of: agyExecutablePath) { _, value in
                            AntigravityExecutablePreference.path = value
                            detectedAgyPath = ACPPaths.detectedAntigravityExecutable.path
                            model.refreshAntigravityCatalog()
                        }
                }
            }

            GlowBlockRow {
                HStack(spacing: 8) {
                    agyExecutableStatus
                    Spacer()
                    Button("Choose…") { chooseAgyExecutable() }
                        .buttonStyle(GlowButtonStyle())
                    Button("Clear") { agyExecutablePath = "" }
                        .buttonStyle(GlowButtonStyle())
                        .disabled(agyExecutablePath.isEmpty)
                }
            }
        }
    }

    private var detectedAgyPathLabel: String {
        detectedAgyPath == "/usr/bin/env" ? "agy not found on PATH" : detectedAgyPath
    }

    private var antigravityTitle: String {
        if let version = model.antigravityAgentVersion, !version.isEmpty {
            return "Antigravity \(version)"
        }
        return "Antigravity"
    }

    private var antigravityStatusLine: String {
        if !ACPPaths.isAntigravityInstalled {
            return "Antigravity CLI (`agy`) not found."
        }
        if model.antigravityAuthRequired {
            return "Sign-in required. Click Log in… to run `agy acp --login`."
        }
        if model.isDiscoveringAntigravityModels {
            return "Discovering available models via ACP…"
        }
        let count = model.antigravityModels.count
        if count > 0 {
            return "\(count) model\(count == 1 ? "" : "s") available in the model picker."
        }
        return "Ready. Click Refresh Models to discover available models."
    }

    private var antigravityStatusColor: Color {
        if !ACPPaths.isAntigravityInstalled || model.antigravityAuthRequired {
            return appTheme.warning
        }
        if !model.antigravityModels.isEmpty {
            return appTheme.palette.good.color
        }
        return appTheme.muted
    }

    @ViewBuilder
    private var agyExecutableStatus: some View {
        if let path = agyExecutablePath.nonEmptyTrimmed {
            if FileManager.default.isExecutableFile(atPath: (path as NSString).expandingTildeInPath) {
                Label("Executable found", systemImage: "checkmark.circle")
                    .font(AppFonts.ui(12))
                    .foregroundStyle(appTheme.muted)
            } else {
                Label("Not found or not executable", systemImage: "exclamationmark.triangle.fill")
                    .font(AppFonts.ui(12))
                    .foregroundStyle(appTheme.warning)
            }
        } else if detectedAgyPath != "/usr/bin/env" {
            Label("Using auto-detected agy", systemImage: "magnifyingglass")
                .font(AppFonts.ui(12))
                .foregroundStyle(appTheme.muted)
        } else {
            Label("agy not detected", systemImage: "exclamationmark.triangle.fill")
                .font(AppFonts.ui(12))
                .foregroundStyle(appTheme.warning)
        }
    }

    private func chooseAgyExecutable() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = true
        panel.showsHiddenFiles = true
        let current = agyExecutablePath.nonEmptyTrimmed.map { ($0 as NSString).expandingTildeInPath }
            ?? (detectedAgyPath == "/usr/bin/env" ? "/usr/local/bin" : detectedAgyPath)
        panel.directoryURL = URL(fileURLWithPath: current).deletingLastPathComponent()
        panel.prompt = "Choose"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                agyExecutablePath = url.path
            }
        }
    }

    private var sessionNamingSection: some View {
        GlowSection("Chat Naming") {
            GlowBlockRow {
                Toggle(isOn: $model.automaticSessionNamingEnabled) {
                    Text("Automatically name new chats")
                        .font(AppFonts.ui(13))
                        .foregroundStyle(appTheme.text)
                }
                .toggleStyle(.glow)
            }

            Group {
                GlowRow("Naming model") {
                    GlowDropdown(selection: $model.sessionNamingModelMode, options: SessionNamingModelMode.allCases, label: { $0.title })
                }

                if model.sessionNamingModelMode == .specific {
                    GlowBlockRow {
                        ModelSelectionControl(
                            title: "Specific model",
                            selection: $model.sessionNamingModelID,
                            models: model.sessionNamingModels,
                            loadState: model.modelCatalogLoadState,
                            retry: model.reloadModelCatalog
                        )
                    }
                }

                GlowBlockRow { titleExtensionsEditor }
            }
            .disabled(!model.automaticSessionNamingEnabled)
            .opacity(model.automaticSessionNamingEnabled ? 1 : 0.55)
        }
    }

    private var titleExtensionsEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Extensions for title generation")
                .font(AppFonts.ui(13))
                .foregroundStyle(appTheme.text)
            TextEditor(text: $titleExtensions)
                .font(AppFonts.code(12))
                .foregroundStyle(appTheme.text)
                .scrollContentBackground(.hidden)
                .focused($titleExtensionsFocused)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .frame(height: 72)
                .glowField(focused: titleExtensionsFocused)
            Text("One path per line. Loaded into the pi process that generates titles.")
                .font(AppFonts.ui(11.5))
                .foregroundStyle(appTheme.muted)
            ForEach(missingTitleExtensionPaths, id: \.self) { path in
                Label("Not found, will be skipped: \(path)", systemImage: "exclamationmark.triangle.fill")
                    .font(AppFonts.ui(11.5))
                    .foregroundStyle(appTheme.warning)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private var missingTitleExtensionPaths: [String] {
        titleExtensions
            .components(separatedBy: .newlines)
            .compactMap(\.nonEmptyTrimmed)
            .filter { !FileManager.default.fileExists(atPath: ($0 as NSString).expandingTildeInPath) }
    }

    private func weekdayBinding(_ day: Int) -> Binding<Bool> {
        Binding {
            model.scheduledWorkWeekdays.contains(day)
        } set: { isOn in
            if isOn { model.scheduledWorkWeekdays.insert(day) }
            else { model.scheduledWorkWeekdays.remove(day) }
        }
    }

    private func minutesBinding(_ source: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: source.wrappedValue / 60, minute: source.wrappedValue % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            source.wrappedValue = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        }
    }
}

/// Small on/off chip for the work-day row.
private struct WeekdayChipToggleStyle: ToggleStyle {
    @Environment(\.appTheme) private var appTheme

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Button { configuration.isOn.toggle() } label: {
            configuration.label
                .font(AppFonts.ui(11.5, weight: configuration.isOn ? .semibold : .regular))
                .foregroundStyle(configuration.isOn ? appTheme.text : appTheme.muted)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(shape.fill(configuration.isOn ? appTheme.brass.opacity(0.18) : appTheme.panel))
                .overlay(shape.stroke(configuration.isOn ? appTheme.brass.opacity(0.55) : appTheme.line, lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// Trigger chrome shared by the time zone and model pickers, matching `GlowDropdown`.
private struct GlowPickerTrigger<Content: View>: View {
    @Environment(\.appTheme) private var appTheme
    let open: Bool
    let label: Content
    @State private var hovering = false

    init(open: Bool, @ViewBuilder label: () -> Content) {
        self.open = open
        self.label = label()
    }

    var body: some View {
        HStack(spacing: 6) {
            label
            Image(systemName: "chevron.down")
                .font(AppFonts.ui(8.5, weight: .bold))
                .foregroundStyle(appTheme.muted)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(hovering || open ? appTheme.panel2 : appTheme.panel)
        )
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(appTheme.line, lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

private struct TimeZoneSelectionControl: View {
    @Environment(\.appTheme) private var appTheme
    @Binding var selection: String
    @State private var isPresented = false
    @State private var query = ""

    private var filteredIdentifiers: [String] {
        guard let needle = query.nonEmptyTrimmed?.lowercased() else {
            return TimeZone.knownTimeZoneIdentifiers
        }
        return TimeZone.knownTimeZoneIdentifiers.filter { $0.lowercased().contains(needle) }
    }

    private var selectionLabel: String {
        selection == DefaultModelSchedule.systemTimeZoneID
            ? "System (\(TimeZone.autoupdatingCurrent.identifier))"
            : selection
    }

    var body: some View {
        GlowRow("Time zone") {
            Button {
                isPresented.toggle()
            } label: {
                GlowPickerTrigger(open: isPresented) {
                    Text(selectionLabel)
                        .font(AppFonts.ui(12))
                        .foregroundStyle(appTheme.text)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isPresented, arrowEdge: .trailing) {
                popoverContent
            }
        }
    }

    private var popoverContent: some View {
        VStack(spacing: 0) {
            GlowTextField("Search time zones", text: $query)
                .padding(10)
            Rectangle().fill(appTheme.line).frame(height: 1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    timeZoneRow(
                        title: "System (\(TimeZone.autoupdatingCurrent.identifier))",
                        identifier: DefaultModelSchedule.systemTimeZoneID
                    )
                    PopoverMenuDivider()
                    ForEach(filteredIdentifiers, id: \.self) { identifier in
                        timeZoneRow(title: identifier, identifier: identifier)
                    }
                }
                .padding(.vertical, 5)
            }
        }
        .frame(width: 340, height: 390)
        .glowPresentationBackground()
        .environment(\.appTheme, appTheme)
    }

    private func timeZoneRow(title: String, identifier: String) -> some View {
        PopoverPickerRow(title: title, isSelected: selection == identifier) {
            selection = identifier
            isPresented = false
        }
    }
}

private struct ScheduleStatus: View {
    @Environment(\.appTheme) private var appTheme
    @ObservedObject private var occlusion = AppOcclusion.shared
    let models: [ModelInfo]

    var body: some View {
        if occlusion.isVisible {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                row(at: context.date)
            }
        } else {
            row(at: Date())
        }
    }

    private func row(at date: Date) -> some View {
        let activeID = DefaultModelSchedule.effectiveModelID(at: date) ?? "Not selected"
        let activeName = models.first(where: { $0.id == activeID })?.displayName ?? activeID
        let activeThinking = DefaultModelSchedule.effectiveThinkingLevel(at: date).capitalized
        return GlowRow("Active for new chats") {
            Text("\(activeName) · \(activeThinking)")
                .font(AppFonts.ui(12.5))
                .foregroundStyle(appTheme.secondaryText)
                .lineLimit(1)
        }
    }
}

/// Model picker row: title on the left, a themed trigger that opens a searchable popover.
/// Draws no row chrome of its own; wrap it in a `GlowBlockRow` inside a `GlowSection`.
struct ModelSelectionControl: View {
    @Environment(\.appTheme) private var appTheme
    @EnvironmentObject private var appModel: AppModel
    let title: String
    @Binding var selection: String
    let models: [ModelInfo]
    let loadState: ModelCatalogLoadState
    let retry: () -> Void
    var allowsEmptySelection = false
    var emptyLabel = "None"
    var clearLabel = "Clear"
    var thinking: Binding<String>? = nil

    @State private var isPresented = false
    @State private var query = ""

    private var selectedModel: ModelInfo? { models.first { $0.id == selection } }
    private var filteredModels: [ModelInfo] {
        guard let needle = query.nonEmptyTrimmed?.lowercased() else { return models }
        return models.filter {
            [$0.name, $0.modelId, $0.provider, $0.id].contains { $0.lowercased().contains(needle) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(title)
                    .font(AppFonts.ui(13))
                    .foregroundStyle(appTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                trigger
                if let thinking {
                    GlowDropdown(selection: thinking, options: SessionController.thinkingLevels, label: { $0.capitalized })
                        .frame(width: 96, alignment: .trailing)
                }
            }

            if selection.isEmpty && !allowsEmptySelection {
                Label("Choose a model.", systemImage: "exclamationmark.triangle.fill")
                    .font(AppFonts.ui(11.5))
                    .foregroundStyle(appTheme.warning)
            } else if !selection.isEmpty && selectedModel == nil && loadState != .loading {
                Label("Saved model is unavailable. It will not be replaced automatically.", systemImage: "exclamationmark.triangle.fill")
                    .font(AppFonts.ui(11.5))
                    .foregroundStyle(appTheme.warning)
            }
        }
    }

    private var trigger: some View {
        Button {
            isPresented.toggle()
        } label: {
            GlowPickerTrigger(open: isPresented) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(selectedModel?.name ?? (selection.isEmpty ? (allowsEmptySelection ? emptyLabel : "Choose model") : selection))
                        .font(AppFonts.ui(12))
                        .foregroundStyle(appTheme.text)
                        .lineLimit(1)
                    if let selectedModel {
                        Text("\(providerDisplayLabel(selectedModel.provider))/\(selectedModel.modelId)")
                            .font(AppFonts.ui(10.5))
                            .foregroundStyle(appTheme.muted)
                            .lineLimit(1)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            pickerContent
        }
    }

    private func providerDisplayLabel(_ provider: String) -> String {
        provider == ACPProvider.antigravity ? ACPProvider.antigravityDisplayName : provider
    }

    private var pickerContent: some View {
        VStack(spacing: 0) {
            GlowTextField("Search models", text: $query)
                .padding(10)

            divider

            if allowsEmptySelection && !selection.isEmpty {
                Button(clearLabel) {
                    selection = ""
                    isPresented = false
                }
                .buttonStyle(GlowButtonStyle())
                .padding(10)
                divider
            }

            if !models.isEmpty {
                if case .failed(let message) = loadState {
                    VStack(spacing: 6) {
                        Text("Model list may be incomplete. \(message)")
                            .font(AppFonts.ui(11.5))
                            .foregroundStyle(appTheme.muted)
                        Button("Retry", action: retry)
                            .buttonStyle(GlowButtonStyle())
                    }
                    .padding(10)
                } else if loadState == .loading {
                    SignalMarchLoadingLabel(text: "Refreshing models…")
                        .padding(10)
                }
            }

            modelList
        }
        .frame(width: 390, height: 410)
        .glowPresentationBackground()
        .environment(\.appTheme, appTheme)
    }

    private var divider: some View {
        Rectangle().fill(appTheme.line).frame(height: 1)
    }

    @ViewBuilder
    private var modelList: some View {
        switch loadState {
        case .loading where models.isEmpty:
            SignalMarchLoadingLabel(text: "Loading models…")
                .frame(maxWidth: .infinity, minHeight: 120)
        case .failed(let message) where models.isEmpty:
            VStack(spacing: 8) {
                Text(message)
                    .font(AppFonts.ui(12.5))
                    .foregroundStyle(appTheme.muted)
                    .multilineTextAlignment(.center)
                Button("Retry", action: retry)
                    .buttonStyle(GlowButtonStyle())
            }
            .padding()
            .frame(maxWidth: .infinity, minHeight: 120)
        default:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let byID = Dictionary(uniqueKeysWithValues: filteredModels.map { ($0.id, $0) })
                    let pinned = appModel.pinnedModelIDs.compactMap { byID[$0] }
                    if !pinned.isEmpty {
                        groupHeader("Pinned")
                        ForEach(pinned) { model in modelRow(model) }
                    }
                    ForEach(Dictionary(grouping: filteredModels.filter { !appModel.isModelPinned($0.id) }, by: \.provider).keys.sorted(), id: \.self) { provider in
                        groupHeader(providerDisplayLabel(provider))
                        ForEach(filteredModels.filter { $0.provider == provider && !appModel.isModelPinned($0.id) }) { model in
                            modelRow(model)
                        }
                    }
                    if filteredModels.isEmpty {
                        Text("No matching models")
                            .font(AppFonts.ui(12.5))
                            .foregroundStyle(appTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                }
                .padding(.vertical, 5)
            }
        }
    }

    private func groupHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(AppFonts.ui(10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(appTheme.muted)
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 3)
    }

    private func modelRow(_ model: ModelInfo) -> some View {
        let pinned = appModel.isModelPinned(model.id)
        return SettingsModelPickerRow(
            model: model,
            isSelected: selection == model.id,
            isPinned: pinned,
            shortcut: pinned ? appModel.favoriteShortcutLabel(for: model.id) : nil,
            select: {
                selection = model.id
                isPresented = false
            },
            togglePin: {
                appModel.togglePinnedModel(model.id)
            }
        )
    }
}

/// One row in the model picker popover: checkmark, name and id, and a pin star.
private struct SettingsModelPickerRow: View {
    @Environment(\.appTheme) private var appTheme
    let model: ModelInfo
    let isSelected: Bool
    let isPinned: Bool
    var shortcut: String? = nil
    let select: () -> Void
    let togglePin: () -> Void
    @State private var hovering = false

    private var providerLabel: String {
        model.provider == ACPProvider.antigravity ? ACPProvider.antigravityDisplayName : model.provider
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: select) {
                HStack {
                    Image(systemName: "checkmark")
                        .font(AppFonts.ui(10, weight: .bold))
                        .foregroundStyle(appTheme.brass)
                        .opacity(isSelected ? 1 : 0)
                        .frame(width: 14)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.name)
                            .font(AppFonts.ui(12.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(appTheme.text)
                        Text("\(providerLabel)/\(model.modelId)")
                            .font(AppFonts.ui(11))
                            .foregroundStyle(appTheme.muted)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let shortcut {
                Text(shortcut)
                    .font(AppFonts.ui(11))
                    .monospacedDigit()
                    .foregroundStyle(appTheme.muted)
            }

            Button(action: togglePin) {
                Image(systemName: isPinned ? "star.fill" : "star")
                    .foregroundStyle(isPinned ? appTheme.brass : appTheme.muted)
            }
            .buttonStyle(.plain)
            .help(isPinned ? "Unpin" : "Pin to top")
            .accessibilityLabel(isPinned ? "Unpin \(model.name)" : "Pin \(model.name)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(hovering ? appTheme.brass.opacity(0.12) : Color.clear)
        .onHover { hovering = $0 }
    }
}
