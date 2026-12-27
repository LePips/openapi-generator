import Foundation
import OpenAPIKit

extension CodeGen {
    func operationPathFileJobs() throws -> [PathFileJob] {
        let operations = try plan.document.paths.flatMap { path, item -> [(
            OpenAPI.Path,
            OpenAPI.PathItem,
            OpenAPI.HttpMethod,
            OpenAPI.Operation
        )] in
            guard shouldGeneratePath(path.rawValue) else { return [] }
            let resolved = try plan.document.components.lookup(item)
            return resolved.allOperations.map { method, operation in (path, resolved, method, operation) }
        }

        return try operations.compactMap { path, item, method, operation in
            guard !shouldRemoveDeprecated(operation.deprecated) else { return nil }
            let operationID = plan.config.rename.operations[operation.operationId ?? ""] ?? (operation.operationId ?? "")
            guard !operationID.isEmpty else { throw GeneratorError("OperationId is invalid or missing for \(path.rawValue)") }
            let declaration = try makeOperation(
                path: path,
                item: item,
                method: method,
                operation: operation,
                operationID: operationID,
                baseName: names.type(operationID),
                memberName: names.property(operationID)
            )
            let filename = names.type(operationID).rawValue
            return .operation(OperationPathFileJob(filename: filename, declaration: declaration))
        }
    }
}
