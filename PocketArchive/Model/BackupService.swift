import Foundation
import SwiftData

/// One file with everything the user has recorded. Restoring brings back what is missing and leaves what is there; before
/// that it saves what is there to a file of its own.
enum BackupService {
    struct HoldingDTO: Codable {
        var cardID: String; var variantID: String?; var condition: String; var quantity: Int
        var gradingCompany: String; var grade: String; var certNumber: String
        var purchasePrice: Double?; var currency: String; var purchaseDate: Date?; var seller: String
        var storageLocation: String; var notes: String; var createdAt: Date
        var updatedAt: Date?              // since build 76
        var portfolio: UUID?              // since build 76
        var memory: String?; var memoryDate: Date?; var memoryPhoto: Data?   // newer than the portfolios

        init(_ h: Holding) {
            cardID = h.cardID; variantID = h.variantID; condition = h.conditionRaw; quantity = h.quantity
            gradingCompany = h.gradingCompany; grade = h.grade; certNumber = h.certNumber
            purchasePrice = h.purchasePrice; currency = h.currency; purchaseDate = h.purchaseDate; seller = h.seller
            storageLocation = h.storageLocation; notes = h.notes; createdAt = h.createdAt; updatedAt = h.updatedAt; portfolio = h.portfolioID
            memory = h.memory; memoryDate = h.memoryDate; memoryPhoto = h.memoryPhoto
        }
        /// A new record that says the same.
        var record: Holding {
            let x = Holding(cardID: cardID, variantID: variantID, condition: CardCondition(rawValue: condition) ?? .nm, quantity: quantity)
            x.gradingCompany = gradingCompany; x.grade = grade; x.certNumber = certNumber
            x.purchasePrice = purchasePrice; x.currency = currency; x.purchaseDate = purchaseDate; x.seller = seller
            x.storageLocation = storageLocation; x.notes = notes; x.createdAt = createdAt; x.updatedAt = updatedAt ?? createdAt; x.portfolioID = portfolio
            x.memory = memory ?? ""; x.memoryDate = memoryDate; x.memoryPhoto = memoryPhoto
            return x
        }
    }
    struct PortfolioDTO: Codable, Equatable {
        var id: UUID; var name: String; var createdAt: Date
        init(_ p: Portfolio) { id = p.id; name = p.name; createdAt = p.createdAt }
        var record: Portfolio { let x = Portfolio(name: name); x.id = id; x.createdAt = createdAt; return x }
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
        var id: UUID?                     // since build 48: unfinished spreads name their binder by it
        var cover: String?; var sticker: String?   // newer still
    }
    struct PickDTO: Codable { var artKey: String; var cardID: String; var state: String; var blind: Bool; var revealedAt: Date?; var decidedAt: Date }
    struct ListDTO: Codable { var name: String; var kind: String; var parameter: String; var cardIDs: [String]; var createdAt: Date }
    struct ProfileDTO: Codable, Equatable { var name = "", bio = ""; var avatar: Data?; var banner: Data? }
    struct EventDTO: Codable { var date: Date; var kind: String; var summary: String; var cardID: String? }
    struct ReportDTO: Codable { var cardID: String; var variantID: String?; var imageID: String?; var reason: String; var date: Date }
    struct Backup: Codable {
        var format = 1; var created = Date()
        var holdings: [HoldingDTO]; var wishes: [WishDTO]; var binders: [BinderDTO]; var lists: [ListDTO]
        // Since build 48; older files have none of these.
        var picks: [PickDTO]?
        var profile: ProfileDTO?; var activity: [EventDTO]?; var reports: [ReportDTO]?
        var spreads: [Data]?              // unfinished designs, each by itself: one that can't be read doesn't hold up the rest
        var portfolios: [PortfolioDTO]?   // since build 76
    }
    /// How much of a backup was missing here and came back, and how much was here already.
    struct Restored: Equatable { var added = 0, kept = 0 }

    /// Names of the files the app saves by itself.
    static let beforeRemoving = "PocketArchive-before-removing", beforeRestoring = "PocketArchive-pre-restore"

