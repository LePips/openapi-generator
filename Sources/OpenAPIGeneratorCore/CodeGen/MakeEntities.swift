import Foundation
import OpenAPIKit

extension CodeGen {
    func makeEntities() throws -> [SwiftDecl] {
        try plan.document.components.schemas.compactMap { key, schema in
            let name = entityTypeName(key.rawValue)
            guard shouldGenerateEntity(name.rawValue), !shouldRemoveDeprecated(schema.deprecated) else { return nil }
            let declaration = try makeDeclaration(name: name, schema: schema, context: .init())
            if plan.config.inlineTypealiases, let alias = declaration as? TypealiasDecl {
                return alias.nested
            }
            return declaration
        }
    }

    func renderEntityFiles(_ entities: [SwiftDecl]) throws -> [GeneratedFile] {
        try entities.map { entity in
            let source = try sourceFile(
                imports: plan.config.entities.imports,
                body: render(entity)
            )
            return GeneratedFile(
                relativePath: "Entities/\(template(plan.config.entities.filenameTemplate, entity.name.rawValue))",
                contents: source
            )
        }
    }

    func entityTypeName(_ rawName: String) -> TypeName {
        let renames = plan.config.rename.entities
        let renamed = renames[names.type(rawName).rawValue] ?? renames[rawName] ?? rawName
        return names.type(template(plan.config.entities.nameTemplate, renamed))
    }

    func shouldGenerateEntity(_ name: String) -> Bool {
        if !plan.config.entities.include.isEmpty {
            return plan.config.entities.include.contains(name)
        }
        return !state.excludedEntities.contains(name)
    }

    func makeDeclaration(name: TypeName, schema: JSONSchema, context: MakeContext) throws -> SwiftDecl {
        switch schema.nonNullValue {
        case .boolean:
            return TypealiasDecl(name: name, type: .builtin("Bool"))
        case let .number(info, _):
            return TypealiasDecl(name: name, type: numberType(for: info.format))
        case let .integer(info, _):
            return TypealiasDecl(name: name, type: integerType(for: info.format))
        case let .string(info, details):
            if plan.config.entities.stringEnums, info.allowedValues != nil {
                return try makeStringEnum(name: name, info: info)
            }
            return TypealiasDecl(name: name, type: stringType(for: info.format, encoding: details.contentEncoding))
        case let .object(info, details):
            return try makeObject(name: name, info: info, details: details, context: context)
        case let .array(_, details):
            guard let item = details.items else { throw GeneratorError("Missing array item type") }
            let element = try typeIdentifier(for: item, fallback: singularized(name.rawValue), context: context)
            return TypealiasDecl(name: name, type: .array(element.type, nullableElements: isNullable(item)), nested: element.nested)
        case let .all(schemas, _) where schemas.count == 1,
             let .one(schemas, _) where schemas.count == 1,
             let .any(schemas, _) where schemas.count == 1:
            return try makeDeclaration(name: name, schema: schemas[0], context: context)
        case let .all(schemas, info):
            return try makeAllOf(name: name, schemas: schemas, info: info, context: context)
        case let .one(schemas, info):
            return try makeOneOf(name: name, schemas: schemas, info: info, context: context)
        case let .any(schemas, info):
            return try makeAnyOf(name: name, schemas: schemas, info: info, context: context)
        case let .reference(reference, _):
            return try TypealiasDecl(name: name, type: referenceType(reference, context: context))
        case .null, .fragment:
            return TypealiasDecl(name: name, type: .userDefined(TypeName("AnyJSON")))
        case .not:
            throw GeneratorError("Unsupported schema 'not' for \(name.rawValue)")
        }
    }

    func makeObject(
        name: TypeName,
        info: JSONSchemaContext,
        details: JSONSchema.ObjectContext,
        context: MakeContext
    ) throws -> SwiftDecl {
        if let dictionary = try dictionaryType(key: name.rawValue, details: details, context: context) {
            return TypealiasDecl(name: name, type: dictionary.type, nested: dictionary.nested)
        }

        var context = context
        let entity = EntityDecl(name: name, kind: .object, metadata: .init(info))
        context.parents.append(entity)

        let properties = try objectProperties(details, name: name, context: context)
            .filter { !$0.type.isVoid }.removingDuplicates(by: \.name)
        entity.properties = sortedProperties(properties)
        entity.protocols = protocols(for: entity, context: context)
        return entity
    }

    private func objectProperties(_ details: JSONSchema.ObjectContext, name: TypeName, context: MakeContext) throws -> [Property] {
        try details.properties.compactMap { key, schema in
            guard !isExcludedProperty(key: key, from: name),
                  !shouldRemoveDeprecated(schema.deprecated) else { return nil }
            let property = try makeProperty(
                key: key,
                schema: schema,
                isRequired: details.requiredProperties.contains(key),
                context: context
            )
            return isExcludedProperty(property, from: name) ? nil : property
        }
    }

