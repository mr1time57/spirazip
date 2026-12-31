import Foundation

/// Persian text helpers for forgiving search matching.
public enum PersianText {

    /// Folds a string for search: unifies Arabic/Persian letter variants, removes diacritics
    /// and tatweel, converts Persian/Arabic digits to Latin digits and lowercases.
    public static func normalizeForSearch(_ text: String) -> String {
        let decomposed = text.precomposedStringWithCanonicalMapping
        var result = ""
        result.reserveCapacity(decomposed.count)
        for scalar in decomposed.unicodeScalars {
            let v = scalar.value
            // Skip Arabic diacritics (harakat) and tatweel.
            if (v >= 0x064B && v <= 0x0652) || v == 0x0640 || v == 0x0670 { continue }
            switch v {
            case 0x064A, 0x0649, 0x06CC, 0x0626: // ي ى ی ئ
                result.append("ی")
            case 0x0643, 0x06A9: // ك ک
                result.append("ک")
            case 0x0629, 0x06C0: // ة ۀ
                result.append("ه")
            case 0x0622, 0x0623, 0x0625, 0x0671: // آ أ إ ٱ
                result.append("ا")
            case 0x0624: // ؤ
                result.append("و")
            case 0x06C1, 0x06D5: // ہ ە
                result.append("ه")
            case 0x06F0...0x06F9: // Persian digits
                let digit = v - 0x06F0
                result.unicodeScalars.append(UnicodeScalar(48 + digit)!)
            case 0x0660...0x0669: // Arabic-Indic digits
                let digit = v - 0x0660
                result.unicodeScalars.append(UnicodeScalar(48 + digit)!)
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result.lowercased()
    }

    /// True when `name` contains `query` after folding both.
    public static func matches(name: String, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        return normalizeForSearch(name).contains(normalizeForSearch(trimmed))
    }

    /// Ensures a file/folder name is usable on iOS: rejects "/", ":", NUL and empty names.
    public static func isValidFileName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", trimmed != ".." else { return false }
        if trimmed.utf8.contains(0) { return false }
        if trimmed.contains("/") || trimmed.contains(":") { return false }
        return true
    }
}
