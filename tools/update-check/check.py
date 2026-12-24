"""TEMPORARY. Installs build 47 in a simulator, gives it a collection, puts this version over it and compares every stored value.
usage: check.py <simulator udid> <app of this version> <sets folder> <output folder>"""
import pathlib, shutil, sqlite3, subprocess, sys, time

BUILD_47 = 'bebb472305a9eab0582b63080c12463977d81fdc'
ID = 'app.pocketarchive.ios'
udid, new_app, sets, out = sys.argv[1], sys.argv[2], sys.argv[3], pathlib.Path(sys.argv[4])
old = pathlib.Path('/tmp/build47'); out.mkdir(parents=True, exist_ok=True)


def run(*args, timeout=600, cwd=None, check=True):
    r = subprocess.run([str(a) for a in args], capture_output=True, text=True, timeout=timeout, cwd=cwd)
    if check and r.returncode: print(r.stdout[-6000:], r.stderr[-3000:]); sys.exit(f'failed: {args[:4]}')
    return r.stdout.strip()


def sim(*args, **k): return run('xcrun', 'simctl', *args, **k)


def change(path, a, b):
    text = path.read_text(); assert text.count(a) == 1, (str(path), a); path.write_text(text.replace(a, b))


def support(): return pathlib.Path(sim('get_app_container', udid, ID, 'data')) / 'Library/Application Support'


def read(name):
    """Every row of every table, from a copy, so that the app's own files stay untouched."""
    copy = pathlib.Path('/tmp') / name; shutil.rmtree(copy, ignore_errors=True); copy.mkdir()
    for f in support().glob('PocketArchive.store*'): shutil.copy(f, copy)
    db = sqlite3.connect(copy / 'PocketArchive.store'); tables = {}
    for (t,) in db.execute("select name from sqlite_master where type='table' and name like 'Z%' and name not like 'Z\\_%' escape '\\'").fetchall():
        cursor = db.execute(f'select * from "{t}"'); names = [d[0] for d in cursor.description]
        tables[t] = {row[names.index('Z_PK')]: dict(zip(names, row)) for row in cursor}
    db.close(); return tables


def pictures(): return {f.name: f.read_bytes() for f in support().glob('.PocketArchive_SUPPORT/_EXTERNAL_DATA/*')}


def photograph(prefix, args, pages):
    for page in pages:
        sim('terminate', udid, ID, check=False)
        sim('launch', udid, ID, *args, '-openRoute', page, timeout=240); time.sleep(12)
        sim('io', udid, 'screenshot', out / f'{prefix}-{page.replace(":", "-")}.png', check=False)


run('git', 'fetch', '-q', '--depth', '1', 'origin', BUILD_47); run('git', 'worktree', 'add', '-f', old, BUILD_47)
# Build 47 keeps demo runs in memory; this lets it write its real store. And a profile with pictures. Its data models stay as they were.
change(old / 'PocketArchive/App/AppModel.swift', 'return uiTesting || demoCatalog != nil', 'return uiTesting')
demo = old / 'PocketArchive/App/DemoCollection.swift'
change(demo, 'import Foundation\n', 'import UIKit\n')
change(demo, 'let p = UserProfile(); ', '''let p = UserProfile(); p.avatarData = noise(400, 400); p.bannerData = noise(1200, 500)
        let report = ImageReport(cardID: base[3].id, variantID: base[3].defaultVariant, imageID: base[3].imageID, reason: "Wrong picture"); context.insert(report)
        let art = WishlistEntry(artwork: "painting-1", language: "ja", name: "An artwork", sampleCardID: base[4].id); art.setState(.fulfilled, note: "Found it"); context.insert(art)
        ''')
