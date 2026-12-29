# How changes are made

- `main` always holds the last version that passed its tests.
- Each change to CalicOS gets its own branch, with one topic per branch and small commits that say what changed and why.
- Before merging: run `tools/build.sh`, boot the result, and run the programs in [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md). Anything that worked on the original must still work.
- Changes are merged through a pull request, so the reason and the test results stay on record.
- Known good versions are tagged.
