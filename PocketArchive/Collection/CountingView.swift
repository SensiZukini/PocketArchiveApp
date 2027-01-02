import SwiftUI

/// Which versions count toward a collection: everything that says what you have and what you need goes by this.
struct CountingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        PageColumn {
            Text("A set is complete when you have every version of every card in it. Switch off what you don't collect, and it isn't asked for anywhere.").font(.body)
            ForEach(VersionKind.groups, id: \.title) { g in
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: g.title)
                    RowPanel {
                        ForEach(g.kinds) { k in
                            if k != g.kinds.first { RowDivider(inset: 16) }
                            Toggle(isOn: Binding(get: { model.counting[k] }, set: { model.counting[k] = $0 })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(k.title).font(.body.weight(.medium))
                                    if let d = k.detail { Text(d).font(.footnote).foregroundStyle(.quiet) }
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 11).accessibilityIdentifier("counts-\(k)")
                        }
                    }
                }
            }
            if !model.counting.leftOut.isEmpty { Button("Count everything") { model.counting = Counting() }.buttonStyle(.softPill).accessibilityIdentifier("count-everything") }
            Note("A version can be several of these at once, like a stamped reverse holo. It counts as long as none of them is switched off. Your copies stay in your collection either way, and switching something on again brings everything back.")
        }
        .sensoryFeedback(.selection, trigger: model.counting)
        .navigationTitle("What counts").navigationBarTitleDisplayMode(.inline)
    }
}
