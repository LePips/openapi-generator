import Foundation
import OpenAPIGeneratorCore
import Testing

extension GenerationPlan {
    func verifyGeneratedCode(main: String) throws {
        let files = try generatedFiles()
        try write(files)
        let mainURL = outputURL.appending(path: "main.swift")
        try main.write(to: mainURL, atomically: true, encoding: .utf8)
        let executableURL = outputURL.appending(path: "verify")
        let sourcePaths = files.filter { $0.relativePath.hasSuffix(".swift") }
            .map { outputURL.appending(path: $0.relativePath).path }
        try run("/usr/bin/env", arguments: ["swiftc"] + sourcePaths + [mainURL.path, "-o", executableURL.path])
        try run(executableURL.path, arguments: [])
    }

    private func run(_ executable: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(String(decoding: output, as: UTF8.self))")
    }
}
