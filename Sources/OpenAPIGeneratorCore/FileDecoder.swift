import Foundation
import OpenAPIKit
import Yams

public struct FileDecoder<T: Decodable> {

    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func load() throws -> T {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw GeneratorError("Unable to read file at \(url.path). \(error)")
        }

        do {
            if url.pathExtension.lowercased() == "json" {
                let decoder = JSONDecoder()
                decoder.userInfo[VendorExtensionsConfiguration.enabledKey] = false
                return try decoder.decode(T.self, from: data)
            } else {
                return try YAMLDecoder().decode(T.self, from: data)
            }
        } catch let DecodingError.dataCorrupted(context) {
            // Yams wraps errors thrown by a Decodable initializer.
            let detail = context.underlyingError.map(String.init(describing:)) ?? context.debugDescription
            throw GeneratorError("Unable to decode \(url.path). \(detail)")
        } catch {
            throw GeneratorError("Unable to decode \(url.path). \(error)")
        }
    }
}
