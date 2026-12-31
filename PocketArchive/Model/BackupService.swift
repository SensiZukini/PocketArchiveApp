import Foundation
import SwiftData

/// One file with everything the user has recorded. Restoring brings back what is missing and leaves what is there; before
/// that it saves what is there to a file of its own.
enum BackupService {
    struct HoldingDTO: Codable, Hashable {
        var id: UUID?                     // newer than build 104
        var cardID: String; var variantID: String?; var condition: String; var quantity: Int
        var gradingCompany: String; var grade: String; var certNumber: String
        var purchasePrice: Double?; var currency: String; var purchaseDate: Date?; var seller: String
        var storageLocation: String; var notes: String; var createdAt: Date
        var updatedAt: Date?              // since build 76
        var portfolio: UUID?              // since build 76
        var memory: String?; var memoryDate: Date?; var memoryPhoto: Data?   // newer than the portfolios

        init(_ h: Holding) {
            id = h.id; cardID = h.cardID; variantID = h.variantID; condition = h.conditionRaw; quantity = h.quantity
            gradingCompany = h.gradingCompany; grade = h.grade; certNumber = h.certNumber
            purchasePrice = h.purchasePrice; currency = h.currency; purchaseDate = h.purchaseDate; seller = h.seller
            storageLocation = h.storageLocation; notes = h.notes; createdAt = h.createdAt; updatedAt = h.updatedAt; portfolio = h.portfolioID
            memory = h.memory; memoryDate = h.memoryDate; memoryPhoto = h.memoryPhoto
        }
        /// The record itself, back again. Without its id it is a new one that says the same.
        var record: Holding {
            let x = Holding(cardID: cardID, variantID: variantID, condition: CardCondition(rawValue: condition) ?? .nm, quantity: quantity)
            if let id { x.id = id }
            x.gradingCompany = gradingCompany; x.grade = grade; x.certNumber = certNumber
            x.purchasePrice = purchasePrice; x.currency = currency; x.purchaseDate = purchaseDate; x.seller = seller
            x.storageLocation = storageLocation; x.notes = notes; x.createdAt = createdAt; x.updatedAt = updatedAt ?? createdAt; x.portfolioID = portfolio
            x.memory = memory ?? ""; x.memoryDate = memoryDate; x.memoryPhoto = memoryPhoto
            return x
        }
        /// Cards scanned together are all made in the same second, a card's normal and its reverse holo too. So without an id the
        /// one that says the same is looked for first, then one of the same version, and then one that was changed since.
        static var keys: [(HoldingDTO) -> AnyHashable?] {
            [{ $0.id }, { var h = $0; h.id = nil; h.updatedAt = nil; h.portfolio = nil; return h }, { [$0.createdAt, $0.cardID, $0.variantID] as [AnyHashable?] }, { [$0.createdAt, $0.cardID] as [AnyHashable?] }]
        }
    }
    struct PortfolioDTO: Codable, Equatable {
        var id: UUID; var name: String; var createdAt: Date
        init(_ p: Portfolio) { id = p.id; name = p.name; createdAt = p.createdAt }
        var record: Portfolio { let x = Portfolio(name: name); x.id = id; x.createdAt = createdAt; return x }
    }
    struct WishDTO: Codable, Hashable {
        var id: UUID?                     // newer than build 104
        var kind: String; var cardID: String?; var variantID: String?; var paintingID: String?; var languageLimit: String?
        var minCondition: String; var quantity: Int; var priority: Int; var targetPrice: Double?; var currency: String
        var notes: String; var state: String; var history: String; var displayName: String; var createdAt: Date

