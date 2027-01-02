#!/usr/bin/env python3
"""Whose work is in this repository and in the app, which servers the app asks, and whether a build may be published.

compliance/rights.json says it by hand. This checks that it is complete:

    python3 scripts/rights.py                          the files and the code: nothing unlisted, nothing changed since it was looked at
    python3 scripts/rights.py --app X.app              also a built app: what is in it and which servers it knows
    python3 scripts/rights.py --app X.app --publish S  also fails while a server the app asks has no yes from the project's owner for S,
                                                       which is "preview" (builds of a pull request) or "release" (builds of main)
    python3 scripts/rights.py --switches S             the build settings for S: whatever has no yes for it is switched off
    python3 scripts/rights.py --write                  writes the lists made from it (THIRD_PARTY_NOTICES.md, docs/sbom.json, the app's notices.json)
    python3 scripts/rights.py --accept FILE            records that a listed file was changed on purpose

Nothing is approved by default, and a yes to one is no yes to the other: anyone can download a preview too. Under "decisions", an entry
of "online" has {"status": "undecided"} for each until the owner decides; then it is "approved" or "refused", with "decided_on" and
"decision" (what was decided and on what grounds). A build made with ENABLE_PRICES=NO or ENABLE_CARD_IMAGES=NO doesn't have that source,
and then needs no decision about it. build-ipa.yml builds with what --switches says, so a decision changed here changes the next build.
"""
import datetime, hashlib, json, pathlib, plistlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST, NOTICES = 'compliance/rights.json', 'PocketArchive/Resources/notices.json'
TEXTS = 'PocketArchive/Resources/Licenses'
# What a person writes and reads. Everything else that is tracked has to be listed, with its hash.
SOURCE = {'.swift', '.py', '.sh', '.md', '.yml', '.txt', '.plist', '.xcprivacy', ''}
LICENCES = {'MIT', 'Apache-2.0', 'BSD-3-Clause', 'CC-BY-4.0'}
TITLES = {'MIT': 'MIT License', 'Apache-2.0': 'Apache License 2.0', 'BSD-3-Clause': 'BSD 3-Clause License', 'CC-BY-4.0': 'Creative Commons Attribution 4.0'}
ONLINE, PUBLISHED = {'prices', 'pictures'}, ('preview', 'release')
# The same words as in the app (FanNotice in Design/Components.swift).
DISCLAIMER = ('Pocket Archive is an unofficial, fan-made collection tracker and is not produced, endorsed, supported, or affiliated with Nintendo, Game Freak, Creatures Inc., or The Pokémon Company International. '
              'All card names, characters, and imagery are trademarks and copyrights of their respective owners.')
CREDIT = 'CardCorpus Scanner, Copyright 2026 The CardCorpus Authors, Apache License 2.0'
# Apple wants a reason for these in PrivacyInfo.xcprivacy. What uses them, and Apple's name for the kind.
REASONS = {'UserDefaults': r'\bUserDefaults\b|@AppStorage',
           'FileTimestamp': r'\.(creationDate|modificationDate|contentModificationDate|contentModificationDateKey|creationDateKey|fileModificationDate)\b|\b(stat|fstat|lstat|getattrlist)\(',
           'SystemBootTime': r'\bsystemUptime\b|\bmach_absolute_time\b', 'DiskSpace': r'volume(Available|Total)Capacity|\.system(Free)?Size\b|\bstatfs\(',
           'ActiveKeyboards': r'\bactiveInputModes\b'}
# Ways to the net. Only App/Online.swift may open one, so that every request passes the same checks.
NET = re.compile(r'URLSession\.shared|URLSession\(|\.dataTask\(|NSURLConnection|WKWebView|SFSafariViewController|\bAsyncImage\b|\bNWConnection\b|\bNWListener\b|\bCFStream|\bCFSocket|Data\(contentsOf: URL\(string')
# Ways to hand something to another app. Nothing may offer a card's picture as a file: what goes out is a backup and a sheet of words.
OUT = re.compile(r'UIImageWriteToSavedPhotosAlbum|PHPhotoLibrary|PHAsset|UIActivityViewController|UIPasteboard|\.fileExporter\(|\.copyable\(|\.onDrag\b|NSItemProvider|UIPrintInteractionController|ShareLink\([^)]*\)?|\.draggable\([^)]*\)?')
OUT_FINE = {'PocketArchive/Profile/ProfileViews.swift': {'ShareLink(item: exportURL)'}, 'PocketArchive/Binder/PrintSetupView.swift': {'ShareLink(item: url)'},
            # Words that name a pocket or a card, for moving it on the same page.
            'PocketArchive/Binder/BinderEditorView.swift': {'.draggable(DragPayload.encode(a)', '.draggable("tray:\\(i)'},
            'PocketArchive/Binder/SpreadComposer.swift': {'.draggable(DragPayload.encode(a)', '.draggable(DragPayload.encode(c.ref)'}}
