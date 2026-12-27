// https://github.com/CreateAPI/URLQueryEncoder

import Foundation

public final class URLQueryEncoder {
    public var explode: Bool
    public var delimiter: String
    public var isDeepObject: Bool

    private var _explode: Bool
    private var _delimiter: String
    private var _isDeepObject: Bool

    /// The strategy for query dates. Defaults to `.iso8601`.
    public var dateEncodingStrategy: DateEncodingStrategy = .iso8601

    /// Formats dates before they become query items.
    public enum DateEncodingStrategy {
        /// Uses the configured query date formatter, defaulting to ISO 8601 with fractional seconds.
        case iso8601

        /// Seconds since the Unix epoch, including the fractional part.
        case secondsSince1970

        /// Whole milliseconds since the Unix epoch.
        case millisecondsSince1970

        /// Uses the supplied date formatter.
        case formatted(DateFormatter)

        /// Uses the supplied closure to produce a query value.
        case custom((Date) -> String)
    }

    public private(set) var queryItems: [URLQueryItem] = []

    /// Unescaped name and value pairs for a Get request.
    public var items: [(String, String?)] {
        queryItems.map { ($0.name, $0.value) }
    }

    /// Returns the query as a string.
    public var query: String? {
        urlComponents.query
    }

    /// The encoded query string, with literal plus signs escaped as `%2B`.
    public var percentEncodedQuery: String? {
        urlComponents.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    }

    private var urlComponents: URLComponents {
        var components = URLComponents()
        components.queryItems = queryItems
        return components
    }

    public init(explode: Bool = true, delimiter: String = ",", isDeepObject: Bool = false) {
        self.explode = explode
        self._explode = explode
        self.delimiter = delimiter
        self._delimiter = delimiter
        self.isDeepObject = isDeepObject
        self._isDeepObject = isDeepObject
    }

    /// Encodes value for the given key.
    @discardableResult
    public func encode(_ value: some Encodable, forKey key: String) -> Self {
        encode(value, forKey: key, explode: nil, delimiter: nil, isDeepObject: nil)
    }

    /// Encodes value for the given key.
    @discardableResult
    public func encode(
        _ value: some Encodable,
        forKey key: String,
        explode: Bool? = nil,
        delimiter: String? = nil,
        isDeepObject: Bool? = nil
    ) -> Self {
        // Apply overrides only for this call.
        _explode = explode ?? self.explode
        _delimiter = delimiter ?? self.delimiter
        _isDeepObject = isDeepObject ?? self.isDeepObject

        let encoder = _URLQueryEncoder(encoder: self)
        do {
            try [key: value].encode(to: encoder)
        } catch {
            // Assume that encoding to String never fails
            assertionFailure("URL encoding failed with an error: \(error)")
        }
        return self
    }

    public static func encode(_ body: some Encodable) -> URLQueryEncoder {
        let encoder = URLQueryEncoder()
        encoder.encode(body, forKey: "value")
        return encoder
    }
}

private extension URLQueryEncoder {
    func encodeNil(forKey codingPath: [CodingKey]) throws {
        // Do nothing
    }

    func encode(_ value: String, forKey codingPath: [CodingKey]) throws {
        append(value, forKey: codingPath)
    }

    func encode(_ value: Bool, forKey codingPath: [CodingKey]) throws {
        append(value ? "true" : "false", forKey: codingPath)
    }

    func encode(_ value: Int, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: Int8, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: Int16, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: Int32, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: Int64, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: UInt, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: UInt8, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: UInt16, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: UInt32, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: UInt64, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: Double, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: Float, forKey codingPath: [CodingKey]) throws {
        append(String(value), forKey: codingPath)
    }

    func encode(_ value: URL, forKey codingPath: [CodingKey]) throws {
        append(value.absoluteString, forKey: codingPath)
    }

    func encode(_ value: Date, forKey codingPath: [CodingKey]) throws {
        let string: String = switch dateEncodingStrategy {
        case .iso8601: <#ISO8601DateString#>
        case .secondsSince1970: String(value.timeIntervalSince1970)
        case .millisecondsSince1970: String(Int64(value.timeIntervalSince1970 * 1000))
        case let .formatted(formatter): formatter.string(from: value)
        case let .custom(closure): closure(value)
        }
        append(string, forKey: codingPath)
    }