        init(_ w: WishlistEntry) {
            id = w.id; kind = w.kindRaw; cardID = w.cardID; variantID = w.variantID; paintingID = w.paintingID; languageLimit = w.languageLimit
            minCondition = w.minConditionRaw; quantity = w.quantity; priority = w.priority; targetPrice = w.targetPrice; currency = w.currency
            notes = w.notes; state = w.stateRaw; history = w.historyJSON; displayName = w.displayName; createdAt = w.createdAt
        }
        var record: WishlistEntry {
            let x = WishlistEntry(printing: cardID ?? "", variantID: variantID, name: displayName)
            if let id { x.id = id }
            x.kindRaw = kind; x.cardID = cardID; x.paintingID = paintingID; x.languageLimit = languageLimit; x.minConditionRaw = minCondition
            x.quantity = quantity; x.priority = priority; x.targetPrice = targetPrice; x.currency = currency; x.notes = notes
            x.stateRaw = state; x.historyJSON = history; x.createdAt = createdAt
            return x
        }
        /// As for a copy.
        static var keys: [(WishDTO) -> AnyHashable?] {
            [{ $0.id }, { var w = $0; w.id = nil; return w }, { [$0.createdAt, $0.kind, $0.cardID, $0.paintingID, $0.variantID] as [AnyHashable?] }, { [$0.createdAt, $0.kind, $0.cardID, $0.paintingID] as [AnyHashable?] }]
        }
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
        /// Goes up when an older app would misread the file. What it merely doesn't know, it leaves out.
        static let newest = 1
        var format = newest; var created = Date()
        var holdings: [HoldingDTO]; var wishes: [WishDTO]; var binders: [BinderDTO]; var lists: [ListDTO]
        // Since build 48; older files have none of these.
        var picks: [PickDTO]?
        var profile: ProfileDTO?; var activity: [EventDTO]?; var reports: [ReportDTO]?
        var spreads: [Data]?              // unfinished designs, each by itself: one that can't be read doesn't hold up the rest
        var portfolios: [PortfolioDTO]?   // since build 76
    }
    /// How much of a backup was missing here and came back, and how much was here already.
    struct Restored: Equatable {
        var added = 0, kept = 0
        /// Unfinished designs that couldn't be read or saved.
        var lostDesigns = 0
    }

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
            wishes: try ctx.fetch(FetchDescriptor<WishlistEntry>()).map(WishDTO.init),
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
    static func missing<T, K: Hashable>(_ backup: [T], here: [T], by key: @escaping (T) -> K) -> [T] { compare(backup, here, by: [{ AnyHashable(key($0)) }]).missing }

    /// Finds each record of a backup among those that are here, by the surest key first. What no key finds is missing; nil fits nothing.
    static func compare<T>(_ backup: [T], _ here: [T], by keys: [(T) -> AnyHashable?]) -> (missing: [T], pairs: [(backup: T, here: T)]) {
        var open = Array(backup.indices), left = Array(here.indices), pairs: [(backup: T, here: T)] = []
        for key in keys where !open.isEmpty && !left.isEmpty {
            var places: [AnyHashable: [Int]] = [:]
            for n in left.reversed() { if let k = key(here[n]) { places[k, default: []].append(n) } }
            var found = Set<Int>()
            open.removeAll { b in
                guard let k = key(backup[b]), let n = places[k]?.popLast() else { return false }
                pairs.append((backup[b], here[n])); found.insert(n); return true
            }
            left.removeAll { found.contains($0) }
        }
        return (open.map { backup[$0] }, pairs)
    }

    enum Problem: LocalizedError {
        case newer
        var errorDescription: String? { "This backup was made by a newer version of Pocket Archive. Update the app, then restore it. Nothing was changed." }
    }
    private struct Head: Decodable { var format: Int? }