change(demo, '    static func fill(', '''    private static func noise(_ w: Int, _ h: Int) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).pngData { c in
            for x in stride(from: 0, to: w, by: 4) { for y in stride(from: 0, to: h, by: 4) {
                UIColor(hue: .random(in: 0.5...0.6), saturation: 0.6, brightness: .random(in: 0.6...1), alpha: 1).setFill(); c.fill(CGRect(x: x, y: y, width: 4, height: 4))
            } }
        }
    }
    static func fill(''')
run('xcodegen', 'generate', cwd=old)
run('xcodebuild', 'build', '-project', 'PocketArchive.xcodeproj', '-scheme', 'PocketArchive', '-destination', f'id={udid}',
    '-derivedDataPath', '/tmp/build47-products', 'CODE_SIGNING_ALLOWED=NO', cwd=old, timeout=2400)
run(sys.executable, old / 'scripts/make_demo_pack.py', '--out', '/tmp/demo47', '--sets', sets)

sim('uninstall', udid, ID, check=False)
sim('install', udid, '/tmp/build47-products/Build/Products/Debug-iphonesimulator/PocketArchive.app')
sim('launch', udid, ID, '-demoCatalog', '/tmp/demo47', '-demoCollection', timeout=240)
for _ in range(60):
    time.sleep(5)
    try:
        if read('waiting').get('ZUSERPROFILE'): break
    except sqlite3.Error: pass
time.sleep(5)
photograph('u1-build-47', ['-demoCatalog', '/tmp/demo47'], ['collection', 'binders', 'lists', 'wishlist'])
sim('terminate', udid, ID, check=False); time.sleep(2)
before, before_pictures = read('before'), pictures()
print('UPDATE build 47 wrote:', {t: len(r) for t, r in sorted(before.items())}, 'pictures outside the store:', [len(b) for b in before_pictures.values()])

# Its store as one file, for a test that stays. The pictures are left out: they lie outside of it.
kept = out / 'build47.store'; shutil.copy('/tmp/before/PocketArchive.store', kept)
db = sqlite3.connect(kept); db.execute('update ZUSERPROFILE set ZAVATARDATA=null, ZBANNERDATA=null'); db.commit()
db.execute('pragma journal_mode=delete'); db.execute('vacuum'); db.close(); print('UPDATE store file:', kept.stat().st_size, 'bytes')

sim('install', udid, new_app)
photograph('u2-this-version', ['-demoCatalog', '/tmp/demo', '-keepData'], ['collection', 'binders', 'lists', 'wishlist', 'page:stats', 'picks'])
sim('terminate', udid, ID, check=False); time.sleep(2)
after, after_pictures = read('after'), pictures()
print('UPDATE this version has:', {t: len(r) for t, r in sorted(after.items())}, 'pictures outside the store:', [len(b) for b in after_pictures.values()])
wrong = []
for table, rows in before.items():
    if set(after.get(table, {})) != set(rows): wrong.append(f'{table}: other rows')
    for key, row in rows.items():
        for column, value in row.items():
            if column in ('Z_ENT', 'Z_OPT'): continue   # Core Data's own numbering of the tables, and its count of saves
            if after.get(table, {}).get(key, {}).get(column, 'gone') != value: wrong.append(f'{table} {key} {column}: {value!r} became {after.get(table, {}).get(key, {}).get(column, "gone")!r}'[:300])
if before_pictures != after_pictures: wrong.append('the profile pictures changed')
if any('quarantine' in f.name for f in support().iterdir()): wrong.append('the old store was put aside instead of opened')
if any(r.get('ZFIRSTPAGELEFT') != 0 for r in after['ZBINDER'].values()): wrong.append('page 1 of an old binder moved')
if after.get('ZARTPICK') is None: wrong.append('no place for art picks')
for w in wrong[:40]: print('UPDATE WRONG', w)
print('UPDATE compared', sum(len(r) for r in before.values()), 'rows,', sum(len(v) for r in before.values() for v in r.values()), 'values:', 'everything kept' if not wrong else f'{len(wrong)} differences')
sys.exit(1 if wrong else 0)
