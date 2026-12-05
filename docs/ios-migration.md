# Cedar — iPhone

> Status: **designed for the phone, not yet shipped**. The iPhone app lives
> behind the `CedarMobile` target. This documents how the phone differs from
> the Mac, the decisions behind those differences, and what is still open.
> iPhone is the priority surface; iPad is not targeted
> (`TARGETED_DEVICE_FAMILY = 1`).

## Why the port is small

Cedar's layering did the hard work up front. Everything below the UI —
`Domain/`, `UseCases/`, `Repositories/`, `Database/`, `Helpers/` — is pure
Swift + GRDB and compiles for iOS unchanged. The ViewModels under
`UI/Screens/` are shared too: the phone screens bind to the same
`DashboardViewModel`, `AccountsViewModel`, etc. that the Mac screens use.

What differs is the *screen*. The Mac screens are desktop pages; the phone
has its own views under `Cedar/UI/iOS/`, built from the same components
(`TransactionRow`, `DeltaPill`, `SegmentedPillPicker`, `BudgetHealthRings`,
`CategoryTaxonomyCard`, `BudgetCard`…) and the same ViewModels. A desktop
screen does not carry `#if os(iOS)` layout branches; if a phone screen needs
a different layout, it gets its own file.

The handful of AppKit/UIKit touchpoints are routed through
`Cedar/App/Platform.swift` (pasteboard, open URL, quit, did-become-active).
`grep -rnE "NSApp|NSWindow|NSWorkspace|NSPasteboard|NSSavePanel|NSOpenPanel" Cedar/`
returns only guarded sites and `Platform.swift`.

## The shell

`CedarApp` picks the root per platform: `ContentView` (sidebar) on macOS,
`iPhoneRootView` (tab bar) on iPhone.

**Five tabs**: Dashboard · Accounts · Activity · Budgets · Categories.
Categories is where the user answers "where does my money go?", so it is a
core screen and earns a tab rather than a spot under "More". **Settings** is
a gear on the Dashboard's navigation bar — the same place Apple's Fitness
and Health apps keep their profile entry.

**The "+" means this tab's thing.** On the Mac the global New Transaction
pill sits in every screen's toolbar. On the phone that becomes the tab's own
primary action: a transaction on Dashboard and Activity, an account (or
Connect Bank / Sync) on Accounts, a budget on Budgets, a category on
Categories. This is the iOS convention (Notes, Reminders) and the phone's
reading of "one primary action per screen, in one place".

**System bars in Cedar's palette** (`iPhoneChrome`). On iOS 18 the
navigation bar and tab bar are painted in the flat `surface` tone with no
hairline — the default translucent material reads as a different product
from the page beneath it. On iOS 26 both bars are Liquid Glass; the glass
takes its tone from Cedar's surface, so only the type is overridden (an
opaque `UINavigationBarAppearance` suppresses the large title on 26, so the
26 path stays on the legacy attribute properties). Large titles are set in
Cormorant, the same serif as the Mac page titles. The appearance proxies
are re-applied on theme change and the shell re-identifies itself so the
bars rebuild with the new palette.

## The page grid

One horizontal margin (`iPhoneLayout.margin`, 20pt) shared by every tab.
Sections separate by whitespace and tonal shifts, never by nesting a card
inside the page margin — that double inset (page padding + card padding)
is what left the first prototype with a 300pt chart on a 393pt screen.
Cards are reserved for repeated secondary items (category cards, budget
cards) and for row groups (`iPhoneRowGroup`).

Ledgers are `List`s because that is the only way to get swipe actions;
`iPhoneListRow()` makes a List row look like a row-group row at the page
margin.

## Screen by screen

**Dashboard** (`iPhoneDashboardView`). The net worth figure *is* the page
title — no navigation title, no "Aggregate Value" + "Net Worth" duplicate.
The chart runs full-bleed at 190pt with its range delta above-right and the
range pills beneath. Then the review nudge (only while new uncategorized
rows wait), Budget Health as a compact rings + top-three block that hands
off to the Budgets tab, Top Categories as a share bar + legend on the page
surface, and the last five rows of activity with "See all".

**Accounts** (`iPhoneAccountsView`). Large title "Holdings". Composition
(assets vs liabilities) on the page surface; one range picker; then one
row group per account group — `AccountRow` shows icon, name, type, balance,
and the period delta. Tap a row → `iPhoneAccountDetailView` (balance hero,
delta, in/out chips, sparkline, range and scope controls, the ledger with
swipe actions and infinite scroll). Long-press → Edit / Unlink / Delete.
Transfers and "Connect your bank" (only until the first institution is
linked) are quiet disclosure rows at the bottom. The desktop's group
filter is gone — the group headings already partition the list.

