import Foundation
import OpenAPIKit

extension CodeGen {
    func pathFileJobs() throws -> [PathFileJob] {
        switch plan.config.paths.style {
        case .operations:
            try operationPathFileJobs()
        case .rest:
            try restPathFileJobs()
        }
    }

    func renderPathFiles(_ jobs: [PathFileJob]) throws -> [GeneratedFile] {
        try jobs.map { job in
            switch job {
            case let .operation(job):
                let body = renderOperation(job.declaration)
                let source = sourceFile(imports: pathImports(), body: body)
                return GeneratedFile(
                    relativePath: "Paths/\(template(plan.config.paths.filenameTemplate, job.filename))",
                    contents: source
                )
            case let .rest(job):
                let body = try renderRestPath(job.job, operations: job.operations)
                let source = sourceFile(imports: pathImports(), body: body)
                return GeneratedFile(
                    relativePath: "Paths/\(template(plan.config.paths.filenameTemplate, job.job.filename))",
                    contents: source
                )
            }
        }
    }

    func shouldGeneratePath(_ path: String) -> Bool {
        if !plan.config.paths.include.isEmpty {
            return plan.config.paths.include.contains(path)
        }
        if !plan.config.paths.exclude.isEmpty {
            return !plan.config.paths.exclude.contains(path)
        }
        return true
    }

    func pathImports() -> Set<String> {
        var imports = plan.config.paths.imports
        imports.remove("URLQueryEncoder")
        return imports
    }

