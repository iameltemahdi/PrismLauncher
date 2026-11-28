import Foundation

struct LauncherState: Codable, Equatable, Sendable {
    static let currentVersion = 2
    var schemaVersion = currentVersion
    var preferences = Preferences()
    var organization = Organization()

    private enum CodingKeys: String, CodingKey { case schemaVersion, preferences, organization, settings, layout }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard [CodingKeys.preferences, .organization, .settings, .layout].contains(where: values.contains)
        else { throw StateError.invalidStructure }
        let version = try values.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        guard version > 0, version <= Self.currentVersion else { throw StateError.unsupportedVersion(version) }
        if version == 1 {
            preferences = try values.decodeIfPresent(Preferences.self, forKey: .settings)
                ?? values.decodeIfPresent(Preferences.self, forKey: .preferences) ?? Preferences()
            organization = try values.decodeIfPresent(Organization.self, forKey: .layout)
                ?? values.decodeIfPresent(Organization.self, forKey: .organization) ?? Organization()
        } else {
            preferences = try values.decode(Preferences.self, forKey: .preferences)
            organization = try values.decode(Organization.self, forKey: .organization)
        }
        preferences.validate()
        organization.normalize()
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(Self.currentVersion, forKey: .schemaVersion)
        try values.encode(preferences, forKey: .preferences)
        try values.encode(organization, forKey: .organization)
    }
}

enum StateError: Error { case unsupportedVersion(Int), tooLarge, invalidStructure }

struct StateFile {
    let url: URL

    static func decode(_ data: Data) throws -> LauncherState {
        guard data.count <= 20 * 1024 * 1024 else { throw StateError.tooLarge }
        return try JSONDecoder().decode(LauncherState.self, from: data)
    }

    static func encode(_ state: LauncherState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(state)
    }

    func read() throws -> LauncherState {
        try Self.decode(Data(contentsOf: url))
    }

    func write(_ state: LauncherState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Self.encode(state).write(to: url, options: .atomic)
    }
}
