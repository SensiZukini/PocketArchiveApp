/// What the catalog doesn't say about its own eras: whose official logo carries the era's branding, and the English name
/// of the eras it names in Japanese only. No pictures here; logos come from the installed pack. Every choice was made by
/// looking at the logos of CardCorpus 2026-12-16. An era that is missing here still shows, under its first expansion's logo.
enum EraBook {
    /// The logo with the era's own name on it where one was published, else that of the set that opened the era.
    /// Japanese eras that opened with twin sets show both: Sword and Shield, X and Y.
    static let logoSets: [String: [String]] = [
        "english/original-series": ["english/base-set"],
        "english/neo-series": ["english/neo-genesis"],
        "english/legendary-collection": ["english/legendary-collection"],
        "english/e-card-series": ["english/expedition-base-set"],
        "english/ex-ruby-sapphire": ["english/ex-ruby-sapphire"],
        "english/diamond-pearl": ["english/diamond-pearl"],
        "english/platinum": ["english/platinum"],
        "english/heartgold-soulsilver": ["english/heartgold-soulsilver"],
        "english/call-of-legends": ["english/call-of-legends"],
        "english/black-white": ["english/black-white"],
        "english/xy": ["english/xy-base-set"],
        "english/sun-moon": ["english/sun-moon"],
        "english/sword-shield": ["english/sword-shield"],
        "english/scarlet-violet": ["english/scarlet-violet"],
        "english/mega-evolution": ["english/mega-evolution-base-set"],

        "japanese/original-era": ["japanese/expansion-pack-base-set"],
        "japanese/neo-era": ["japanese/gold-silver-to-a-new-world-neo-genesis"],
        "japanese/vs-era": ["japanese/pokemon-vs"],
        "japanese/web-era": ["japanese/pokemon-web"],
        "japanese/e-card-era": ["japanese/expedition-expansion"],
        "japanese/advanced-generation": ["japanese/adv-expansion-pack"],
        "japanese/pcg-era": ["japanese/flight-of-legends"],
        "japanese/diamond-pearl": ["japanese/space-time-creation"],
        "japanese/platinum": ["japanese/dpt-gift-box-pikachu"],
        "japanese/legend": ["japanese/heartgold-collection", "japanese/soulsilver-collection"],
        "japanese/black-white": ["japanese/black-collection", "japanese/white-collection"],
        "japanese/xy": ["japanese/collection-x", "japanese/collection-y"],
        "japanese/sun-moon": ["japanese/enhanced-expansion-pack-sun-moon"],
        "japanese/sword-shield": ["japanese/sword", "japanese/shield"],
        "japanese/scarlet-violet": ["japanese/scarlet-violet-promos"],
        "japanese/mega-evolution": ["japanese/mega-evolution-promos"]
    ]

    static let englishNames: [String: String] = [
        "japanese/diamond-pearl": "Diamond & Pearl",
        "japanese/platinum": "Platinum",
        "japanese/black-white": "Black & White",
        "japanese/sun-moon": "Sun & Moon",
        "japanese/sword-shield": "Sword & Shield",
        "japanese/scarlet-violet": "Scarlet & Violet",
        "japanese/mega-evolution": "Mega Evolution"
    ]

    /// The source has the logos of these two the wrong way round: the picture filed under Mega Brave reads Mega Symphonia.
    /// Told by file name, so a corrected source is left alone.
    private static let misfiled: [String: (file: String, readsAs: String)] = [
        "japanese/mega-brave": ("2a60f1bfdc8eee93b42109f3c700bb52", "japanese/mega-symphonia"),
        "japanese/mega-symphonia": ("c1daa5c9a8f0d211a8cc78d2546042b4", "japanese/mega-brave")
    ]
    /// The set whose logo file shows this set's logo, given the file the catalog has for it.
    static func logoHolder(of set: String, file: String) -> String {
        guard let m = misfiled[set], file == m.file else { return set }
        return m.readsAs
    }
}
