/// What the catalog doesn't say about its own eras: which set's official logo carries the era's branding, and the
/// English name of the eras it names in Japanese only. No pictures here; logos come from the installed pack.
/// Eras and set ids: CardCorpus 2026-12-16. An era that is missing here still shows, under its first expansion's logo.
enum EraBook {
    static let logoSets: [String: String] = [
        "english/original-series": "english/base-set",
        "english/neo-series": "english/neo-genesis",
        "english/legendary-collection": "english/legendary-collection",
        "english/e-card-series": "english/expedition-base-set",
        "english/ex-ruby-sapphire": "english/ex-ruby-sapphire",
        "english/diamond-pearl": "english/diamond-pearl",
        "english/platinum": "english/platinum",
        "english/heartgold-soulsilver": "english/heartgold-soulsilver",
        "english/call-of-legends": "english/call-of-legends",
        "english/black-white": "english/black-white",
        "english/xy": "english/xy-base-set",
        "english/sun-moon": "english/sun-moon",
        "english/sword-shield": "english/sword-shield",
        "english/scarlet-violet": "english/scarlet-violet",
        "english/mega-evolution": "english/mega-evolution-base-set",

        "japanese/original-era": "japanese/expansion-pack-base-set",
        "japanese/neo-era": "japanese/gold-silver-to-a-new-world-neo-genesis",
        "japanese/vs-era": "japanese/pokemon-vs",
        "japanese/web-era": "japanese/pokemon-web",
        "japanese/e-card-era": "japanese/expedition-expansion",
        "japanese/advanced-generation": "japanese/adv-promos",
        "japanese/pcg-era": "japanese/pcg-promos",
        "japanese/diamond-pearl": "japanese/diamond-pearl-promos",
        "japanese/platinum": "japanese/platinum-promos",
        "japanese/legend": "japanese/legend-promos",
        "japanese/black-white": "japanese/black-white-promos",
        "japanese/xy": "japanese/xy-promos",
        "japanese/sun-moon": "japanese/sun-moon-promos",
        "japanese/sword-shield": "japanese/sword-shield-promos",
        "japanese/scarlet-violet": "japanese/scarlet-violet-promos",
        "japanese/mega-evolution": "japanese/mega-evolution-promos"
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
}