    func encodeEncodable(_ value: some Encodable, forKey codingPath: [CodingKey]) throws {
        switch value {
        case let value as String: try encode(value, forKey: codingPath)
        case let value as Bool: try encode(value, forKey: codingPath)
        case let value as Int: try encode(value, forKey: codingPath)
        case let value as Int8: try encode(value, forKey: codingPath)
        case let value as Int16: try encode(value, forKey: codingPath)
        case let value as Int32: try encode(value, forKey: codingPath)
        case let value as Int64: try encode(value, forKey: codingPath)
        case let value as UInt: try encode(value, forKey: codingPath)
        case let value as UInt8: try encode(value, forKey: codingPath)
        case let value as UInt16: try encode(value, forKey: codingPath)
        case let value as UInt32: try encode(value, forKey: codingPath)
        case let value as UInt64: try encode(value, forKey: codingPath)
        case let value as Double: try encode(value, forKey: codingPath)
        case let value as Float: try encode(value, forKey: codingPath)
        case let value as Date: try encode(value, forKey: codingPath)
        case let value as URL: try encode(value, forKey: codingPath)
        case let value: try value.encode(to: _URLQueryEncoder(encoder: self, codingPath: codingPath))
        }
    }

    func append(_ value: String, forKey codingPath: [CodingKey]) {
        guard let key = codingPath.first?.stringValue else { return }
        let property = codingPath.count == 2 ? codingPath[1].stringValue : nil

        if _isDeepObject, let property {
            queryItems.append(URLQueryItem(name: "\(key)[\(property)]", value: value))
        } else if _explode {
            queryItems.append(URLQueryItem(name: property ?? key, value: value))
        } else {
            let item = property.map { "\($0),\(value)" } ?? value
            if let last = queryItems.last, last.name == key, let previous = last.value {
                let separator = property == nil ? _delimiter : ","
                queryItems[queryItems.endIndex - 1].value = previous + separator + item
            } else {
                queryItems.append(URLQueryItem(name: key, value: item))
            }
        }
    }
}

private struct _URLQueryEncoder: Encoder {
    let encoder: URLQueryEncoder
    var codingPath: [CodingKey] = []
    var userInfo: [CodingUserInfoKey: Any] {
        [:]
    }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        KeyedEncodingContainer(KeyedContainer<Key>(encoder: encoder, codingPath: codingPath))
    }

    func unkeyedContainer() -> UnkeyedEncodingContainer {
        UnkeyedContainer(encoder: encoder, codingPath: codingPath)
    }

    func singleValueContainer() -> SingleValueEncodingContainer {
        SingleValueContainer(encoder: encoder, codingPath: codingPath)
    }
}

private struct KeyedContainer<Key: CodingKey>: KeyedEncodingContainerProtocol {
    let encoder: URLQueryEncoder
    let codingPath: [CodingKey]

    func encode(_ value: some Encodable, forKey key: Key) throws {
        try encoder.encodeEncodable(value, forKey: codingPath + [key])
    }

    func encodeNil(forKey key: Key) throws {
        try encoder.encodeNil(forKey: codingPath + [key])
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type, forKey key: Key) -> KeyedEncodingContainer<NestedKey> {
        assertionFailure("URLQueryEncoder doesn't support nested objects")
        return KeyedEncodingContainer(KeyedContainer<NestedKey>(encoder: encoder, codingPath: codingPath + [key]))
    }

    func nestedUnkeyedContainer(forKey key: Key) -> UnkeyedEncodingContainer {
        assertionFailure("URLQueryEncoder doesn't support nested objects")
        return UnkeyedContainer(encoder: encoder, codingPath: codingPath + [key])
    }

    func superEncoder() -> Encoder {
        assertionFailure("URLQueryEncoder doesn't support nested objects")
        return _URLQueryEncoder(encoder: encoder, codingPath: codingPath)
    }

    func superEncoder(forKey key: Key) -> Encoder {
        assertionFailure("URLQueryEncoder doesn't support nested objects")
        return _URLQueryEncoder(encoder: encoder, codingPath: codingPath + [key])
    }
}

private final class UnkeyedContainer: UnkeyedEncodingContainer {
    var encoder: URLQueryEncoder
    var codingPath: [CodingKey]

    private(set) var count = 0

    init(encoder: URLQueryEncoder, codingPath: [CodingKey]) {
        self.encoder = encoder
        self.codingPath = codingPath
    }

    func encodeNil() throws {
        try encoder.encodeNil(forKey: codingPath)
        count += 1
    }

    func encode(_ value: some Encodable) throws {
        try encoder.encodeEncodable(value, forKey: codingPath)
        count += 1
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        assertionFailure("URLQueryEncoder doesn't support nested objects")
        return KeyedEncodingContainer(KeyedContainer<NestedKey>(encoder: encoder, codingPath: codingPath))
    }

    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
        assertionFailure("URLQueryEncoder doesn't support nested objects")
        return self
    }

    func superEncoder() -> Encoder {
        assertionFailure("URLQueryEncoder doesn't support nested objects")
        return _URLQueryEncoder(encoder: encoder, codingPath: codingPath)
    }
}

private struct SingleValueContainer: SingleValueEncodingContainer {
    let encoder: URLQueryEncoder
    var codingPath: [CodingKey]

    mutating func encodeNil() throws {
        try encoder.encodeNil(forKey: codingPath)
    }

    mutating func encode(_ value: some Encodable) throws {
        try encoder.encodeEncodable(value, forKey: codingPath)
    }
}
