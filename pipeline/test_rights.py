"""scripts/rights.py on made-up entries, files and builds."""
import copy, json, pathlib, sys, tempfile, unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import rights  # noqa: E402

M = json.loads((ROOT / rights.MANIFEST).read_text(encoding='utf-8'))
PRIVACY = {'NSPrivacyTracking': False, 'NSPrivacyTrackingDomains': [], 'NSPrivacyAccessedAPITypes': []}
PROJECT = 'settings:\n  ENABLE_PRICES: "YES"\n  ENABLE_CARD_IMAGES: "YES"\n'
NET = {'PocketArchive/App/Online.swift': f'import Foundation\n// {rights.DISCLAIMER}\nlet a = "prices.cardcorpus.com", b = "img.cardcorpus.com"; URLSession(configuration: c)'}


class Rights(unittest.TestCase):
    def setUp(self): self.m = copy.deepcopy(M)

    def test_the_repository_as_it_is(self): self.assertEqual(rights.everything(M), [])

    def test_nothing_is_approved_without_a_day_and_a_reason(self):
        for status, more, ok in [('undecided', {}, True), ('', {}, False), ('yes', {}, False), ('approved', {}, False), ('approved', {'decided_on': '2027-01-02', 'decision': 'ok'}, False),
                                  ('approved', {'decided_on': 'soon', 'decision': 'The owner looked at the terms and agreed'}, False), ('approved', {'decided_on': '2027-01-02', 'decision': 'The owner looked at the terms and agreed'}, True)]:
            for kind in rights.PUBLISHED:
                m = copy.deepcopy(M); m['online'][0]['decisions'][kind] = {'status': status, **more}
                self.assertEqual(not rights.manifest_errors(m), ok, (kind, status, more))
        del self.m['online'][1]['decisions']['preview']; self.assertIn('pictures, preview: "status"', '\n'.join(rights.manifest_errors(self.m)))

    def test_a_work_needs_a_known_licence_and_its_text(self):
        self.m['works'][1]['licence'] = 'free'; self.m['works'][2]['text'] = 'Nowhere'; del self.m['works'][3]['holder']
        said = '\n'.join(rights.manifest_errors(self.m))
        for part in ("'free' is not a licence", 'Nowhere.txt is missing', 'pokeapi: holder is missing'): self.assertIn(part, said)

    def test_a_file_nobody_listed_or_that_changed_is_named(self):
        said = '\n'.join(rights.file_errors(self.m, ['PocketArchive/Resources/card.webp', 'README.md', 'a/b.swift', 'docs/sbom.json']))
        self.assertIn('card.webp: whose is it?', said); self.assertEqual(said.count('whose is it'), 1)
        f = next(iter(self.m['works'][0]['files'])); self.m['works'][0]['files'][f] = '0' * 64; self.m['works'][1]['files'][f] = '0' * 64
        said = '\n'.join(rights.file_errors(self.m, []))
        self.assertIn(f'{f}: changed since it was looked at', said); self.assertIn('listed twice', said)

    def test_a_server_a_package_or_a_way_past_the_checks_is_found(self):
        self.assertEqual(rights.code_errors(M, NET, PROJECT, PRIVACY), [])
        bad = {'PocketArchive/X.swift': 'import Tracker\nlet u = "https://collect.example.com/v1"; URLSession.shared.dataTask(with: r)'}
        said = '\n'.join(rights.code_errors(M, NET | bad, PROJECT + 'packages:\n  X:\n', PRIVACY))
        for part in ('import Tracker', 'collect.example.com', 'URLSession.shared goes past', 'a package was added'): self.assertIn(part, said)
        self.assertIn('ENABLE_CARD_IMAGES is missing', '\n'.join(rights.code_errors(M, NET, 'ENABLE_PRICES: "YES"', PRIVACY)))

    def test_no_picture_can_be_handed_to_another_app(self):
        fine = {'PocketArchive/Binder/PrintSetupView.swift': 'ShareLink(item: url) { Label("Share or print") }', 'PocketArchive/Binder/SpreadComposer.swift': '.draggable(DragPayload.encode(a))'}
        self.assertEqual(rights.code_errors(M, NET | fine, PROJECT, PRIVACY), [])
        for way in ('UIImageWriteToSavedPhotosAlbum(i, nil, nil, nil)', 'PHPhotoLibrary.shared()', 'UIPasteboard.general.image = i', 'ShareLink(item: picture)', '.draggable(Image(uiImage: i))', 'UIActivityViewController(activityItems: [i])', '.fileExporter(isPresented: $x)'):
            for f in ('PocketArchive/Card/CardViewer.swift', 'PocketArchive/Binder/PrintSetupView.swift'): self.assertIn('could hand a card picture', '\n'.join(rights.code_errors(M, NET | {f: way}, PROJECT, PRIVACY)), (f, way))

    def test_the_app_says_it_is_unofficial(self):
        self.assertIn('unofficial', '\n'.join(rights.code_errors(M, {f: t.replace('fan-made', '') for f, t in NET.items()}, PROJECT, PRIVACY)))

    def test_apples_privacy_manifest_has_to_match_the_code(self):
        said = rights.code_errors(M, NET | {'PocketArchive/Y.swift': 'UserDefaults.standard'}, PROJECT, PRIVACY)
        self.assertEqual(len(said), 1); self.assertIn("the code uses ['UserDefaults']", said[0])
        self.assertIn('tracks people', '\n'.join(rights.code_errors(M, NET, PROJECT, PRIVACY | {'NSPrivacyTracking': True})))

    def app(self, folder, **more):
        a = pathlib.Path(folder) / 'PocketArchive.app'; a.mkdir()
        for w in M['works']:
            (a / f"{w['text']}.txt").write_text('x')
            for f in w['files']:
                if f.startswith('PocketArchive/') and 'Assets' not in f: (a / pathlib.Path(f).name).write_bytes((ROOT / f).read_bytes())
        for n, t in {'Info.plist': '', 'PkgInfo': '', 'Assets.car': '', 'PrivacyInfo.xcprivacy': '', 'notices.json': rights.notices(M), 'PocketArchive': 'code https://www.ebay.com/sch http://www.apple.com', **more}.items(): (a / n).write_text(t, encoding='utf-8')
        return a

    def test_a_built_app_holds_only_what_is_listed(self):
        with tempfile.TemporaryDirectory() as d: self.assertEqual(rights.app_errors(M, self.app(d)), [])
        with tempfile.TemporaryDirectory() as d:
            a = self.app(d, **{'charizard.avif': 'a picture', 'connections.json': '[]', 'notices.json': '{}', 'PocketArchive': 'https://collect.example.com/v1'}); (a / 'Apache-2.0.txt').unlink()
            said = '\n'.join(rights.app_errors(M, a))
        for part in ('charizard.avif, which is not listed', 'connections.json is not the file', 'an old one', 'collect.example.com', 'not in the app: Apache-2.0.txt'): self.assertIn(part, said)

    def test_publishing_waits_for_the_owner_unless_the_build_leaves_the_source_out(self):
        for o in self.m['online']: o['decisions'] = {k: {'status': 'undecided'} for k in rights.PUBLISHED}
        on = rights.switched_on(self.m, {'OnlinePrices': 'YES', 'OnlinePictures': 'YES'})
        for kind in rights.PUBLISHED:
            self.assertEqual(len(rights.publish_errors(on, kind)), 2)
            self.assertEqual(rights.publish_errors(rights.switched_on(self.m, {'OnlinePrices': 'NO', 'OnlinePictures': '$(ENABLE_CARD_IMAGES)'}), kind), [])
        on[0]['decisions']['preview'] = {'status': 'approved'}; on[1]['decisions']['preview'] = {'status': 'refused'}
        said = rights.publish_errors(on, 'preview'); self.assertEqual(len(said), 1); self.assertIn('decided against it', said[0])
        self.assertEqual(len(rights.publish_errors(on, 'release')), 2, 'a yes to a preview is no yes to a release')

    def test_a_build_leaves_out_what_has_no_yes(self):
        for o in self.m['online']: o['decisions'] = {'preview': {'status': 'approved'}, 'release': {'status': 'refused' if o['id'] == 'prices' else 'undecided'}}
        self.assertEqual(rights.switches(self.m, 'preview'), ['ENABLE_PRICES=YES', 'ENABLE_CARD_IMAGES=YES'])
        self.assertEqual(rights.switches(self.m, 'release'), ['ENABLE_PRICES=NO', 'ENABLE_CARD_IMAGES=NO'])
        for kind in rights.PUBLISHED:   # what --switches gives can be published, whatever was decided
            for m in (M, self.m):
                info = {o['plist']: s.split('=')[1] for o, s in zip(m['online'], rights.switches(m, kind))}
                self.assertEqual(rights.publish_errors(rights.switched_on(m, info), kind), [])

    def test_the_inventory_names_every_part_and_server(self):
        b = json.loads(rights.sbom(M, '1'))
        self.assertEqual({s['endpoints'][0] for s in b['services']}, {f"https://{o['host']}" for o in M['online']}); self.assertLessEqual({w['id'] for w in M['works'][1:]}, {c['bom-ref'] for c in b['components']})
        for w in M['works'][1:]: self.assertIn(w['notice'].split('\n')[0], rights.third_party(M))


if __name__ == '__main__': unittest.main()
