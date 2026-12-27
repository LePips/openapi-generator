import Foundation
import OpenAPIGeneratorCore
import Testing

struct OpenAPIVersionTests {
    @Test(arguments: [
        "3.0.0", "3.0.1", "3.0.2", "3.0.3", "3.0.4", "3.0.99",
        "3.1.0", "3.1.1", "3.1.2", "3.1.99",
        "3.2.0", "3.2.1", "3.2.99"
    ], ["json", "yaml"])
    func `supported versions`(version: String, format: String) throws {
        let spec = format == "json" ? """
        {
          "info": { "title": "Test", "version": "7.8.9" },
          "openapi": "\(version)",
          "paths": {},
          "components": { "schemas": { "Item": {
            "type": "object", "properties": { "openapi": { "type": "string" } }
          } } }
        }
        """ : """
        info: { title: Test, version: 7.8.9 }
        openapi: \(version)
        paths: {}
        components:
          schemas:
            Item:
              type: object
              properties:
                openapi: { type: string }
        """
        let files = try generate(spec, format: format)
        #expect(files["Entities/Item.swift"]?.contains("openapi: String?") == true)
        #expect(files["Extensions/Info.swift"]?.contains("\"7.8.9\"") == true)
    }

    @Test(arguments: ["2.0", "3.1", "3.1.1-rc1", "3.1.x", "3.1.1.0", "3.3.0", "3.10.0", "4.0.0"], ["json", "yaml"])
    func `unsupported or malformed versions`(version: String, format: String) throws {
        let spec = format == "json" ? #"{"openapi":"\#(version)"}"# : "openapi: '\(version)'"
        let error = try #require(throws: GeneratorError.self) {
            try generate(spec, format: format)
        }
        #expect(error.message.contains(version))
        #expect(error.message.contains("3.0.x, 3.1.x or 3.2.x"))
    }

    @Test
    func `Swagger and missing versions`() throws {
        let swagger = try #require(throws: GeneratorError.self) {
            try generate("swagger: '2.0'", format: "yaml")
        }
        #expect(swagger.message.contains("Unsupported Swagger version 2.0"))
        let missing = try #require(throws: GeneratorError.self) {
            try generate(#"{"info":{"version":"3.1.1"}}"#, format: "json")
        }
        #expect(missing.message.contains("root `openapi`"))
    }

    @Test
    func `querystring parameters are reported instead of dropped`() throws {
        let spec = """
        openapi: 3.2.0
        info: { title: Test, version: 1.0.0 }
        paths:
          /items:
            get:
              operationId: listItems
              parameters:
                - name: filter
                  in: querystring
                  content:
                    application/x-www-form-urlencoded:
                      schema: { type: object }
              responses:
                "204": {}
        """
        let error = try #require(throws: GeneratorError.self) {
            try generate(spec, format: "yaml")
        }
        #expect(error.message.contains("querystring parameter 'filter'"))
    }

    @Test
    func `paths are required only in 3.0`() throws {
        let spec = """
        info: { title: Test, version: 1.0.0 }
        components:
          schemas:
            Item:
              type: object
              properties:
                label: { type: ["null", string] }
              required: [label]
        """
        for version in ["3.1.1", "3.2.1"] {
            let files = try generate("openapi: \(version)\n" + spec, format: "yaml")
            #expect(files["Entities/Item.swift"]?.contains("label: String?") == true)
        }
        let error = try #require(throws: GeneratorError.self) {
            try generate("openapi: 3.0.4\ninfo: { title: Test, version: 1.0.0 }", format: "yaml")
        }
        #expect(error.message.contains("paths"))
    }

    private func generate(_ spec: String, format: String) throws -> [String: String] {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "spec.\(format)")
        try spec.write(to: url, atomically: true, encoding: .utf8)
        let plan = try GenerationPlan(config: .init(), inputURL: url, outputURL: directory)
        return try Dictionary(uniqueKeysWithValues: plan.generatedFiles().map { ($0.relativePath, $0.contents) })
    }
}
