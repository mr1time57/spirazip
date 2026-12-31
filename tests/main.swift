import Foundation

// Pure-logic unit tests for SpiraZip Core.
// Run with: tests/run_tests.sh (compiles Core/*.swift + tests/main.swift with swiftc).

var passed = 0
var failed = 0
var currentSuite = ""

func suite(_ name: String) {
    currentSuite = name
    print("== \(name) ==")
}

func check(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("FAIL [\(currentSuite)] \(message) (line \(line))")
    }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, line: UInt = #line) {
    if actual == expected {
        passed += 1
    } else {
        failed += 1
        print("FAIL [\(currentSuite)] \(message): got \(actual), expected \(expected) (line \(line))")
    }
}

// MARK: - ArchiveSafety

suite("ArchiveSafety")
if case .success(let safe) = ArchiveSafety.validate(entryPath: "folder/file.txt") {
    checkEqual(safe.relativePath, "folder/file.txt", "plain relative path")
    checkEqual(safe.components, ["folder", "file.txt"], "plain components")
    check(!safe.isDirectory, "file not directory")
} else { check(false, "plain relative path should be safe") }

if case .success(let safe) = ArchiveSafety.validate(entryPath: "a\\b\\c.txt") {
    checkEqual(safe.relativePath, "a/b/c.txt", "windows backslashes normalised")
} else { check(false, "backslash path should be safe after normalisation") }

if case .success(let safe) = ArchiveSafety.validate(entryPath: "a//b/./c") {
    checkEqual(safe.relativePath, "a/b/c", "empty and dot segments dropped")
} else { check(false, "redundant separators should be safe") }

if case .success(let safe) = ArchiveSafety.validate(entryPath: "./readme") {
    checkEqual(safe.relativePath, "readme", "leading dot slash")
} else { check(false, "./readme should be safe") }

if case .success(let safe) = ArchiveSafety.validate(entryPath: "dir/") {
    checkEqual(safe.relativePath, "dir", "trailing slash trimmed")
    check(safe.isDirectory, "trailing slash marks directory")
} else { check(false, "dir/ should be safe") }

if case .failure(let issue) = ArchiveSafety.validate(entryPath: "../evil") {
    checkEqual(issue, .parentTraversal, "leading parent traversal rejected")
} else { check(false, "../evil must be rejected") }

if case .failure(let issue) = ArchiveSafety.validate(entryPath: "a/../../b") {
    checkEqual(issue, .parentTraversal, "nested parent traversal rejected")
} else { check(false, "a/../../b must be rejected") }

if case .failure(let issue) = ArchiveSafety.validate(entryPath: "/etc/passwd") {
    checkEqual(issue, .absolutePath, "absolute path rejected")
} else { check(false, "/etc/passwd must be rejected") }

if case .failure(let issue) = ArchiveSafety.validate(entryPath: "C:\\Windows\\win.ini") {
    checkEqual(issue, .windowsDrive, "windows drive rejected")
} else { check(false, "C:\\ path must be rejected") }

if case .failure(let issue) = ArchiveSafety.validate(entryPath: "a\u{0000}b") {
    checkEqual(issue, .nullByte, "null byte rejected")
} else { check(false, "null byte must be rejected") }

if case .failure(let issue) = ArchiveSafety.validate(entryPath: ".") {
    checkEqual(issue, .empty, "dot only is empty")
} else { check(false, "dot only must be rejected") }

if case .failure(let issue) = ArchiveSafety.validate(entryPath: "a/..\\b") {
    checkEqual(issue, .parentTraversal, "backslash parent traversal rejected")
} else { check(false, "mixed separator traversal must be rejected") }

checkEqual(ArchiveSafety.sanitizedRelativePath("ok/file.txt"), "ok/file.txt", "sanitized path")
check(ArchiveSafety.sanitizedRelativePath("../bad") == nil, "sanitized nil for traversal")
check(ArchiveSafety.isSafe(entryPath: "x/y"), "isSafe true")
check(!ArchiveSafety.isSafe(entryPath: "/x/y"), "isSafe false for absolute")