    func makeAllOf(name: TypeName, schemas: [JSONSchema], info: JSONSchemaContext, context: MakeContext) throws -> SwiftDecl {
        var context = context
        let entity = EntityDecl(name: name, kind: .allOf, metadata: .init(info))
        context.parents.append(entity)

        entity.properties = try schemas.flatMap { schema -> [Property] in
            switch schema.value {
            case let .object(_, details):
                return try objectProperties(details, name: name, context: context)
            case let .reference(reference, _):
                if plan.config.entities.inlineReferencedSchemas,
                   let referenced = referencedSchema(for: reference),
                   case let .object(_, details) = referenced.value
                {
                    return try objectProperties(details, name: name, context: context)
                }
                let type = try referenceType(reference, context: context)
                return [Property(
                    name: names.property(type.name.rawValue),
                    type: type,
                    isOptional: false,
                    key: type.name.rawValue,
                    metadata: .init(schema.coreContext)
                )]
            default:
                let typeName = makeTypeName(for: schema, fallback: "Object")
                return try [makeProperty(key: typeName.rawValue, schema: schema, isRequired: true, context: context)]
            }
        }.removingDuplicates(by: \.name)
        entity.properties = sortedProperties(entity.properties)
        entity.protocols = protocols(for: entity, context: context)
        return entity
    }

    func excludedProperties(for name: TypeName) -> Set<String> {
        state.excludedPropertiesByEntity[name.rawValue] ?? []
    }

    func isExcludedProperty(key: String, from name: TypeName) -> Bool {
        excludedProperties(for: name).contains(key)
    }

    func isExcludedProperty(_ property: Property, from name: TypeName) -> Bool {
        let propertyName = property.name.rawValue.trimmingCharacters(in: .ticks)
        return excludedProperties(for: name).contains(propertyName)
    }

    func sortedProperties(_ properties: [Property]) -> [Property] {
        guard plan.config.entities.sortProperties else { return properties }
        return properties.sorted { $0.name.rawValue < $1.name.rawValue }
    }

    func makeAnyOf(name: TypeName, schemas: [JSONSchema], info: JSONSchemaContext, context: MakeContext) throws -> SwiftDecl {
        var context = context
        let entity = EntityDecl(name: name, kind: .anyOf, metadata: .init(info))
        context.parents.append(entity)
        entity.properties = try makeVariantProperties(schemas: schemas, context: context).filter { !$0.type.isVoid }
        entity.protocols = protocols(for: entity, context: context)
        return entity
    }

    func makeOneOf(name: TypeName, schemas: [JSONSchema], info: JSONSchemaContext, context: MakeContext) throws -> SwiftDecl {
        var context = context
        let entity = EntityDecl(name: name, kind: .oneOf, metadata: .init(info))
        context.parents.append(entity)
        entity.properties = try makeVariantProperties(schemas: schemas, context: context).removingDuplicates(by: \.type)
        entity.protocols = protocols(for: entity, context: context)
        entity.discriminator = try discriminator(info: info, properties: entity.properties, context: context)
        return entity
    }

    func makeVariantProperties(schemas: [JSONSchema], context: MakeContext) throws -> [Property] {
        let typeNames = schemas.map { makeTypeName(for: $0, fallback: "Object").rawValue }.disambiguateDuplicateNames()
        return try zip(typeNames, schemas).map { key, schema in
            try makeProperty(key: key, schema: schema, isRequired: false, context: context)
        }
    }

    func makeStringEnum(name: TypeName, info: JSONSchemaContext) throws -> SwiftDecl {
        let values = (info.allowedValues ?? []).compactMap { $0.value as? String }
        guard !values.isEmpty else { throw GeneratorError("Enum \(name.rawValue) has no values") }
        var deduplicator = NameDeduplicator()
        let cases = values.map { value -> EnumCase in
            let renamed = plan.config.rename.enumCases["\(name.rawValue).\(value)"] ?? plan.config.rename.enumCases[value]
            let rawCaseName = renamed ?? sanitizeEnumCaseName(value).trimmingCharacters(in: .whitespaces)
            let caseName = rawCaseName.isEmpty ? "empty" : rawCaseName
            return EnumCase(name: deduplicator.add(name: names.property(caseName).rawValue), rawValue: value)
        }
        return StringEnumDecl(name: name, cases: cases, metadata: .init(info))
    }

