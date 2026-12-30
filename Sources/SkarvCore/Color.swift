/// A color as in "#0a84ff". The parts go from 0 to 1.
public struct Color: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init?(_ text: String) {
        let digits = text.dropFirst()
        // UInt32 would also accept a sign.
        guard text.first == "#", digits.utf8.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }),
            let number = UInt32(digits, radix: 16)
        else { return nil }
        red = Double(number >> 16) / 255
        green = Double(number >> 8 & 0xFF) / 255
        blue = Double(number & 0xFF) / 255
    }
}

/// The line around the window that has the keyboard.
public struct BorderStyle: Equatable, Sendable {
    /// There is no border if this is 0.
    public var width = 3.0
    public var color = Color("#0a84ff")!
    /// The corners of the window itself. The line goes around them.
    public var radius = 16.0

    public init() {}
}
