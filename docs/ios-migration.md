# Cedar — iOS (iPhone) migration

> Status: **prototype**. This documents the iPhone port that lives behind the
> `CedarMobile` target, the interaction decisions it encodes, and what is
> deliberately left as follow-up. iPhone is the priority surface (iPad is ~1% of
> users and is not targeted yet: `TARGETED_DEVICE_FAMILY = 1`).

## Why the port is small

Cedar's layering did the hard work up front. The entire stack below the UI —
`Domain/`, `UseCases/`, `Repositories/`, `Database/`, `Helpers/` — is pure Swift
+ GRDB and compiles for iOS unchanged. GRDB runs natively on iOS. There is no
AppKit below the UI layer.

The only platform coupling was in the UI, and it was shallow: eight files. All
of it is now quarantined behind `#if os(...)` or routed through a single shim,
`Cedar/App/Platform.swift`:

| Site | macOS | iOS |
| --- | --- | --- |
| `CopyableCodeBlock` | `NSPasteboard` | `UIPasteboard` (via `Platform.copyToPasteboard`) |
| `BankSyncCoordinator`, Plaid sheets | `NSWorkspace.open` | `UIApplication.open` (via `Platform.open`, `@MainActor`) |
| `SettingsView` | `NSApp.terminate` + "restart to finish" alert | no quit; iOS alert just confirms the wipe (screens reload on appear) |
| `HostedLinkWaitingSheet` | `NSApplication.didBecomeActive` | `UIApplication.didBecomeActive` (via `Platform.didBecomeActiveNotification`) |
| `SettingsViewModel` | `NSSavePanel` / `NSOpenPanel` | CSV buttons hidden on iOS pending `.fileExporter`/`.fileImporter` |
| `HostedLinkAuthSession` | `NSWindow` anchor | `UIWindow` anchor (key window from the connected scene) |
| `AppFonts` | `NSFontDescriptor` lining/tabular numerals | same features via `UIFontDescriptor`, + Dynamic Type (`UIFontMetrics`, display sizes capped at 1.5×) |
| `GrainOverlay`, `ContentView` | already `#if os(macOS)`-guarded | already had iOS branches |

Desktop modal sizing is also platform-guarded: `FormSheet`'s size presets
(620pt+ min widths), `DashboardView`'s edit sheet, `PlaidSetupSheet`, and
`HostedLinkWaitingSheet` apply their fixed frames under `#if os(macOS)` only —
on iPhone the sheet owns its size. A fixed frame inside sheet content silently
clips on a 393pt screen; grep for `frame(minWidth:` when adding a modal.

`grep -rnE "NSApp|NSWindow|NSWorkspace|NSPasteboard|NSSavePanel|NSOpenPanel" Cedar/`
now returns only guarded sites and `Platform.swift`.

## The shell: tab bar, not sidebar

macOS uses a `NavigationSplitView` sidebar (`ContentView`). iPhone uses the
platform-idiomatic tab bar (`iPhoneRootView`). `CedarApp` picks the root per
platform; everything else is shared.

Cedar has six destinations and a tab bar comfortably seats ~five, so the four
everyday money-facing screens get tabs (Dashboard · Accounts · Activity ·
Budgets) and Categories + Settings tuck in under **More**. The global "New
Transaction" CTA — a toolbar pill on every macOS screen — becomes a nav-bar `+`
on the money-facing tabs, presenting the same `NewTransactionView` as a
full-height sheet (no 1040pt frame).

## The headline decision: hover → touch

macOS reveals per-row edit/delete on hover (`HoverRevealActions`). The product
principle is *"hover reveals, doesn't decorate"* — the resting view stays calm;
actions surface only on intent. The faithful touch translation of that same
principle, and the iOS industry standard, is the **swipe + tap + long-press**
trio, implemented in `iPhoneTransactionsView`:

- **Trailing swipe → Delete** (destructive), on the same edge the macOS hover
  trash occupies. Routes through the same confirmation alert — financial rows
  don't delete on a slip.
- **Leading swipe → Edit.**
- **Tap the row → open the editor.** The whole 44pt+ row is the target. (On
  macOS the row isn't tappable; on touch, "tap the thing to open it" is the
  lowest-friction gesture there is.)
- **Long-press → context menu** mirroring the full action set, so the actions
  stay discoverable without knowing the swipe gestures exist.

Crucially, the row itself is the **same `TransactionRow` component as macOS** —
its `.onHover` simply never fires under a finger, so the visual is identical and
there is no forked row to maintain. The iOS affordances are layered on at the
`List` level. This is why a future restyle of `TransactionRow` lands on both
platforms at once.

Rejected alternatives (all violate "reveals, doesn't decorate"): persistent
per-row edit/delete buttons, a persistent `⋯` kebab, and a global Edit-mode
toggle.

Note this is the one decision with a structural cost: `.swipeActions` only works
inside a SwiftUI `List`, so the iPhone Activity screen is a `List` (with
`.listStyle(.plain)`, hidden separators, and a rounded tonal row background to
keep the Cedar look) rather than the macOS `ScrollView`/`VStack`.

## What's in the prototype

- `Cedar/App/Platform.swift` — cross-platform shim.
- `Cedar/App/CedarApp.swift` — per-platform root selection.
- `Cedar/UI/iOS/iPhoneRootView.swift` — tab-bar shell, VM wiring, create sheets.
- `Cedar/UI/iOS/iPhoneTransactionsView.swift` — the reference hover→touch screen.
- `project.yml` — `CedarMobile` iOS target + scheme (`CEDAR_PLAID_ENV=mock` so
  the simulator opens on seeded demo data).

## Run it

```sh
xcodegen generate
open Cedar.xcodeproj      # select the CedarMobile scheme + an iPhone simulator
```

The `CedarMobile` scheme seeds the isolated `cedar-mock.sqlite` on first launch,
so the Activity tab has transactions to swipe, tap, and long-press immediately.

## Follow-up (not in this prototype)

- **Per-screen iPhone layout.** Largely done: every tab now reflows for the
  393pt canvas (grids collapse to 1–2 columns, side-by-side heroes stack,
  control bands become rows) and the shared components refuse to letter-wrap
  (`.fixedSize()` on badges/pills/legend items, `.minimumScaleFactor` on money
  figures). Two conventions to keep: money never wraps mid-number, and a
  capsule is all-or-nothing — give it a new row, don't squeeze it. Remaining:
  the New-* form internals and Settings are functional but haven't had a
  deliberate design pass at phone width.
- **CSV import/export on iOS** — swap the guarded `NSSavePanel`/`NSOpenPanel` for
  `.fileExporter` / `.fileImporter`. The use cases are already portable.
- **Plaid Hosted Link on iOS** — the `ASWebAuthenticationSession` anchor is
  shimmed, but the `cedar://` callback needs a `CFBundleURLSchemes` entry and
  end-to-end testing on device.
- **Sync.** Two devices will expect it; the GRDB-free repository protocols were
  designed to absorb a CloudKit/sync backend additively (see `architecture.md`).

## Status note

The prototype was originally authored without an Xcode toolchain
(reviewed-by-construction). It has since been audited with a real toolchain:
both targets build clean (no warnings), and CedarMobile was installed and
launched in an iPhone 16 Pro simulator against the seeded mock ledger. The
audit fixes are folded in above; interactions beyond the launch screen (swipe
actions, form entry, Plaid flows) still deserve hands-on simulator time.

Deployment target is iOS 18 (for the modern `Tab` API — `tabItem` is
deprecated there). The target is new, so no installed base was left behind.