    func makeOperation(
        path: OpenAPI.Path,
        item: OpenAPI.PathItem,
        method: OpenAPI.HttpMethod,
        operation: OpenAPI.Operation,
        operationID: String,
        baseName: TypeName,
        memberName: PropertyName
    ) throws -> PathOp {
        let isStatic = plan.config.paths.style == .operations
        var parameters: [FuncParam] = []
        var call: [String] = []
        var nested: [SwiftDecl] = []

        if isStatic {
            let route = try pathParameters(item: item, operation: operation).values
            let expression = try pathExpression(path.rawValue, parameters: route)
            call.append("path: \(expression)")
            for parameter in route {
                parameters.append(.init(
                    label: parameter.name.rawValue,
                    externalName: parameter.name.rawValue,
                    type: .builtin(parameter.type.rawValue),
                    defaultValue: nil
                ))
            }
        } else {
            call.append("path: self.path")
        }
        call.append("method: \(method.rawValue.swiftStringLiteral)")

        let response = try responseType(operation: operation, nestedTypeName: baseName.appending("Response"))
        if let nestedResponse = response.nested {
            nested.append(nestedResponse)
        }

        let query = try resolvedParameters(in: .query, item: item, operation: operation).values
            .compactMap(queryParameter).removingDuplicates(by: \.name)
        let pathLabels = Set(parameters.map(\.label))
        if let limit = plan.config.paths.inlineQueryParameterLimit, !query.isEmpty, query.count <= limit,
           query.allSatisfy({ $0.nested == nil && !pathLabels.contains($0.name.rawValue) })
        {
            for item in query {
                parameters.append(.init(
                    label: item.name.rawValue,
                    externalName: item.name.rawValue,
                    type: item.type,
                    defaultValue: item.isOptional ? "nil" : nil,
                    isOptional: item.isOptional
                ))
            }
            if query.count < 3,
               query.allSatisfy({ ["String", "Int", "Double", "Bool"].contains($0.type.name.rawValue) && !$0.isOptional })
            {
                call.append("query: \(keyValuePairs(query))")
            } else {
                state.usage.usesQueryEncoder = true
                let functionName = "make\(baseName.appending("Query").rawValue)"
                call.append("query: \(functionName)(\(query.map(\.name.rawValue).joined(separator: ", ")))")
                nested.append(InlineFunctionDecl(
                    name: TypeName(functionName),
                    contents: renderInlineQueryFunction(name: functionName, properties: query, isStatic: isStatic)
                ))
            }
        } else if !query.isEmpty {
            state.usage.usesQueryEncoder = true
            let type = baseName.appending("Parameters")
            let allOptional = query.allSatisfy(\.isOptional)
            parameters.append(.init(
                label: "parameters",
                externalName: "parameters",
                type: .userDefined(type),
                defaultValue: allOptional ? "nil" : nil,
                isOptional: allOptional
            ))
            call.append("query: parameters\(allOptional ? "?" : "").asQuery")
            let entity = EntityDecl(name: type, kind: .object, metadata: .empty, isForm: true)
            entity.properties = query
            entity.protocols = []
            entity.isRenderedAsStruct = true
            nested.append(entity)
        }

        if let requestBody = operation.requestBody, method != .get {
            let body = try requestBodyType(requestBody, nestedTypeName: baseName.appending("Request"))
            if !body.type.isVoid {
                if plan.config.paths.inlineSimpleRequests, !body.isOptional,
                   let entity = body.nested as? EntityDecl,
                   body.type == .userDefined(entity.name), entity.kind == .object,
                   entity.properties.count == 1, let property = entity.properties.first,
                   property.nested == nil, !parameters.contains(where: { $0.label == property.name.rawValue })
                {
                    parameters.append(.init(
                        label: property.name.rawValue,
                        externalName: property.name.rawValue,
                        type: property.type,
                        defaultValue: property.isOptional ? "nil" : nil,
                        isOptional: property.isOptional
                    ))
                    call.append("body: [\(property.key.swiftStringLiteral): \(property.name.rawValue)]")
                } else {
                    parameters.append(.init(
                        label: "body",
                        externalName: "_",
                        type: body.type,
                        defaultValue: body.isOptional ? "nil" : nil,
                        isOptional: body.isOptional
                    ))
                    call.append("body: body")
                    if let bodyNested = body.nested {
                        nested.append(bodyNested)
                    }
                }
                if let contentType = body.mediaType?.requestContentType(for: body.type) {
                    let headers = "[\"Content-Type\": \(contentType.swiftStringLiteral)]"
                    call.append("headers: \(body.isOptional ? "body == nil ? nil : " : "")\(headers)")
                }
            }
        }

        if !operationID.isEmpty {
            call.append("id: \(operationID.swiftStringLiteral)")
        }
        return PathOp(
            name: memberName,
            isStatic: isStatic,
            summary: operation.summary,
            description: operation.description,
            isDeprecated: operation.deprecated,
            responseType: response.type,
            isResponseOptional: response.isOptional,
            parameters: parameters,
            requestExpression: "Request(\(call.joined(separator: ", ")))",
            nested: nested.removingDuplicates(by: \.name)
        )
    }

    func pathExpression(_ template: String, parameters: [PathParam]) throws -> String {
        var literal = template.debugDescription
        for parameter in parameters {
            literal = literal.replacingOccurrences(of: "{\(parameter.key)}", with: "\\(segment: \(parameter.name))")
        }
        guard !literal.contains("{") else { throw GeneratorError("Missing path parameter in \(template)") }
        if !parameters.isEmpty {
            state.usage.usesPathSegments = true
        }
        return literal
    }

    // An operation can replace a path item's parameter with the same name and location.
    private func resolvedParameters(
        in location: OpenAPI.Parameter.Context.Location,
        item: OpenAPI.PathItem,
        operation: OpenAPI.Operation?
    ) throws -> OrderedDictionary<String, OpenAPI.Parameter> {
        var parameters: OrderedDictionary<String, OpenAPI.Parameter> = [:]
        for input in item.parameters + (operation?.parameters ?? []) {
            let parameter = try plan.document.components.lookup(input)
            if parameter.location == .querystring {
                throw GeneratorError("Unsupported OpenAPI querystring parameter '\(parameter.name)'.")
            }
            if parameter.location == location {
                parameters[parameter.name] = parameter
            }
        }
        return parameters
    }

