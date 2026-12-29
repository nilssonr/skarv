/// The sizes below which the windows of an app are no longer useful.
public struct SizeRules: Equatable, Sendable {
    public struct Rule: Equatable, Sendable {
        /// A name or a bundle identifier.
        public var app: String
        public var size: Size
    }

    /// The last rule for an app counts.
    public private(set) var rules: [Rule]

    /// The sidebar and the toolbar of Finder leave room for only a few files in a small window.
    public init() {
        rules = [Rule(app: "com.apple.finder", size: Size(width: 600, height: 350))]
    }

    public mutating func add(_ size: Size, for app: String) {
        rules.append(Rule(app: app, size: size))
    }

    public func minimum(name: String, bundle: String) -> Size? {
        rules.last { $0.app == name || $0.app == bundle }?.size
    }
}
