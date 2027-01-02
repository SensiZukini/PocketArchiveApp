import SwiftUI

/// Pushed screens that belong to the user's own data or to one section. They are values, like Route, so a tab knows its
/// whole path and tapping the tab again can go back to its first page. They have no deep links.
enum Screen: Hashable {
    case holding(Holding), binder(Binder), list(UserList), wish(WishlistEntry), editProfile(UserProfile)
    case quality, recordedValue, upgrades, activity, counting, settings, backup, collectr, pictures, imageReview, cardShow, privacy, licenses
    case license(LicenseText)
    case year(String), printings(Card), finish(VocabItem), shelf(ShelfPlace)
}

struct ScreenView: View {
    let screen: Screen
    var body: some View {
        switch screen {
        case .holding(let h): RecordPage(record: h) { HoldingEditor(holding: h) }
        case .binder(let b): RecordPage(record: b) { BinderEditorView(binder: b) }
        case .list(let l): RecordPage(record: l) { ListDetailView(list: l) }
        case .wish(let w): RecordPage(record: w) { WishEditor(entry: w) }
        case .editProfile(let p): ProfileEditor(profile: p)
        case .quality: QualityCenterView()
        case .recordedValue: ValueChartView()
        case .upgrades: UpgradesView()
        case .activity: ActivityLogView()
        case .counting: CountingView()
        case .settings: SettingsView()
        case .backup: BackupView()
        case .collectr: CollectrView()
        case .pictures: PicturesView()
        case .imageReview: ImageReviewView()
        case .privacy: PrivacyView()
        case .licenses: LicensesView()
        case .license(let l): LicenseTextView(which: l)
        case .cardShow: CardShowView()
        case .year(let y): YearView(year: y)
        case .printings(let c): PrintingFamilyView(card: c)
        case .shelf(let s): ShelfPage(place: s)
        case .finish(let f): FinishCardsView(id: f.id, label: f.entry.label, tell: f.entry.tell)
        }
    }
}
