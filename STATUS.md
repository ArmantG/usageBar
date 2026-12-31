# UsageBar Status

- **Branch:** `integration/upstream-2026-12-25` (uncommitted Agent Runway–inspired upgrade across Pillars 1–4)
- **Installed app:** `/Applications/UsageBar.app` (signed arm64 Release, `com.steipete.codexbar.debug`, `MallocSpaceEfficient=1`, **88 MB**, no `CodexBarWidget.appex`)
- **Live check:** Running at `/Applications/UsageBar.app/Contents/MacOS/CodexBar`; MCP healthy at `http://127.0.0.1:48123/health` (`usagebar-mcp`).
- **Backup:** `../UsageBar-backup-pre-2026-12-31.tar.gz` (plus `../UsageBar-backup-pre-2026-12-25.tar.gz`)
- **New features (2026-12-31):**
  1. Glide-path pace chart + run-out forecast (`QuotaBurndownModel`, `GlidePathBurndownChartView`, OpenCode Go support).
  2. Card & menu bar polish: provider accent edges, 20-cell segmented `UsageProgressBar`, Overview "Next resets" strip, and `× 45m` exhausted countdown in custom menu bar layouts.
  3. Floating tear-off Monitor `NSPanel` (`Sources/CodexBar/Monitor/`) with vibrancy, pin-on-top, multi-account switcher, All-fleet view, and live glide-path chart.
  4. Dedicated Usage Analytics window (`Sources/CodexBar/Analytics/`) with KPI strip, multi-account glide-path grid, daily/hourly spend scrubber, Projects, Models & Token Mix, and merged live+historical Sessions & Subagents.
- **Preserved fork features:** Multi-account Antigravity, local MCP server (`Sources/CodexBar/MCP`), dual Codex accounts, `CodexParserHash` predecessor (`d25336901f268bf2`).
- **Verified:** 447/447 focused Swift Testing cases across 16 suites + `codesign --verify --deep --strict` + `verify_packaged_app_launch.sh` smoke check.
- **Next:** Review live UI (Floating Monitor, Usage Analytics, Overview strip, segmented bars, Plan Usage glide-path) and commit/merge `integration/upstream-2026-12-25` when satisfied.
