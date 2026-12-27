# Working on Pocket Archive

- **One pull request at a time.** Look for an open one first and add to its branch. Don't open a pull request for each bug.
- **Collect fixes, then push once.** Every push starts Macs and cancels the tests of the one before it. Mark commits as in
  [CONTRIBUTING.md](CONTRIBUTING.md#how-builds-work): `[no preview]` while a batch is unfinished, `[skip ci]` for documentation only, nothing for
  the last commit of a batch, so that it is tested whole.
- **No workflows for one-off experiments.** Start **Simulator screenshots** by hand with the parts you need.
- Before a push: `python3 scripts/check_repo.py` and `python3 -m unittest discover -s pipeline -p "test_*.py"`.
- The rules of the project are in CONTRIBUTING.md, what is tested in TESTING.md, how the parts fit together in ARCHITECTURE.md.
