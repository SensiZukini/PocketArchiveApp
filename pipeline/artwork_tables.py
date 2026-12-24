"""The tables the app reads about illustrations (PocketArchive/Catalog/ArtStore.swift). One row per artwork, however
often it was printed. Written into a file of their own by build_artwork.py, and into the demo catalog by make_demo_pack.py.
No pictures and no words from a card: only where the illustration sits, its colours, what it shows and what looks like it."""

SCHEMA = '''
CREATE TABLE arts(id INTEGER PRIMARY KEY, key TEXT NOT NULL, look INTEGER NOT NULL, dex INTEGER NOT NULL, light INTEGER NOT NULL,
  vivid INTEGER NOT NULL, printings INTEGER NOT NULL, kind TEXT NOT NULL, en TEXT, ja TEXT, palette TEXT, near TEXT);
CREATE TABLE art_crops(card TEXT PRIMARY KEY, x INTEGER NOT NULL, y INTEGER NOT NULL, w INTEGER NOT NULL, h INTEGER NOT NULL) WITHOUT ROWID;
CREATE TABLE art_tags(tag TEXT NOT NULL, art INTEGER NOT NULL, score REAL NOT NULL, sure INTEGER NOT NULL, PRIMARY KEY(tag, art)) WITHOUT ROWID;
CREATE TABLE art_colors(color TEXT NOT NULL, art INTEGER NOT NULL, share REAL NOT NULL, main INTEGER NOT NULL, PRIMARY KEY(color, art)) WITHOUT ROWID;
CREATE TABLE art_color_info(color TEXT PRIMARY KEY, cover_en TEXT, cover_ja TEXT) WITHOUT ROWID;
CREATE TABLE art_scenes(tag TEXT PRIMARY KEY, grp TEXT NOT NULL, label TEXT NOT NULL, precision REAL, wider REAL, cover_en TEXT, cover_ja TEXT,
  sort INTEGER NOT NULL) WITHOUT ROWID;
'''
INDEXES = '''
CREATE UNIQUE INDEX arts_key ON arts(key);
CREATE INDEX art_tags_art ON art_tags(art);
CREATE INDEX art_colors_art ON art_colors(art);
'''
TABLES = ('arts', 'art_crops', 'art_tags', 'art_colors', 'art_color_info', 'art_scenes')
GROUPS = ('place', 'sky', 'life', 'look')          # SceneIndex.groups in Discover/Gallery.swift
KINDS = ('pokemon', 'people', 'places', 'items', 'energy')


def write(db, rows):
    """rows: {table: [tuples in column order]}. Replaces the tables if they are there."""
    for t in TABLES: db.execute(f'DROP TABLE IF EXISTS {t}')
    db.executescript(SCHEMA)
    for t in TABLES:
        for r in rows.get(t, []):
            db.execute(f"INSERT INTO {t} VALUES ({','.join('?' * len(r))})", r)
    db.executescript(INDEXES)


def check(db):
    """Everything the app relies on; returns what is wrong, in words."""
    one = lambda q: db.execute(q).fetchone()[0]
    bad = []
    if one("SELECT COUNT(*) FROM arts WHERE kind NOT IN ('pokemon','people','places','items','energy')"): bad.append('an artwork of an unknown kind')
    if one('SELECT COUNT(*) FROM arts WHERE en IS NULL AND ja IS NULL'): bad.append('an artwork without a card')
    if one('SELECT COUNT(*) FROM arts WHERE light NOT BETWEEN 0 AND 100 OR vivid NOT BETWEEN 0 AND 100'): bad.append('light or vivid outside 0...100')
    if one('SELECT COUNT(*) FROM art_crops WHERE x<0 OR y<0 OR w<50 OR h<50 OR x+w>1000 OR y+h>1000'): bad.append('a crop outside its card')
    for t in ('art_tags', 'art_colors'):
        if one(f'SELECT COUNT(*) FROM {t} WHERE art NOT IN (SELECT id FROM arts)'): bad.append(f'{t} names an artwork that is not there')
    if one('SELECT COUNT(*) FROM art_tags WHERE tag NOT IN (SELECT tag FROM art_scenes)'): bad.append('a scene without a name')
    if one(f"SELECT COUNT(*) FROM art_scenes WHERE grp NOT IN ({','.join(repr(g) for g in GROUPS)})"): bad.append('a scene in an unknown group')
    return bad
