import SwiftData
import SwiftUI

/// Home begins with what is yours: the last card that came in, the binder you are filling, and the set that is nearly done.
struct MyShelf: View {
    let progress: [SetProgress]
    @Environment(AppModel.self) private var model
    @Environment(\.collection) private var collection
    @Environment(\.pocketStatus) private var status
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.theme) private var theme
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]

    var body: some View {
        if let last = collection.all.max(by: { $0.createdAt < $1.createdAt }), let card = model.catalog?.card(last.cardID) {
            VStack(alignment: .leading, spacing: 14) {
                newest(last, card)
                VStack(spacing: 0) {
                    if let (b, left) = filling {
                        Rectangle().fill(theme.hairline).frame(height: 0.5)
                        NavigationLink(value: Screen.binder(b)) { line("“\(b.name)” needs \(left == 1 ? "one more card" : "\(left) more cards")") }.buttonStyle(.plain).accessibilityIdentifier("home-binder")
                    }
                    if let p = progress.first(where: { $0.have < $0.total }) {
                        Rectangle().fill(theme.hairline).frame(height: 0.5)
                        NavigationLink(value: Route.set(p.id)) { line("\(cardCount(p.total - p.have)) left in \(p.set.englishName)") }.buttonStyle(.plain).accessibilityIdentifier("home-set")
                    }
                }
            }
        }
    }

    private func newest(_ copy: Holding, _ card: Card) -> some View {
        let beside = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
        return NavigationLink(value: Route.card(card.id)) {
            beside {
                CardPicture(card: card, maxPixel: 420).frame(width: 112).shadow(color: theme.shadow, radius: 7, y: 4).rotationEffect(.degrees(-2))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your latest card, \(copy.createdAt.formatted(.relative(presentation: .named)))").font(.footnote).foregroundStyle(.quiet)
                    Lettering(card.title, .title).fits(2, downTo: 0.7)
                    if let set = model.catalog?.set(card.setID) { Text(set.englishName).font(.subheadline).foregroundStyle(.quiet) }
                    if !copy.memory.isEmpty { Text(copy.memory).font(.custom("Noteworthy-Light", size: 16, relativeTo: .callout)).lineLimit(2).padding(.top, 2) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable).accessibilityElement(children: .combine).accessibilityIdentifier("home-latest")
    }

    private func line(_ text: String) -> some View {
        HStack(spacing: 10) {
            Text(text).font(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
            Spacer(minLength: 6)
            ChevronMark()
        }
        .padding(.vertical, 12).frame(minHeight: 48).contentShape(Rectangle())
    }

    /// The binder you worked on last that still has cards to find. Only the latest few are opened to look.
    private var filling: (Binder, Int)? {
        for b in binders.prefix(6) {
            let refs = b.layout.placedRefs, left = refs.filter { !status.isOwned($0) }.count
            if left > 0 && left < refs.count { return (b, left) }
        }
        return nil
    }
}
