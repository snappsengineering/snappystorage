import Foundation

extension JSONEncoder {

    // MARK: - Writing

    func encodePayload<T: Encodable>(_ value: T) throws -> Data {
        do {
            return try encode(value)
        } catch {
            throw EncoderError.encodingFailed(error)
        }
    }
}

extension JSONDecoder {

    // MARK: - Reading

    func decodePayload<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try decode(type, from: data)
        } catch {
            throw EncoderError.decodingFailed(error)
        }
    }
}
