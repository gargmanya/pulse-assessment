import Foundation

/// Display formatting only. The app never does billing arithmetic.
enum Format {
    /// 450 → "₹4.50"
    static func rupees(_ paise: Int) -> String {
        let sign = paise < 0 ? "-" : ""
        let value = abs(paise)
        return "\(sign)₹\(value / 100).\(String(format: "%02d", value % 100))"
    }

    /// 75 → "1:15"
    static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):\(String(format: "%02d", s % 60))"
    }
}
