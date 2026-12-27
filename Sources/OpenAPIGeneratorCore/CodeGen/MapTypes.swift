import OpenAPIKit

extension CodeGen {
    func stringType(for format: JSONTypeFormat.StringFormat, encoding: OpenAPI.ContentEncoding?) -> SwiftType {
        let key = switch (format, encoding) {
        case (.generic, .base64): "byte"
        case (.generic, .binary): "binary"
        default: format.rawValue
        }
        if let override = plan.config.dataTypes.string[key] {
            return .builtin(override)
        }
        return switch key {
        case "byte", "binary": .builtin("Data")
        case "date-time": .builtin("Date")
        case "uri": .builtin("URL")
        case "uuid": .builtin("UUID")
        default: .builtin("String")
        }
    }

    func numberType(for format: JSONTypeFormat.NumberFormat) -> SwiftType {
        switch format {
        case .double:
            .builtin(plan.config.dataTypes.number["double"] ?? "Double")
        case .float:
            .builtin(plan.config.dataTypes.number["float"] ?? "Float")
        case let .other(format):
            .builtin(plan.config.dataTypes.number[format] ?? "Double")
        case .generic:
            .builtin("Double")
        }
    }

    func integerType(for format: JSONTypeFormat.IntegerFormat) -> SwiftType {
        switch format {
        case .int32:
            .builtin(plan.config.dataTypes.integer["int32"] ?? "Int32")
        case .int64:
            .builtin(plan.config.dataTypes.integer["int64"] ?? "Int64")
        case let .other(format):
            .builtin(plan.config.dataTypes.integer[format] ?? "Int")
        case .generic:
            .builtin("Int")
        }
    }

    func makeTypeName(for schema: JSONSchema, fallback: String) -> TypeName {
        switch schema.value {
        case let .reference(reference, _):
            return names.type(reference.name ?? fallback)
        case let .array(_, details):
            if let item = details.items {
                let name = makeTypeName(for: item, fallback: fallback).rawValue
                return TypeName(plan.config.pluralizeProperties ? pluralized(names.property(name).rawValue) : names.property(name).rawValue)
            }
            return names.type(fallback)
        default:
            return names.type(fallback)
        }
    }
}