    static var backupDir: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    static func snapshot(_ ctx: ModelContext, spreads: SpreadDrafts = .standard) throws -> Backup {
        Backup(
            holdings: try ctx.fetch(FetchDescriptor<Holding>()).map(HoldingDTO.init),
            wishes: try ctx.fetch(FetchDescriptor<WishlistEntry>()).map {
                WishDTO(kind: $0.kindRaw, cardID: $0.cardID, variantID: $0.variantID, paintingID: $0.paintingID, languageLimit: $0.languageLimit,
                        minCondition: $0.minConditionRaw, quantity: $0.quantity, priority: $0.priority, targetPrice: $0.targetPrice, currency: $0.currency,
                        notes: $0.notes, state: $0.stateRaw, history: $0.historyJSON, displayName: $0.displayName, createdAt: $0.createdAt)
            },
            binders: try ctx.fetch(FetchDescriptor<Binder>()).map {
                BinderDTO(name: $0.name, mode: $0.modeRaw, representative: $0.representativeRaw, wcd: $0.includeWorldChampionship, jumbo: $0.includeJumbo,
                          errors: $0.includeErrors, source: $0.sourceJSON, layout: $0.layoutData, createdAt: $0.createdAt, firstPageLeft: $0.firstPageLeft, id: $0.id, cover: $0.coverRaw, sticker: $0.stickerRaw)
            },
            lists: try ctx.fetch(FetchDescriptor<UserList>()).map {
                ListDTO(name: $0.name, kind: $0.kindRaw, parameter: $0.parameter, cardIDs: $0.cardIDs, createdAt: $0.createdAt)
            },
            picks: try ctx.fetch(FetchDescriptor<ArtPick>()).map {
                PickDTO(artKey: $0.artKey, cardID: $0.cardID, state: $0.stateRaw, blind: $0.blind, revealedAt: $0.revealedAt, decidedAt: $0.decidedAt)
            },
            profile: try ctx.fetch(FetchDescriptor<UserProfile>()).first.map { ProfileDTO(name: $0.name, bio: $0.bio, avatar: $0.avatarData, banner: $0.bannerData) },
            activity: try ctx.fetch(FetchDescriptor<ActivityEvent>()).map { EventDTO(date: $0.date, kind: $0.kind, summary: $0.summary, cardID: $0.cardID) },
            reports: try ctx.fetch(FetchDescriptor<ImageReport>()).map { ReportDTO(cardID: $0.cardID, variantID: $0.variantID, imageID: $0.imageID, reason: $0.reason, date: $0.date) },
            spreads: spreads.all().compactMap { try? JSONEncoder().encode($0) },
            portfolios: try ctx.fetch(FetchDescriptor<Portfolio>()).map(PortfolioDTO.init))
    }