check(ArchiveSafety.isContained(rootPath: "/doc/out", candidatePath: "/doc/out/a.txt"), "contained file")
check(ArchiveSafety.isContained(rootPath: "/doc/out/", candidatePath: "/doc/out"), "contained same with trailing slash")
check(!ArchiveSafety.isContained(rootPath: "/doc/out", candidatePath: "/doc/outside/a.txt"), "sibling prefix not contained")
check(!ArchiveSafety.isContained(rootPath: "/doc/out", candidatePath: "/doc/out2"), "shared prefix not contained")
check(!ArchiveSafety.isContained(rootPath: "/doc/out", candidatePath: "/doc/out/../x"), "dot dot candidate not contained")

checkEqual(ArchiveSafety.join(rootPath: "/doc/out/", relativePath: "a/b"), "/doc/out/a/b", "join trailing slash root")
checkEqual(ArchiveSafety.join(rootPath: "/doc/out", relativePath: "a"), "/doc/out/a", "join plain root")

check(!ArchiveSafety.symlinkEscapesRoot(symlinkRelativePath: "a/link", target: "../x"), "symlink inside root")
check(ArchiveSafety.symlinkEscapesRoot(symlinkRelativePath: "link", target: "../../etc"), "symlink escapes with dot dot")
check(ArchiveSafety.symlinkEscapesRoot(symlinkRelativePath: "a/link", target: "/etc/passwd"), "absolute symlink escapes")
check(ArchiveSafety.symlinkEscapesRoot(symlinkRelativePath: "link", target: ".."), "symlink to parent escapes")
check(!ArchiveSafety.symlinkEscapesRoot(symlinkRelativePath: "a/link", target: "b/c"), "relative symlink stays inside")
check(ArchiveSafety.symlinkEscapesRoot(symlinkRelativePath: "a/link", target: "C:\\x"), "windows drive symlink escapes")

// MARK: - FormatDetector

suite("FormatDetector")
checkEqual(FormatDetector.format(forFileName: "archive.zip"), .zip, "zip")
checkEqual(FormatDetector.format(forFileName: "App.IPA"), .zip, "ipa case insensitive")
checkEqual(FormatDetector.format(forFileName: "data.7z"), .sevenZip, "7z")
checkEqual(FormatDetector.format(forFileName: "data.rar"), .rar, "rar")
checkEqual(FormatDetector.format(forFileName: "data.tar"), .tar, "tar")
checkEqual(FormatDetector.format(forFileName: "data.tar.gz"), .tarGz, "tar.gz")
checkEqual(FormatDetector.format(forFileName: "data.tgz"), .tarGz, "tgz")
checkEqual(FormatDetector.format(forFileName: "data.tar.bz2"), .tarBz2, "tar.bz2")
checkEqual(FormatDetector.format(forFileName: "data.tbz2"), .tarBz2, "tbz2")
checkEqual(FormatDetector.format(forFileName: "data.tar.xz"), .tarXz, "tar.xz")
checkEqual(FormatDetector.format(forFileName: "data.txz"), .tarXz, "txz")
checkEqual(FormatDetector.format(forFileName: "data.tar.zst"), .tarZst, "tar.zst")
checkEqual(FormatDetector.format(forFileName: "data.tzst"), .tarZst, "tzst")
checkEqual(FormatDetector.format(forFileName: "data.tar.lz4"), .tarLz4, "tar.lz4")
checkEqual(FormatDetector.format(forFileName: "notes.txt.gz"), .gzip, "gz")
checkEqual(FormatDetector.format(forFileName: "notes.txt.bz2"), .bzip2, "bz2")
checkEqual(FormatDetector.format(forFileName: "notes.txt.xz"), .xz, "xz")
checkEqual(FormatDetector.format(forFileName: "notes.txt.zst"), .zstd, "zst")
checkEqual(FormatDetector.format(forFileName: "disc.iso"), .iso, "iso")
checkEqual(FormatDetector.format(forFileName: "setup.cab"), .cab, "cab")
checkEqual(FormatDetector.format(forFileName: "initrd.cpio"), .cpio, "cpio")
checkEqual(FormatDetector.format(forFileName: "libfoo.ar"), .ar, "ar")
check(FormatDetector.format(forFileName: "photo.jpg") == nil, "jpg not archive")
check(FormatDetector.format(forFileName: "notes.txt") == nil, "txt not archive")
check(FormatDetector.format(forFileName: ".zip") == nil, "hidden dot zip not archive")
check(FormatDetector.format(forFileName: "zip") == nil, "bare zip word not archive")

