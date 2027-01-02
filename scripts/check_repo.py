#!/usr/bin/env python3
"""Fail if tracked files contain likely secrets, card scans, model weights or oversized files, or a page asks for deleted records.
Run by CI and by the git pre-push hook (scripts/install_hooks.sh)."""
import pathlib, re, subprocess, sys

MAX_BYTES = 3_000_000  # the enriched fixture catalog (~2.2 MB) is the largest allowed file
BLOCKED_EXT = {'.avif', '.papack', '.safetensors', '.onnx', '.mlmodel', '.mlpackage', '.pt', '.ckpt', '.parquet', '.ipa', '.p12', '.mobileprovision', '.env'}
SECRET = re.compile(r'(postgres(ql)?://[^\s"\']+:[^\s"\']+@|sk_live_|ghp_[A-Za-z0-9]{30,}|github_pat_|-----BEGIN [A-Z ]*PRIVATE KEY|service_role|AKIA[0-9A-Z]{16})')
# artwork.sqlite: what pipeline/build_artwork.py measured on the illustrations (numbers and card ids, no pictures). It ships
# with the app, so finding cards by scene or color needs no new catalog pack.
ALLOW_LARGE = {'PocketArchive/Resources/Fixture/catalog.sqlite', 'PocketArchive/Resources/artwork.sqlite'}

files = subprocess.run(['git', 'ls-files', '-z'], capture_output=True, text=True, check=True).stdout.split('\0')
bad = []
for f in filter(None, files):
    p = pathlib.Path(f)
    if not p.exists():
        continue
    if p.suffix.lower() in BLOCKED_EXT:
        bad.append(f'{f}: blocked file type')
    if p.stat().st_size > MAX_BYTES and f not in ALLOW_LARGE:
        bad.append(f'{f}: {p.stat().st_size} bytes exceeds limit')
    if f == 'scripts/check_repo.py' or p.suffix.lower() in {'.sqlite', '.png', '.jpg'}:
        continue
    try:
        text = p.read_text(encoding='utf-8', errors='ignore')
        if SECRET.search(text):
            bad.append(f'{f}: looks like it contains a secret')
        # A plain query can go on handing out records that were deleted.
        if f.startswith('PocketArchive/') and re.search(r'@Query[ (]', text):
            bad.append(f'{f}: pages read records with @Kept, not @Query (Shell/RecordPage.swift)')
    except OSError:
        pass
if bad:
    print('Repository check failed:\n  ' + '\n  '.join(bad))
    sys.exit(1)
print(f'Repository check passed ({len(files)} tracked files).')