    func pathParameters(item: OpenAPI.PathItem, operation: OpenAPI.Operation?) throws -> OrderedDictionary<String, PathParam> {
        try resolvedParameters(in: .path, item: item, operation: operation).mapValues { parameter in
            let schema = try plan.document.components.lookup(parameter.schemaContext().schema)
            let type = if case let .integer(info, _) = schema.nonNullValue {
                plan.config.dataTypes.integer[info.format.rawValue] ?? "Int"
            } else {
                "String"
            }
            return PathParam(key: parameter.name, name: names.property(parameter.name), type: TypeName(type))
        }
    }

    func queryParameter(_ parameter: OpenAPI.Parameter) throws -> Property? {
        let schemaContext = try parameter.schemaContext()
        let schema = try plan.document.components.lookup(schemaContext.schema)
        let type = try queryType(parameterName: parameter.name, schema: schema)
        guard !type.type.isVoid else { return nil }
        let generatedParameterName = names.property(parameter.name).rawValue
        let renames = plan.config.rename.parameters
        let renamedParameterName = renames[generatedParameterName] ?? renames[parameter.name] ?? parameter.name
        var propertyName = names.property(renamedParameterName)
        if type.type.isBool, plan.config.useSwiftyPropertyNames {
            propertyName = propertyName.asBoolean(acronyms: plan.config.acronyms)
        }
        return Property(
            name: propertyName,
            type: type.type,
            isOptional: !parameter.required,
            key: parameter.name,
            explode: schemaContext.explode,
            style: schemaContext.style,
            metadata: .init(schema.coreContext),
            nested: type.nested
        )
    }

    func queryType(parameterName: String, schema: JSONSchema) throws -> (type: SwiftType, nested: SwiftDecl?) {
        switch schema.nonNullValue {
        case .boolean:
            return (.builtin("Bool"), nil)
        case let .number(info, _):
            return (numberType(for: info.format), nil)
        case let .integer(info, _):
            return (integerType(for: info.format), nil)
        case let .string(info, details):
            if info.allowedValues != nil {
                let name = names.type(parameterName)
                return try (.userDefined(name), makeStringEnum(name: name, info: info))
            }
            return (stringType(for: info.format, encoding: details.contentEncoding), nil)
        case let .array(_, details):
            guard let item = details.items else { throw GeneratorError("Missing array item type") }
            let itemType = try queryType(parameterName: parameterName, schema: item)
            return (.array(itemType.type, nullableElements: isNullable(item)), itemType.nested)
        case let .reference(reference, _):
            return try (referenceType(reference, context: .init()), nil)
        case let .all(schemas, _) where schemas.count == 1:
            return try queryType(parameterName: parameterName, schema: schemas[0])
        case .object, .all, .one, .any:
            // The query encoder needs the object's original coding keys, including for deepObject.
            return try typeIdentifier(for: schema, fallback: parameterName, context: .init())
        case .null, .fragment:
            return (.builtin("String"), nil)
        case .not:
            throw GeneratorError("Unsupported query parameter type \(parameterName)")
        }
    }

    func responseType(operation: OpenAPI.Operation, nestedTypeName: TypeName) throws -> BodyUse {
        let overrides = plan.config.paths.responseTypeOverrides
        if let id = operation.operationId, let override = overrides[names.type(id).appending("Response").rawValue] {
            return BodyUse(type: .userDefined(override))
        }

        let successes = operation.responses.keys.filter(\.isSuccess)
        var body: BodyUse?
        var hasEmptyResponse = false
        for status in successes.isEmpty ? [.default] : successes {
            guard let response = operation.responses[status] else { continue }
            if status == 204 || status == 205 {
                hasEmptyResponse = true
                continue
            }
            if case let .a(reference) = response, let name = reference.name, let override = overrides[name] {
                body = body ?? BodyUse(type: .userDefined(override))
                continue
            }
            let content = try plan.document.components.lookup(response).content
            if content.isEmpty {
                hasEmptyResponse = true
            } else if body == nil {
                body = try bodyType(content: content, nestedTypeName: nestedTypeName)
            }
        }
        guard var body else { return BodyUse(type: .builtin("Void")) }
        // Get represents empty raw text and bytes directly. Optional<String> and Optional<Data> use JSON decoding.
        let responseType = body.type.builtinName ?? body.type.description
        body.isOptional = body.isOptional || (hasEmptyResponse && !["Void", "String", "Data"].contains(responseType))
        return body
    }