// Multi-volume
checkEqual(FormatDetector.format(forFileName: "backup.part1.rar"), .rar, "rar part1")
checkEqual(FormatDetector.format(forFileName: "backup.part2.rar"), .rar, "rar part2")
checkEqual(FormatDetector.format(forFileName: "backup.r00"), .rar, "old rar r00")
checkEqual(FormatDetector.format(forFileName: "big.7z.001"), .sevenZip, "7z split 001")
checkEqual(FormatDetector.format(forFileName: "big.zip.002"), .zip, "zip split 002")

if let v = FormatDetector.multiVolumeInfo(forFileName: "backup.part2.rar") {
    checkEqual(v.kind, .rarNew, "part rar kind")
    checkEqual(v.baseName, "backup", "part rar base")
    checkEqual(v.partNumber, 2, "part rar number")
    check(!v.isFirstPart, "part2 not first")
} else { check(false, "backup.part2.rar must be multi-volume") }

if let v = FormatDetector.multiVolumeInfo(forFileName: "backup.part01.rar") {
    checkEqual(v.partNumber, 1, "zero padded part number")
    check(v.isFirstPart, "part01 is first")
} else { check(false, "backup.part01.rar must be multi-volume") }

if let v = FormatDetector.multiVolumeInfo(forFileName: "backup.r03") {
    checkEqual(v.kind, .rarOld, "old rar kind")
    checkEqual(v.partNumber, 5, "old rar r03 is part 5")
} else { check(false, "backup.r03 must be multi-volume") }

if let v = FormatDetector.multiVolumeInfo(forFileName: "big.7z.002") {
    checkEqual(v.kind, .sevenZipSplit, "7z split kind")
    checkEqual(v.baseName, "big", "7z split base")
    checkEqual(v.partNumber, 2, "7z split number")
} else { check(false, "big.7z.002 must be multi-volume") }

check(FormatDetector.multiVolumeInfo(forFileName: "plain.zip") == nil, "plain zip not multi-volume")
check(FormatDetector.isContinuationVolume("backup.part2.rar"), "part2 is continuation")
check(!FormatDetector.isContinuationVolume("backup.part1.rar"), "part1 is not continuation")
check(!FormatDetector.isContinuationVolume("plain.zip"), "plain zip not continuation")

checkEqual(FormatDetector.expectedFirstVolumeName(forFileName: "backup.part2.rar"), "backup.part1.rar", "expected first part rar")
checkEqual(FormatDetector.expectedFirstVolumeName(forFileName: "backup.part02.rar"), "backup.part01.rar", "expected first part rar padded")
checkEqual(FormatDetector.expectedFirstVolumeName(forFileName: "backup.r01"), "backup.rar", "expected first old rar")
checkEqual(FormatDetector.expectedFirstVolumeName(forFileName: "big.7z.002"), "big.7z.001", "expected first 7z split")
checkEqual(FormatDetector.expectedFirstVolumeName(forFileName: "big.zip.002"), "big.zip.001", "expected first zip split")
check(FormatDetector.expectedFirstVolumeName(forFileName: "backup.part1.rar") == nil, "first part has no expected first")

checkEqual(FormatDetector.firstVolumeName(forFileName: "backup.part2.rar", among: ["notes.txt", "Backup.Part1.rar", "backup.part2.rar"]), "Backup.Part1.rar", "first volume matched case-insensitively")
check(FormatDetector.firstVolumeName(forFileName: "backup.part2.rar", among: ["notes.txt"]) == nil, "no first volume found")

checkEqual(FormatDetector.decompressedOutputName(forArchiveFileName: "notes.txt.gz"), "notes.txt", "gunzip name")
checkEqual(FormatDetector.decompressedOutputName(forArchiveFileName: "backup.tar.gz"), "backup.tar", "gunzip tar name")
checkEqual(FormatDetector.decompressedOutputName(forArchiveFileName: "noext.gz"), "noext", "gunzip extensionless name")

