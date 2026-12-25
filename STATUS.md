# STATUS · UsageBar (CodexBar Fork)
Updated: 2026-12-20 | Branch: main (8d5f71e84) | Checks: targeted Swift tests passed, `make check` (0/3268), live Release app & MCP verified

## DONE
- Profiled live `UsageBar.app` (`118 MB` footprint / `135 MB` peak; `120 MB` Debug binary; `87 MB` Malloc Small; 174 retained closed `NSMenuItem`s, 93 backing layers, 40Hz Debug hang watchdog).
- Implemented runtime RAM optimizations: disabled `URLCache.shared`, added 60s idle closed-menu teardown + skipped background pre-warming of empty closed menus, converted `MenuBarLayoutTitleCache` to bounded LRU (16) and tightened `menuCardHeightCache` (64) & `IconRenderer` morph cache (200), added `ProviderBrandIcon.trimCaches()` + `IconRenderer.clearCaches()` on memory pressure, and scheduled post-close malloc page relief when Settings or idle menus tear down.
- Added opt-in `CODEXBAR_ALLOW_DEV_RELEASE=1` + `CODEXBAR_BUNDLE_ID_OVERRIDE` in `Scripts/package_app.sh` so local Apple Development installs can run `-O` Release builds while preserving `com.steipete.codexbar.debug` preferences/accounts/widgets.
- Backed up prior `~/Applications/UsageBar.app` to `../UsageBar-backup-pre-ram-opt.tar.gz`, installed signed Release build (`40 MB` binary), verified live PID `24849` at **26 MB** footprint (`-78%`) and MCP `/health` OK, and pushed `8d5f71e84` to `origin/main`.

## NEXT
- Monitor live RAM over extended daily use (after opening/closing menus and Settings).
- Rollback if needed: `pkill -x CodexBar; rm -rf ~/Applications/UsageBar.app; tar -xzf ~/Developer/2.Web_Projects/SvelteKit_Projects/usageBar/UsageBar-backup-pre-ram-opt.tar.gz -C ~/Applications && open ~/Applications/UsageBar.app`.

## FILES
- `Sources/CodexBar/StatusItem/StatusItemController+MenuTracking.swift` — 60s idle closed-menu teardown & empty closed-menu deferral
- `Sources/CodexBar/Menu/MenuBarLayoutRenderer.swift` — bounded LRU `MenuBarLayoutTitleCache`
- `Sources/CodexBar/Settings/SettingsWindowController.swift` — post-close icon cache trim & malloc relief
- `Sources/CodexBar/ProviderBrandIcon.swift`, `Sources/CodexBar/IconRenderer.swift`, `Sources/CodexBar/CodexbarApp.swift` — `URLCache` disabled & cache trimming
- `Scripts/package_app.sh` — opt-in dev-signed Release build with bundle ID override
