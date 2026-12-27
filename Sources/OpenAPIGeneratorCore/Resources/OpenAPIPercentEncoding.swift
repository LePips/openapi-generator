import Foundation

enum OpenAPIPercentEncoding {
    private static let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// Percent-encode UTF-8, preserving only RFC 3986 unreserved characters.
    static func unreserved(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: allowed)
            ?? value.utf8.map { String(format: "%%%02X", $0) }.joined()
    }
}

extension String.StringInterpolation {
    mutating func appendInterpolation(segment value: some Any) {
        let segment = String(describing: value)
        switch segment {
        case ".": appendLiteral("%2E")
        case "..": appendLiteral("%2E%2E")
        default: appendLiteral(OpenAPIPercentEncoding.unreserved(segment))
        }
    }
}
