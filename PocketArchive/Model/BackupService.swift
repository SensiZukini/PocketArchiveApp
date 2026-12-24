import Foundation
import SwiftData

/// JSON backup of private user data. Restore always writes a recoverable backup first.
enum BackupService {
    struct HoldingDTO: Codable {
        var cardID: String; var variantID: String?; var condition: String; var quantity: Int
        var gradingCompany: String; var grade: String; var certNumber: String
        var purchasePrice: Double?; var currency: String; var purchaseDate: Date?; var seller: String
        var storageLocation: String; var notes: String; var createdAt: Date
    }
    struct WishDTO: Codable {
        var kind: String; var cardID: String?; var variantID: String?; var paintingID: String?; var languageLimit: String?
        var minCondition: String; var quantity: Int; var priority: Int; var targetPrice: Double?; var currency: String
        var notes: String; var state: String; var history: String; var displayName: String; var createdAt: Date
    }
    struct BinderDTO: Codable {
        var name: String; var mode: String; var representative: String; var wcd: Bool; var jumbo: Bool; var errors: Bool
        var source: String; var layout: Data; var createdAt: Date
        var firstPageLeft: Bool?          // since build 48
    }
    struct PickDTO: Codable { var artKey: String; var cardID: String; var state: String; var blind: Bool; var revealedAt: Date?; var decidedAt: Date }
    struct ListDTO: Codable { var name: String; var kind: String; var parameter: String; var cardIDs: [String]; var createdAt: Date }
    struct Backup: Codable {
        var format = 1; var created = Date()
        var holdings: [HoldingDTO]; var wishes: [WishDTO]; var binders: [BinderDTO]; var lists: [ListDTO]
        var picks: [PickDTO]?             // since build 48; older files have none
    }

    static var backupDir: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func snapshot(_ ctx: ModelContext) throws -> Backup {
        Backup(
            holdings: try ctx.fetch(FetchDescriptor<Holding>()).map {
                HoldingDTO(cardID: $0.cardID, variantID: $0.variantID, condition: $0.conditionRaw, quantity: $0.quantity, gradingCompany: $0.gradingCompany,
                           grade: $0.grade, certNumber: $0.certNumber, purchasePrice: $0.purchasePrice, currency: $0.currency, purchaseDate: $0.purchaseDate,
                           seller: $0.seller, storageLocation: $0.storageLocation, notes: $0.notes, createdAt: $0.createdAt)
            },
            wishes: try ctx.fetch(FetchDescriptor<WishlistEntry>()).map {
                WishDTO(kind: $0.kindRaw, cardID: $0.cardID, variantID: $0.variantID, paintingID: $0.paintingID, languageLimit: $0.languageLimit,
                        minCondition: $0.minConditionRaw, quantity: $0.quantity, priority: $0.priority, targetPrice: $0.targetPrice, currency: $0.currency,
                        notes: $0.notes, state: $0.stateRaw, history: $0.historyJSON, displayName: $0.displayName, createdAt: $0.createdAt)
            },
            binders: try ctx.fetch(FetchDescriptor<Binder>()).map {
                BinderDTO(name: $0.name, mode: $0.modeRaw, representative: $0.representativeRaw, wcd: $0.includeWorldChampionship, jumbo: $0.includeJumbo,
                          errors: $0.includeErrors, source: $0.sourceJSON, layout: $0.layoutData, createdAt: $0.createdAt, firstPageLeft: $0.firstPageLeft)
            },
            lists: try ctx.fetch(FetchDescriptor<UserList>()).map {
                ListDTO(name: $0.name, kind: $0.kindRaw, parameter: $0.parameter, cardIDs: $0.cardIDs, createdAt: $0.createdAt)
            },
            picks: try ctx.fetch(FetchDescriptor<ArtPick>()).map {
                PickDTO(artKey: $0.artKey, cardID: $0.cardID, state: $0.stateRaw, blind: $0.blind, revealedAt: $0.revealedAt, decidedAt: $0.decidedAt)
            })
    }

    static func write(_ b: Backup, prefix: String) throws -> URL {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = backupDir.appendingPathComponent("\(prefix)-\(stamp).json")
        try enc.encode(b).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func export(context: ModelContext) throws -> URL { try write(snapshot(context), prefix: "PocketArchive-backup") }

    /// Adds items from a backup after saving a pre-restore backup. Never deletes existing data.
    static func restore(from url: URL, context: ModelContext) throws -> Int {
        _ = try write(snapshot(context), prefix: "PocketArchive-pre-restore")
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let b = try dec.decode(Backup.self, from: Data(contentsOf: url))
        for h in b.holdings {
            let x = Holding(cardID: h.cardID, variantID: h.variantID, condition: CardCondition(rawValue: h.condition) ?? .nm, quantity: h.quantity)
            x.gradingCompany = h.gradingCompany; x.grade = h.grade; x.certNumber = h.certNumber; x.purchasePrice = h.purchasePrice
            x.currency = h.currency; x.purchaseDate = h.purchaseDate; x.seller = h.seller; x.storageLocation = h.storageLocation
            x.notes = h.notes; x.createdAt = h.createdAt
            context.insert(x)
        }
        for w in b.wishes {
            let x = WishlistEntry(printing: w.cardID ?? "", variantID: w.variantID, name: w.displayName)
            x.kindRaw = w.kind; x.cardID = w.cardID; x.paintingID = w.paintingID; x.languageLimit = w.languageLimit; x.minConditionRaw = w.minCondition
            x.quantity = w.quantity; x.priority = w.priority; x.targetPrice = w.targetPrice; x.currency = w.currency; x.notes = w.notes
            x.stateRaw = w.state; x.historyJSON = w.history; x.createdAt = w.createdAt
            context.insert(x)
        }
        for d in b.binders {
            let x = Binder(name: d.name, mode: BinderMode(rawValue: d.mode) ?? .custom)
            x.representativeRaw = d.representative; x.includeWorldChampionship = d.wcd; x.includeJumbo = d.jumbo; x.includeErrors = d.errors
            x.sourceJSON = d.source; x.layoutData = d.layout; x.createdAt = d.createdAt
            x.firstPageLeft = d.firstPageLeft ?? false
            context.insert(x)
        }
        for l in b.lists {
            let x = UserList(name: l.name, kind: ListKind(rawValue: l.kind) ?? .manual, parameter: l.parameter)
            x.cardIDs = l.cardIDs; x.createdAt = l.createdAt
            context.insert(x)
        }
        // One decision for each artwork: the ones made since the backup stay.
        var decided = Set(try context.fetch(FetchDescriptor<ArtPick>()).map(\.artKey)), picks = 0
        for p in b.picks ?? [] where decided.insert(p.artKey).inserted {
            let x = ArtPick(artKey: p.artKey, cardID: p.cardID, state: ArtPickState(rawValue: p.state) ?? .saved, blind: p.blind)
            x.revealedAt = p.revealedAt; x.decidedAt = p.decidedAt
            context.insert(x); picks += 1
        }
        try context.save()
        return b.holdings.count + b.wishes.count + b.binders.count + b.lists.count + picks
    }

    /// If the store can't be opened (failed migration), move it aside instead of deleting it.
    static func quarantineStore(named name: String) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let stamp = Int(Date().timeIntervalSince1970)
        for ext in ["store", "store-shm", "store-wal"] {
            let src = support.appendingPathComponent("\(name).\(ext)")
            if FileManager.default.fileExists(atPath: src.path) {
                try? FileManager.default.moveItem(at: src, to: support.appendingPathComponent("\(name)-quarantine-\(stamp).\(ext)"))
            }
        }
    }
}
