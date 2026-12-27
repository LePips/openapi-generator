import Foundation
import OpenAPIKit

public struct HelperFile: Sendable {
    public static func files(for plan: GenerationPlan, usage: GenerationUsage = .init()) throws -> [GeneratedFile] {
        let config = plan.config
        let enabled = config.extensions.emit
        var files: [GeneratedFile] = []

        func append(_ name: String, contents: String? = nil) throws {
            let source = try contents ?? template(named: name)
            let body = [config.fileHeader.trimmedForSource, source.trimmedForSource].filter { !$0.isEmpty }.joined(separator: "\n\n")
            files.append(GeneratedFile(relativePath: "Extensions/\(name).swift", contents: body + "\n"))
        }

        if enabled.contains(.anyJSON) {
            try append("AnyJSON")
        }
        if enabled.contains(.stringCodingKey), config.entities.codingStrategy == .stringCodingKey {
            try append("StringCodingKey")
        }
        if enabled.contains(.pathsNamespace) {
            try append(config.paths.namespace, contents: "\(config.access.rawValue) enum \(config.paths.namespace) {}")
        }
        if usage.usesPathSegments {
            try append("OpenAPIPercentEncoding")
        }
        if enabled.contains(.indirect) {
            try append("Indirect")
        }
        if enabled.contains(.info) {
            try append(config.extensions.infoName, contents: infoSource(for: plan))
        }
        if usage.usesQueryEncoder {
            let dateString = config.extensions.queryDateFormatter.map { "\($0).string(from: value)" }
                ?? "Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(value)"
            try append(
                "URLQueryEncoder",
                contents: template(named: "URLQueryEncoder").replacingOccurrences(of: "<#ISO8601DateString#>", with: dateString)
            )
        }
        return files
    }

    private static func template(named name: String) throws -> String {
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: "swift",
            subdirectory: "Resources"
        ) else {
            throw GeneratorError("Missing helper file template: \(name).swift")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }
}

private extension HelperFile {
    static func infoSource(for plan: GenerationPlan) throws -> String {
        let info = plan.document.info
        let target = plan.config.extensions.infoExtension
        let typeName = target ?? plan.config.extensions.infoName
        let declaration = target.map { "extension \($0)" } ?? "public struct \(typeName): Sendable"

        var properties = [
            computedProperty(name: "title", type: "String", expression: info.title.swiftStringLiteral),
        ]

        var nestedTypes: [String] = []

        if let summary = info.summary {
            properties.append(computedProperty(name: "summary", type: "String", expression: summary.swiftStringLiteral))
        }

        if let description = info.description {
            properties.append(computedProperty(name: "description", type: "String", expression: description.swiftStringLiteral))
        }

        if let termsOfService = info.termsOfService {
            properties.append(computedProperty(name: "termsOfService", type: "URL", expression: urlExpression(termsOfService)))
        }

        if let contact = info.contact {
            properties.append(computedProperty(
                name: "contact",
                type: "Contact",
                expression: contactExpression(contact, typeName: typeName)
            ))
            nestedTypes.append(contactType(for: contact))
        }

        if let license = info.license {
            properties.append(computedProperty(
                name: "license",
                type: "License",
                expression: licenseExpression(license, typeName: typeName)
            ))
            nestedTypes.append(licenseType(for: license))
        }

        properties.append(computedProperty(name: "version", type: "Version", expression: info.version.swiftStringLiteral))
        try nestedTypes.insert(template(named: "Version").trimmedForSource, at: 0)

        return """
        import Foundation

        \(declaration) {
        \(properties.joined(separator: "\n").indented(count: 1))

        \(nestedTypes.joined(separator: "\n\n").indented(count: 1))
        }
        """
    }

    static func computedProperty(name: String, type: String, expression: String) -> String {
        """
        public var \(name): \(type) {
        \(expression.indented)
        }
        """
    }

    static func contactExpression(_ contact: OpenAPI.Document.Info.Contact, typeName: String) -> String {
        let arguments = [
            contact.name.map { "name: \($0.swiftStringLiteral)" },
            contact.url.map { "url: \(urlExpression($0))" },
            contact.email.map { "email: \($0.swiftStringLiteral)" },
        ].compactMap(\.self)
        return "\(typeName).Contact(\(arguments.joined(separator: ", ")))"
    }

    static func licenseExpression(_ license: OpenAPI.Document.Info.License, typeName: String) -> String {
        var arguments = ["name: \(license.name.swiftStringLiteral)"]
        switch license.identifier {
        case let .url(url):
            arguments.append("url: \(urlExpression(url))")
        case let .spdx(identifier):
            arguments.append("identifier: \(identifier.swiftStringLiteral)")
        case nil:
            break
        }
        return "\(typeName).License(\(arguments.joined(separator: ", ")))"
    }

    static func contactType(for contact: OpenAPI.Document.Info.Contact) -> String {
        var properties: [String] = []
        var initParameters: [String] = []
        var assignments: [String] = []

        if contact.name != nil {
            properties.append("public let name: String")
            initParameters.append("name: String")
            assignments.append("self.name = name")
        }
        if contact.url != nil {
            properties.append("public let url: URL")
            initParameters.append("url: URL")
            assignments.append("self.url = url")
        }
        if contact.email != nil {
            properties.append("public let email: String")
            initParameters.append("email: String")
            assignments.append("self.email = email")
        }

        let initializer = if initParameters.isEmpty {
            "public init() {}"
        } else {
            """
            public init(
            \(initParameters.map { "\($0.indented(count: 1))" }.joined(separator: ",\n"))
            ) {
            \(assignments.joined(separator: "\n").indented)
            }
            """
        }

        return """
        public struct Contact: Sendable {
        \(properties.joined(separator: "\n").indented)

        \(initializer.indented)
        }
        """
    }

    static func licenseType(for license: OpenAPI.Document.Info.License) -> String {
        var properties = ["public let name: String"]
        var initParameters = ["name: String"]
        var assignments = ["self.name = name"]

        switch license.identifier {
        case .url:
            properties.append("public let url: URL")
            initParameters.append("url: URL")
            assignments.append("self.url = url")
        case .spdx:
            properties.append("public let identifier: String")
            initParameters.append("identifier: String")
            assignments.append("self.identifier = identifier")
        case nil:
            break
        }

        return """
        public struct License: Sendable {
        \(properties.joined(separator: "\n").indented)

            public init(
        \(initParameters.map { "\($0.indented(count: 2))" }.joined(separator: ",\n"))
            ) {
        \(assignments.joined(separator: "\n").indented(count: 2))
            }
        }
        """
    }

    static func urlExpression(_ url: URL) -> String {
        "URL(string: \(url.absoluteString.swiftStringLiteral))!"
    }
}
