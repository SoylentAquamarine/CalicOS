# CalicOS — Rebranding Plan

## Identity
- Official spelling: `CalicOS` (capital C, lowercase alic, uppercase OS, no space).
- Logo: a calico cat, halfway between cartoon and ink line drawing, with selective color. Initial proposed palette: charcoal, burnt orange and cream.
- Prepare full logo, small icon, monochrome and boot-screen variants for approval. Check name conflicts before public release.
- Preserve attribution to Terry A. Davis and the TempleOS heritage; keep the Classic reference repository unchanged.

## Phase 0 — Self-contained source migration (Claude Code, local machine)
- Use the existing local TempleOS Classic checkout as the baseline, not a fresh upstream download. Record its commit and verify it matches the expected build baseline; reconcile differences explicitly.
- Preserve all Lab changes and uncommitted work. Establish a known-good build and backup before migration.
- Import the original source into Lab and integrate the existing build-time patches in their correct order. Keep attribution and license notices; never modify Classic.
- Update the Lab build to use the committed integrated source tree directly. Remove upstream source fetching and patch application only after proving equivalent builds and boot behavior. Retain migration history and document external toolchain requirements separately.
- Verify a clean Lab checkout can build without accessing Classic or downloading TempleOS source. Test existing hardware and VM functionality, and commit the migration separately from branding changes.
- Only after this migration succeeds, audit the integrated source and perform terminology changes. Do not execute migration as part of this documentation update.

## Religious terminology inventory
The following is a preliminary audit checklist, not a verified exhaustive inventory. Confirm exact identifiers and paths in the integrated Lab source after Phase 0, using Classic only as a historical reference.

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
| Temple / TempleOS | Product identity | CalicOS (except historical attribution) |
| Divine, holy, prayer, hymn, scripture, Jesus, Christ, Lord, angel, demon, Satan, heaven, hell, prophet, altar, worship, religious quotations | Candidate search terms; not confirmed identifiers | Context-specific neutral language |

