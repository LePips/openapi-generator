import Foundation
import OpenAPIGeneratorCore
import Testing

struct GeneratedCodeTests {
    @Test
    func `OpenAPI 3.1.1 schemas and path item references`() throws {
        var config = Configuration()
        config.paths.imports = ["Foundation"]
        config.extensions.emit = [.info, .pathsNamespace, .stringCodingKey]

        try verify("openapi-3.1.1.yaml", config: config, main: #"""
        import Foundation

        public struct Request<Response> {
            let path: String
            let method: String
            let id: String
        }

        let request: Request<Widget> = Paths.getWidget(id: 42)
        precondition(request.path == "/widgets/42")
        let json = #"{"id":42,"name":null,"rating":4.5,"owner":{"name":"Sam"},"data":"QQ==","tags":["a",null]}"#
        let widget = try JSONDecoder().decode(Widget.self, from: Data(json.utf8))
        precondition(widget.id == 42 && widget.name == nil && widget.rating == 4.5)
        precondition(widget.owner?.name == "Sam" && widget.tags == ["a", nil])
        precondition(widget.data == Data("A".utf8))
        precondition(Info().version.description == "7.8.9")
        precondition(Info().summary == "Widget catalog" && Info().license.identifier == "MIT")
        """#)
    }

    @Test(arguments: [Paths.Style.operations, .rest])
    func `OpenAPI 3.2 methods and media type references`(style: Paths.Style) throws {
        var config = Configuration()
        config.paths.style = style
        config.paths.imports = ["Foundation"]
        config.extensions.emit = [.pathsNamespace]
        let query = style == .rest ? "Paths.widgets.query(42)" : "Paths.findWidgets(42)"
        let copy = style == .rest ? "Paths.widgets.copy" : "Paths.copyWidgets"

        try verify("openapi-3.2.1.yaml", config: config, main: #"""
        public struct Request<Response> {
            let method: String
            let body: Int?
            init(path: String, method: String, body: Int? = nil, id: String) {
                self.method = method
                self.body = body
            }
        }

        let query: Request<Int?> = \#(query)
        let copy: Request<Void> = \#(copy)
        precondition(query.method == "QUERY" && query.body == 42)
        precondition(copy.method == "COPY" && copy.body == nil)
        """#)
    }

    @Test(arguments: [true, false])
    func `nullable dictionary entries`(inline: Bool) throws {
        var config = Configuration()
        config.generate = [.entities]
        config.inlineTypealiases = inline
        config.rename.entities = ["LabelMap": "Labels"]
        config.extensions.emit = [.stringCodingKey]

        try verify("nullable-dictionary-values.yaml", config: config, main: #"""
        import Foundation

        func decode(_ json: String) throws -> Maps {
            try JSONDecoder().decode(Maps.self, from: Data(json.utf8))
        }

        let value = try decode(#"{"counts":{"a":{"x":1},"b":null},"groups":[{"bad":null,"ok":{"x":null}}],"labels":{"a":"A","b":null}}"#)
        precondition(value.counts == ["a": ["x": 1]])
        precondition(value.groups == [["ok": [:]]])
        precondition(value.labels == ["a": "A"])
        let missing = try decode(#"{"counts":{}}"#)
        let empty = try decode(#"{"counts":{},"labels":{"a":null}}"#)
        precondition(missing.labels == nil && empty.labels == [:])
        for json in [#"{"counts":{"a":{"x":null}}}"#, #"{"counts":{},"labels":{"a":1}}"#] {
            do {
                _ = try decode(json)
                fatalError("Expected invalid dictionary value to throw")
            } catch is DecodingError {}
        }
        """#)
    }

    @Test(arguments: [Paths.Style.operations, .rest], [true, false])
    func `path segments and queries`(style: Paths.Style, customFormatter: Bool) throws {
        var config = Configuration()
        config.paths.style = style
        config.paths.imports = ["Foundation"]
        config.extensions.emit = [.pathsNamespace]
        config.dataTypes.integer["int64"] = "Int64"
        config.extensions.queryDateFormatter = customFormatter ? "APIDates" : nil
        let request = style == .rest
            ? "Paths.tracks.name(name, part: 42).get(options: options, path: \"extra\")"
            : "Paths.getTrack(name: name, part: 42, options: options, path: \"extra\")"

        try verify("path-segments.yaml", config: config, main: #"""
        import Foundation

        public struct Request<Response> {
            let path: String
            let method: String
            let query: [(String, String?)]
            let id: String
        }
        enum APIDates {
            static func string(from value: Date) -> String { "custom" }
        }

        let name = "a/b%2F?# é"
        let options = ["codec": "a+b"]
        let track = \#(request)
        precondition(track.path == "/tracks/a%2Fb%252F%3F%23%20%C3%A9.42")
        precondition(track.query.count == 2 && track.query[0] == ("options[codec]", "a+b"))
        precondition(track.query[1] == ("path", "extra"))
        precondition("\(segment: ".")/\(segment: "..")" == "%2E/%2E%2E")
        let encoder = URLQueryEncoder()
        encoder.encode(Date(timeIntervalSince1970: 0.125), forKey: "since")
        encoder.encode("a+b", forKey: "q")
        precondition(encoder.percentEncodedQuery == "since=\#(customFormatter ? "custom" : "1970-01-01T00:00:00.125Z")&q=a%2Bb")
        """#)
    }

    private func verify(_ spec: String, config: Configuration, main: String) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try #require(Bundle.module.resourceURL?.appending(path: "Specs/\(spec)"))
        try GenerationPlan(config: config, inputURL: url, outputURL: directory).verifyGeneratedCode(main: main)
    }
}
