import Foundation

/// One record read from a ZIP central directory.
public struct ZipCentralDirectoryEntry: Equatable, Sendable {
    public let path: String
    public let compressedSize: UInt64
    public let uncompressedSize: UInt64
    public let crc32: UInt32
    public let isDirectory: Bool
    public let isEncrypted: Bool
    public let isAES: Bool
    public let compressionMethod: UInt16
    public let flags: UInt16
    public let modificationDate: Date?
    public let localHeaderOffset: UInt64

    public init(
        path: String,
        compressedSize: UInt64,
        uncompressedSize: UInt64,
        crc32: UInt32,
        isDirectory: Bool,
        isEncrypted: Bool,
        isAES: Bool,
        compressionMethod: UInt16,
        flags: UInt16,
        modificationDate: Date?,
        localHeaderOffset: UInt64
    ) {
        self.path = path
        self.compressedSize = compressedSize
        self.uncompressedSize = uncompressedSize
        self.crc32 = crc32
        self.isDirectory = isDirectory
        self.isEncrypted = isEncrypted
        self.isAES = isAES
        self.compressionMethod = compressionMethod
        self.flags = flags
        self.modificationDate = modificationDate
        self.localHeaderOffset = localHeaderOffset
    }
}

/// Lightweight pure-Swift ZIP central directory reader.
///
/// Used to show per-entry compressed sizes, encryption flags and modification dates
/// in the Archive Explorer without any extra dependency.
public enum ZipCentralDirectory {

    private static let eocdSignature: UInt32 = 0x0605_4B50
    private static let zip64LocatorSignature: UInt32 = 0x0706_4B50
    private static let zip64EOCDSignature: UInt32 = 0x0606_4B50
    private static let centralHeaderSignature: UInt32 = 0x0201_4B50

    public static func parse(fileURL: URL) -> [ZipCentralDirectoryEntry]? {
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { return nil }
        return parse(data: data)
    }

    public static func parse(data: Data) -> [ZipCentralDirectoryEntry]? {
        guard data.count >= 22 else { return nil }
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [ZipCentralDirectoryEntry]? in
            guard let base = raw.baseAddress else { return nil }
            let bytes = base.assumingMemoryBound(to: UInt8.self)
            let count = raw.count

            func readU16(_ offset: Int) -> UInt16? {
                guard offset >= 0, offset + 2 <= count else { return nil }
                return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
            }
            func readU32(_ offset: Int) -> UInt32? {
                guard offset >= 0, offset + 4 <= count else { return nil }
                return UInt32(bytes[offset])
                    | (UInt32(bytes[offset + 1]) << 8)
                    | (UInt32(bytes[offset + 2]) << 16)
                    | (UInt32(bytes[offset + 3]) << 24)
            }
            func readU64(_ offset: Int) -> UInt64? {
                guard let low = readU32(offset), let high = readU32(offset + 4) else { return nil }
                return UInt64(low) | (UInt64(high) << 32)
            }

            // 1. Locate End Of Central Directory record.
            let minimumEOCD = Swift.max(0, count - 22 - 65535)
            var eocdOffset = -1
            var search = count - 22
            while search >= minimumEOCD {
                if readU32(search) == eocdSignature {
                    let commentLength = Int(readU16(search + 20) ?? 0)
                    if search + 22 + commentLength == count {
                        eocdOffset = search
                        break
                    }
                }
                search -= 1
            }
            guard eocdOffset >= 0 else { return nil }

            var entryCount = UInt64(readU16(eocdOffset + 10) ?? 0)
            var directorySize = UInt64(readU32(eocdOffset + 12) ?? 0)
            var directoryOffset = UInt64(readU32(eocdOffset + 16) ?? 0)

            // 2. ZIP64 support when the classic fields are saturated.
            if entryCount == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
                let locatorOffset = eocdOffset - 20
                if locatorOffset >= 0, readU32(locatorOffset) == zip64LocatorSignature,
                   let zip64EOCDOffset = readU64(locatorOffset + 8),
                   let offsetInt = Int(exactly: zip64EOCDOffset),
                   offsetInt >= 0, offsetInt + 56 <= count,
                   readU32(offsetInt) == zip64EOCDSignature {
                    entryCount = readU64(offsetInt + 32) ?? entryCount
                    directorySize = readU64(offsetInt + 40) ?? directorySize
                    directoryOffset = readU64(offsetInt + 48) ?? directoryOffset
                }
            }

            guard directoryOffset <= UInt64(count), directorySize <= UInt64(count) else { return nil }
            guard let start = Int(exactly: directoryOffset) else { return nil }
            let end = min(count, start + Int(directorySize))

