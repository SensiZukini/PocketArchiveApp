import SwiftUI

/// "On the card": everything it prints, laid out the way a card lays it out.
struct CardTextPanel: View {
    let card: Card
    @Environment(AppModel.self) private var model
    @State private var language: CatalogLanguage = .en

    var body: some View {
        let prints = model.catalog?.printedText(card) ?? []
        if let shown = prints.first(where: { $0.language == language }) ?? prints.first {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "On the card", subtitle: shown.text.headline.isEmpty ? nil : shown.text.headline)
                if prints.count > 1 {
                    SegmentBar(selection: $language, segments: prints.map { Segment(value: $0.language, title: $0.language.label) })
                }
                CardTextBody(text: shown.text).surface()
                if shown.cardID != card.id { Note("The text of this card's English print.") }
                else if !shown.checked { Note("From card lists, not yet checked against the card itself.") }
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("card-text")
        }
    }
}

private struct CardTextBody: View {
    let text: CardText
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if text.hp != nil || text.types != nil || text.markers != nil { top }
            ForEach(Array((text.abilities ?? []).enumerated()), id: \.offset) { _, a in
                VStack(alignment: .leading, spacing: 5) {
                    if let l = a.label { Text(l).font(.caption.weight(.semibold)).foregroundStyle(theme.accent) }
                    Text(a.name).font(.headline)
                    words(a.text)
                }
            }
            ForEach(Array((text.attacks ?? []).enumerated()), id: \.offset) { _, a in attack(a) }
            ForEach(Array((text.effect ?? []).enumerated()), id: \.offset) { _, e in CardWords(raw: e).font(.callout) }
            ForEach(Array((text.rules ?? []).enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 3) {
                    if let l = r.label { Text(l).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    CardWords(raw: r.text).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if text.kind == "pokemon" && (text.weakness != nil || text.resistance != nil || text.retreat != nil) {
                Rectangle().fill(theme.hairline).frame(height: 0.5)
                HStack(alignment: .top, spacing: 12) {
                    matchup("Weakness", text.weakness)
                    matchup("Resistance", text.resistance)
                    foot("Retreat", spoken: text.retreat.map { "\($0)" } ?? "none printed") {
                        if let n = text.retreat, n > 0 { ForEach(0..<n, id: \.self) { _ in EnergyOrb(energy: .normal, size: 18) } }
                        else { Text("–").foregroundStyle(.secondary) }
                    }
                }
            }
            if let f = text.flavor { Text(f).font(.footnote).italic().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private var top: some View {
        HStack(alignment: .center, spacing: 10) {
            if let hp = text.hp {
                HStack(alignment: .firstTextBaseline, spacing: 4) { Text("HP").font(.caption.weight(.bold)).foregroundStyle(.secondary); Text("\(hp)").font(.number).monospacedDigit() }
                    .accessibilityElement(children: .combine)
            }
            ForEach(text.types ?? [], id: \.self) { t in
                if let e = Energy(printed: t) { EnergyOrb(energy: e, size: 26).accessibilityElement(children: .ignore).accessibilityLabel("\(e.printedName) type") }
            }
            Spacer(minLength: 0)
            if let m = text.markers { Text(m.joined(separator: " · ")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
        }
    }

    private func attack(_ a: CardText.Attack) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let l = a.label { Text(l).font(.caption.weight(.semibold)).foregroundStyle(theme.accent) }
            HStack(alignment: .center, spacing: 10) {
                if !a.cost.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(Array(a.cost.enumerated()), id: \.offset) { _, c in
                            if let e = Energy(printed: c) { EnergyOrb(energy: e, size: 20) } else { Text(c == "[plus]" ? "+" : c).font(.footnote.weight(.bold)) }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Costs " + a.cost.map { Energy(printed: $0)?.printedName ?? "plus" }.joined(separator: ", "))
                }
                Text(a.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if !a.damage.isEmpty { Text(a.damage).font(.title3.weight(.bold).monospacedDigit()).accessibilityLabel("\(a.damage) damage") }
            }
            words(a.text)
        }
    }

    @ViewBuilder private func words(_ raw: String) -> some View {
        if !raw.isEmpty { CardWords(raw: raw).font(.callout).foregroundStyle(.secondary) }
    }
    private func matchup(_ title: String, _ m: [CardText.Matchup]?) -> some View {
        foot(title, spoken: m.map { $0.map { "\($0.type) \($0.value)" }.joined(separator: ", ") } ?? "none printed") {
            if let m {
                ForEach(Array(m.enumerated()), id: \.offset) { _, x in
                    if let e = Energy(printed: x.type) { EnergyOrb(energy: e, size: 18) }
                    if !x.value.isEmpty { Text(x.value).font(.subheadline.weight(.semibold).monospacedDigit()) }
                }
            } else { Text("–").foregroundStyle(.secondary) }
        }
    }
    private func foot<C: View>(_ title: String, spoken: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 4) { content() }.frame(minHeight: 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(spoken)
    }
}

/// A sentence off a card, with its energy signs drawn in the line.
struct CardWords: View {
    let raw: String
    var body: some View {
        let pieces = CardTextPiece.pieces(raw)
        line(pieces).fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(pieces.map(\.spoken).joined())
    }
    private func line(_ pieces: [CardTextPiece]) -> Text {
        var out = Text("")
        for p in pieces {
            switch p {
            case .words(let w): out = out + Text(w)
            case .energy(let e): out = out + Text(Image(systemName: e.symbol)).foregroundColor(e.base)
            }
        }
        return out
    }
}
