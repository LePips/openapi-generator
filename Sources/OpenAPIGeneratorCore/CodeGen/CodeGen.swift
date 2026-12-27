import Foundation
import OpenAPIKit30

public final class CodeGen {
    let plan: GenerationPlan
    let names: NameResolver
    var state: BuildState

    public init(plan: GenerationPlan) {
        self.plan = plan
        names = NameResolver(config: plan.config)
        state = BuildState(config: plan.config)
    }

    public func generate() throws -> GeneratedSourceBundle {
        var entities = try plan.config.generate.contains(.entities) ? makeEntities() : []
        var pathJobs = try plan.config.generate.contains(.paths) ? pathFileJobs() : []
        try applySharedShapeDeduplication(entities: &entities, pathJobs: &pathJobs)
        let files = try renderEntityFiles(entities) + renderPathFiles(pathJobs)
        return GeneratedSourceBundle(files: files, usage: state.usage)
    }
}

enum PathFileJob {
    case operation(OperationPathFileJob)
    case rest(RestPathFileJob)
}

struct OperationPathFileJob {
    let filename: String
    var declaration: PathOp
}

struct RestPathFileJob {
    let job: CodeGen.RestPathJob
    var operations: [PathOp]
}

struct BuildState {
    var usage = GenerationUsage()
    var referenceTypes: [ReferenceTypeCacheKey: SwiftType] = [:]
    let excludedEntities: Set<String>
    let excludedPropertiesByEntity: [String: Set<String>]

    init(config: Configuration) {
        excludedEntities = Set(config.entities.exclude.compactMap { $0.child == nil ? $0.parent : nil })

        var excludedPropertiesByEntity: [String: Set<String>] = [:]
        for path in config.entities.exclude {
            guard let child = path.child else { continue }
            excludedPropertiesByEntity[path.parent, default: []].insert(child)
        }
        self.excludedPropertiesByEntity = excludedPropertiesByEntity
    }
}

struct ReferenceTypeCacheKey: Hashable {
    let referenceName: String
    let canInlineTypealias: Bool
}