            // 3. Walk central directory headers.
            var entries: [ZipCentralDirectoryEntry] = []
            var cursor = start
            var safety = 0
            while cursor + 46 <= end {
                safety += 1
                if safety > 1_000_000 { break }
                guard readU32(cursor) == centralHeaderSignature else { break }

                let flags = readU16(cursor + 8) ?? 0
                let method = readU16(cursor + 10) ?? 0
                let dosTime = readU16(cursor + 12) ?? 0
                let dosDate = readU16(cursor + 14) ?? 0
                let crc = readU32(cursor + 16) ?? 0
                var compressed = UInt64(readU32(cursor + 20) ?? 0)
                var uncompressed = UInt64(readU32(cursor + 24) ?? 0)
                let nameLength = Int(readU16(cursor + 28) ?? 0)
                let extraLength = Int(readU16(cursor + 30) ?? 0)
                let commentLength = Int(readU16(cursor + 32) ?? 0)
                var localOffset = UInt64(readU32(cursor + 42) ?? 0)

                let nameStart = cursor + 46
                guard nameStart + nameLength <= end else { break }
                let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
                let name = decodeName(nameData, isUTF8: (flags & 0x0800) != 0)

                // Parse extra fields for ZIP64 sizes / offsets.
                var extraCursor = nameStart + nameLength
                let extraEnd = extraCursor + extraLength
                while extraCursor + 4 <= extraEnd && extraCursor + 4 <= end {
                    let headerID = readU16(extraCursor) ?? 0
                    let fieldSize = Int(readU16(extraCursor + 2) ?? 0)
                    let fieldStart = extraCursor + 4
                    if headerID == 0x0001 {
                        var p = fieldStart
                        let fieldEnd = min(fieldStart + fieldSize, end)
                        if uncompressed == 0xFFFF_FFFF, p + 8 <= fieldEnd, let v = readU64(p) {
                            uncompressed = v; p += 8
                        }
                        if compressed == 0xFFFF_FFFF, p + 8 <= fieldEnd, let v = readU64(p) {
                            compressed = v; p += 8
                        }
                        if localOffset == 0xFFFF_FFFF, p + 8 <= fieldEnd, let v = readU64(p) {
                            localOffset = v
                        }
                    }
                    extraCursor = fieldStart + fieldSize
                }

                let isDirectory = name.hasSuffix("/")
                let isEncrypted = (flags & 0x0001) != 0
                let isAES = method == 99
                entries.append(ZipCentralDirectoryEntry(
                    path: name,
                    compressedSize: compressed,
                    uncompressedSize: uncompressed,
                    crc32: crc,
                    isDirectory: isDirectory,
                    isEncrypted: isEncrypted,
                    isAES: isAES,
                    compressionMethod: method,
                    flags: flags,
                    modificationDate: date(dosTime: dosTime, dosDate: dosDate),
                    localHeaderOffset: localOffset
                ))

                cursor = nameStart + nameLength + extraLength + commentLength
                if entries.count >= Int(entryCount) && entryCount > 0 { break }
            }

            if entryCount > 0 && entries.isEmpty { return nil }
            return entries
        }
    }

    private static func decodeName(_ data: Data, isUTF8: Bool) -> String {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let latin = String(data: data, encoding: .isoLatin1) { return latin }
        return ""
    }

    /// Converts MS-DOS date/time fields to a Date (interpreted in GMT for determinism).
    public static func date(dosTime: UInt16, dosDate: UInt16) -> Date? {
        guard dosDate != 0 || dosTime != 0 else { return nil }
        let year = Int((dosDate >> 9) & 0x7F) + 1980
        let month = Int((dosDate >> 5) & 0x0F)
        let day = Int(dosDate & 0x1F)
        let hour = Int((dosTime >> 11) & 0x1F)
        let minute = Int((dosTime >> 5) & 0x3F)
        let second = Int(dosTime & 0x1F) * 2
        guard month >= 1, month <= 12, day >= 1, day <= 31 else { return nil }
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return components.date
    }

    /// True when the ZIP looks like an iOS `.ipa`: it contains `Payload/<name>.app/...`.
    public static func containsIPAPayload(_ entries: [ZipCentralDirectoryEntry]) -> Bool {
        for entry in entries {
            let path = entry.path
            guard path.hasPrefix("Payload/") else { continue }
            let remainder = path.dropFirst("Payload/".count)
            guard let slash = remainder.firstIndex(of: "/") else { continue }
            let top = remainder[..<slash]
            if top.hasSuffix(".app") { return true }
        }
        return false
    }

    /// Convenience: checks a file on disk for an `.ipa` payload.
    public static func fileContainsIPAPayload(_ url: URL) -> Bool {
        guard let entries = parse(fileURL: url) else { return false }
        return containsIPAPayload(entries)
    }
}
