import Foundation
import OpenAPIKit

extension CodeGen {
    struct RestPathJob {
        let types: [TypeName]
        let accessorName: PropertyName
        let component: String
        let path: OpenAPI.Path
        let components: [String]
        let isSubpath: Bool
        let item: OpenAPI.PathItem

        var type: TypeName {
            types.last ?? TypeName("Root")
        }

        var isTopLevel: Bool {
            components.count == 1
        }

        var filename: String {
            "Paths" + types.map(\.rawValue).joined()
        }
    }

    func restPathFileJobs() throws -> [PathFileJob] {
        try makeRestPathJobs().map { job in
            let operations: [PathOp] = job.isSubpath ? [] : try job.item.allOperations.compactMap { method, operation in
                guard !shouldRemoveDeprecated(operation.deprecated) else { return nil }
                let operationID = operation.operationId ?? ""
                return try makeOperation(
                    path: job.path,
                    item: job.item,
                    method: method,
                    operation: operation,
                    operationID: operationID,
                    baseName: names.type(method.rawValue.lowercased()),
                    memberName: names.property(method.rawValue.lowercased())
                )
            }
            return .rest(RestPathFileJob(job: job, operations: operations))
        }
    }

    func makeRestPathJobs() throws -> [RestPathJob] {
        guard !plan.document.paths.isEmpty else { return [] }

        let commonIndices = findCommonPathComponentCount()
        var jobs: [RestPathJob] = []
        var encountered = Set<String>()
        var generatedNames: [String: Int] = [:]

        for (path, item) in plan.document.paths {
            guard shouldGeneratePath(path.rawValue) else { continue }
            let resolved = try plan.document.components.lookup(item)
            let components = pathComponents(path)
            for index in components.indices where index >= commonIndices {
                let subcomponents = Array(components[...index])
                let subpathRawValue = rawPath(from: subcomponents)
                let isSubpath = index < components.endIndex - 1
                if isSubpath, documentContainsPath(subpathRawValue), shouldGeneratePath(subpathRawValue) {
                    continue
                }
                guard encountered.insert(subpathRawValue).inserted else { continue }

                var types = subcomponents.map(restPathTypeName)
                let typesKey = types.map(\.rawValue).joined(separator: ".")
                var accessorName = restPathAccessorName(for: components[index])
                if let count = generatedNames[typesKey] {
                    if let last = types.popLast() {
                        types.append(last.appending("\(count + 1)"))
                    }
                    accessorName = PropertyName(accessorName.rawValue + "\(count + 1)")
                    generatedNames[typesKey] = count + 1
                } else {
                    generatedNames[typesKey] = 1
                }

                jobs.append(RestPathJob(
                    types: types,
                    accessorName: accessorName,
                    component: components[index],
                    path: OpenAPI.Path(rawValue: subpathRawValue),
                    components: Array(components[commonIndices ... index]),
                    isSubpath: isSubpath,
                    item: resolved
                ))
            }
        }

        return jobs
    }

    func findCommonPathComponentCount() -> Int {
        guard plan.config.paths.removeRedundantPaths else { return 0 }
        let paths = plan.document.paths.map(\.key)
        guard let first = paths.first else { return 0 }
        let firstComponents = pathComponents(first)
        var commonIndices = 0

        for index in firstComponents.indices {
            let component = firstComponents[index]
            guard !component.contains("{") else { return commonIndices }
            for path in paths {
                let components = pathComponents(path)
                guard components.indices.contains(index), components[index] == component else {
                    return commonIndices
                }
                if components.indices.contains(index + 1), components[index + 1].contains("{") {
                    return commonIndices
                }
                if let item = plan.document.paths[OpenAPI.Path(rawValue: rawPath(from: Array(components[...index])))],
                   let resolved = try? plan.document.components.lookup(item),
                   !resolved.allOperations.isEmpty
                {
                    return commonIndices
                }
            }
            commonIndices += 1
        }
        return commonIndices
    }

    func renderRestPath(_ job: RestPathJob, operations: [PathOp]) throws -> String {
        let parentTypes = Array(job.types.suffix(job.components.count)).dropLast()
        let extensionOf = ([plan.config.paths.namespace] + parentTypes.map(\.rawValue)).joined(separator: ".")
        let accessor = try renderRestPathAccessor(job)
        let entity = renderRestPathEntity(job, operations: operations)
        return renderPathExtension(of: extensionOf, contents: [accessor, entity].joined(separator: "\n\n"))
    }

    func renderRestPathAccessor(_ job: RestPathJob) throws -> String {
        let available = try pathParameters(item: job.item, operation: job.item.allOperations.first?.1)
        let parameters = pathParameterNames(in: job.component).map { key in
            available[key] ?? PathParam(key: key, name: names.property(key), type: TypeName("String"))
        }
        let suffix = try pathExpression(job.isTopLevel ? job.path.rawValue : "/" + job.component, parameters: parameters)
        let expression = job.isTopLevel ? suffix : "self.path + \(suffix)"
        let ownership = job.isTopLevel ? "static " : ""
        let declaration: String
        if parameters.isEmpty {
            declaration = "var \(job.accessorName): \(job.type)"
        } else {
            let arguments = parameters.enumerated().map { index, parameter in
                "\(index == 0 ? "_ " : "")\(parameter.name): \(parameter.type)"
            }.joined(separator: ", ")
            declaration = "func \(job.accessorName)(\(arguments)) -> \(job.type)"
        }
        return """
        \(access)\(ownership)\(declaration) {
        \("\(job.type)(path: \(expression))".indented)
        }
        """
    }

    func renderRestPathEntity(_ job: RestPathJob, operations: [PathOp]) -> String {
        let operationMembers = operations.map(renderPathMember).joined(separator: "\n\n")
        let contents = [
            """
            /// Path: `\(job.path.rawValue)`
            \(access)let path: String
            """,
            operationMembers,
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")

        return """
        \(access)struct \(job.type.rawValue) {
        \(contents.indented)
        }
        """
    }

    func restPathTypeName(for component: String) -> TypeName {
        if component.isEmpty {
            return TypeName("Root")
        }
        if let parameter = pathParameterNames(in: component).first {
            return names.type("with \(component.replacingOccurrences(of: "{\(parameter)}", with: parameter))")
        }
        return names.type(component)
    }

    func restPathAccessorName(for component: String) -> PropertyName {
        if component.isEmpty {
            return PropertyName("root")
        }
        return names.property(pathParameterNames(in: component).first ?? component)
    }

    func pathParameterNames(in component: String) -> [String] {
        component.matches(of: /\{([^{}]+)\}/).map { String($0.1) }.removingDuplicates(by: \.self)
    }

    func pathComponents(_ path: OpenAPI.Path) -> [String] {
        let rawValue = path.rawValue.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if rawValue.isEmpty {
            return [""]
        }
        return rawValue.split(separator: "/").map(String.init)
    }

    func rawPath(from components: [String]) -> String {
        if components == [""] {
            return "/"
        }
        return "/" + components.joined(separator: "/")
    }

    func documentContainsPath(_ rawValue: String) -> Bool {
        plan.document.paths[OpenAPI.Path(rawValue: rawValue)] != nil
    }
}
