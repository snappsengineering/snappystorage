import Foundation

// MARK: - Header

// Read first so a newer schema is reported before the body is decoded
private struct Header: Decodable {
    let type: String
    let schema: Int
}

// MARK: - JSONFile

// The {type, schema, version, ...} files written by Service and SingleValueService
enum JSONFile {

    static func encode(_ file: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(file)
    }

    // Checks type and schema before the whole file is decoded
    static func decode<F: Decodable>(_ file: F.Type, from data: Data, type: String, schema: Int) throws -> F {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.type == type else { throw SnappyError.corrupted }
        guard header.schema <= schema else { throw SnappyError.unsupportedSchema(header.schema) }
        guard let decoded = try? decoder.decode(F.self, from: data) else { throw SnappyError.corrupted }
        return decoded
    }
}