checkEqual(FormatDetector.baseNameStrippingArchiveExtension("archive.part1.rar"), "archive", "base from part rar")
checkEqual(FormatDetector.baseNameStrippingArchiveExtension("photos.tar.gz"), "photos", "base from tar.gz")
checkEqual(FormatDetector.baseNameStrippingArchiveExtension("MyApp.ipa"), "MyApp", "base from ipa")
checkEqual(FormatDetector.baseNameStrippingArchiveExtension("x.zip.001"), "x", "base from split zip")
checkEqual(FormatDetector.baseNameStrippingArchiveExtension("my file.zip"), "my file", "base with spaces")
checkEqual(FormatDetector.baseNameStrippingArchiveExtension("plain"), "plain", "plain base unchanged")

checkEqual(FormatDetector.suggestedArchiveBaseName(for: [URL(fileURLWithPath: "/tmp/Photos")]), "Photos", "suggested single folder")
checkEqual(FormatDetector.suggestedArchiveBaseName(for: [URL(fileURLWithPath: "/tmp/notes.txt")]), "notes", "suggested single file strips extension")
checkEqual(FormatDetector.suggestedArchiveBaseName(for: [URL(fileURLWithPath: "/tmp/a"), URL(fileURLWithPath: "/tmp/b")]), "آرشیو", "suggested multiple")

// MARK: - FileSizeFormatter

suite("FileSizeFormatter")
checkEqual(FileSizeFormatter.formatBytes(0), "۰ بایت", "0 bytes")
checkEqual(FileSizeFormatter.formatBytes(512), "۵۱۲ بایت", "512 bytes")
checkEqual(FileSizeFormatter.formatBytes(1023), "۱۰۲۳ بایت", "1023 bytes")
checkEqual(FileSizeFormatter.formatBytes(1024), "۱٫۰ کیلوبایت", "1 KB")
checkEqual(FileSizeFormatter.formatBytes(1536), "۱٫۵ کیلوبایت", "1.5 KB")
checkEqual(FileSizeFormatter.formatBytes(1024 * 1024), "۱٫۰ مگابایت", "1 MB")
checkEqual(FileSizeFormatter.formatBytes(1_572_864), "۱٫۵ مگابایت", "1.5 MB")
checkEqual(FileSizeFormatter.formatBytes(1024 * 1024 * 100), "۱۰۰ مگابایت", "100 MB no decimals")
checkEqual(FileSizeFormatter.formatBytes(UInt64(1024) * 1024 * 1024 * 3), "۳٫۰ گیگابایت", "3 GB")
checkEqual(FileSizeFormatter.formatExactBytes(1234), "۱٬۲۳۴ بایت", "exact grouped bytes")
checkEqual(FileSizeFormatter.formatExactBytes(999), "۹۹۹ بایت", "exact small bytes")
checkEqual(FileSizeFormatter.formatCount(42), "۴۲", "count digits")
checkEqual(FileSizeFormatter.persianDigits("12.5%"), "۱۲٫۵٪", "persian digits with separators")
checkEqual(FileSizeFormatter.formatPercent(77.6), "۷۸٪", "percent rounding")
checkEqual(FileSizeFormatter.savedPercent(compressed: 220, original: 1000), 78, "saved percent")
check(FileSizeFormatter.savedPercent(compressed: 100, original: 0) == nil, "saved percent nil for empty original")
checkEqual(FileSizeFormatter.savedPercent(compressed: 1200, original: 1000), 0, "saved percent clamped at 0")
checkEqual(FileSizeFormatter.compressionRatio(compressed: 250, original: 1000), 0.25, "compression ratio")
check(FileSizeFormatter.compressionRatio(compressed: 1, original: 0) == nil, "ratio nil for zero")
checkEqual(FileSizeFormatter.compressionSummary(compressed: 220, original: 1000), "کاهش ۷۸٪", "summary saved")
checkEqual(FileSizeFormatter.compressionSummary(compressed: 1200, original: 1000), "بدون کاهش حجم", "summary bigger than original")
checkEqual(FileSizeFormatter.compressionSummary(compressed: 100, original: 0), "بدون کاهش حجم", "summary zero original")

