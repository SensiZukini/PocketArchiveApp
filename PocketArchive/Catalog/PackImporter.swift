import Foundation
import CryptoKit

/// Imports a `.papack` asset pack (see pipeline/build_pack.py): free-space check, streaming
/// per-file SHA-256 verification into staging, resumable, then atomic activation.
///
/// A pack can come as one file or as numbered parts. Parts go in one at a time and in any order; staging keeps what is
/// in, and the installed catalog stays in use until nothing is missing. Files the installed catalog already has, byte for
/// byte, are taken from it, so a part that holds only those isn't needed.
enum CatalogLocation {
    static var base: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Catalog", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var active: URL { base.appendingPathComponent("active", isDirectory: true) }
    static var staging: URL { base.appendingPathComponent("staging", isDirectory: true) }
    static var hasActive: Bool { FileManager.default.fileExists(atPath: active.appendingPathComponent("catalog.sqlite").path) }
}

struct PackManifest: Codable {
    struct Entry: Codable { let path: String; let size: Int64; let sha256: String }
    let format: Int
    let pack_version: String
    let created: String
    let fixture: Bool
    let catalog_sha256: String
    let total_bytes: Int64
    let part: Int?               // format 2 and 3: this file is one part of the pack
    let parts: Int?
    let entries: [Entry]
}

/// What staging holds of a pack that isn't complete yet; kept in the staging folder.
struct StagedPack: Codable, Equatable {
    let catalogSHA: String
    var nextIndex = 0            // first file of the current pack file that isn't copied yet
    var version: String?         // the rest only for a pack in parts
    var created: String?
    var part: Int?
    var parts: Int?
    var done: [Int]?
    var needed: [Int]?

    var isInParts: Bool { parts != nil }
}

enum PackError: Error, LocalizedError {
    case badMagic, badManifest, unsupported(Int), fixturePack, insufficientSpace(need: Int64, have: Int64)
    case unsafePath(String), checksum(String), truncated, catalogInvalid(String), otherPackUnfinished(String), alreadyInstalled(String)
    var errorDescription: String? {
        switch self {
        case .badMagic: "This file is not a Pocket Archive pack."
        case .badManifest: "The pack's table of contents could not be read."
        case .unsupported(let v): "Pack format \(v) is not supported by this app version."
        case .fixturePack: "This is a test fixture pack, not a catalog."
        case .insufficientSpace(let need, let have):
            "Not enough free space: needs \(ByteCountFormatter.string(fromByteCount: need, countStyle: .file)), \(ByteCountFormatter.string(fromByteCount: have, countStyle: .file)) available."
        case .unsafePath(let p): "Pack contains an unsafe path: \(p)"
        case .checksum(let p): "Checksum mismatch for \(p). The pack file may be damaged; copy it again."
        case .truncated: "The pack file ends early. Copy it again."
        case .catalogInvalid(let m): "The catalog in the pack failed verification: \(m)"
        case .otherPackUnfinished(let v): "Pack \(v) isn't complete yet. Add its missing parts, or discard it first."
        case .alreadyInstalled(let v): "Pack \(v) is already installed."
        }
    }
}

struct PackProgress: Sendable { let done: Int; let total: Int; let bytes: Int64; let totalBytes: Int64; var part: Int? = nil; var parts: Int? = nil }

