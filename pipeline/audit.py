#!/usr/bin/env python3
"""Read-only audit of the local Pocket Archive source data (stdlib only, Windows-friendly).

Never modifies source assets. Writes results to --out (default: ../PocketArchiveWork/audit),
which is outside the git repository.

    python -I pipeline/audit.py --root "C:/.../Pocket Archiveq"
"""
import argparse, collections, csv, hashlib, json, pathlib, re, sys

AVIF_BRANDS = (b'avif', b'avis')
CATALOGS = {'english': 'en', 'japanese': 'ja'}
DIGITAL_SET_TYPES = {'digital', 'pocket', 'tcg_pocket', 'online'}  # by metadata, never by keyword


def is_avif(head: bytes) -> bool:
    return len(head) > 32 and head[4:8] == b'ftyp' and any(b in head[:64] for b in AVIF_BRANDS)


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with p.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def load(p: pathlib.Path):
    return json.loads(p.read_bytes())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', required=True, type=pathlib.Path)
    ap.add_argument('--out', type=pathlib.Path)
    ap.add_argument('--images', nargs='+', default=['pokemon_images_480/images', 'pokemon_images_hf960/images'])
    ap.add_argument('--no-hash', action='store_true', help='skip sha256 of every image (fast mode)')
    a = ap.parse_args()
    root = a.root.resolve()
    out = (a.out or root / 'PocketArchiveWork' / 'audit').resolve()
    out.mkdir(parents=True, exist_ok=True)
    cache = root / 'PokemonStrictWork' / 'cache'
    imgdirs = [root / d for d in a.images]

    # 1. Source snapshot fingerprint: hash every cached CardCorpus JSON file.
    snap = hashlib.sha256()
    files = sorted(p for p in cache.rglob('*.json'))
    for p in files:
        snap.update(p.relative_to(cache).as_posix().encode() + b'\0' + hashlib.sha256(p.read_bytes()).digest())
    index = load(cache / 'index.json')
    species = load(cache / 'pokemon.json')['species']

    # 2. Expected inventory from the pinned snapshot.
    need = {}            # image_id -> list of (lang,set,card,variant|'' ,side)
    card_rows, var_rows = [], []
    problems = collections.Counter()
    issues = []
    set_counts = {}
    digital_sets = []
    for cat, lang in CATALOGS.items():
        sets = load(cache / 'sets' / f'{cat}.json')['sets']
        decl = next(c for c in index['catalogs'] if c['id'] == cat)
        ncards = nvars = 0
        for s in sets:
            if str(s.get('type', '')).lower() in DIGITAL_SET_TYPES:
                digital_sets.append(s['id'])
            sp = cache / 'sets' / f"{s['id']}.json"
            if not sp.exists():
                problems['set_file_missing'] += 1; issues.append(('set_file_missing', s['id'])); continue
            for c in load(sp)['cards']:
                ncards += 1
                pic = (c.get('picture') or {}).get('front') or {}
                of = pic.get('of') or {}
                borrowed = bool(of) and (of.get('set') != c['set'] or of.get('card') != c['id'])
                card_rows.append((lang, c['set'], c['id'], c.get('cardType') or '', pic.get('image') or '', 'borrowed' if borrowed else ''))
                if not pic.get('image'):
                    problems['card_no_front'] += 1
                for v in c.get('variants', []):
                    nvars += 1
                    vp = (v.get('picture') or {}).get('front') or {}
                    vof = vp.get('of') or {}
                    vborrow = bool(vof) and not (vof.get('set') == c['set'] and vof.get('card') == c['id'] and vof.get('id') in (None, v['id']))
                    iid = vp.get('image') or ''
                    var_rows.append((lang, c['set'], c['id'], v['id'], v.get('finish') or '', iid,
                                     ('borrowed:' + json.dumps(vof, ensure_ascii=False)) if vborrow else ''))
                    if not iid:
                        problems['variant_no_front'] += 1
                    elif vborrow:
                        problems['variant_front_borrowed'] += 1
                    else:
                        need.setdefault(iid, []).append((lang, c['set'], c['id'], v['id']))
        set_counts[cat] = {'sets': len(sets), 'declared_sets': decl['setCount'], 'cards': ncards,
                           'declared_cards': decl['cardCount'], 'variants': nvars, 'declared_variants': decl['variantCount']}

    # 3. Local image inventory.
    local = {}
    bad = []
    for p in (q for d in imgdirs if d.exists() for q in d.glob('*')):
        if p.suffix == '.part':
            bad.append((p.name, 'partial download')); continue
        with p.open('rb') as f:
            head = f.read(128)
        if not is_avif(head):
            bad.append((p.name, 'not AVIF')); continue
        local.setdefault(p.stem, p)
    hashes = {}
    if not a.no_hash:
        for i, (k, p) in enumerate(local.items()):
            hashes[k] = sha256_file(p)
            if i % 10000 == 0:
                print(f'hashed {i}/{len(local)}', flush=True)
    dup = collections.defaultdict(list)
    for k, h in hashes.items():
        dup[h].append(k)
    dup_groups = [v for v in dup.values() if len(v) > 1]

    # 4. Reconcile.
    expected_ids = set(need)
    have = expected_ids & set(local)
    missing = expected_ids - set(local)
    extra = set(local) - expected_ids
    by_lang = collections.defaultdict(lambda: [0, 0])
    by_type = collections.defaultdict(lambda: [0, 0])
    ctype = {(r[0], r[1], r[2]): r[3] for r in card_rows}
    for lang, sid, cid, vid, fin, iid, b in var_rows:
        if not iid or b:
            continue
        by_lang[lang][0] += 1; by_type[ctype[(lang, sid, cid)] or 'unknown'][0] += 1
        if iid in local:
            by_lang[lang][1] += 1; by_type[ctype[(lang, sid, cid)] or 'unknown'][1] += 1

    # 5. Species inventory.
    dexes = sorted(int(s['dex']) for s in species)
    species_ok = dexes == list(range(1, 1026))

    summary = {
        'snapshot': {'cardcorpus_version': index.get('version'), 'json_files': len(files), 'sha256': snap.hexdigest()},
        'catalogs': set_counts,
        'digital_sets_found': digital_sets,
        'species': {'count': len(species), 'national_dex_1_1025_exact': species_ok},
        'problems': dict(problems),
        'images': {
            'local_files_valid_avif': len(local), 'local_invalid_or_partial': len(bad),
            'expected_unique_exact_variant_images': len(expected_ids), 'present': len(have), 'missing': len(missing),
            'local_not_in_expected_set': len(extra), 'sha256_duplicate_groups': len(dup_groups),
            'variant_coverage_by_language': {k: {'expected': v[0], 'present': v[1]} for k, v in by_lang.items()},
            'variant_coverage_by_card_type': {k: {'expected': v[0], 'present': v[1]} for k, v in by_type.items()},
        },
        'gates': {
            'core_catalog_bilingual': False, 'exact_image_coverage': len(missing) == 0 and problems['variant_no_front'] == 0 and problems['variant_front_borrowed'] == 0,
        },
    }
    (out / 'summary.json').write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding='utf-8')
    with (out / 'missing_images.csv').open('w', newline='', encoding='utf-8') as f:
        w = csv.writer(f); w.writerow(['image_id', 'language', 'set', 'card', 'variant'])
        for iid in sorted(missing):
            for ref in need[iid]:
                w.writerow([iid, *ref])
    with (out / 'variants_without_exact_image.csv').open('w', newline='', encoding='utf-8') as f:
        w = csv.writer(f); w.writerow(['language', 'set', 'card', 'variant', 'finish', 'image_id', 'reason'])
        for r in var_rows:
            if not r[5] or r[6]:
                w.writerow([*r[:6], r[6] or 'no front picture in source'])
    with (out / 'invalid_images.csv').open('w', newline='', encoding='utf-8') as f:
        csv.writer(f).writerows([('file', 'reason'), *bad])
    if hashes:
        with (out / 'image_hashes.csv').open('w', newline='', encoding='utf-8') as f:
            w = csv.writer(f); w.writerow(['image_id', 'sha256']); w.writerows(sorted(hashes.items()))
    json.dump(dup_groups, (out / 'duplicate_groups.json').open('w', encoding='utf-8'))
    print(json.dumps(summary, indent=2, ensure_ascii=False))


if __name__ == '__main__':
    sys.exit(main())
