# Upstream Integration & Widget Removal (2026-12-25)

Branch: `integration/upstream-2026-12-25` (from `main` at `8d5f71e84`)

## Summary of Changes

1. **Desktop Widget Removed (`31c8d99aa`)**
   - Removed `Sources/CodexBarWidget/`, `WidgetExtension/`, `WidgetExtensionRecovery.swift`, widget locale scripts, widget package lockfile checks, and 24 widget-only test suites (~15.2k lines).
   - Retained the lightweight `WidgetSnapshot` model so `UsageBarMCPService` (`read_usage` / `refresh_usage`) remains intact.
   - `CodexBar.app` no longer embeds `Contents/PlugIns/CodexBarWidget.appex`.

2. **Performance, Memory & Launch Optimizations**
   - Adopted upstream `v0.88.0`–`v0.88.3` + `0.88.4-dev` memory/CPU fixes: `MallocSpaceEfficient=1` (`#5795`), single 30s idle relief pass (`#5797`), deferred launch cost histories (`#5843`), shared diskless `URLSession` (`#5846`), Apple Silicon WebView immediate teardown (`#5627`), Settings picker leak fix (`#5677`), stopped idle plugin timers (`#5723`), shared Google/Anthropic status requests (`#5836`), cached LaunchServices browser scans, and single dashboard history hash (`#5649`).
   - Adopted the Codex & Claude cost-history overhaul: Application Support ledger relocation (`#5643`), idle Codex ledger release (`#5691`), shared `models.dev` decode (`#5728`), compressed Codex `.zst` session support with vendored `Sources/CZstd/` (`#5851`), single-session streaming (`#5862`), plus open **PR `#5902`** (10x JSONL tail scan + 5.9x Codex prefilter).
   - Preserved fork Codex parser predecessor hash (`d25336901f268bf2`) and regenerated `CodexParserHash.generated.swift` (`7d93ed2cbc4e2651`).

3. **Reliability Fixes (Multi-Account Antigravity Preserved)**
   - Excluded upstream `#5463` and related single-account Antigravity commits; multi-account Antigravity (saved Google OAuth accounts, switching, remote usage fetcher, pool deduplication) and local MCP server (`127.0.0.1:48123`) remain intact.
   - Folded compatible Antigravity fixes (`#5602`, `#5641`, `#5647`, `#5792`, `#5850`), Codex fixes (`#5651`, `#5875`, open **PR `#5896`** New Year reset date fix), and Claude/Core fixes (`#5730`, `#5794`, `#5831`, `#5847`, `#5848`, `#5849`, `#5877`, `#5891`).

## Build & Deployment Results

- **Bundle size:** `283 MB` (prior Debug + widget) → **`87 MB`** (signed arm64 Release, no widget) — **-196 MB (-69%)**
- **Live RSS:** **`~78 MB`** (`80128 KB`, PID running `/Applications/UsageBar.app/Contents/MacOS/CodexBar`)
- **Bundle ID:** `com.steipete.codexbar.debug` (preserves existing user preferences & saved accounts)
- **MCP health:** `http://127.0.0.1:48123/health` → `{"ok":true,"service":"usagebar-mcp","version":"0.86.1"}`
- **Backup:** `/Users/armant/Developer/2.Web_Projects/SvelteKit_Projects/usageBar/UsageBar-backup-pre-2026-12-25.tar.gz`

## Rollback

```bash
pkill -x CodexBar || true
rm -rf /Applications/UsageBar.app
tar -xzf /Users/armant/Developer/2.Web_Projects/SvelteKit_Projects/usageBar/UsageBar-backup-pre-2026-12-25.tar.gz -C /Applications
open -n /Applications/UsageBar.app
```