// MARK: - ArchiveTreeBuilder

suite("ArchiveTreeBuilder")
let entries: [ArchiveEntryInfo] = [
    ArchiveEntryInfo(path: "docs/", isDirectory: true, uncompressedSize: 0),
    ArchiveEntryInfo(path: "docs/a.txt", isDirectory: false, uncompressedSize: 100, isEncrypted: true),
    ArchiveEntryInfo(path: "docs/sub/b.txt", isDirectory: false, uncompressedSize: 200),
    ArchiveEntryInfo(path: "root.txt", isDirectory: false, uncompressedSize: 50),
    ArchiveEntryInfo(path: "docs/../../evil.txt", isDirectory: false, uncompressedSize: 999, hasUnsafePath: true),
    ArchiveEntryInfo(path: "empty/", isDirectory: true, uncompressedSize: 0)
]
let tree = ArchiveTreeBuilder.build(from: entries)
checkEqual(tree.count, 3, "top level node count")
checkEqual(tree.map { $0.name }, ["docs", "empty", "root.txt"], "directories sorted first then files")
checkEqual(tree[0].totalSize, 300, "folder total size recursive")
checkEqual(tree[0].fileCount, 2, "folder file count recursive")
check(tree[0].isEncrypted, "folder reports encrypted descendant")
checkEqual(tree[0].children.map { $0.name }, ["sub", "a.txt"], "docs children sorted dirs first")
checkEqual(tree[1].children.count, 0, "empty folder has no children")
checkEqual(tree[1].fileCount, 0, "empty folder file count zero")
check(tree.first(where: { $0.path == "docs/../../evil.txt" }) == nil, "unsafe entry not in tree")

if let sub = ArchiveTreeBuilder.findNode(path: "docs/sub", in: tree) {
    checkEqual(sub.name, "sub", "find sub node")
    checkEqual(sub.children.first?.name, "b.txt", "sub child")
} else { check(false, "docs/sub should exist") }
check(ArchiveTreeBuilder.findNode(path: "missing", in: tree) == nil, "missing node nil")

let docsFiles = ArchiveTreeBuilder.files(below: "docs", in: tree)
checkEqual(docsFiles.count, 2, "files below docs")
checkEqual(Set(docsFiles.map { $0.name }), ["a.txt", "b.txt"], "files below docs names")
checkEqual(ArchiveTreeBuilder.files(below: "", in: tree).count, 3, "files below root")
checkEqual(ArchiveTreeBuilder.files(below: "empty", in: tree).count, 0, "files below empty")

if let rootFile = ArchiveTreeBuilder.findNode(path: "root.txt", in: tree) {
    let under = ArchiveTreeBuilder.entries(under: rootFile)
    checkEqual(under.count, 1, "entries under file node")
    checkEqual(under.first?.path, "root.txt", "entries under file path")
    check(!rootFile.isDirectory, "root file not directory")
} else { check(false, "root.txt should exist") }

let implicit = ArchiveTreeBuilder.build(from: [ArchiveEntryInfo(path: "a/b/c.txt", isDirectory: false, uncompressedSize: 10)])
checkEqual(implicit.count, 1, "implicit top folder")
checkEqual(implicit.first?.name, "a", "implicit first component")
checkEqual(implicit.first?.children.first?.name, "b", "implicit second component")
checkEqual(implicit.first?.children.first?.children.first?.name, "c.txt", "implicit leaf")
checkEqual(implicit.first?.totalSize, 10, "implicit total size")

// MARK: - ZipCentralDirectory