    func makeProperty(
        key: String,
        schema: JSONSchema,
        isRequired: Bool,
        context: MakeContext
    ) throws -> Property {
        let renamedKey = renamedProperty(key: key, context: context)
        let overridePropertyName = makePropertyName(for: renamedKey, schema: schema)
        let overriddenType = propertyTypeOverride(key: key, propertyName: overridePropertyName, context: context)

        let type: (type: SwiftType, nested: SwiftDecl?)
        let propertyName: PropertyName
        if let overriddenType {
            type = (.builtin(TypeName(overriddenType)), nil)
            propertyName = overridePropertyName
        } else {
            type = try typeIdentifier(for: schema, fallback: key, context: context)
            propertyName = makePropertyName(for: renamedKey, type: type.type)
        }

        let resolvedType = type.type
        let isOptional = !isRequired || isNullable(schema)

        var defaultValue: String?
        if plan.config.entities.defaultValues, resolvedType.isBool {
            defaultValue = (schema.defaultValue?.value as? Bool).map { $0 ? "true" : "false" }
        }

        let qualified = "\(context.parents.first?.name.rawValue ?? "").\(propertyName.rawValue.trimmingCharacters(in: .ticks))"
        let isIndirect = plan.config.entities.indirectProperties.contains(qualified)

        return Property(
            name: propertyName,
            type: resolvedType,
            isOptional: isOptional,
            key: key,
            defaultValue: defaultValue,
            metadata: .init(schema.coreContext),
            nested: type.nested,
            isIndirect: isIndirect
        )
    }

    func makePropertyName(for key: String, schema: JSONSchema) -> PropertyName {
        let propertyName = names.property(key)
        guard isBooleanSchema(schema), plan.config.useSwiftyPropertyNames else { return propertyName }
        return propertyName.asBoolean(acronyms: plan.config.acronyms)
    }

    func makePropertyName(for key: String, type: SwiftType) -> PropertyName {
        let propertyName = names.property(key)
        guard type.isBool, plan.config.useSwiftyPropertyNames else { return propertyName }
        return propertyName.asBoolean(acronyms: plan.config.acronyms)
    }

    func propertyTypeOverride(key: String, propertyName: PropertyName, context: MakeContext) -> String? {
        guard let entityName = context.parents.first?.name.rawValue else { return nil }
        let generatedName = propertyName.rawValue.trimmingCharacters(in: .ticks)
        let overrides = plan.config.entities.propertyTypeOverrides
        return overrides["\(entityName).\(generatedName)"] ?? overrides["\(entityName).\(key)"]
    }

    func isBooleanSchema(_ schema: JSONSchema) -> Bool {
        if case .boolean = schema.nonNullValue {
            return true
        }
        return false
    }

    func typeIdentifier(
        for schema: JSONSchema,
        fallback: String,
        context: MakeContext
    ) throws -> (type: SwiftType, nested: SwiftDecl?) {
        let declaration = try makeDeclaration(name: names.type(fallback), schema: schema, context: context)
        if let alias = declaration as? TypealiasDecl {
            return (alias.type, alias.nested)
        }
        return (.userDefined(declaration.name), declaration)
    }

    func referenceType(_ reference: JSONReference<JSONSchema>, context: MakeContext) throws -> SwiftType {
        guard let referenceName = reference.name else { throw GeneratorError("Reference name is missing") }
        let canInlineTypealias = !context.parents.contains(where: { $0.name.rawValue == referenceName })
        let cacheKey = ReferenceTypeCacheKey(
            referenceName: referenceName,
            canInlineTypealias: canInlineTypealias
        )
        if let cached = state.referenceTypes[cacheKey] {
            return cached
        }
        if let key = OpenAPI.ComponentKey(rawValue: referenceName), plan.document.components.schemas[key] == nil {
            let type = SwiftType.userDefined(TypeName("AnyJSON"))
            state.referenceTypes[cacheKey] = type
            return type
        }
        let typeName = entityTypeName(referenceName)
        let named = SwiftType.userDefined(typeName)
        // A recursive reference must keep its name when resolving an alias's underlying type.
        state.referenceTypes[cacheKey] = named
        guard canInlineTypealias, let schema = referencedSchema(for: reference),
              let underlying = try inlineTypealiasType(name: typeName, schema: schema, context: context)
        else { return named }
        let type: SwiftType = plan.config.inlineTypealiases ? underlying : .alias(typeName, underlying)
        state.referenceTypes[cacheKey] = type
        return type
    }