URL = re.compile(r'https?://([A-Za-z0-9.-]+)')
SCHEMAS = {'www.apple.com', 'ns.adobe.com', 'www.w3.org'}   # names of file formats, never asked


def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()


def manifest_errors(m):
    """The list itself: every field filled in, no licence nobody knows, no decision without a date and a reason."""
    bad = []
    for w in m['works']:
        for k in ('id', 'name', 'holder', 'licence', 'evidence', 'reviewed', 'use', 'notice', 'text', 'files'):
            if k not in w or (k != 'files' and not str(w[k]).strip()): bad.append(f"{w.get('id', '?')}: {k} is missing")
        if w.get('licence') not in LICENCES: bad.append(f"{w.get('id', '?')}: {w.get('licence')!r} is not a licence this project has looked at")
        if w.get('text') and not (ROOT / TEXTS / f"{w['text']}.txt").exists(): bad.append(f"{w['id']}: its licence text {w['text']}.txt is missing")
    ids = [w.get('id') for w in m['works']]
    if len(set(ids)) != len(ids): bad.append('two works have the same id')
    if {o.get('id') for o in m['online']} != ONLINE: bad.append(f'"online" has to be {sorted(ONLINE)}, the sources App/Online.swift knows')
    for o in m['online']:
        for k in ('name', 'host', 'operator', 'switch', 'plist', 'asks', 'sees', 'keeps', 'terms'):
            if not str(o.get(k, '')).strip(): bad.append(f"{o.get('id', '?')}: {k} is missing")
        for s in PUBLISHED:
            d, name = o.get('decisions', {}).get(s, {}), f"{o.get('id')}, {s}"
            if d.get('status') not in ('undecided', 'approved', 'refused'): bad.append(f'{name}: "status" is undecided, approved or refused')
            if d.get('status') in ('approved', 'refused'):
                try: datetime.date.fromisoformat(str(d.get('decided_on')))
                except ValueError: bad.append(f'{name}: a decision needs its day, decided_on')
                if len(str(d.get('decision', '')).split()) < 5: bad.append(f'{name}: a decision needs its grounds, in "decision"')
    return bad


def file_errors(m, tracked):
    """Every tracked file that isn't source is listed once and is the one that was looked at."""
    bad, listed = [], {}
    for w in m['works']:
        for f, h in w['files'].items():
            if f in listed: bad.append(f'{f}: listed twice')
            listed[f] = h
            if not (ROOT / f).exists(): bad.append(f'{f}: listed, but not there')
            elif sha(ROOT / f) != h: bad.append(f'{f}: changed since it was looked at. If that is right: python3 scripts/rights.py --accept {f}')
        for f in w.get('code', []):
            if not (ROOT / f).exists() or CREDIT not in (ROOT / f).read_text(encoding='utf-8'): bad.append(f'{f}: says nothing of the work it is based on ({w["name"]})')
    own = {MANIFEST, NOTICES, 'docs/sbom.json'}
    for f in tracked:
        p = pathlib.PurePosixPath(f)
        if f in listed or f in own or p.suffix.lower() in SOURCE or p.name == 'Contents.json' or p.name.startswith('.git'): continue
        bad.append(f'{f}: whose is it? List it in {MANIFEST}')
    return bad


def code_errors(m, sources, project, privacy):
    """The app's code names only the servers, sites and system parts that are listed, and gives Apple the reasons it has to."""
    bad = []
    hosts, links = {o['host'] for o in m['online']}, set(m['links'])
    everything = '\n'.join(sources.values())
    for f, text in sources.items():
        for h in sorted(set(URL.findall(text)) - hosts - links - SCHEMAS): bad.append(f'{f}: {h} is not a listed server or site')
        for name in re.findall(r'^\s*(?:@\w+ )?import (?:struct |class |func )?(\w+)', text, re.M):
            if name not in m['frameworks']: bad.append(f'{f}: import {name} is not listed')
        if not f.endswith('App/Online.swift') and f.endswith('.swift') and (hit := NET.search(text)): bad.append(f'{f}: {hit.group(0)} goes past App/Online.swift')
        for way in sorted(set(OUT.findall(text)) - OUT_FINE.get(f, set())): bad.append(f'{f}: {way} could hand a card picture to another app. If it can\'t, list it in OUT_FINE')
    if DISCLAIMER not in everything: bad.append('the app doesn\'t say that it is unofficial, in the words of DISCLAIMER')
    for h in sorted(hosts):
        if h not in everything: bad.append(f'{h}: listed as asked, but the app doesn\'t name it')
    if re.search(r'^packages:', project, re.M): bad.append('project.yml: a package was added. List its licence and what it does with data')
    for o in m['online']:
        if f"{o['switch']}:" not in project: bad.append(f"project.yml: {o['switch']} is missing")
    swift = '\n'.join(t for f, t in sources.items() if f.endswith('.swift'))
    used = {k for k, p in REASONS.items() if re.search(p, swift)}
    said = {t['NSPrivacyAccessedAPIType'].replace('NSPrivacyAccessedAPICategory', '') for t in privacy['NSPrivacyAccessedAPITypes'] if t['NSPrivacyAccessedAPITypeReasons']}
    if used != said: bad.append(f'PrivacyInfo.xcprivacy gives reasons for {sorted(said)}, the code uses {sorted(used)}')
    if privacy['NSPrivacyTracking'] or privacy['NSPrivacyTrackingDomains']: bad.append('PrivacyInfo.xcprivacy says the app tracks people')
    return bad


