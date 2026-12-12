import Foundation

// MARK: - Header

// Read first so a newer schema or version is reported before the body is decoded; version is optional only so a newer schema without it is still reported as such
private struct Header: Decodable {
    let type: String
    let schema: Int
    let version: Int?
}

// MARK: - JSONFile

// The {type, schema, version, ...} files written by Service and SingleValueService
enum JSONFile {

    // Where the stored objects sit: an items array, or one value
    enum Body {
        case items
        case value
    }

    static func encode(_ file: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(file)
    }

    // Runs the model's steps in memory when the file is older, migrated is true when they ran
    static func decode<F: Decodable>(_ file: F.Type, from data: Data, type: String, schema: Int, model: (any Versioned.Type)?, body: Body) throws -> (file: F, migrated: Bool) {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.type == type else { throw SnappyError.corrupted }
        guard header.schema <= schema else { throw SnappyError.unsupportedSchema(header.schema) }
        guard let stored = header.version else { throw SnappyError.corrupted }
        let current = model?.version ?? 1
        guard stored <= current else { throw SnappyError.newerVersion(stored) }
        guard stored < current, let model else {
            guard let decoded = try? decoder.decode(F.self, from: data) else { throw SnappyError.corrupted }
            return (decoded, false)
        }
        let migrated = try migrate(data, from: stored, to: current, model: model, body: body)
        guard let decoded = try? decoder.decode(F.self, from: migrated) else { throw SnappyError.migrationFailed(stored, reason: "the migrated data does not match the current model") }
        return (decoded, true)
    }

    // MARK: Private

    // One adjacent step at a time for every object; only object values are passed to the steps
    private static func migrate(_ data: Data, from stored: Int, to current: Int, model: any Versioned.Type, body: Body) throws -> Data {
        guard var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw SnappyError.corrupted }
        switch body {
        case .items:
            guard var items = json["items"] as? [[String: Any]] else { throw SnappyError.corrupted }
            try run(from: stored) {
                for version in stored..<current {
                    for index in items.indices { try model.migrate(&items[index], from: version) }
                }
            }
            json["items"] = items
        case .value:
            guard var object = json["value"] as? [String: Any] else { break }
            try run(from: stored) {
                for version in stored..<current { try model.migrate(&object, from: version) }
            }
            json["value"] = object
        }
        json["version"] = current
        return try JSONSerialization.data(withJSONObject: json)
    }

    // Any error from the app's steps becomes migrationFailed, keeping its text
    private static func run(from stored: Int, _ steps: () throws -> Void) throws {
        do {
            try steps()
        } catch {
            throw SnappyError.migrationFailed(stored, reason: error.localizedDescription)
        }
    }
}