    func inlineTypealiasType(name: TypeName, schema: JSONSchema, context: MakeContext) throws -> SwiftType? {
        switch schema.nonNullValue {
        case .boolean:
            return .builtin("Bool")
        case let .number(info, _):
            return numberType(for: info.format)
        case let .integer(info, _):
            return integerType(for: info.format)
        case let .string(info, details):
            if plan.config.entities.stringEnums, info.allowedValues != nil {
                return nil
            }
            return stringType(for: info.format, encoding: details.contentEncoding)
        case let .array(_, details):
            guard let item = details.items else { throw GeneratorError("Missing array item type") }
            let itemName = names.type(singularized(name.rawValue))
            let itemType = try inlineTypealiasType(name: itemName, schema: item, context: context) ?? .userDefined(itemName)
            return .array(itemType, nullableElements: isNullable(item))
        case let .all(schemas, _), let .one(schemas, _), let .any(schemas, _):
            guard schemas.count == 1 else { return nil }
            return try inlineTypealiasType(name: name, schema: schemas[0], context: context)
        case let .reference(reference, _):
            return try referenceType(reference, context: context)
        case .null, .fragment:
            return .userDefined(TypeName("AnyJSON"))
        case let .object(_, details):
            return try inlineDictionaryType(name: name, details: details, context: context)
        case .not:
            throw GeneratorError("Unsupported schema 'not' for \(name.rawValue)")
        }
    }

    func inlineDictionaryType(
        name: TypeName,
        details: JSONSchema.ObjectContext,
        context: MakeContext
    ) throws -> SwiftType? {
        let additionalProperties = details.additionalProperties ?? .a(true)
        switch additionalProperties {
        case let .a(allowed):
            if !allowed, details.properties.isEmpty {
                return .builtin("Void")
            }
            guard details.properties.isEmpty else { return nil }
            return .dictionary(value: .userDefined(TypeName("AnyJSON")))
        case let .b(schema):
            let nestedName = names.type(singularized(name.rawValue))
            let valueType = try inlineTypealiasType(name: nestedName, schema: schema, context: context) ?? .userDefined(nestedName)
            return .dictionary(value: valueType, nullableValues: isNullable(schema))
        }
    }

    func referencedSchema(for reference: JSONReference<JSONSchema>) -> JSONSchema? {
        guard let name = reference.name, let key = OpenAPI.ComponentKey(rawValue: name) else { return nil }
        return plan.document.components.schemas[key]
    }

    func dictionaryType(
        key: String,
        details: JSONSchema.ObjectContext,
        context: MakeContext
    ) throws -> (type: SwiftType, nested: SwiftDecl?)? {
        let additionalProperties = details.additionalProperties ?? .a(true)
        switch additionalProperties {
        case let .a(allowed):
            if !allowed, details.properties.isEmpty {
                return (.builtin("Void"), nil)
            }
            if !details.properties.isEmpty {
                return nil
            }
            return (.dictionary(value: .userDefined(TypeName("AnyJSON"))), nil)
        case let .b(schema):
            let value = try typeIdentifier(for: schema, fallback: singularized(key), context: context)
            return (.dictionary(value: value.type, nullableValues: isNullable(schema)), value.nested)
        }
    }

    func isNullable(_ value: JSONSchema) -> Bool {
        var schema = value
        var visited = Set<JSONReference<JSONSchema>>()
        while !schema.nullable, case let .reference(reference, _) = schema.value,
              visited.insert(reference).inserted,
              let target = referencedSchema(for: reference)
        {
            schema = target
        }
        return schema.nullable
    }

    func discriminator(info: JSONSchemaContext, properties: [Property], context: MakeContext) throws -> Discriminator? {
        try info.discriminator.flatMap { discriminator in
            var mappings: [String: SwiftType] = [:]
            var cases: [String: PropertyName] = [:]
            mappings.reserveCapacity(discriminator.mapping?.count ?? 0)
            for (key, value) in discriminator.mapping ?? [:] {
                let type = try referenceType(discriminatorReference(value), context: context)
                mappings[key] = type
                cases[key] = properties.first { $0.type == type }?.name
            }
            return Discriminator(
                propertyName: discriminator.propertyName,
                mapping: mappings,
                cases: cases
            )
        }
    }

    func discriminatorReference(_ value: String) throws -> JSONReference<JSONSchema> {
        if value.hasPrefix("#") {
            return .internal(.path(.init(rawValue: value)))
        }
        if let url = URL(string: value) {
            return .external(url)
        }
        throw GeneratorError("Expected mapping value '\(value)' to be a valid reference")
    }

    func protocols(for entity: EntityDecl, context _: MakeContext) -> [String] {
        var protocols = plan.config.entities.conformances
        if plan.config.entities.automaticIdentifiable,
           entity.properties.contains(where: { $0.name.rawValue == "id" && $0.type.isBuiltin })
        {
            protocols.insert("Identifiable")
        }
        return orderedProtocols(protocols)
    }

    func renamedProperty(key: String, context: MakeContext) -> String {
        let names = context.parents.map(\.name.rawValue) + [key]
        for index in names.indices {
            let candidate = names[index...].joined(separator: ".")
            if let renamed = plan.config.rename.properties[candidate] {
                return renamed
            }
        }
        return key
    }
}