    static func encoded(_ b: Backup) throws -> Data {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(b)
    }
    static func fileName(_ prefix: String, at now: Date = Date()) -> String {
        "\(prefix)-\(ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")).json"
    }
    static func write(_ b: Backup, prefix: String) throws -> URL {
        let url = backupDir.appendingPathComponent(fileName(prefix))
        try encoded(b).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    /// Copies the app saved by itself before a restore or before many cards were removed, and the ones you made, the latest first.
    static func saved(in folder: URL = backupDir) -> [(file: URL, at: Date)] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []).filter { $0.pathExtension.lowercased() == "json" }
            .map { ($0, (try? $0.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast) }.sorted { $0.1 > $1.1 }
    }

    static func export(context: ModelContext, spreads: SpreadDrafts = .standard) throws -> URL { try write(snapshot(context, spreads: spreads), prefix: "PocketArchive-backup") }

    /// What the backup has and this iPhone doesn't. There may be several with the same key: as many as are here count as here.
    static func missing<T, K: Hashable>(_ backup: [T], here: [T], by key: (T) -> K) -> [T] {
        var left = Dictionary(here.map { (key($0), 1) }, uniquingKeysWith: +)
        return backup.filter { r in
            let k = key(r)
            guard let n = left[k], n > 0 else { return true }
            left[k] = n - 1; return false
        }
    }

    /// Brings back what is missing. A record is known by its card and the moment it was made, so what you changed since stays as
    /// you changed it. A binder or list that looks different now comes back beside the one you have.
    static func restore(from url: URL, context: ModelContext, spreads: SpreadDrafts = .standard) throws -> Restored {
        try context.save()
        let saved = try write(snapshot(context, spreads: spreads), prefix: beforeRestoring)
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let b = try dec.decode(Backup.self, from: Data(contentsOf: url))
        let now = try dec.decode(Backup.self, from: Data(contentsOf: saved))   // read from its file: moments are as exact there as in the backup
        var out = Restored()
        func lost<T, K: Hashable>(_ backup: [T], _ here: [T], by key: (T) -> K) -> [T] {
            let new = missing(backup, here: here, by: key)
            out.added += new.count; out.kept += backup.count - new.count
            return new
        }
        struct Key: Hashable { var at: Date, what = "", pages: BinderLayout? = nil, cards: [String] = [] }

        // A portfolio of the same name is the same one, even if it was made anew since.
        var shelves: [UUID: UUID] = [:], back = Set<UUID>()
        for p in now.portfolios ?? [] { shelves[p.id] = p.id }
        for p in b.portfolios ?? [] where shelves[p.id] == nil {
            if let same = now.portfolios?.first(where: { $0.name == p.name }) { shelves[p.id] = same.id; continue }
            context.insert(p.record); shelves[p.id] = p.id; back.insert(p.id)
        }
        out.added += back.count; out.kept += (b.portfolios?.count ?? 0) - back.count
        let copy: (HoldingDTO) -> Key = { Key(at: $0.createdAt, what: $0.cardID) }
        let new = lost(b.holdings, now.holdings, by: copy)
        for h in new {
            let x = h.record
            x.portfolioID = h.portfolio.flatMap { shelves[$0] }
            context.insert(x)
        }
        // Copies that stayed when their portfolio was deleted go back into it, unless they are in another one by now.
        let lone = back.isEmpty ? [] : try context.fetch(FetchDescriptor<Holding>()).filter { $0.portfolioID == nil }
        if !lone.isEmpty {
            var places = Dictionary(grouping: b.holdings.filter { $0.portfolio.map(back.contains) ?? false }, by: copy)
            for h in new where h.portfolio.map(back.contains) ?? false { _ = places[copy(h)]?.popLast() }
            let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
            let moments = try dec.decode([Date].self, from: enc.encode(lone.map(\.createdAt)))   // as exact as in the backup
            for (h, at) in zip(lone, moments) {
                if let p = places[Key(at: at, what: h.cardID)]?.popLast()?.portfolio { h.portfolioID = p }
            }
        }
        for w in lost(b.wishes, now.wishes, by: { Key(at: $0.createdAt, what: "\($0.kind) \($0.cardID ?? "") \($0.paintingID ?? "")") }) {
            let x = WishlistEntry(printing: w.cardID ?? "", variantID: w.variantID, name: w.displayName)
            x.kindRaw = w.kind; x.cardID = w.cardID; x.paintingID = w.paintingID; x.languageLimit = w.languageLimit; x.minConditionRaw = w.minCondition
            x.quantity = w.quantity; x.priority = w.priority; x.targetPrice = w.targetPrice; x.currency = w.currency; x.notes = w.notes
            x.stateRaw = w.state; x.historyJSON = w.history; x.createdAt = w.createdAt
            context.insert(x)
        }
        let pages: (BinderDTO) -> Key = { Key(at: $0.createdAt, pages: try? JSONDecoder().decode(BinderLayout.self, from: $0.layout)) }
        var binders = Set(try context.fetch(FetchDescriptor<Binder>()).map(\.id))
        for d in lost(b.binders, now.binders, by: pages) {
            let changed = now.binders.contains { $0.createdAt == d.createdAt }
            let x = Binder(name: d.name + (changed ? " (backup)" : ""), mode: BinderMode(rawValue: d.mode) ?? .custom)
            if let id = d.id, binders.insert(id).inserted { x.id = id }
            x.representativeRaw = d.representative; x.includeWorldChampionship = d.wcd; x.includeJumbo = d.jumbo; x.includeErrors = d.errors
            x.sourceJSON = d.source; x.layoutData = d.layout; x.createdAt = d.createdAt
            x.firstPageLeft = d.firstPageLeft ?? false
            x.coverRaw = d.cover ?? ""; x.stickerRaw = d.sticker ?? ""
            context.insert(x)
        }
        for l in lost(b.lists, now.lists, by: { Key(at: $0.createdAt, what: "\($0.kind) \($0.parameter)", cards: $0.cardIDs) }) {
            let changed = now.lists.contains { $0.createdAt == l.createdAt }
            let x = UserList(name: l.name + (changed ? " (backup)" : ""), kind: ListKind(rawValue: l.kind) ?? .manual, parameter: l.parameter)
            x.cardIDs = l.cardIDs; x.createdAt = l.createdAt
            context.insert(x)
        }
        // One decision for each artwork: the ones made since the backup stay.
        for p in lost(b.picks ?? [], now.picks ?? [], by: \.artKey) {
            let x = ArtPick(artKey: p.artKey, cardID: p.cardID, state: ArtPickState(rawValue: p.state) ?? .saved, blind: p.blind)
            x.revealedAt = p.revealedAt; x.decidedAt = p.decidedAt
            context.insert(x)
        }
        for e in missing(b.activity ?? [], here: now.activity ?? [], by: { Key(at: $0.date, what: $0.summary) }) {
            let x = ActivityEvent(kind: e.kind, summary: e.summary, cardID: e.cardID); x.date = e.date
            context.insert(x)
        }
        for r in missing(b.reports ?? [], here: now.reports ?? [], by: { Key(at: $0.date, what: $0.cardID) }) {
            let x = ImageReport(cardID: r.cardID, variantID: r.variantID, imageID: r.imageID, reason: r.reason); x.date = r.date
            context.insert(x)
        }
        // The profile: only what you haven't set here.
        if let p = b.profile, p != ProfileDTO() {
            let mine = try context.fetch(FetchDescriptor<UserProfile>()).first ?? { let new = UserProfile(); context.insert(new); return new }()
            var took = false
            if mine.name.isEmpty, !p.name.isEmpty { mine.name = p.name; took = true }
            if mine.bio.isEmpty, !p.bio.isEmpty { mine.bio = p.bio; took = true }
            if mine.avatarData == nil, let d = p.avatar { mine.avatarData = d; took = true }
            if mine.bannerData == nil, let d = p.banner { mine.bannerData = d; took = true }
            if took { out.added += 1 } else { out.kept += 1 }
        }
        do { try context.save() } catch { context.rollback(); throw error }
        // Designs, now that their binders are back.
        let designs = (b.spreads ?? []).compactMap { try? JSONDecoder().decode(SpreadDraft.self, from: $0) }.filter { $0.isNew || binders.contains($0.binder) }
        for d in lost(designs, spreads.all(), by: \.id) { spreads.keep(d) }
        return out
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
