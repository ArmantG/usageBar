---
summary: "Saved Codex and Antigravity subscriptions, isolated UsageBar builds, and live checks."
read_when:
  - Verifying cross-provider account widgets
  - Building the subscription-monitoring changes on macOS
---

# Subscription monitoring

## Development checkpoint

The work started from `44839248b5baea50254fbc9e44aeb03131109edd`, eight commits after
`v0.85.0`. Those commits contain no macOS account-widget fix.

The account refresh opt-in already fetched saved Antigravity accounts with the six-account cap.
The snapshot writer required a verified owner ID and discarded Antigravity results that carried
only an email. The account picker read the saved snapshot correctly. Codex accounts used their
separate managed account and workspace projection. The main menu could display Gemini quotas
from a local source even if the OAuth response included only Claude/GPT.

The Antigravity fetchers now attach Google's verified user ID to the existing widget ownership
field. They use the effective quota bearer for the check. Auto saved-account monitoring uses the
existing isolated CLI report and OAuth fallback. The UUID, verified owner and saved scope still
determine the opaque pin. Credential replacement invalidates cached quota until the owner is
verified again. Missing lanes retain their unavailable state and saved readings keep their
measurement time.

The changes live in the Antigravity provider fetchers, `UsageStore` account refresh and snapshot
extensions, the SwiftUI widget sources and the existing Xcode extension target. Existing widgets
retain their kinds and intent configuration. The optional `refreshFailed` snapshot field is
compatible with older JSON readers.

## Build and install

Build on Apple Silicon with full Xcode 27, the toolchain used by the repository. Complete Xcode's
first-launch setup. The destination Mac can run the signed app without Xcode.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -version
make test-fast FILTER='AntigravityRemoteUsageFetcherTests|AntigravityScopedPrintFetchTests|WidgetAccountCompatibilityTests|WidgetTokenOwnerTests|WidgetSnapshotPublicationTests|WidgetSnapshotCompatibilityTests|SubscriptionOverviewWidgetTests'
make check
security find-identity -v -p codesigning
ARCHES=arm64 CODEXBAR_SIGNING=identity APP_IDENTITY='YOUR_CERTIFICATE_SHA1' ./Scripts/package_app.sh debug
codesign --verify --deep --strict CodexBar.app
file CodexBar.app/Contents/MacOS/CodexBar \
  CodexBar.app/Contents/PlugIns/CodexBarWidget.appex/Contents/MacOS/CodexBarWidget