actor PackImporter {
    private static var stateURL: URL { CatalogLocation.staging.appendingPathComponent(".resume.json") }
    private static var installedURL: URL { CatalogLocation.active.appendingPathComponent(".pack.json") }
    static let magic = Data("PAPACK01".utf8)

    static func readManifest(_ h: FileHandle) throws -> (PackManifest, UInt64) {
        guard let m = try h.read(upToCount: 8), m == magic else { throw PackError.badMagic }
        guard let lenData = try h.read(upToCount: 8), lenData.count == 8 else { throw PackError.badManifest }
        let len = lenData.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }.littleEndian
        guard len < 200_000_000, let blob = try h.read(upToCount: Int(len)), blob.count == Int(len) else { throw PackError.badManifest }
        guard let manifest = try? JSONDecoder().decode(PackManifest.self, from: blob) else { throw PackError.badManifest }
        switch manifest.format {
        case 1: guard manifest.part == nil else { throw PackError.badManifest }
        case 2, 3: guard let part = manifest.part, let parts = manifest.parts, (2...99).contains(parts), (1...parts).contains(part) else { throw PackError.badManifest }
        default: throw PackError.unsupported(manifest.format)
        }
        return (manifest, 16 + len)
    }

    // MARK: A pack in parts

    private static func staged() -> StagedPack? { try? JSONDecoder().decode(StagedPack.self, from: Data(contentsOf: stateURL)) }
    /// The pack in parts that is waiting for more of them.
    static func unfinished() -> StagedPack? { staged().flatMap { $0.isInParts ? $0 : nil } }
    static func discardUnfinished() { try? FileManager.default.removeItem(at: CatalogLocation.staging) }
    /// The installed pack, if it came in parts. Up to build 47 it wasn't noted when the pack was made; a file of it that is
    /// still on the phone tells, and then it is noted.
    static func installed(completedBy packs: [LocalPack] = []) -> StagedPack? {
        guard var pack = try? JSONDecoder().decode(StagedPack.self, from: Data(contentsOf: installedURL)) else { return nil }
        if pack.created == nil, let created = packs.first(where: { $0.sha == pack.catalogSHA })?.created {
            pack.created = created
            try? JSONEncoder().encode(pack).write(to: installedURL, options: .atomic)
        }
        return pack
    }

    private struct PackFile { let path: String; let sha: String; let bytes: Int; let part: Int }
    /// Everything a catalog says belongs to it: the card pictures and, from format 3 on, the artwork, logos and scanner.
    private static func files(_ store: CatalogStore, inParts: Bool) -> [PackFile] {
        ["images", "pack_files"].flatMap { table in
            (try? store.db.query("SELECT file, sha256, bytes, \(inParts ? "part" : "0") FROM \(table)") {
                PackFile(path: $0.text(0), sha: $0.text(1), bytes: $0.int(2) ?? -1, part: $0.int(3) ?? 0)
            }) ?? []
        }
    }

    /// The parts still needed. Until part 1 brings the catalog that's every other part; after that, the ones with a file
    /// neither staging nor the installed catalog has. Files the installed catalog has are linked in, which takes no space.
    private static func partsNeeded(_ s: StagedPack) throws -> [Int] {
        let open = Set(1...(s.parts ?? 1)).subtracting(s.done ?? [])
        guard !open.contains(1) else { return open.sorted() }
        let fm = FileManager.default, staging = CatalogLocation.staging, active = CatalogLocation.active
        var installed: [String: String] = [:]
        if let old = try? CatalogStore(root: active) { for f in files(old, inParts: false) { installed[f.path] = f.sha } }
        var missing = Set<Int>(), folders = Set<String>()
        for f in files(try CatalogStore(root: staging), inParts: true) where open.contains(f.part) {
            guard isSafe(f.path) else { throw PackError.unsafePath(f.path) }
            let dest = staging.appendingPathComponent(f.path)
            if fm.fileExists(atPath: dest.path) { continue }
            let have = active.appendingPathComponent(f.path)
            // Catalogs before format 3 don't list their artwork and logos, so those few files are read to be sure.
            if size(of: have) == f.bytes, (installed[f.path] ?? sha256(of: have)) == f.sha {
                let folder = dest.deletingLastPathComponent()
                if folders.insert(folder.path).inserted { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
                if (try? fm.linkItem(at: have, to: dest)) != nil { continue }
            }
            missing.insert(f.part)
        }
        return missing.sorted()
    }

    private static func sha256(of url: URL) -> String? {
        (try? Data(contentsOf: url, options: .mappedIfSafe)).map { hex(SHA256.hash(data: $0)) }
    }
    private static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    private static func size(of url: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int }

    static func isSafe(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\\") && !path.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }

    /// Copies one pack file in. The catalog is installed when the pack is complete; until then `unfinished()` says what is
    /// missing. `allowFixture` is only for unit tests of the format.
    func importPack(from url: URL, allowFixture: Bool = false, progress: @Sendable @escaping (PackProgress) -> Void) async throws -> PackManifest {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let (manifest, dataStart) = try Self.readManifest(h)
        if manifest.fixture && !allowFixture { throw PackError.fixturePack }
        for e in manifest.entries where !Self.isSafe(e.path) { throw PackError.unsafePath(e.path) }
        if manifest.part ?? 1 == 1 { guard manifest.entries.first?.path == "catalog.sqlite" else { throw PackError.badManifest } }

        let fm = FileManager.default
        let staging = CatalogLocation.staging
        if manifest.part != nil, Self.installed()?.catalogSHA == manifest.catalog_sha256 { throw PackError.alreadyInstalled(manifest.pack_version) }
        var state: StagedPack
        if let s = Self.staged(), s.catalogSHA == manifest.catalog_sha256 { state = s }
        else {
            if let other = Self.unfinished() { throw PackError.otherPackUnfinished(other.version ?? "") }   // gigabytes of parts are never dropped unasked
            try? fm.removeItem(at: staging)
            state = StagedPack(catalogSHA: manifest.catalog_sha256)
        }
        if let part = manifest.part {
            if (state.done ?? []).contains(part) || state.needed.map({ !$0.contains(part) }) == true {
                if state.needed != [] { return manifest }
                state.nextIndex = manifest.entries.count   // everything is in, only the switch below didn't happen
            } else if state.part != part { state.nextIndex = 0 }
            state.version = manifest.pack_version; state.created = manifest.created; state.part = part; state.parts = manifest.parts
        }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        var excluded = URLResourceValues(); excluded.isExcludedFromBackup = true
        var folder = staging; try? folder.setResourceValues(excluded)   // parts can wait here for days
        try JSONEncoder().encode(state).write(to: Self.stateURL, options: .atomic)

        // Free space for what is still to be written, with a 10% margin.
        let remaining = manifest.entries.dropFirst(state.nextIndex).reduce(Int64(0)) { $0 + $1.size }
        let values = try CatalogLocation.base.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let have = values.volumeAvailableCapacityForImportantUsage ?? 0
        let need = remaining + remaining / 10
        if have < need { throw PackError.insufficientSpace(need: need, have: have) }

        var offset = dataStart + UInt64(manifest.entries.prefix(state.nextIndex).reduce(Int64(0)) { $0 + $1.size })
        try h.seek(toOffset: offset)
        var written = manifest.total_bytes - remaining
        for i in state.nextIndex..<manifest.entries.count {
            try Task.checkCancellation()
            let e = manifest.entries[i]
            let dest = staging.appendingPathComponent(e.path)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            let tmp = dest.appendingPathExtension("tmp")
            fm.createFile(atPath: tmp.path, contents: nil)
            let out = try FileHandle(forWritingTo: tmp)
            var hasher = SHA256()
            var left = e.size
            while left > 0 {
                let chunk = try h.read(upToCount: Int(min(left, 1 << 20))) ?? Data()
                if chunk.isEmpty { try? out.close(); throw PackError.truncated }
                hasher.update(data: chunk); try out.write(contentsOf: chunk)
                left -= Int64(chunk.count)
            }
            try out.close()
            guard Self.hex(hasher.finalize()) == e.sha256 else { try? fm.removeItem(at: tmp); throw PackError.checksum(e.path) }
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: tmp, to: dest)
            offset += UInt64(e.size); written += e.size
            state.nextIndex = i + 1
            if i % 250 == 0 || i == manifest.entries.count - 1 {
                try JSONEncoder().encode(state).write(to: Self.stateURL, options: .atomic)
                progress(PackProgress(done: i + 1, total: manifest.entries.count, bytes: written, totalBytes: manifest.total_bytes, part: manifest.part, parts: manifest.parts))
            }
        }

        if let part = manifest.part {
            state.done = Set((state.done ?? []) + [part]).sorted()
            state.part = nil; state.nextIndex = 0
            let needed = try Self.partsNeeded(state)
            state.needed = needed
            try JSONEncoder().encode(state).write(to: Self.stateURL, options: .atomic)
            if !needed.isEmpty { return manifest }
        }

        // Verify the catalog itself before activation.
        do {
            let store = try CatalogStore(root: staging)
            if store.isFixture && !allowFixture { throw PackError.fixturePack }
            guard store.meta["schema_version"] == "1" else { throw PackError.catalogInvalid("schema version") }
        } catch let e as PackError { throw e } catch { throw PackError.catalogInvalid(error.localizedDescription) }

        try Self.activateStaging()
        return manifest
    }

    /// Swap staging in as active; the previous catalog is removed only after the swap succeeds.
    static func activateStaging() throws {
        let fm = FileManager.default
        let active = CatalogLocation.active, staging = CatalogLocation.staging
        // A pack in parts leaves its note behind, so one of its parts can't start it over.
        if let s = unfinished(), let note = try? JSONEncoder().encode(s) { try? note.write(to: staging.appendingPathComponent(".pack.json")) }
        try? fm.removeItem(at: staging.appendingPathComponent(".resume.json"))
        var excluded = URLResourceValues(); excluded.isExcludedFromBackup = true
        var s = staging; try? s.setResourceValues(excluded)
        if fm.fileExists(atPath: active.path) {
            _ = try fm.replaceItemAt(active, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: active)
        }
    }
}