def app_errors(m, app):
    """A built app holds only what it should: its own code, listed files as they were looked at, and no server nobody listed."""
    bad = []
    expected = {pathlib.PurePosixPath(f).name: h for w in m['works'] for f, h in w['files'].items() if f.startswith('PocketArchive/')}
    texts = {f"{w['text']}.txt" for w in m['works']}
    usual = re.compile(r'(PocketArchive|Info\.plist|PkgInfo|Assets\.car|PrivacyInfo\.xcprivacy|notices\.json|AppIcon[^/]*\.png|_CodeSignature/CodeResources|embedded\.mobileprovision)')
    there = {str(p.relative_to(app)): p for p in app.rglob('*') if p.is_file()}
    for f, p in sorted(there.items()):
        if f in expected and f != 'icon.png':
            if sha(p) != expected[f]: bad.append(f'in the app, {f} is not the file that was looked at')
        elif not usual.fullmatch(f) and f not in texts: bad.append(f'in the app: {f}, which is not listed')
    for f in sorted((set(expected) - {'icon.png'} | texts | {'PrivacyInfo.xcprivacy', 'notices.json', 'Info.plist', 'PocketArchive'}) - set(there)): bad.append(f'not in the app: {f}')
    if 'PocketArchive' in there:
        known = {o['host'] for o in m['online']} | set(m['links']) | SCHEMAS
        for h in sorted({h.decode() for h in re.findall(rb'https?://([A-Za-z0-9.-]+\.[a-z]{2,})', there['PocketArchive'].read_bytes())} - known): bad.append(f'the app\'s code knows {h}, which is not listed')
    if 'notices.json' in there and there['notices.json'].read_text(encoding='utf-8') != notices(m): bad.append('the app\'s list of licences is an old one')
    return bad


def switched_on(m, info):
    """The sources this build may ask. As in App/Online.swift, only "YES" counts."""
    return [o for o in m['online'] if info.get(o['plist']) == 'YES']


def switches(m, kind):
    """Build settings for a preview or a release."""
    return [f"{o['switch']}={'YES' if o['decisions'][kind]['status'] == 'approved' else 'NO'}" for o in m['online']]


def publish_errors(on, kind):
    """Why a build may not be published as a preview or a release."""
    said = {'undecided': f'the owner has not decided yet whether a {kind} may use it', 'refused': f'the owner decided against it for a {kind}'}
    return [f"{o['name']} ({o['host']}): {said[s]}. Decide it in {MANIFEST}, or build with {o['switch']}=NO" for o in on if (s := o['decisions'][kind]['status']) != 'approved']


# MARK: the lists made from it

def notices(m):
    return json.dumps({'entries': [{'id': w['id'], 'name': w['name'], 'use': w['use'], 'licence': TITLES[w['licence']], 'notice': w['notice'], 'link': w.get('link'), 'text': w['text']} for w in m['works']]},
                      ensure_ascii=False, indent=1) + '\n'


def third_party(m):
    out = ['# Third-party notices', '', f'Made from [{MANIFEST}]({MANIFEST}) by `python3 scripts/rights.py --write`. Don\'t edit it here. The app shows the same under Settings → Licenses.', '']
    for w in m['works'][1:]:
        out += [f"## {w['name']}", '', f"{w['use']}. {TITLES[w['licence']]}: [full text]({TEXTS}/{w['text']}.txt). [Source]({w['link']})", '', *(f'> {line}'.rstrip() for line in w['notice'].split('\n')), '', w['remarks'], '']
    out += ['## Asked while the app runs', '', '| What | Server | When | What the server sees |', '|---|---|---|---|', *(f"| {o['name']} | `{o['host']}` ({o['operator']}) | {o['asks']} | {o['sees']} |" for o in m['online']), '',
            'Nothing is asked before the person using the app has agreed. ' + ' '.join(f"{o['name']}: {o['terms']}" for o in m['online']), '',
            '## Not covered by any licence here', '',
            'Card pictures, set logos, printed card text, and the names and drawings of Pokémon belong to The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists. None of the pictures, logos or printed texts are in this repository or in a published build. The licence of this project covers its own code and nothing of theirs, nor what CardCorpus\' servers answer. Card and Pokémon names are used to say which card is meant.', '', f'> {DISCLAIMER}']
    return '\n'.join(out) + '\n'


