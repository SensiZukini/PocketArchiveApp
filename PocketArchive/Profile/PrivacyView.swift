import SwiftData
import SwiftUI

/// What stays on the phone, what the app asks for and of whom, and how to change that, take everything along, or erase it.
struct PrivacyView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var erasing = false
    private var supply: PictureSupply { .shared }
    /// Reports go where the source is. They are public, and the page says so.
    static let reports = URL(string: "https://github.com/SensiZukini/PocketArchiveApp/issues/new/choose")!

    var body: some View {
        PageColumn {
            part("On this iPhone", "Your cards, portfolios, binders, lists, wishlist, notes, photos, profile and backups are kept here and nowhere else. There is no account. If your iPhone backs itself up to iCloud or a computer, they are in that backup too.")
            if OnlineSource.allCases.contains(where: { $0.isBuiltIn() }) { asked }
            part("Camera and photos", "The scanner recognizes cards with AI models that run on this iPhone, and the app sends no picture anywhere. It can be wrong, so check what it found. It keeps a small photo of each scanned card until you add the card or take it off the list. Photos you choose are saved without the place and time they were taken.") {
                RowPanel {
                    Button { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: { RowLabel(title: "Camera access", detail: "In your iPhone's settings", symbol: "camera.fill") }
                        .buttonStyle(.plain)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Your data")
                RowPanel {
                    NavigationLink(value: Screen.backup) { RowLabel(title: "Take a copy", detail: "Everything you put in, in one file other programs can read too", symbol: "arrow.up.doc.fill") }.buttonStyle(.plain)
                    RowDivider()
                    Button { erasing = true } label: { RowLabel(title: "Erase everything", detail: "All you've recorded, and your settings", symbol: "trash.fill", chevron: false) }
                        .buttonStyle(.plain).accessibilityIdentifier("erase-everything")
                }
                Note("The app's makers have no copy of your data, so there is nothing to ask them for. Copies you put somewhere else, files you put into the Pocket Archive folder yourself and your iPhone's own backups are yours to delete.")
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Something wrong?", subtitle: OnlineSource.prices.isBuiltIn() ? "A price, a card, a picture, or a question about this page." : "A card, a picture, or a question about this page.")
                RowPanel { Link(destination: Self.reports) { RowLabel(title: "Tell us on GitHub", detail: "Opens your browser. What you write there is public.", symbol: "exclamationmark.bubble.fill") }.buttonStyle(.plain) }
            }
        }
        .navigationTitle("Privacy and data").navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("privacy")
        .confirmationDialog("Erase everything you recorded?", isPresented: $erasing, titleVisibility: .visible) {
            Button("Erase, but keep the backups", role: .destructive) { erase(backups: false) }
            Button("Erase the backups too", role: .destructive) { erase(backups: true) }
        } message: {
            Text("Your cards, portfolios, binders, lists, wishlist, scans, photos, profile and settings go for good. With the backups on this iPhone you could bring them back. The catalog stays, and so does your choice about prices and pictures.")
        }
    }

    private func erase(backups: Bool) {
        let context = context
        Task { await app.eraseEverything(backups: backups, in: context) }
    }

    @ViewBuilder private var asked: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Asked of CardCorpus", subtitle: "An independent project. \(OnlineSource.prices.isBuiltIn() && OnlineSource.pictures.isBuiltIn() ? "Prices and pictures come" : OnlineSource.prices.isBuiltIn() ? "Prices come" : "Pictures come") from its servers.")
            RowPanel {
                if OnlineSource.prices.isBuiltIn() {
                    Toggle(isOn: Binding(get: { app.consent.prices }, set: { app.allowPrices($0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Market prices").font(.body.weight(.medium))
                            Text("Once a day for the sets of cards you own or want, and for each card you open").font(.footnote).foregroundStyle(.quiet)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 11).accessibilityIdentifier("allow-prices")
                }
                if OnlineSource.pictures.isBuiltIn(), app.catalog != nil {
                    if OnlineSource.prices.isBuiltIn() { RowDivider(inset: 16) }
                    NavigationLink(value: Screen.pictures) { RowLabel(title: "Card pictures", detail: "Those your pack doesn't have, and set logos, when a page shows them", value: supply.mode.title) }
                        .buttonStyle(.plain).accessibilityIdentifier("privacy-pictures")
                }
            }
            Note("CardCorpus sees what is asked for and your internet address, so it could tell which sets and cards you have or like. The app sends no name, no ID and no cookies, and none of your notes, amounts or photos. We don't know how long CardCorpus keeps such requests."
                + (app.consent.answered.map { " You decided this on \($0.formatted(date: .long, time: .omitted))." } ?? ""))
        }
    }

    private func part(_ title: String, _ text: String) -> some View { part(title, text) { EmptyView() } }
    private func part<C: View>(_ title: String, _ text: String, @ViewBuilder _ more: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title)
            Text(text).font(.callout).foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            more()
        }
    }
}

/// Asked once, when there is a catalog and before anything is asked of a server. Yes and no are equally easy, and both can be changed.
struct OnlineQuestion: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let prices = OnlineSource.prices.isBuiltIn(), pictures = OnlineSource.pictures.isBuiltIn()
        let what = prices && pictures ? "prices and pictures" : prices ? "prices" : "pictures"
        PaperNavigationStack {
            PageColumn(spacing: 24) {
                PocketFan(symbol: "arrow.down.circle.fill", width: 84).frame(maxWidth: .infinity).padding(.top, 10)
                VStack(alignment: .leading, spacing: 8) {
                    Lettering("Load \(what)?", .title).accessibilityAddTraits(.isHeader)
                    Text((prices && pictures ? "Market prices, card pictures your pack doesn't have, and set logos come" : prices ? "Market prices come" : "Card pictures your pack doesn't have, and set logos, come") + " from CardCorpus, an independent project.")
                        .font(.callout).foregroundStyle(.quiet)
                }
                VStack(alignment: .leading, spacing: 16) {
                    line("arrow.up.forward", "The app asks for " + (prices ? "the sets of cards you own or want, and for cards you open" : "") + (prices && pictures ? ", and for " : "") + (pictures ? "pictures that a page shows" : "") + ".")
                    line("eye", "CardCorpus sees that and your internet address. It gets no name, and none of your notes, amounts or photos.")
                    line("slider.horizontal.3", "Without it everything else works. Change it anytime in Settings, under Privacy and data.")
                }
            }
            .safeAreaInset(edge: .bottom) {
                ActionBar {
                    HStack(spacing: 10) {
                        Button("Not now") { app.answer(prices: false, pictures: false) }.buttonStyle(.softPill).accessibilityIdentifier("online-no")
                        Button("Load them") { app.answer(prices: true, pictures: true) }.buttonStyle(.pill).accessibilityIdentifier("online-yes")
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }
    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 13) {
            Image(systemName: symbol).font(.callout.weight(.semibold)).foregroundStyle(.quiet).frame(width: 26).accessibilityHidden(true)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
