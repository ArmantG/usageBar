# UsageBar Status

- **Branch:** `integration/upstream-2026-12-25` (branched from `main` at `8d5f71e84`; unmerged/unpushed)
- **Installed app:** `/Applications/UsageBar.app` (signed arm64 Release, `com.steipete.codexbar.debug`, `MallocSpaceEfficient=1`, **87 MB** vs prior 283 MB, no `CodexBarWidget.appex`)
- **Live check:** Running at ~78 MB RSS; MCP healthy at `http://127.0.0.1:48123/health` (`usagebar-mcp`).
- **Backup:** `../UsageBar-backup-pre-2026-12-25.tar.gz`
- **Preserved fork features:** Multi-account Antigravity, local MCP server (`Sources/CodexBar/MCP`), private aliases, `stableLimitedCodexVisibleAccounts`, historical Codex cost SQLite predecessor hash (`d25336901f268bf2`).
- **Details:** See `docs/upstream-integration-2026-12-25.md`.
- **Next:** Merge `integration/upstream-2026-12-25` into `main` (and push if desired) once live app looks good.
