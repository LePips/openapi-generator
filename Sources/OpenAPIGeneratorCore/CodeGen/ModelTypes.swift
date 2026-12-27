import Foundation
import OpenAPIKit

protocol SwiftDecl {
    var name: TypeName { get }
}

struct TypeName: Hashable, CustomStringConvertible {
    let rawValue: String

    init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    var description: String {
        rawValue
    }

    func appending(_ suffix: String) -> TypeName {
        TypeName(rawValue + suffix)
    }
}

struct PropertyName: Hashable, CustomStringConvertible {
    let rawValue: String

    init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    var description: String {
        rawValue
    }

    var accessor: String {
        rawValue == "`self`" ? rawValue : rawValue.trimmingCharacters(in: .ticks)
    }

    func asBoolean(acronyms: [String]) -> PropertyName {
        var string = rawValue.trimmingCharacters(in: .ticks)
        let words = string.words
        guard !words.isEmpty, !words.contains(where: booleanExceptions.contains) else { return self }
        let first = words[0]
        if acronyms.contains(first.lowercased()) {
            string.removeFirst(first.count)
            string = first.uppercased() + string
        }
        return PropertyName("is" + string.capitalizingFirstLetter())
    }
}

indirect enum SwiftType: Hashable, CustomStringConvertible {
    case builtin(TypeName)
    case userDefined(TypeName)
    case alias(TypeName, SwiftType)
    case array(SwiftType, nullableElements: Bool)
    case dictionary(key: SwiftType = .builtin("String"), value: SwiftType, nullableValues: Bool = false)

    static func builtin(_ value: String) -> SwiftType {
        .builtin(TypeName(value))
    }

    static func userDefined(_ value: String) -> SwiftType {
        .userDefined(TypeName(value))
    }

    var description: String {
        switch self {
        case let .builtin(name), let .userDefined(name), let .alias(name, _):
            name.rawValue
        case let .array(element, nullableElements):
            "[\(element)\(nullableElements ? "?" : "")]"
        case let .dictionary(key, value, _):
            "[\(key): \(value)]"
        }
    }

    var name: TypeName {
        TypeName(description)
    }

    var isBool: Bool {
        builtinName == "Bool"
    }

    var isString: Bool {
        builtinName == "String"
    }

    var isVoid: Bool {
        builtinName == "Void"
    }

    var isBuiltin: Bool {
        builtinName != nil
    }

    var builtinName: String? {
        switch self {
        case let .builtin(name):
            name.rawValue
        case let .alias(_, underlying):
            underlying.builtinName
        default:
            nil
        }
    }
}

struct Property {
    var name: PropertyName
    var type: SwiftType
    var isOptional: Bool
    var key: String
    var explode = true
    var style: OpenAPI.Parameter.SchemaContext.Style?
    var defaultValue: String?
    var metadata: DeclarationMetadata?
    var nested: SwiftDecl?
    var isIndirect = false
}

struct StringEnumDecl: SwiftDecl {
    let name: TypeName
    let cases: [EnumCase]
    let metadata: DeclarationMetadata
}

struct EnumCase {
    let name: String
    let rawValue: String
}

final class EntityDecl: SwiftDecl {
    let name: TypeName
    let kind: EntityKind
    let metadata: DeclarationMetadata
    let isForm: Bool
    var protocols: [String] = []
    var properties: [Property] = []
    var discriminator: Discriminator?
    var isRenderedAsStruct = false

    init(name: TypeName, kind: EntityKind, metadata: DeclarationMetadata, isForm: Bool = false) {
        self.name = name
        self.kind = kind
        self.metadata = metadata
        self.isForm = isForm
    }

    var nested: [SwiftDecl] {
        properties.compactMap(\.nested)
    }
}

enum EntityKind {
    case object
    case allOf
    case anyOf
    case oneOf
}

struct TypealiasDecl: SwiftDecl {
    let name: TypeName
    var type: SwiftType
    var nested: SwiftDecl?
}

struct InlineFunctionDecl: SwiftDecl {
    let name: TypeName
    let contents: String
}

struct Discriminator {
    let propertyName: String
    let mapping: [String: SwiftType]
    let cases: [String: PropertyName]
}

struct DeclarationMetadata {
    var title: String?
    var description: String?
    var isDeprecated: Bool

    static let empty = DeclarationMetadata(title: nil, description: nil, isDeprecated: false)

    init(title: String?, description: String?, isDeprecated: Bool) {
        self.title = title
        self.description = description
        self.isDeprecated = isDeprecated
    }

    init(_ schema: JSONSchemaContext?) {
        title = schema?.title
        description = schema?.description
        isDeprecated = schema?.deprecated ?? false
    }
}

struct PathOp {
    let name: PropertyName
    let isStatic: Bool
    let summary: String?
    let description: String?
    let isDeprecated: Bool
    let responseType: SwiftType
    let isResponseOptional: Bool
    let parameters: [FuncParam]
    let requestExpression: String
    let nested: [SwiftDecl]
}

struct FuncParam {
    let label: String
    let externalName: String
    let type: SwiftType
    let defaultValue: String?
    var isOptional = false

    var signature: String {
        let prefix = externalName == label ? "\(label):" : "\(externalName) \(label):"
        return "\(prefix) \(type)\(isOptional ? "?" : "")\(defaultValue.map { " = \($0)" } ?? "")"
    }
}

struct PathParam {
    let key: String
    let name: PropertyName
    let type: TypeName
}

struct BodyUse {
    var type: SwiftType
    var nested: SwiftDecl?
    var isOptional = false
    var mediaType: OpenAPI.ContentType?
}

struct MakeContext {
    var parents: [EntityDecl] = []
}

public struct GeneratorError: Error, CustomStringConvertible, LocalizedError {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var description: String {
        message
    }

    public var errorDescription: String? {
        message
    }
}
