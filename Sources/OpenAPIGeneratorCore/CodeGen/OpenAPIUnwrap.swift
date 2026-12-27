import Foundation
import OpenAPIKit30

extension Either where A == JSONReference<JSONSchema>, B == JSONSchema {
    func unwrapped(in spec: OpenAPI.Document) throws -> JSONSchema {
        switch self {
        case let .a(reference):
            try reference.dereferenced(in: spec.components).jsonSchema
        case let .b(schema):
            schema
        }
    }
}

extension Either where A == JSONReference<OpenAPI.PathItem>, B == OpenAPI.PathItem {
    func unwrapped(in spec: OpenAPI.Document) throws -> OpenAPI.PathItem {
        switch self {
        case let .a(reference):
            try reference.dereferenced(in: spec.components).underlyingPathItem
        case let .b(value):
            value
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
    var allOperations: [(String, OpenAPI.Operation)] {
        [
            get.map { ("get", $0) },
            post.map { ("post", $0) },
            put.map { ("put", $0) },
            patch.map { ("patch", $0) },
            delete.map { ("delete", $0) },
            options.map { ("options", $0) },
            head.map { ("head", $0) },
            trace.map { ("trace", $0) },
        ].compactMap(\.self)
    }
}
