# usageBar Upstream Integration Log — 2026-12-13

## Baseline & Scope

- **Destination repo:** `ArmantG/usageBar` (`main` @ `73ca61a12ec28cc6b9a757501be0debd10a1dbef`)
- **Upstream reference:** `steipete/CodexBar` (`upstream/main` @ `0f0cc72a5`)
- **Common ancestor:** `b8e841050e63d19c1aeb7d98a16d2c3da8c2b4b7` (`8` fork-only commits vs. `103` upstream-only commits)
- **Integration branch:** `integration/upstream-2026-12-13`
- **Codex parser hash:** `e64dded73fdd3d8f` (verified against `Sources/CodexBarCore/Generated/CodexParserHash.generated.swift`)
- **Preparation environment:** Source-level preparation on Linux x86_64 sandbox (no macOS Swift/Xcode toolchain or `gh` push credentials). Compilation, Swift test execution, packaged macOS app verification, and GitHub push/PR creation must be run on macOS.

## PR Ledger

| Order | Upstream PR | Upstream SHA | Local SHA | Disposition | Notes |
|---|---|---|---|---|---|
| 1 | #5410 | `2189c21c2a7e9c1164acb873893aa4d80d2ba5bf` | `5dab1f117` | Imported | Clean cherry-pick: SQLite sort-write elimination in Codex ledger reads |
| 2 | #5409 | `d91fa7d6f80e16a2159e890b152dd67e4c54666d` | `c7742903b` | Imported | Clean cherry-pick: reuse Codex report reads and skip unused ledger decoding |
| 3 | #5425 | `e8792974a12b9cc249785aaacd3239a14a1fc6ed` | `49274ab03` | Imported | Clean cherry-pick: stop missing Codex logs from forcing recovery refreshes |
| 4 | #5455 | `8a68b599a5961f83c7031b8dcb99919b1092b454` | `e51e36364` | Imported | Clean cherry-pick: recount local Claude and Codex usage (cached input & report calendar fixes) |
| 5 | #5481 | `105e51a1c47387430731f2b2374bb1c1547068ef` | `b75826bb5` | Imported | Resolved 2-line `CHANGELOG.md` conflict preserving usageBar's Antigravity entry; Swift/tests/docs merged cleanly |
| 6 | #5476 | `19c5988848368686b624dd3cb71fc70304ed487a` | `bc0ef67d9` | Imported | Clean cherry-pick: reuse validated Codex scans after changed saves |
| 7 | #5440 | `1c6b98d0fea842595f555697095f867c6256385d` | `1f2382e08` | Imported | Clean cherry-pick: resolve Codex title databases once per project per scan |
| 8 | #5441 | `97455d5f715ba0407e6a50f032d80274cd70711c` | `ec9349389` | Imported | Clean cherry-pick: collect unreachable QuickJS cycles after fetches |
| 9 | #5457 | `8ad0506881f8aa0d65dec47cbd34d78acac36844` | `321f21261` | Imported | Clean cherry-pick: reject directories during executable lookup |
| 10 | #5246 | `136e9d2ff1fabc95c3683893654811bc6d25f422` | `d0ddafa04` | Imported | Auto-merged cleanly into `CodexbarApp.swift` before UI, single-instance, widget, and MCP startup; helper uses `csOpsCDHash` with no hardcoded bundle ID |
| 11 | #5461 | `fc0feee262f6100e34dab4c4190505dab448dc8a` | `b1c85c95c` | Imported | Clean cherry-pick: preserve Antigravity burndown history through small quota corrections |
| 12 | #5491 | `7fbdef3490660659c9ede24b392f6e2fe80268d4` | `4af3e58b0` | Imported | Clean cherry-pick: price observed Claude effort variants at base rates in `AntigravityLocalReader.swift` |
| 13 | #5485 | `2e11938a7db310265a610ed484951b5ebbc0b6db` | `a8f18cb01` | Adapted | Adapted 3 context conflicts in `MenuBarLayout.swift`, `MenuBarLayoutEditor.swift`, and `MenuBarLayoutRenderer.swift` to drop unimported `extraPace` (#5177) references while keeping account-scoped `.extraResetCountdown(id:)` and `v7Compatible` intact |
| 14 | #5456 | `30297bf8cba43199603816d3e0c7a63e63a4232a` | — | Deferred | Touches 47 files (26 overlapping fork files incl. 23 `Localizable.strings`, `MenuBarLayoutRenderer.swift`, `StatusItemController+Animation.swift`); upstream grid is provider-scoped (4 providers), not 4 subscriptions across 2 providers. Deferred per plan Section 8 to avoid uncompiled UI regressions |
| Extra | #5466 | `284af16fa` | `36ee01f56` | Imported | Clean cherry-pick: reuse Claude conversation reports in local cost scanning (zero fork overlap) |
| Excluded | #5463 | `e33483b20c913c7164d1275cbe1a2c3d1db73b45` | — | Excluded | Deliberately blocked: retires saved Antigravity Google OAuth accounts, account switching, and saved-account widgets |
| Extra | #5465 | `a43d89b0e` | — | Deferred | Linux-focused subprocess exit/socket fix (`TestsLinux/SubprocessExitTests.swift`) |
| Extra | #5444, #5447 | `028a3f8e4`, `7785cc890` | — | Deferred | Claude web/CLI provider fixes outside primary Codex + Antigravity scope |
| Extra | #5488 | `8a5e18c4a` | — | Deferred | Separate Gemini web `/u/N` account picker; not a replacement for saved Antigravity accounts |

## Protected Surfaces Verification

- **Exclusion check:** `git merge-base --is-ancestor e33483b20c913c7164d1275cbe1a2c3d1db73b45 HEAD` returns non-zero (not present).
- **Protected paths diff (`origin/main...HEAD`):**
  - `Sources/CodexBar/MCP`: untouched
  - `Sources/CodexBar/UsageStore`: untouched
  - `Sources/CodexBarWidget` & `WidgetExtension`: untouched
  - `Scripts/package_app.sh`: untouched
  - `Sources/CodexBarCore/Providers/Antigravity`: only `AntigravityLocalReader.swift` modified (for `#5491` Claude effort pricing)

## Verification Status

### Verified in Linux sandbox
- Clean git history (`git diff --check origin/main...HEAD` clean, zero conflict markers).
- Codex parser hash matches `Sources/CodexBarCore/Generated/CodexParserHash.generated.swift` (`e64dded73fdd3d8f`).
- Static check of `MenuBarLayoutToken` switches for `.extraResetCountdown`.

### Outstanding on macOS (must run before marking PR ready)
1. `bash Scripts/regenerate-codex-parser-hash.sh --check`
2. `source Scripts/test_environment.sh && make check`
3. Phase A cost cohort + Phase B/C/fork regression suites (`make test-fast FILTER=...`)
4. Native macOS debug packaging & signing check (`./Scripts/package_app.sh debug`, `codesign --verify --deep --strict`)
5. Live 4-account smoke test (2× Codex Business + 2× Antigravity AI Pro, widgets, account ordering, MCP server, sleep/wake).
