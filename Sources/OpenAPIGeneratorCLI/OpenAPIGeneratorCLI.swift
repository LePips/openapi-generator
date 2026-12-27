import ArgumentParser
import Foundation
import OpenAPIGeneratorCore

@main
struct OpenAPIGenerator: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "openapi-generator",
        abstract: "Generate Swift SDK sources from an OpenAPI document."
    )

    @Argument(help: "OpenAPI 3.0.x, 3.1.x or 3.2.x document in JSON or YAML format.")
    var input: String

    @Option(name: [.customShort("o"), .long], help: "Output directory for generated folders.")
    var output: String = "Sources"

    @Option(name: [.customShort("c"), .long], help: "Configuration in JSON or YAML format.")
    var config: String?

    mutating func run() async throws {
        let currentDirectory = URL(
            filePath: FileManager.default.currentDirectoryPath,
            directoryHint: .isDirectory
        )
        let inputURL = resolve(input, relativeTo: currentDirectory)
        let outputURL = resolve(output, relativeTo: currentDirectory)
        let configURL = config.map { resolve($0, relativeTo: currentDirectory) }

        let config = try configURL.flatMap { url in
            try FileDecoder<Configuration>(url: url).load()
        } ?? Configuration()

        let plan = try GenerationPlan(
            config: config,
            inputURL: inputURL,
            outputURL: outputURL
        )

        try plan.write(plan.generatedFiles())
    }

    private func resolve(_ path: String, relativeTo base: URL) -> URL {
        if path.hasPrefix("/") {
            return URL(filePath: path).standardizedFileURL
        }
        return base.appending(path: path).standardizedFileURL
    }
}
