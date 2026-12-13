# usageBar Upstream Integration Log — 2026-12-13

## Baseline & Scope

- **Destination repo:** `ArmantG/usageBar` (`main` @ `73ca61a12ec28cc6b9a757501be0debd10a1dbef`)
- **Upstream reference:** `steipete/CodexBar` (`upstream/main` @ `4c6eb39f5`)
- **Common ancestor:** `b8e841050e63d19c1aeb7d98a16d2c3da8c2b4b7` (`8` fork-only commits vs. `114` upstream-only commits)
- **Integration branch:** `integration/upstream-2026-12-13`
- **Codex parser hash:** `d25336901f268bf2` (verified via `bash Scripts/regenerate-codex-parser-hash.sh --check`; compatible predecessor hashes include `main`'s `822b2792490a7205` and intermediate `e64dded73fdd3d8f`, preserving historical cost SQLite rows and retained reports with zero rebuilds)
- **Verification environment:** Native Apple Silicon macOS with Xcode 27.2 (`27B52`), Apple Development signing identity `14E0C94CE8F3CB087290A3362F75822871EBD026` (Team `YYUFG373DM`).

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
| 13 | #5485 | `2e11938a7db310265a610ed484951b5ebbc0b6db` | `a8f18cb01` | Adapted | Adapted context conflicts in `MenuBarLayout*` to drop unimported `extraPace` (#5177) references while keeping account-scoped `.extraResetCountdown(id:)` and `v7Compatible` intact; extracted reset helpers to `MenuBarLayoutRenderer+Resets.swift` and added multi-account Antigravity named reset tests (`394b9ffc4`) |
| 14 | #5466 | `284af16fa` | `36ee01f56` | Imported | Clean cherry-pick: reuse Claude conversation reports in local cost scanning |
| 15 | #5494 | `2bdf0e60104e3664b8e3835b663847971c18206e` | `049705468` | Imported | Clean cherry-pick: skip unchanged UsageStore cache updates and simplify refresh decisions without altering fork widget/account ordering (`stableLimitedCodexVisibleAccounts` intact) |
| 16 | — | `be8734be9` | `5278a315b` | Imported | Clean cherry-pick: release expired plugin runtime values on write and share cost rollups |
| 17 | — | `0c43ddc8d` | `6ac21b095` | Imported | Clean cherry-pick: reuse Spend Dashboard trend projections and simplify dashboard grouping |
| 18 | #5458 | `4a2a4af0788650abff09dc2b43686e73abc07986` | `504253be9` | Adapted | Preserves measured Codex spend as a lower bound beside missing fork parents; dropped unimported `cursorGrokBot` references in 2 UsageStore guards, preserved `822b2792490a7205`/`e64dded73fdd3d8f` compatible predecessor hashes, regenerated `CodexParserHash` to `d25336901f268bf2`, and exposed `MenuLayoutScreenshotRenderTests.pngData` (`4915f0d09`) |
| 19 | #5471 | `21642ac6a56dfeec63c95b616676d84fef5029dd` | `59c66ae27` | Adapted | Refreshes all visible Codex accounts shown in Overview in bounded batches; resolved 1 conflict in `UsageStore+AccountRefreshPolicy.swift` preserving all fork saved-account & `stableLimitedCodexVisibleAccounts` helpers, and moved `shouldRefreshCodexOverviewAccounts` into `StatusItemController+Actions.swift` (`41385eed1`) to stay under SwiftLint's 1,500-line file limit |
| 20 | — | `4c6eb39f5` | `c10e1b7ba` | Imported | Clean cherry-pick: stabilize Spend Dashboard catch-up sleep tests |
| Deferred | #5469 | — (OPEN upstream) | — | Deferred | Still `OPEN` (unmerged) in `steipete/CodexBar` (`fix: correct quota visibility and cost history selection`, 25 files including `CodexBarWidgetViews.swift`); defer until merged upstream and re-evaluated against fork widgets |
| Deferred | #5456 | `30297bf8cba43199603816d3e0c7a63e63a4232a` | — | Deferred | Touches 47 files (26 overlapping fork files incl. 23 `Localizable.strings`); upstream grid is provider-scoped (4 providers), not 4 subscriptions across 2 providers |
| Deferred | #5465 | `a43d89b0e` | — | Deferred | Linux-focused subprocess exit/socket fix (`TestsLinux/SubprocessExitTests.swift`) |
| Deferred | #5444, #5447 | `028a3f8e4`, `7785cc890` | — | Deferred | Claude web/CLI provider fixes outside primary Codex + Antigravity scope |
| Deferred | #5488 | `8a5e18c4a` | — | Deferred | Separate Gemini web `/u/N` account picker; not a replacement for saved Antigravity accounts |
| Deferred | #5482 | `77d33cee5` | — | Deferred | Notarized universal CLI slicing touching protected `Scripts/package_app.sh` |
| Excluded | #5463 | `e33483b20c913c7164d1275cbe1a2c3d1db73b45` | — | Excluded | Deliberately blocked: retires saved Antigravity Google OAuth accounts, account switching, and saved-account widgets |
| Excluded | — | `82c3eaa21` | — | Excluded | Depends on `#5463` (removes Antigravity quota summary identity/source plumbing still used by UsageBar saved accounts) |

## Protected Surfaces Verification

- **Exclusion check:** `git merge-base --is-ancestor e33483b20c913c7164d1275cbe1a2c3d1db73b45 HEAD` returns non-zero (`#5463` absent).
- **Preserved fork surfaces:**
  - `Sources/CodexBar/MCP`: untouched (`UsageBarMCPServer`, `read_usage` / `refresh_usage`, `/health`).
  - `Sources/CodexBarWidget` & `WidgetExtension`: untouched (`CodexBarSubscriptionOverviewWidget`, UsageBar branding & Retina typography).
  - `Scripts/package_app.sh`: untouched.
  - `Sources/CodexBarCore/Providers/Antigravity`: only `AntigravityLocalReader.swift` modified (+3 lines for `#5491` Claude effort pricing); OAuth Gemini fallback (`AntigravityRemoteUsageFetcher.swift`) and remote reset-only pool deduplication (`AntigravityStatusProbe.swift`) untouched.
  - Account ordering (`stableLimitedCodexVisibleAccounts`), private menu aliases, and existing credentials/caches preserved.
  - Historical cost records: `main` parser hash `822b2792490a7205` and intermediate `e64dded73fdd3d8f` remain in `CostUsageStore.compatiblePredecessorParserHashes` and excluded from `incompatibleRetainedReportPredecessorParserHashes`.

## Native macOS Verification Results

- **Codex parser fingerprint:** `bash Scripts/regenerate-codex-parser-hash.sh --check` → current (`d25336901f268bf2`).
- **`make check`:** Passed with **0 violations, 0 serious** across 3,268 Swift files (plus SwiftFormat `0/3269`, locales, manifests, docs, packaging/signing script tests, and oxlint/oxfmt).
- **Regression suites (native macOS debug build):**
  - **Cohort A (Cost accounting, cache migration, Spend Dashboard):** `1,291` tests in `146` suites (`CodexBarTests`) + `72` tests in `8` suites (`CodexBarLinuxTests`) = **1,363 passed, 0 failed**.
  - **Cohort B (Keychain, ACL subprocess, executable security, idle work, plugins, shutdown):** `1` XCTest + `268` tests (`48` suites) + `53` tests (`2` suites) + `1` test (`1` suite) = **323 passed, 0 failed**.
  - **Cohort C (Menu renderer, named resets incl. 2 new multi-account Antigravity tests / 4 test cases, burndown, Antigravity/Codex isolation, widgets, Subscription Overview widget, UsageStore, MCP server):** `791` Swift Testing tests (`70` suites) + `6` executed XCTests (`18` opt-in screenshot captures skipped) = **797 executed passed (18 skipped), 0 failed**.
  - **Supplemental Spend Dashboard + CodexAccountScopedRefresh:** `383` Swift Testing tests (`38` suites) + `4` XCTests = **387 passed, 0 failed** (`ProviderArchitectureGatekeeperTests`: `47/48` passed; the single failure flags only pre-existing fork Antigravity saved-account clusters outside provider folders).
- **Keychain ACL subprocess early-exit verification:** Verified statically (`Sources/CodexBar/CodexbarApp.swift:31-34` runs before `CodexBarApp.main()` at line 60) and dynamically against the signed `CodexBar.app` binary (`exit=1` when `debugDisableKeychainAccess=1`; `exit=0` printing `{"observedLockedKeychain":false,"inspection":{"notFound":{}}}` when enabled; MCP port `48199` never bound).
- **Signed macOS packaging & launch smoke:** `ARCHES=arm64 CODEXBAR_SIGNING=identity APP_IDENTITY='14E0C94CE8F3CB087290A3362F75822871EBD026' ./Scripts/package_app.sh debug` → `codesign --verify --deep --strict` valid on disk & satisfies Designated Requirement (`com.steipete.codexbar.debug`, Team `YYUFG373DM`, `arm64` app + `CodexBarWidget.appex`); `./Scripts/verify_packaged_app_launch.sh CodexBar.app` passed all 5 probes including 6s checkout-isolated run.