## Source audit findings — first pass
Source: [TempleOS archive](https://github.com/cia-foundation/TempleOS), default branch source files inspected directly; Classic's [file inventory](https://github.com/SoylentAquamarine/templeos-classic/blob/main/docs/stats.json) was also inspected. Exact baseline commit still needs verification.

| Confirmed term / identifier family | Location and role | Proposed action |
|---|---|---|
| Holy Spirit / HolySpirit / HSNotes | Adam/God/HolySpirit.HC: timing-based random input and help links | Rename module to Entropy; rewrite help; retain behavior until RNG replacement is tested |
| GodPick, GodBitsIns, GodHexIns, GodBits, GodInit, GodWordStr, GodWord, god, GOD_BAD_BITS, GOD_GOOD_BITS | Adam/God/HolySpirit.HC | Rename to descriptive random/entropy identifiers; do not treat timing source as cryptographically secure |
| GodBiblePassage, BibleInit, BibleLine2Verse, BibleVerse, BIBLE_FILENAME, ST_BIBLE_BOOKS, ST_BIBLE_BOOK_LINES, ST_BIBLE_LINES | Adam/God/HolySpirit.HC and GodBible.HC | Separate optional Bible corpus and verse indexing from core; retain generic text functions |
| Biblical book titles (66 entries, Genesis through Revelation) | Adam/God/GodBible.HC | Remove from default core with optional corpus, rather than rename individual book titles |
| GodSong, GodSongStr, god_simple_songs, god_normal_songs, god_complex_songs | Adam/God/GodSong.HC | Rename to RandomSong family; preserve music generation |
| Psalmody / PsmNote / PsmCtrl / PSM* | Apps/Psalmody/Psalmody.HC | Rename music editor and related identifiers consistently |
| RedSea, CRedSeaBoot, MBR_PT_REDSEA, FSt_REDSEA, RedSeaInit, RedSeaFmt, RedSeaValidate, RedSeaFileFind | Kernel/BlkDev/FileSysRedSea.HC | Rename filesystem symbols without changing disk signatures or numeric values |
| GodDoodle, GodExt, MakeGod, TOSHolySpirit, NumBible, DskISORedSea | Classic file inventory (filenames verified; bodies pending) | Inspect dependencies and rename or isolate according to actual function |

This is a partial source audit, not an exhaustive scan. Classic's GitHub repository contains analysis and file statistics rather than the source itself. Audit the remaining source bodies, documentation and non-text assets after import. Do not count HelloWorld as a religious match.

## Audit and migration
1. Inventory distinct terms, exact spelling, paths, identifiers, technical purpose and dependencies. Search source, filenames, build patches, documentation, UI strings, boot screens, help, bundled texts, graphics and audio. Inspect non-text assets separately. Distinguish religious usage from unrelated matches.
2. Classify each finding: branding, technical identifier, user-visible content, optional application, or historical attribution. Record proposed replacement and compatibility risks. Obtain approval before renaming.
3. Replace visible branding first, then internal identifiers in small tested changes. Preserve file formats, ABI, boot behavior and compiler compatibility unless an intentional migration is approved. Avoid blind global replacements.
4. Use the self-contained source workflow established in Phase 0 and keep original attribution and license notices intact. Keep the original Classic repository read-only for reference.
5. Test builds, boot, filesystem access and existing functionality after each phase. Re-scan for remaining religious themes; document intentional historical exceptions.
6. Follow GOALS.md: preserve elegance, simplicity, portability, security and performance. Rebranding must not introduce unnecessary complexity.

## Status
Planning only. No source changes, repository rename or final logo approval are implied. The complete source inventory and final replacement names remain pending.

## Tabby C

The language of CalicOS. **Version 1.0 is a direct copy of HolyC as it is in TempleOS 5.03**: only the name is different. What we add later starts at version 1.1, and everything written in HolyC keeps working.

- [x] Change the name in this project: documents, website, comments, the desktop and the SSH greeting (28 December 2026)
- [ ] Change the name in what comes from TempleOS, when the disk image is built: about 20 help pages in `Doc`, and comments and messages in `Kernel`, `Compiler`, `Adam` and `Apps`. Many of these files have pictures stored after the text, so change only the text part and compare the rest. The help page `Doc/HolyC.DD` becomes `Doc/TabbyC.DD`, with the old name still opening it: `tools/remove_features.py` and links in other pages use it
- [ ] The compiler can say its version: Tabby C 1.0
- [ ] Change the code names inside the compiler together with the other internal renames, not before
- [ ] Suggested, not decided: new files end in `.TC`. Files ending in `.HC` go on working without a change. Nothing old is renamed
- [ ] **Always give credit:** the About page and the language guide say that Tabby C is based on HolyC, made by Terry A. Davis for TempleOS. Historical texts and TempleOS's own programs keep the word HolyC
- [ ] Before version 1.1, write down what HolyC is today and make a test for it, so every addition is checked against the old programs
- [ ] What is added, and in which order: [docs/TABBY-C.md](docs/TABBY-C.md)
- [ ] Each addition gets a page in the guide: what it does, why, and an example

Another small project is called the [Tabby Programming Language](https://tabby-lang.github.io). Always write the full name, Tabby C, and check again before a big public release.

## Approved terminology decisions

> **Newer decisions, 27 December 2026.** These win over the list below where they differ. The removal plan is in [docs/TERMS_AUDIT.md](docs/TERMS_AUDIT.md).
>
> - Adam → init. Seth → kworker.
> - RedSea → CalicoFS. The on-disk format, partition type 0x88 and the disc label `TempleOS RedSea` do not change.
> - **HolyC → Tabby C** (`TabbyC` in code). Steve, 28 December 2026, because the language is going to be extended. This replaces "HolyC stays" here and below. See [Tabby C](#tabby-c).
> - Psalmody → Music Editor (`MusicEditor` in code).
> - The God, Holy Spirit and random word, passage, song and doodle features are removed, not renamed. So are HSNotes.DD, Vocab.DD, Bible.TXT and all Bible links.

- God (subsystem name) → Randomizer. Apply consistently to the subsystem; individual function names remain subject to review.

- Holy Spirit / HolySpirit (module) → Entropy Collector / EntropyCollector.

- Psalmody → Music Editor (MusicEditor in identifiers).

- RedSea → retain unchanged as an explicit compatibility exception, including existing filesystem identifiers and on-disk format. This supersedes earlier rename proposals.

- Adam → Init (INIT where uppercase naming conventions apply). Preserve existing task semantics; this is a naming change, not a Unix init implementation. Supersedes earlier System proposal.

- ~~HolyC → retain unchanged as a compatibility and historical attribution exception. Supersedes the proposed CalicoC rename.~~ Replaced on 28 December 2026: HolyC → Tabby C.

- Bible → retain unchanged, including the existing Bible corpus and its associated functionality. Supersedes earlier proposals to remove or isolate the corpus.

- GodSong → RandomSong (automatic music generator; preserve functionality).

- GodWord → RandomWord; GodWordStr → RandomWordStr. Preserve functionality pending any separate removal decision.

## Core dependency policy (approved)

No core system feature may depend on random word, music, Bible passage, oracle, or similar novelty generators. Audit all callers and initialization dependencies, decouple core services, and replace any required randomness with a conventional RNG appropriate to its security requirements. Preserve the Bible corpus and manual music editor independently. Earlier generator rename approvals do not require retaining those generators; removal scope must be validated by dependency audit and build/boot tests.

## Repository-wide indexed terminology search
Upstream archive commit c26482bb6ad3f80106d28504ec5db3c6a360732c. Searched 24 candidate terms using repository code search; this is not a byte-by-byte scan and compressed assets may be omitted.

- Eden: returned precedence/antecedent substring matches; no verified OS component. HolyAsm: no indexed matches. Do not rename either without evidence.
- Oracle / Tongues: Doc/Features.DD, Doc/StandBy.DD, Adam/God/HSNotes.DD; remove novelty commands and update help. Preserve Oracle corporate trademark references.
- Adam/MakeAdam.HC includes GodExt; inspect initialization order. Adam/God/MakeGod.HC includes generator modules. Adam/DolDoc/DocPutKey.HC and Doc/EdPullDown.DD expose word, passage, song and doodle commands; remove those bindings. Adam/DolDoc/MakeDoc.HC defines Bible filename; preserve corpus access.
- Apps/Psalmody/PsalmodyMain.HC calls GodSongStr; JukeBox.HC calls GodWordStr for reward text. Remove these features while retaining manual editor and playback.
- Demo/AcctExample/TOS/TOSHolySpirit.HC, TOSIns.HC, TOSExt.HC, TOSNIST.HC, TOSBlog.HC and TOSMisc.HC: inspect novelty entropy, code jumps, reward/blog features; isolate demos from core.
- Christ: Doc/Date.DD and Doc/TimeDate.DD describe date epoch; neutralize wording without changing representation. Jesus, prayer, divine, hymn, scripture, prophet, altar, worship, heaven and offering appear in documentation/vocabulary; preserve historical and corpus material separately. Lord, angel, demon, hell, Moses and Egypt need contextual review; substring matches such as demo and HelloWorld are not religious identifiers. Satan had no indexed matches.
- Documentation review targets: Charter, Demands, Strategy, Welcome, WhyNotMore, Credits, Snd, StdTempleOSPC, God, Features, StandBy, HSNotes. Separate historical author statements from current technical documentation.

## Compiler source audit additions
- Compiler/AsmInit.HC: adam_task; Compiler/CExcept.HC: AdamErr, RLf_ADAM_SERVER. Include in approved Init migration.
- Compiler/Lex.HC: Psalmody and PsalmodyFile; include lexer integration in MusicEditor migration.
- Compiler/CInit.HC, CMain.HC, CMisc.HC, CompilerA.HH, OptPass012.HC, OptPass3.HC, OptPass4.HC: HolyC and typecast identifiers; retain under approved HolyC exception.
- Additional 12 compiler files scanned directly; full source audit remains incomplete.
