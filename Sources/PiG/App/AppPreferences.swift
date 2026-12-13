import Foundation

extension UserDefaults {
    func bool(forKey key: String, default fallback: Bool) -> Bool {
        object(forKey: key) == nil ? fallback : bool(forKey: key)
    }

    func integer(forKey key: String, default fallback: Int) -> Int {
        object(forKey: key) == nil ? fallback : integer(forKey: key)
    }

    func string(forKey key: String, default fallback: String) -> String {
        string(forKey: key) ?? fallback
    }

    func stringArray(forKey key: String, default fallback: [String]) -> [String] {
        stringArray(forKey: key) ?? fallback
    }

    func storedEnum<Value: RawRepresentable>(forKey key: String, default fallback: Value) -> Value where Value.RawValue == String {
        string(forKey: key).flatMap(Value.init(rawValue:)) ?? fallback
    }

    func trimmedString(forKey key: String) -> String? {
        string(forKey: key)?.nonEmptyTrimmed
    }

    func setTrimmedString(_ value: String?, forKey key: String) {
        if let value = value?.nonEmptyTrimmed { set(value, forKey: key) }
        else { removeObject(forKey: key) }
    }
}

enum PiExecutablePreference {
    private static let key = "PiG.piExecutablePath"

    static var path: String? {
        get { UserDefaults.standard.trimmedString(forKey: key) }
        set { UserDefaults.standard.setTrimmedString(newValue, forKey: key) }
    }
}

enum TextSizePreference {
    static let steps: [CGFloat] = [0.85, 0.92, 1, 1.08, 1.16, 1.25, 1.35, 1.5]
    static let actualSizeStep = 2
    private static let key = "PiG.view.textSizeStep"
    private static var cachedStep = min(max(UserDefaults.standard.integer(forKey: key, default: actualSizeStep), 0), steps.count - 1)

    static var step: Int {
        get { cachedStep }
        set {
            let clamped = min(max(newValue, 0), steps.count - 1)
            cachedStep = clamped
            UserDefaults.standard.set(clamped, forKey: key)
        }
    }

    static var scale: CGFloat { steps[cachedStep] }
}

enum NotificationPreference {
    private static let key = "PiG.notificationsEnabled"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key, default: true) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

enum QuickChatsFolderPreference {
    static let key = "PiG.quickChats.folderPath"

    static var path: String? {
        UserDefaults.standard.trimmedString(forKey: key)
    }
}

enum HTMLRenderPreference {
    static let key = "PiG.htmlRender.enabled"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: key, default: true)
    }
}

enum ResponseStreamingPreference: String, CaseIterable, Identifiable {
    case live
    case paragraphs

    static let key = "PiG.responseStreaming"

    static var current: ResponseStreamingPreference {
        ResponseStreamingPreference(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .live
    }

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .live: return "Live"
        case .paragraphs: return "Finished paragraphs"
        }
    }
}

enum TitleGenerationExtensionsPreference {
    static let key = "PiG.sessionNaming.titleExtensions"

    static var paths: [String] {
        UserDefaults.standard.string(forKey: key, default: "")
            .components(separatedBy: .newlines)
            .compactMap(\.nonEmptyTrimmed)
            .map { ($0 as NSString).expandingTildeInPath }
            .filter { FileManager.default.fileExists(atPath: $0) }
    }
}

enum SessionInboxStore {
    private static let key = "PiG.sidebar.sessionInbox"
    private static func isPersistent(_ id: String) -> Bool {
        id.hasPrefix("session:") || id.hasPrefix("hermes:") || id.hasPrefix("acp:")
    }

    static var ids: [String] {
        let stored = UserDefaults.standard.stringArray(forKey: key) ?? []
        var seen = Set<String>()
        return stored
            .filter(isPersistent)
            .filter { seen.insert($0).inserted }
    }

    static func save(_ ids: [String]) {
        UserDefaults.standard.set(ids.filter(isPersistent), forKey: key)
    }
}

enum PinnedResourceStore {
    private static let key = "PiG.resources.pinnedIDs"

    static var ids: [String] {
        var seen = Set<String>()
        return (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .filter { seen.insert($0).inserted }
    }

    static func save(_ ids: [String]) {
        UserDefaults.standard.set(ids, forKey: key)
    }
}

enum ThinkingTracePreference {
    private static let key = "PiG.view.showThinkingTraces"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key, default: false) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

enum ComposerFocusAccentPreference {
    private static let key = "PiG.composer.focusAccent"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key, default: true) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

