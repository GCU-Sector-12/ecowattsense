import Foundation

enum Format {
    /// 3347 mW -> "3.35 W"
    static func watts(_ milliwatts: Double) -> String {
        String(format: "%.2f W", milliwatts / 1000)
    }

    /// 2.01 -> "2.0 p", 250 -> "£2.50"
    static func pence(_ pence: Double) -> String {
        guard pence >= 100 else { return String(format: "%.1f p", pence) }
        return String(format: "£%.2f", pence / 100)
    }
}
