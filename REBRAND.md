# calicoOS — Rebranding Plan

## Identity
- Official spelling: `calicoOS` (lowercase calico, uppercase OS, no space).
- Logo: a calico cat, halfway between cartoon and ink line drawing, with selective color. Initial proposed palette: charcoal, burnt orange and cream.
- Prepare full logo, small icon, monochrome and boot-screen variants for approval. Check name conflicts before public release.
- Preserve attribution to Terry A. Davis and the TempleOS heritage; keep the Classic reference repository unchanged.

## Religious terminology inventory
The following is a preliminary audit checklist, not a verified exhaustive inventory. Confirm exact identifiers and paths in the Lab source and upstream reference before renaming.

| Original term or theme | Technical role or audit target | Proposed secular replacement (not approved) |
|---|---|---|
| HolyC | Language/compiler | CalicoC |
| HolyAsm | Assembler terminology, if present | CalicoAsm |
| Adam | System task/session or source namespace | System |
| RedSea | Filesystem | CalicoFS (retain on-disk compatibility) |
| God / GodWord / GodSong | Random-word, oracle and related features | RandomWord / RandomSong or descriptive names |
| Bible | Text corpus and references | Text corpus; optional historical content |
| Oracle | Random-text feature | Random Text |
| Eden | Verify occurrences and meaning | Context-specific |
| Temple / TempleOS | Product identity | calicoOS (except historical attribution) |
| Divine, holy, prayer, hymn, scripture, Jesus, Christ, Lord, angel, demon, Satan, heaven, hell, prophet, altar, worship, religious quotations | Candidate search terms; not confirmed identifiers | Context-specific neutral language |

## Audit and migration
1. Inventory distinct terms, exact spelling, paths, identifiers, technical purpose and dependencies. Search source, filenames, build patches, documentation, UI strings, boot screens, help, bundled texts, graphics and audio. Inspect non-text assets separately. Distinguish religious usage from unrelated matches.
2. Classify each finding: branding, technical identifier, user-visible content, optional application, or historical attribution. Record proposed replacement and compatibility risks. Obtain approval before renaming.
3. Replace visible branding first, then internal identifiers in small tested changes. Preserve file formats, ABI, boot behavior and compiler compatibility unless an intentional migration is approved. Avoid blind global replacements.
4. Preserve the existing upstream-source/build-time patch workflow and keep original attribution and license notices intact. Keep the original Classic repository read-only for reference.
5. Test builds, boot, filesystem access and existing functionality after each phase. Re-scan for remaining religious themes; document intentional historical exceptions.
6. Follow GOALS.md: preserve elegance, simplicity, portability, security and performance. Rebranding must not introduce unnecessary complexity.

## Status
Planning only. No source changes, repository rename or final logo approval are implied. The complete source inventory and final replacement names remain pending.
