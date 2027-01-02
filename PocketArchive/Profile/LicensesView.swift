import SwiftUI

/// The work of others in this app, with the text of each licence. `scripts/rights.py` writes the list from compliance/rights.json.
struct Notices: Decodable {
    struct Entry: Decodable, Hashable, Identifiable {
        let id: String, name: String, use: String, licence: String, notice: String
        let link: String?
        /// The licence's text, a file in the app.
        let text: String
    }
    let entries: [Entry]

    static func load(_ bundle: Bundle = .main) -> Notices? {
        bundle.url(forResource: "notices", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Notices.self, from: $0) }
    }
    static func text(_ name: String, _ bundle: Bundle = .main) -> String? {
        bundle.url(forResource: name, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}

struct LicensesView: View {
    /// What came with the installed pack: the scanner's models have licences of their own, and the pack carries their texts.
    private var fromPack: [(title: String, detail: String, file: URL)] {
        let folder = CatalogLocation.active.appendingPathComponent("scanner", isDirectory: true)
        return [("Scanner models", "Built with DINOv3. What each file is", "NOTICE"), ("Scanner models: licences", "Which licence each file has", "LICENSE.md"),
                ("DINOv3 License", "For the card matcher", "LICENSE-DINOv3.md"), ("Apache License 2.0", "For the other models", "LICENSE-Apache-2.0.txt")]
            .map { ($0.0, $0.1, folder.appendingPathComponent($0.2)) }.filter { FileManager.default.fileExists(atPath: $0.2.path) }
    }

    var body: some View {
        PageColumn {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "In this app", subtitle: "Data and code by others, used under their licenses.")
                if let entries = Notices.load()?.entries {
                    RowPanel {
                        ForEach(entries) { e in
                            NavigationLink(value: Screen.license(.notice(e))) { RowLabel(title: e.name, detail: "\(e.use). \(e.licence)") }.buttonStyle(.plain).accessibilityIdentifier("license-\(e.id)")
                            if e != entries.last { RowDivider(inset: 16) }
                        }
                    }
                }
            }
            let pack = fromPack
            if !pack.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "In your catalog pack")
                    RowPanel {
                        ForEach(pack, id: \.file) { p in
                            NavigationLink(value: Screen.license(.file(p.title, p.file))) { RowLabel(title: p.title, detail: p.detail) }.buttonStyle(.plain)
                            if p.file != pack.last?.file { RowDivider(inset: 16) }
                        }
                    }
                }
            }
            Note("These licenses are for the data and code named here. None of them covers card pictures, names, logos or printed card text, which belong to The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists.")
        }
        .navigationTitle("Licenses").navigationBarTitleDisplayMode(.inline).accessibilityIdentifier("licenses")
    }
}

enum LicenseText: Hashable { case notice(Notices.Entry), file(String, URL) }

struct LicenseTextView: View {
    let which: LicenseText
    var body: some View {
        PageColumn(spacing: 18) {
            switch which {
            case .notice(let e):
                VStack(alignment: .leading, spacing: 8) {
                    Text(e.notice).font(.callout)
                    if let link = e.link.flatMap(URL.init) { Link(e.link ?? "", destination: link).font(.callout) }
                }
                if let t = Notices.text(e.text) { words(t) }
            case .file(_, let url): if let t = try? String(contentsOf: url, encoding: .utf8) { words(t) }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
    private var title: String { switch which { case .notice(let e): e.name; case .file(let t, _): t } }
    /// Paragraph by paragraph: one long text would be laid out whole before the page comes up.
    private func words(_ t: String) -> some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(Array(t.components(separatedBy: "\n\n").enumerated()), id: \.offset) { Text($0.element).font(.footnote).foregroundStyle(.primary.opacity(0.82)).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .textSelection(.enabled)
    }
}