**Activity** (`iPhoneTransactionsView`). Large title, search in the
navigation bar, a tonal In/Out strip, a horizontal rail of filter chips
(date, category, tag, Uncategorized), and the review buckets while
reviewing. Rows: tap opens the editor; leading swipe edits (and marks seen
while reviewing); trailing swipe deletes behind the same confirmation the
Mac uses; long-press offers the full set — Set Category, Mark as Seen,
Always Categorize Like This…, Mark as Transfer…, Unmark Transfer. A pending
row says "Pending" where its date would go rather than squeezing a third
badge into the meta line.

**Budgets** (`iPhoneBudgetsView`). The rings carry the page; This Month and
Pace beneath; one budget card per row. Long-press → Edit / Delete.

**Categories** (`iPhoneCategoriesView`). Large title; month navigator; one
Expense / Income toggle that drives both the share section and the
two-column grid (the Mac's two side-by-side panels plus a separate
All/Expense/Income filter collapse into it). Tap a card → the category's
ledger, pushed (`CategoryTransactionsView`, which drops its desktop frame
and close button on iOS). Tags as chips; Rules and Restore Defaults as
disclosure rows.

**Settings** (`SettingsView` under `#if os(iOS)`). Each control sits under
its label at full width — beside it, a segmented pill wraps its words
letter by letter. Two theme columns; bank-sync actions wrap.

**Form sheets** (`FormSheet` on iOS). A navigation-bar sheet: title in the
bar, Cancel leading, Save trailing ("Save Transaction" → "Save"; the title
already says what is being saved). The footer's destructive action becomes
a red row at the end of the form. Date and Account stack in the
transaction form.

## Verifying on the simulator

```sh
xcodegen generate
xcodebuild -project Cedar.xcodeproj -scheme CedarMobile \
  -destination 'platform=iOS Simulator,id=<udid>' build
xcrun simctl install <udid> <DerivedData>/Build/Products/Debug-iphonesimulator/CedarMobile.app
SIMCTL_CHILD_CEDAR_PLAID_ENV=mock xcrun simctl launch <udid> com.oceanchen.Cedar
xcrun simctl io <udid> screenshot out.png
```

Use a UDID for the destination — several simulators share a name. Without
`CEDAR_PLAID_ENV=mock` the app opens on an empty ledger (the `CedarMobile`
scheme sets it, `simctl launch` does not). Debug builds also read
`CEDAR_UI_TAB` (dashboard · accounts · activity · budgets · categories) and
`CEDAR_UI_ROUTE` (settings · new · account · transfers · category) so a
screenshot run can open straight onto the screen under review, and
`CEDAR_UI_ANCHOR` scrolls Settings to a section (appearance · display ·
bankSync · data) — see `iPhoneDebugRoute`. Check both an iOS 18 and an
iOS 26 simulator: the bars render differently on each.

Settings is still the shared `SettingsView`, with phone branches: section
titles sit on the page above one tonal group (`iPhoneSectionTitle` + the
row-group fill), themes use the compact `ThemeSwatch`, and rows that pair a
label with pills stack on the phone.

## On a real iPhone

Install a Release build over USB or Wi-Fi (once the phone is paired with
Developer Mode on). The bundle id is shared with the Mac app, so it reads the
same iCloud-synced Plaid tokens and offers "Recover a previous connection":

```sh
xcodebuild -project Cedar.xcodeproj -scheme CedarMobile -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath <dd> \
  -allowProvisioningUpdates -authenticationKeyPath <AuthKey.p8> \
  -authenticationKeyID <id> -authenticationKeyIssuerID <issuer> build
xcrun devicectl device install app --device <device id> <dd>/Build/Products/Release-iphoneos/CedarMobile.app
```

Day to day, use TestFlight instead: `scripts/upload-testflight.sh` (see the
README's Releasing section).

## Open

- **Chart scrubbing.** `NetWorthLineChart` reveals a point on pointer hover;
  a drag gesture for touch is the natural phone equivalent.
- **CSV import/export on iOS** — swap the guarded `NSSavePanel`/`NSOpenPanel`
  for `.fileExporter` / `.fileImporter`. The use cases are already portable.
- **Plaid Hosted Link on device.** `ASWebAuthenticationSession` intercepts
  the `cedar://` completion on both platforms without a `CFBundleURLSchemes`
  entry, so the flow should work as-is; it has not been exercised end to
  end on a phone.
- **Sync.** Two devices will expect it; the GRDB-free repository protocols
  were designed to absorb a CloudKit/sync backend additively (see
  `architecture.md`).
- **Desktop Activity.** The phone's search + filter-chip design would also
  improve the Mac's Transactions header; tracked separately.
