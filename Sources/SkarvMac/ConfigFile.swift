import Foundation
import SkarvCore

/// The config file of the user. skarv only reads it.
public struct ConfigFile: Sendable {
    public static let standard = ConfigFile(
        url: URL.homeDirectory.appending(path: ".config/skarv/skarv.toml"))
    public static let example = "https://github.com/nilssonr/skarv/blob/main/skarv.example.toml"

    public var url: URL

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case missing(path: String)
        case unreadable(path: String, reason: String)
        case mistake(path: String, ConfigError)

        public var description: String {
            switch self {
            case .missing(let path): "there is no config file. Create \(path), for example from \(ConfigFile.example)"
            case .unreadable(let path, let reason): "\(path) can't be read: \(reason)"
            case .mistake(let path, let error): "\(path), \(error)"
            }
        }
    }

    public func read() throws(Failure) -> Config {
        let path = (url.path as NSString).abbreviatingWithTildeInPath
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            throw .missing(path: path)
        } catch {
            throw .unreadable(path: path, reason: error.localizedDescription)
        }
        guard let text = String(validating: data, as: UTF8.self) else {
            throw .unreadable(path: path, reason: "it isn't UTF-8 text")
        }
        do {
            return try Config(toml: text)
        } catch {
            throw .mistake(path: path, error)
        }
    }
}