    func requestBodyType(
        _ requestBody: Either<OpenAPI.Reference<OpenAPI.Request>, OpenAPI.Request>,
        nestedTypeName: TypeName
    ) throws -> BodyUse {
        let request = try plan.document.components.lookup(requestBody)
        var body = try bodyType(content: request.content, nestedTypeName: nestedTypeName)
        body.isOptional = !request.required
        return body
    }

    func bodyType(content: OpenAPI.Content.Map, nestedTypeName: TypeName) throws -> BodyUse {
        for mediaType in content.keys {
            if let override = plan.config.paths.bodyTypeOverrides[mediaType.rawValue] {
                return BodyUse(type: .userDefined(override), mediaType: mediaType)
            }
        }

        // Honor the established preference order when an operation offers multiple representations.
        func preferred(_ types: [OpenAPI.ContentType]) -> OpenAPI.ContentType? {
            for type in types {
                if let match = content.keys.first(where: { $0.typeAndSubtype.lowercased() == type.typeAndSubtype }) {
                    return match
                }
            }
            return nil
        }

        guard let mediaType = preferred([
            .json,
            .jsonapi,
            .other("application/scim+json"),
            .other("text/json")
        ]) ?? content.keys.first(where: { $0.typeAndSubtype.lowercased().hasSuffix("+json") }) else {
            if let text = preferred([
                .css,
                .csv,
                .html,
                .javascript,
                .txt,
                .xml,
                .yaml,
                .anyText,
                .other("text/xml"),
                .other("plain/text")
            ]) {
                return BodyUse(type: .builtin(text.isUTF8 ? "String" : "Data"), mediaType: text)
            }
            guard let type = content.keys.first else { return BodyUse(type: .builtin("Void")) }
            return BodyUse(type: .builtin("Data"), mediaType: type)
        }

        guard let entry = content[mediaType], let schema = try plan.document.components.lookup(entry).schema else {
            return BodyUse(type: .builtin("String"), mediaType: mediaType)
        }
        if case let .string(info, details) = schema.nonNullValue {
            return BodyUse(
                type: stringType(for: info.format, encoding: details.contentEncoding),
                isOptional: isNullable(schema),
                mediaType: mediaType
            )
        }
        let value = try typeIdentifier(for: schema, fallback: nestedTypeName.rawValue, context: .init())
        return BodyUse(type: value.type, nested: value.nested, isOptional: isNullable(schema), mediaType: mediaType)
    }
}

private extension OpenAPI.ContentType {
    var isUTF8: Bool {
        // Get reads and writes String bodies as UTF-8. Keep the bytes for other declared encodings.
        guard let charset = parameters.first(where: { $0.key.lowercased() == "charset" })?.value else { return true }
        return ["utf-8", "utf8"].contains(charset.trimmingCharacters(in: CharacterSet(charactersIn: "\"")).lowercased())
    }

    func requestContentType(for type: SwiftType) -> String? {
        guard self != .json, !typeAndSubtype.contains("*") else { return nil }

        if typeAndSubtype.lowercased() == "text/plain", type.description == "String",
           !parameters.keys.contains(where: { $0.lowercased() == "charset" })
        {
            return rawValue + "; charset=utf-8"
        }
        return rawValue
    }
}