    /// Brings back what is missing, or changes nothing at all. A copy or a wish is known by its id, so what you changed since stays as
    /// you changed it. Files of builds up to 104 have no ids: there it is known by its card, the second it was made, and what it says.
    /// A binder or list that looks different now comes back beside the one you have.
    static func restore(from url: URL, context: ModelContext, spreads: SpreadDrafts = .standard, saving: (ModelContext) throws -> Void = { try $0.save() }) throws -> Restored {
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let data = try Data(contentsOf: url)
        if let format = try dec.decode(Head.self, from: data).format, format > Backup.newest { throw Problem.newer }
        let b = try dec.decode(Backup.self, from: data)
        try context.save()
        let saved = try write(snapshot(context, spreads: spreads), prefix: beforeRestoring)
        let now = try dec.decode(Backup.self, from: Data(contentsOf: saved))   // read from its file: moments are as exact there as in the backup
        // Everything is read before anything is changed.
        let holdings = Dictionary(try context.fetch(FetchDescriptor<Holding>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var binders = Set(try context.fetch(FetchDescriptor<Binder>()).map(\.id))
        let me = try context.fetch(FetchDescriptor<UserProfile>()).first

        var out = Restored()
        func lost<T, K: Hashable>(_ backup: [T], _ here: [T], by key: @escaping (T) -> K) -> [T] {
            let new = missing(backup, here: here, by: key)
            out.added += new.count; out.kept += backup.count - new.count
            return new
        }
        struct Key: Hashable { var at: Date, what = "", pages: BinderLayout? = nil, cards: [String] = [] }
        var asBefore: [() -> Void] = []   // for the records that were here: taking the save back must leave them as they were on every page too
        do { try context.inOnePiece(saving: saving) {
            // A portfolio of the same name is the same one, even if it was made anew since.
            var shelves: [UUID: UUID] = [:], back = Set<UUID>()
            for p in now.portfolios ?? [] { shelves[p.id] = p.id }
            for p in b.portfolios ?? [] where shelves[p.id] == nil {
                if let same = now.portfolios?.first(where: { $0.name == p.name }) { shelves[p.id] = same.id; continue }
                context.insert(p.record); shelves[p.id] = p.id; back.insert(p.id)
            }
            out.added += back.count; out.kept += (b.portfolios?.count ?? 0) - back.count
            var ids = Set(holdings.keys)
            let copies = compare(b.holdings, now.holdings, by: HoldingDTO.keys)
            out.added += copies.missing.count; out.kept += copies.pairs.count
            for h in copies.missing {
                let x = h.record
                if !ids.insert(x.id).inserted { x.id = UUID() }
                x.portfolioID = h.portfolio.flatMap { shelves[$0] }
                context.insert(x)
            }
            // Copies that stayed when their portfolio was deleted go back into it, unless they are in another one by now.
            for (old, here) in copies.pairs {
                if let p = old.portfolio, back.contains(p), let h = here.id.flatMap({ holdings[$0] }), h.portfolioID == nil { asBefore.append { h.portfolioID = nil }; h.portfolioID = p }
            }
            let wishes = compare(b.wishes, now.wishes, by: WishDTO.keys)
            out.added += wishes.missing.count; out.kept += wishes.pairs.count
            ids = Set(now.wishes.compactMap(\.id))
            for w in wishes.missing {
                let x = w.record
                if !ids.insert(x.id).inserted { x.id = UUID() }
                context.insert(x)
            }
            let pages: (BinderDTO) -> Key = { Key(at: $0.createdAt, pages: try? JSONDecoder().decode(BinderLayout.self, from: $0.layout)) }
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
                let mine = me ?? { let new = UserProfile(); context.insert(new); return new }()
                if let me { let was = ProfileDTO(name: me.name, bio: me.bio, avatar: me.avatarData, banner: me.bannerData); asBefore.append { me.name = was.name; me.bio = was.bio; me.avatarData = was.avatar; me.bannerData = was.banner } }
                var took = false
                if mine.name.isEmpty, !p.name.isEmpty { mine.name = p.name; took = true }
                if mine.bio.isEmpty, !p.bio.isEmpty { mine.bio = p.bio; took = true }
                if mine.avatarData == nil, let d = p.avatar { mine.avatarData = d; took = true }
                if mine.bannerData == nil, let d = p.banner { mine.bannerData = d; took = true }
                if took { out.added += 1 } else { out.kept += 1 }
            }
        } } catch { asBefore.forEach { $0() }; throw error }
        // Designs, now that their binders are back. Each is a file of its own; one that can't be read or written is told.
        let designs = (b.spreads ?? []).compactMap { try? JSONDecoder().decode(SpreadDraft.self, from: $0) }
        out.lostDesigns = (b.spreads?.count ?? 0) - designs.count
        for d in lost(designs.filter { $0.isNew || binders.contains($0.binder) }, spreads.all(), by: \.id) {
            spreads.keep(d)
            if !spreads.all().contains(where: { $0.id == d.id }) { out.added -= 1; out.lostDesigns += 1 }
        }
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