```

Use an Apple Development or Developer ID Application certificate for live WidgetKit testing.
Sign in to Xcode under **Settings → Apple Accounts**. Xcode can create the development identity
when you select your team for automatic signing in a local Mac app project. The local package signs
both targets with the selected identity and gives them the same team-prefixed App Group. The debug
bundle ID is `com.steipete.codexbar.debug` and the extension ID is `com.steipete.codexbar.debug.widget`.
Changing the signing team changes the shared widget container. The app repopulates it from its own
account data after launch. A different macOS user may need to sign in to providers again.

Ad hoc packaging can build and launch the app, but macOS 27.3 denied the ad hoc process access to
the upstream team's App Group even with a folder-scoped grant. Use your own matching signing team
for the app and extension to get live widget publication.
UsageBar is the macOS display name and the prefix in the widget gallery. Debug identifiers isolate
the widget group. Some provider configuration and private caches use home-relative paths, so use
a separate macOS user or VM for a clean credential setup.

Copy the debug bundle to a new path using the test macOS user and leave the installed release
at its existing path. Quitting the debug build and reopening the release rolls back the app.
Widget placements are tied to the installed extension identity.

```sh
mkdir -p "$HOME/Applications"
ditto CodexBar.app "$HOME/Applications/UsageBar.app"
open "$HOME/Applications/UsageBar.app"
```

## Live verification

1. In the test build, add two managed Codex OAuth accounts with the intended Business workspaces.
   Add both Google grants in **Providers → Antigravity → Add Account**. Use **Auto** or **OAuth**.
   Enable **Menu → Widgets → Keep accounts updated for widgets**. Select **5 minutes** under
   **General → Refreshing** and set the app's **Low Power Mode** option to **Off** for the fixed-cadence test.
2. Use the app's **Refresh All** action. Run the command below with the debug app's signing team.
   Expect two Antigravity entries and two Codex entries. The command prints only opaque pins, numeric
   measurements and timestamps. Compare the lanes against each saved menu account.
3. Open the macOS widget gallery and look for **UsageBar**. Add one **UsageBar Account Usage** widget per
   account and one large **UsageBar Subscription Overview** with all four.
   Rename the accounts in **Settings → Providers → Codex** or **Antigravity**. Use short aliases such as
   Main and Secondary. Both widgets show aliases without email addresses when **Hide personal
   information** is on. The overview lists the provider alongside each alias. A rename keeps the existing
   widget selection and the last measured quota, and Google reauthorization keeps the alias.
   Check the selected order and medium, dark and tinted appearances, including a known exhausted quota
   or unavailable lane if the provider reports one.
4. Leave CodexBar idle for two refresh intervals, with its menu closed. Change the active account in
   CodexBar and in external Codex and Antigravity clients. Confirm the four pins stay fixed and only
   the matching account's timestamps and readings advance. Repeat after a CodexBar restart and
   a Mac sleep/wake cycle. WidgetKit controls when the desktop renders the refreshed data.
5. Take the test Mac offline across a scheduled refresh. Check that each retained measurement
   keeps its timestamp and is marked stale. Restore the connection and use **Refresh All** to
   verify recovery. Observe an exhausted quota across its actual reset if possible. A countdown
   reaching zero should leave the old measurement in place until a successful fetch.
6. In the test profile, remove one saved account. Verify that only its pin disappears and that
   its widget shows unavailable. Re-add it as a new account and explicitly configure the new pin.

```sh
team_id='YOUR_SIGNING_TEAM_ID'
snapshot="$HOME/Library/Group Containers/$team_id.com.steipete.codexbar.debug/widget-snapshot.json"
jq '{
  generatedAt,
  accountCounts: ([.accounts[]?] | group_by(.provider) |
    map({provider: .[0].provider, count: length})),
  accounts: [.accounts[]? | {provider, id, refreshFailed, measuredAt: .usage.updatedAt,
    lanes: [.usage.usageRows[]? | {id, percentLeft, resetsAt: .window.resetsAt}]}]
}' "$snapshot"
```

## Overhead and verification status

Use **Usage & Spend → Track costs**, **Providers → Codex → Local session cost estimates** and
**Historical tracking**, **General → Check provider status**, and **Advanced → Show provider storage
usage** to disable those workloads. Leave them off for a quota-focused performance comparison.
Antigravity still saves lightweight quota observations for its existing history display. OAuth
avoids the temporary `agy` process used by Auto's richer CLI report.

The installed v0.85.0 baseline reported 0.0% CPU and 89 MB in `top`'s `MEM` column. The team-signed
debug app reported 0.0–0.1% CPU and 25 MB over four one-second idle samples. These are short app
process samples. The WidgetKit host was outside the measurement.

On 5 December 2026, Xcode 27.2 built the Apple Silicon app and extension. The focused tests passed
137 tests in nine suites, `make check` reported zero lint violations, and the app passed
`Scripts/verify_packaged_app_launch.sh` with the checkout inaccessible. The app at
`~/Applications/UsageBar.app` and its embedded extension passed strict signature verification.

The team-signed app published four verified pins at startup and again at its next five-minute
refresh, with the menu closed. Both desktop widgets rendered live readings. The large overview
showed Codex Main, Codex Secondary, Antigravity Main and Antigravity Secondary, including the
unavailable Antigravity five-hour windows. The old test bundle was archived. The reopened gallery
listed both widgets under **UsageBar**, and Launch Services resolved only `UsageBar.app` for the debug
identifier. Sleep/wake, a live OAuth reauthorization and a real network interruption remain untested.

## Local MCP server

While `UsageBar.app` is running, it exposes a loopback-only Streamable HTTP MCP server at
`http://127.0.0.1:48123/mcp` (and `GET /health`). Cross-origin browser requests and non-loopback
`Host` headers are rejected with `403`, and `USAGEBAR_MCP_TOKEN` optionally enforces a Bearer token.
Set `USAGEBAR_MCP_PORT` to override the port or `USAGEBAR_DISABLE_MCP=1` to disable it.

- `read_usage`: reads cached subscription quotas across enabled providers and saved accounts (with
  optional `provider` and `account` filters), returning privacy-safe aliases, `measuredAt`,
  staleness flags, reset timestamps, and `unavailable: true` (`percentLeft: null`) for disabled
  lanes without triggering provider network calls.
- `refresh_usage`: triggers a background-safe refresh for one provider or `"all"` (with a 15-second
  per-provider cooldown), updates the widget snapshot, and returns the refreshed usage.

To register it in T3 Code, point an HTTP MCP entry named `usagebar` at `http://127.0.0.1:48123/mcp`.
