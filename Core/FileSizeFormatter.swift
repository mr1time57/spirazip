import Foundation

/// Human-readable size, count and percentage formatting with Persian digits.
public enum FileSizeFormatter {

    private static let byteUnit = "بایت"
    private static let units = ["کیلوبایت", "مگابایت", "گیگابایت", "ترابایت", "پتابایت"]

    /// Converts Latin digits in a string to Persian digits.
    public static func persianDigits(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            if let digit = scalar.value >= 48 && scalar.value <= 57 ? Int(scalar.value - 48) : nil {
                result.unicodeScalars.append(UnicodeScalar(0x06F0 + digit)!)
                continue
            }
            switch scalar {
            case ".": result.append("٫")
            case ",": result.append("٬")
            case "%": result.append("٪")
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Formats a decimal number with fixed fraction digits using Latin separators, then converts to Persian digits.
    public static func persianNumber(_ value: Double, fractionDigits: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        let raw = formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(fractionDigits)f", value)
        return persianDigits(raw)
    }

    /// "۲.۴ مگابایت" style formatting (1024-based).
    public static func formatBytes(_ bytes: UInt64) -> String {
        if bytes < 1024 {
            return "\(persianDigits(String(bytes))) \(byteUnit)"
        }
        var value = Double(bytes) / 1024.0
        var unitIndex = 0
        while value >= 1024.0 && unitIndex < units.count - 1 {
            value /= 1024.0
            unitIndex += 1
        }
        let fraction = value < 100 ? 1 : 0
        return "\(persianNumber(value, fractionDigits: fraction)) \(units[unitIndex])"
    }

    /// Exact byte count with grouping: "۱٬۲۳۴ بایت".
    public static func formatExactBytes(_ bytes: UInt64) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        let raw = formatter.string(from: NSNumber(value: Double(bytes))) ?? String(bytes)
        return "\(persianDigits(raw)) \(byteUnit)"
    }

    public static func formatCount(_ count: Int) -> String {
        persianDigits(String(count))
    }

    /// "۷۸٪"
    public static func formatPercent(_ percent: Double) -> String {
        let rounded = Int(percent.rounded())
        return "\(persianDigits(String(rounded)))٪"
    }

    /// Percentage of size saved by compression (clamped 0...100), nil when original is zero.
    public static func savedPercent(compressed: UInt64, original: UInt64) -> Int? {
        guard original > 0 else { return nil }
        if compressed >= original { return 0 }
        let saved = (Double(original) - Double(compressed)) / Double(original) * 100.0
        return max(0, min(100, Int(saved.rounded())))
    }

    /// Ratio compressed / original, nil when original is zero.
    public static func compressionRatio(compressed: UInt64, original: UInt64) -> Double? {
        guard original > 0 else { return nil }
        return Double(compressed) / Double(original)
    }

    /// Persian summary such as "کاهش ۷۸٪" or "بدون کاهش حجم".
    public static func compressionSummary(compressed: UInt64, original: UInt64) -> String {
        guard let percent = savedPercent(compressed: compressed, original: original) else {
            return "بدون کاهش حجم"
        }
        if percent <= 0 { return "بدون کاهش حجم" }
        return "کاهش \(persianDigits(String(percent)))٪"
    }
}
