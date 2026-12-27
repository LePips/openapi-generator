import Foundation
import OpenAPIKit
import OpenAPIKit30
import OpenAPIKitCompat

public extension GenerationPlan {
    init(config: Configuration, inputURL: URL, outputURL: URL) throws {
        let input = try FileDecoder<OpenAPIDocument>(url: inputURL).load()
        self.init(config: config, document: input.document, outputURL: outputURL)
    }
}

private struct OpenAPIDocument: Decodable {
    typealias Document = OpenAPIKit.OpenAPI.Document
    typealias Document30 = OpenAPIKit30.OpenAPI.Document

    let document: Document

    private enum CodingKeys: String, CodingKey {
        case openapi
        case swagger
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: CodingKeys.self)
        let supported = "Expected OpenAPI 3.0.x, 3.1.x or 3.2.x."
        guard let version = try? root.decode(String.self, forKey: .openapi) else {
            if let swagger = try? root.decode(String.self, forKey: .swagger) {
                throw GeneratorError("Unsupported Swagger version \(swagger). \(supported)")
            }
            throw GeneratorError("Missing or invalid root `openapi` version. \(supported)")
        }

        if Document30.Version(rawValue: version) != nil {
            document = try Document30(from: decoder).convert(to: .v3_1_2)
        } else if Document.Version(rawValue: version) != nil {
            document = try Document(from: decoder)
        } else if let match = version.wholeMatch(of: /3\.([012])\.(?:0|[1-9][0-9]*)/) {
            // OpenAPI defines features by major.minor. OpenAPIKit only accepts known patches.
            if match.1 == "0" {
                let patched = PatchVersionDecoder(base: decoder, version: Document30.Version.v3_0_4)
                document = try Document30(from: patched).convert(to: .v3_1_2)
            } else {
                let patched = PatchVersionDecoder(base: decoder, version: match.1 == "1" ? "3.1.2" : "3.2.0")
                document = try Document(from: patched)
            }
        } else {
            throw GeneratorError("Unsupported OpenAPI version '\(version)'. \(supported)")
        }
    }
}

// Substitute only the root version, preserving the original decoder, key order and nested values.
private struct PatchVersionDecoder<Version>: Decoder {
    let base: Decoder
    let version: Version

    var codingPath: [CodingKey] { base.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { base.userInfo }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        try KeyedDecodingContainer(Container(base: base.container(keyedBy: type), version: version))
    }

    func unkeyedContainer() throws -> UnkeyedDecodingContainer { try base.unkeyedContainer() }
    func singleValueContainer() throws -> SingleValueDecodingContainer { try base.singleValueContainer() }

    private struct Container<Key: CodingKey>: KeyedDecodingContainerProtocol {
        let base: KeyedDecodingContainer<Key>
        let version: Version

        var codingPath: [CodingKey] { base.codingPath }
        var allKeys: [Key] { base.allKeys }

        func contains(_ key: Key) -> Bool { base.contains(key) }
        func decodeNil(forKey key: Key) throws -> Bool { try base.decodeNil(forKey: key) }

        func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
            if key.stringValue == "openapi", let value = version as? T {
                return value
            }
            return try base.decode(type, forKey: key)
        }

        func nestedContainer<K: CodingKey>(keyedBy type: K.Type, forKey key: Key) throws -> KeyedDecodingContainer<K> {
            try base.nestedContainer(keyedBy: type, forKey: key)
        }

        func nestedUnkeyedContainer(forKey key: Key) throws -> UnkeyedDecodingContainer {
            try base.nestedUnkeyedContainer(forKey: key)
        }

        func superDecoder() throws -> Decoder { try base.superDecoder() }
        func superDecoder(forKey key: Key) throws -> Decoder { try base.superDecoder(forKey: key) }
    }
}