def sbom(m, version):
    """CycloneDX 1.5: the parts of the app and the services it asks. No build date, so that the same parts give the same file."""
    parts = [{'type': 'data' if w['id'] != 'cardcorpus-scanner' else 'library', 'bom-ref': w['id'], 'name': w['name'], 'supplier': {'name': w['holder']}, 'description': w['use'],
              'licenses': [{'license': {'id': w['licence']}}], 'copyright': re.search(r'Copyright[^.\n]*', w['notice']).group(0), 'externalReferences': [{'type': 'website', 'url': w['link']}]} for w in m['works'][1:]]
    parts += [{'type': 'framework', 'bom-ref': f'apple-{f}', 'name': f, 'supplier': {'name': 'Apple'}, 'description': 'Part of iOS, not in the app', 'scope': 'required'} for f in m['frameworks']]
    own = m['works'][0]
    return json.dumps({'bomFormat': 'CycloneDX', 'specVersion': '1.5', 'version': 1,
                       'metadata': {'component': {'type': 'application', 'bom-ref': own['id'], 'name': own['name'], 'version': version, 'licenses': [{'license': {'id': own['licence']}}]}},
                       'components': parts,
                       'services': [{'bom-ref': f"service-{o['id']}", 'name': o['name'], 'provider': {'name': o['operator']}, 'endpoints': [f"https://{o['host']}"], 'authenticated': False, 'x-trust-boundary': True,
                                     'description': f"{o['asks']}. The server sees: {o['sees']}."} for o in m['online']]}, ensure_ascii=False, indent=1) + '\n'


def generated(m):
    version = re.search(r'MARKETING_VERSION: "([^"]+)"', (ROOT / 'project.yml').read_text()).group(1)
    return {NOTICES: notices(m), 'THIRD_PARTY_NOTICES.md': third_party(m), 'docs/sbom.json': sbom(m, version)}


def everything(m):
    tracked = [f for f in subprocess.run(['git', 'ls-files', '-z'], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split('\0') if f and (ROOT / f).exists()]
    sources = {f: (ROOT / f).read_text(encoding='utf-8') for f in tracked if f.startswith('PocketArchive/') and f.endswith(('.swift', '.plist'))}
    bad = manifest_errors(m)
    if bad: return bad
    bad = file_errors(m, tracked) + code_errors(m, sources, (ROOT / 'project.yml').read_text(encoding='utf-8'), plistlib.loads((ROOT / 'PocketArchive/PrivacyInfo.xcprivacy').read_bytes()))
    return bad + [f'{f} is not what {MANIFEST} says: python3 scripts/rights.py --write' for f, t in generated(m).items() if not (ROOT / f).exists() or (ROOT / f).read_text(encoding='utf-8') != t]


def main(args):
    m = json.loads((ROOT / MANIFEST).read_text(encoding='utf-8'))
    if '--switches' in args:
        if bad := manifest_errors(m): sys.exit('\n'.join(bad))
        return print(' '.join(switches(m, args[args.index('--switches') + 1])))
    if '--accept' in args:
        f = args[args.index('--accept') + 1]
        work = next((w for w in m['works'] if f in w['files']), None)
        if not work: sys.exit(f'{f} is not listed. Add it to the work it belongs to in {MANIFEST}, or add that work, with its licence and where the licence is written.')
        work['files'][f] = sha(ROOT / f)
        (ROOT / MANIFEST).write_text(json.dumps(m, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    if '--write' in args:
        for f, t in generated(m).items(): (ROOT / f).write_text(t, encoding='utf-8')
    bad = everything(m)
    if '--app' in args:
        app = pathlib.Path(args[args.index('--app') + 1])
        bad += app_errors(m, app)
        on = switched_on(m, plistlib.loads((app / 'Info.plist').read_bytes()))
        print('This build can ask for: ' + (', '.join(o['name'].lower() for o in on) or 'nothing') + '.')
        if '--publish' in args: bad += publish_errors(on, args[args.index('--publish') + 1])
    if bad:
        for b in bad: print(f'::error::{b}' if '--app' in args else f'  {b}')
        sys.exit('Rights check failed.')
    print(f"Rights check passed: {len(m['works'])} works, {sum(len(w['files']) for w in m['works'])} listed files, {len(m['online'])} servers.")


if __name__ == '__main__': main(sys.argv[1:])