suite("ZipCentralDirectory")
if CommandLine.arguments.count > 1 {
    let fixtureURL = URL(fileURLWithPath: CommandLine.arguments[1])
    if let zipEntries = ZipCentralDirectory.parse(fileURL: fixtureURL) {
        checkEqual(zipEntries.count, 3, "fixture central directory entries")
        let byName = Dictionary(uniqueKeysWithValues: zipEntries.map { ($0.path, $0) })
        if let hello = byName["hello.txt"] {
            checkEqual(hello.uncompressedSize, 11, "hello.txt uncompressed size")
            checkEqual(hello.compressedSize, 11, "stored hello.txt compressed size")
            check(!hello.isDirectory, "hello not dir")
            check(!hello.isEncrypted, "hello not encrypted")
            check(!hello.isAES, "hello not AES")
            check(hello.modificationDate != nil, "hello has modification date")
        } else { check(false, "hello.txt missing from fixture") }
        if let data = byName["folder/data.bin"] {
            checkEqual(data.uncompressedSize, 4096, "data.bin size")
            check(data.compressedSize <= data.uncompressedSize, "deflated size smaller")
            checkEqual(data.compressionMethod, 8, "deflate method")
        } else { check(false, "folder/data.bin missing from fixture") }
        if let dir = byName["folder/"] {
            check(dir.isDirectory, "folder/ is directory")
        } else { check(false, "folder/ missing from fixture") }
        check(!ZipCentralDirectory.containsIPAPayload(zipEntries), "plain zip has no ipa payload")
    } else {
        check(false, "fixture zip should parse")
    }
} else {
    check(false, "fixture zip path argument missing")
}

