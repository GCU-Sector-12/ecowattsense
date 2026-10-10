import Foundation

enum Format {
    /// 3347 mW -> "3.35 W"
    static func watts(_ milliwatts: Double) -> String {
        String(format: "%.2f W", milliwatts / 1000)
    }
}
