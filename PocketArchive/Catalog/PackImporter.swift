import Foundation
import CryptoKit

/// Imports a `.papack` asset pack (see pipeline/build_pack.py): free-space check, streaming
/// per-file SHA-256 verification into staging, resumable, then atomic activation.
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
    let entries: [Entry]
}

enum PackError: Error, LocalizedError {
    case badMagic, badManifest, unsupported(Int), fixturePack, insufficientSpace(need: Int64, have: Int64)
    case unsafePath(String), checksum(String), truncated, catalogInvalid(String)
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
        }
    }
}

struct PackProgress: Sendable { let done: Int; let total: Int; let bytes: Int64; let totalBytes: Int64 }

actor PackImporter {
    private struct Resume: Codable { let catalogSHA: String; var nextIndex: Int }
    static let magic = Data("PAPACK01".utf8)

    static func readManifest(_ h: FileHandle) throws -> (PackManifest, UInt64) {
        guard let m = try h.read(upToCount: 8), m == magic else { throw PackError.badMagic }
        guard let lenData = try h.read(upToCount: 8), lenData.count == 8 else { throw PackError.badManifest }
        let len = lenData.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }.littleEndian
        guard len < 200_000_000, let blob = try h.read(upToCount: Int(len)), blob.count == Int(len) else { throw PackError.badManifest }
        guard let manifest = try? JSONDecoder().decode(PackManifest.self, from: blob) else { throw PackError.badManifest }
        guard manifest.format == 1 else { throw PackError.unsupported(manifest.format) }
        return (manifest, 16 + len)
    }

    static func isSafe(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\\") && !path.split(separator: "/").contains { $0 == ".." || $0 == "." }
    }

    /// `allowFixture` is only for unit tests of the format.
    func importPack(from url: URL, allowFixture: Bool = false, progress: @Sendable @escaping (PackProgress) -> Void) async throws -> PackManifest {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let (manifest, dataStart) = try Self.readManifest(h)
        if manifest.fixture && !allowFixture { throw PackError.fixturePack }
        for e in manifest.entries where !Self.isSafe(e.path) { throw PackError.unsafePath(e.path) }
        guard manifest.entries.first?.path == "catalog.sqlite" else { throw PackError.badManifest }

        let fm = FileManager.default
        let staging = CatalogLocation.staging
        let resumeURL = staging.appendingPathComponent(".resume.json")
        var resume = (try? JSONDecoder().decode(Resume.self, from: Data(contentsOf: resumeURL)))
        if resume?.catalogSHA != manifest.catalog_sha256 {
            try? fm.removeItem(at: staging)
            resume = Resume(catalogSHA: manifest.catalog_sha256, nextIndex: 0)
        }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)

        // Free space for what is still to be written, with a 10% margin.
        let remaining = manifest.entries.dropFirst(resume!.nextIndex).reduce(Int64(0)) { $0 + $1.size }
        let values = try CatalogLocation.base.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let have = values.volumeAvailableCapacityForImportantUsage ?? 0
        let need = remaining + remaining / 10
        if have < need { throw PackError.insufficientSpace(need: need, have: have) }

        var offset = dataStart + UInt64(manifest.entries.prefix(resume!.nextIndex).reduce(Int64(0)) { $0 + $1.size })
        try h.seek(toOffset: offset)
        var written = manifest.total_bytes - remaining
        for i in resume!.nextIndex..<manifest.entries.count {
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
            let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            guard digest == e.sha256 else { try? fm.removeItem(at: tmp); throw PackError.checksum(e.path) }
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.moveItem(at: tmp, to: dest)
            offset += UInt64(e.size); written += e.size
            resume!.nextIndex = i + 1
            if i % 250 == 0 || i == manifest.entries.count - 1 {
                try JSONEncoder().encode(resume!).write(to: resumeURL, options: .atomic)
                progress(PackProgress(done: i + 1, total: manifest.entries.count, bytes: written, totalBytes: manifest.total_bytes))
            }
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