// Hand-built central directory (AES encrypted entry) to test flags without external tools.
func buildCentralDirectory(entries: [(name: String, method: UInt16, flags: UInt16, crc: UInt32, compressed: UInt32, uncompressed: UInt32, dosTime: UInt16, dosDate: UInt16, offset: UInt32)]) -> Data {
    var data = Data()
    for e in entries {
        let nameData = Data(e.name.utf8)
        data.append(contentsOf: [0x50, 0x4B, 0x01, 0x02]) // signature
        data.append(contentsOf: [20, 3]) // version made by
        data.append(contentsOf: [20, 0]) // version needed
        appendU16(&data, e.flags)
        appendU16(&data, e.method)
        appendU16(&data, e.dosTime)
        appendU16(&data, e.dosDate)
        appendU32(&data, e.crc)
        appendU32(&data, e.compressed)
        appendU32(&data, e.uncompressed)
        appendU16(&data, UInt16(nameData.count))
        appendU16(&data, 0) // extra
        appendU16(&data, 0) // comment
        appendU16(&data, 0) // disk start
        appendU16(&data, 0) // internal attrs
        appendU32(&data, 0) // external attrs
        appendU32(&data, e.offset)
        data.append(nameData)
    }
    return data
}
func appendU16(_ data: inout Data, _ value: UInt16) {
    data.append(UInt8(value & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
}
func appendU32(_ data: inout Data, _ value: UInt32) {
    data.append(UInt8(value & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
    data.append(UInt8((value >> 16) & 0xFF))
    data.append(UInt8((value >> 24) & 0xFF))
}
func appendU64(_ data: inout Data, _ value: UInt64) {
    appendU32(&data, UInt32(value & 0xFFFF_FFFF))
    appendU32(&data, UInt32((value >> 32) & 0xFFFF_FFFF))
}

let cd = buildCentralDirectory(entries: [
    ("secret.txt", 99, 0x0001, 0x1234_5678, 120, 300, 0x0000, 0x5A21, 0),
    ("Payload/MyApp.app/Info.plist", 8, 0x0801, 0xAA, 50, 100, 0x4000, 0x5A21, 0)
])
var sample = Data()
sample.append(cd)
let eocdOffset = UInt32(sample.count)
sample.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
sample.append(contentsOf: [0, 0, 0, 0]) // disk numbers
appendU16(&sample, 2)
appendU16(&sample, 2)
appendU32(&sample, UInt32(cd.count))
appendU32(&sample, 0) // central directory offset
appendU16(&sample, 0) // comment length
if let parsed = ZipCentralDirectory.parse(data: sample) {
    checkEqual(parsed.count, 2, "hand-built central dir entries")
    checkEqual(parsed[0].path, "secret.txt", "aes entry path")
    check(parsed[0].isEncrypted, "aes entry encrypted flag")
    check(parsed[0].isAES, "aes method 99 flagged")
    checkEqual(parsed[0].compressedSize, 120, "aes compressed size")
    checkEqual(parsed[0].uncompressedSize, 300, "aes uncompressed size")
    checkEqual(parsed[0].crc32, 0x1234_5678, "aes crc")
    check(parsed[0].modificationDate != nil, "aes dos date parsed")
    check(ZipCentralDirectory.containsIPAPayload(parsed), "ipa payload detected")
    check(parsed[1].isEncrypted, "ipa entry encrypted via flag bit 0")
    check(!parsed[1].isAES, "ipa entry deflate not AES")
} else {
    check(false, "hand-built central directory should parse")
}

// ZIP64 saturated EOCD test
let cd64 = buildCentralDirectory(entries: [("big.bin", 0, 0, 0, 10, 20, 0, 0, 0)])
var sample64 = Data()
sample64.append(cd64)
let cdOffset64 = 0
let zip64Offset = UInt64(sample64.count)
sample64.append(contentsOf: [0x50, 0x4B, 0x06, 0x06]) // zip64 EOCD
appendU64(&sample64, 44) // size of zip64 EOCD record
appendU16(&sample64, 45) // version made
appendU16(&sample64, 45) // version needed
appendU32(&sample64, 0) // disk number
appendU32(&sample64, 0) // disk with cd
appendU64(&sample64, 1) // entries on disk
appendU64(&sample64, 1) // total entries
appendU64(&sample64, UInt64(cd64.count)) // cd size
appendU64(&sample64, UInt64(cdOffset64)) // cd offset
// Locator
sample64.append(contentsOf: [0x50, 0x4B, 0x06, 0x07])
sample64.append(contentsOf: [0, 0, 0, 0]) // disk with zip64 EOCD
appendU64(&sample64, zip64Offset)
appendU32(&sample64, 1) // total disks
// Saturated classic EOCD
sample64.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
sample64.append(contentsOf: [0, 0, 0, 0])
appendU16(&sample64, 0xFFFF)
appendU16(&sample64, 0xFFFF)
appendU32(&sample64, 0xFFFF_FFFF)
appendU32(&sample64, 0xFFFF_FFFF)
appendU16(&sample64, 0)
if let parsed64 = ZipCentralDirectory.parse(data: sample64) {
    checkEqual(parsed64.count, 1, "zip64 entry parsed")
    checkEqual(parsed64.first?.path, "big.bin", "zip64 entry path")
} else {
    check(false, "zip64 archive should parse")
}
check(ZipCentralDirectory.parse(data: Data([1, 2, 3])) == nil, "garbage data returns nil")

// MARK: - PersianText

suite("PersianText")
check(PersianText.matches(name: "گزارش سالانه.pdf", query: "سالانه"), "persian substring match")
check(PersianText.matches(name: "علي.txt", query: "علی"), "arabic yeh matches persian yeh")
check(PersianText.matches(name: "كتاب.pdf", query: "کتاب"), "arabic kaf matches persian kaf")
check(PersianText.matches(name: "کِتاب.pdf", query: "کتاب"), "diacritics ignored")
check(PersianText.matches(name: "file123.txt", query: "۱۲۳"), "persian digits query matches latin digits")
check(PersianText.matches(name: "PHOTO.JPG", query: "photo"), "case insensitive")
check(PersianText.matches(name: "anything", query: "   "), "blank query matches")
check(!PersianText.matches(name: "photo.jpg", query: "video"), "non matching query")
checkEqual(PersianText.normalizeForSearch("ي ك ة آ ۱۲3"), "ی ک ه ا 123", "normalisation result")

check(PersianText.isValidFileName("ok name.txt"), "valid name")
check(!PersianText.isValidFileName(""), "empty name invalid")
check(!PersianText.isValidFileName("   "), "blank name invalid")
check(!PersianText.isValidFileName("a/b"), "slash invalid")
check(!PersianText.isValidFileName("a:b"), "colon invalid")
check(!PersianText.isValidFileName(".."), "dot dot invalid")
check(!PersianText.isValidFileName("."), "dot invalid")

// MARK: - Summary

print("")
print("PASSED: \(passed)")
print("FAILED: \(failed)")
if failed > 0 {
    exit(1)
}
