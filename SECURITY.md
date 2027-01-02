# Security

Pocket Archive keeps a collection on one iPhone. It has no accounts and no server, so most problems would be in how it reads files (packs, backups,
Collectr exports, photos), what it leaves on the phone, and what it asks CardCorpus' servers for.

**Found something?** If the repository's [Security tab](https://github.com/SensiZukini/PocketArchiveApp/security) shows **Report a vulnerability**, please use that:
only the maintainer sees it. Otherwise open an [issue](https://github.com/SensiZukini/PocketArchiveApp/issues/new/choose) that says only that you have found a security problem, without details, and
the maintainer will tell you how to send them.

Fixes go into the newest build. Older builds aren't repaired; install the newest one over them, your collection stays.

This is a hobby project of volunteers: there is no promised time to answer and no reward.

## What protects your data

- Nothing goes online before you allow it, and then only encrypted, to two servers ([what exactly](docs/DATA_INVENTORY.md)).
- Every file of a catalog pack is checked against its SHA-256 before the pack is used, and a loaded 960 px picture against the one the catalog names.
- Backups are encrypted by iOS while the phone is locked. They are readable files once you copy them elsewhere, so choose the place with care.
- The builds here are not signed by Apple. Take them only from this repository's releases; whoever signs them for your phone could change them.
- The repository is checked for secrets, and for anything whose origin isn't listed, before every build (`scripts/check_repo.py`, `scripts/rights.py`).
