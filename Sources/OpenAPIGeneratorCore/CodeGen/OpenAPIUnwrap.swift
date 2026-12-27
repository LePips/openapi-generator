import OpenAPIKit

extension JSONSchema {
    // OpenAPIKit marks the union as nullable but also keeps the explicit null alternative.
    // Represent it with Swift optionality instead of generating a catch-all AnyJSON case.
    var nonNullValue: Schema {
        switch value {
        case let .one(schemas, info), let .any(schemas, info):
            guard schemas.contains(where: \.isNull) else { return value }
            let variants = schemas.filter { !$0.isNull }
            guard let first = variants.first else { return .null(info) }
            guard variants.count > 1 else { return first.nonNullValue }
            if case .one = value { return .one(of: variants, core: info) }
            return .any(of: variants, core: info)
        default:
            return value
        }
    }
}

extension OpenAPI.Parameter {
    func schemaContext() throws -> OpenAPI.Parameter.SchemaContext {
        switch schemaOrContent {
        case let .a(schema):
            schema
        case .b:
            throw GeneratorError("Parameter content map not supported for \(name)")
        }
    }
}

extension OpenAPI.PathItem {
    var allOperations: [(OpenAPI.HttpMethod, OpenAPI.Operation)] {
        // Keep the established order of generated REST members before adding custom methods.
        let methods: [OpenAPI.HttpMethod] = [.get, .post, .put, .patch, .delete, .options, .head, .trace, .query]
        return methods.compactMap { method in
            self[method].map { (method, $0) }
        } + additionalOperations.map { ($0.key, $0.value) }
    }
}
