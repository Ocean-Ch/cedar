# Shipping the Mac app

How Cedar for Mac reaches people, and what the App Sandbox changed. When this
doc and the source disagree, the source wins.

## Channels

| Channel | Who it's for | Signed by | Sandboxed | Ledger sync | Updates |
| --- | --- | --- | --- | --- | --- |
| **TestFlight** (main) | Anyone with an Apple account who is invited | Apple Distribution, team BL28B363Z5 | Yes | Yes | Automatic, through the TestFlight app |
| **GitHub DMG, unsigned** | People without an Apple account, or who don't want TestFlight | Ad-hoc | No | No | By hand: download the next DMG |
| GitHub DMG, Developer ID | Only if the release workflow has signing secrets | Developer ID, same team | Yes | Yes | By hand |

### TestFlight

- **Uploading.** `scripts/upload-testflight.sh` archives both apps and uploads
  them. `PLATFORM=macos` uploads only the Mac app; `ios` only the iPhone app;
  the default is `both`. It signs with an App Store Connect API key (Admin
  role), so it runs without Xcode's UI.
- **One app record.** The Mac and iPhone apps share the bundle id
  `com.oceanchen.Cedar`, so in App Store Connect they are one app ("Cedar
  Ledger") with an iOS platform and a macOS platform. That's also what lets
  both read the same iCloud Keychain items.
- **Updates are automatic.** The TestFlight app on the Mac installs each new
  build, unless the tester turned that off.
- **Builds expire after 90 days.** Upload at least that often, or testers
  are left with an app that won't open.
- **Internal testers** (people on the App Store Connect team, up to 100) get
  every build as soon as Apple finishes processing it. No review.
- **External testers** (anyone else, by email or public link) need Beta App
  Review. Apple reviews the first build of each version; later builds of
  that version usually go out without another review.

### GitHub DMG

`.github/workflows/release.yml` runs `scripts/build-release.sh` on every
`v*` tag. Without signing secrets it builds an **ad-hoc** app:

- It has **no entitlements**. `keychain-access-groups` is restricted, and an
  ad-hoc app that claims it is killed at launch. So the Plaid keys stay in
  this Mac's login keychain, and **ledger sync is unavailable**. Settings →
  Sync says so.
- It's **not sandboxed**, so it keeps its data in
  `~/Library/Application Support/cedar.sqlite`, as every build did before.
  Why not sandbox it too: see [Mixing signatures](#mixing-signatures).

The DMG stays for people who can't or won't use TestFlight.

## The App Sandbox

TestFlight and the Mac App Store accept only sandboxed apps, so the `Cedar`
target is sandboxed when it runs from Xcode (Debug) and when it ships
(Release). It isn't sandboxed in the Test configuration (see
[Tests never move the ledger](#tests-never-move-the-ledger)).

| Entitlement | Why | File |
| --- | --- | --- |
| `com.apple.security.app-sandbox` | Required by TestFlight | both |
| `com.apple.security.network.client` | Plaid, the sync server, exchange rates | both |
| `com.apple.security.files.user-selected.read-write` | CSV import and export through `NSOpenPanel` and `NSSavePanel` | both |
| `keychain-access-groups` | The synced keychain (Plaid secrets, the sync key) | both |
| `com.apple.security.network.server` | `DebugServer` on 127.0.0.1:8722, for the MCP server | Debug only |

The Release file is `Config/Cedar-macOS.entitlements` and the Debug file is
`Config/Cedar-macOS-Debug.entitlements`. `Config/Cedar.entitlements` is the
iPhone app's, and the Mac test host's.

### Tests never move the ledger

The unit tests run inside `Cedar.app`. If that host were sandboxed, the first
`xcodebuild test` on a Mac would move the real ledger into the container
without anyone noticing, and agents run the tests all the time. So
`project.yml` has a third configuration, **Test**. It's a copy of Debug, with
`DEBUG` and testability on, but the Mac app signs with
`Config/Cedar.entitlements` (just the keychain group, no sandbox). Every
scheme's test action uses it. Run stays on Debug and archive on Release, both
sandboxed.

A Test build behaves like the pre-sandbox app: it opens
`~/Library/Application Support/`. The test schemes set
`CEDAR_PLAID_ENV=mock`, so tests only ever touch `cedar-mock.sqlite`.

### Where the data lives now

Sandboxed builds (Xcode Debug, Release, TestFlight):

```
~/Library/Containers/com.oceanchen.Cedar/Data/Library/Application Support/cedar.sqlite
```

The code didn't change. `FileManager`'s Application Support URL points
into the container once the app is sandboxed. Debug and Release builds share
one container because they share a bundle id. So the Xcode build that the MCP
server talks to still opens the same ledger as the TestFlight build.

UserDefaults moves too, to
`~/Library/Containers/com.oceanchen.Cedar/Data/Library/Preferences/`.

macOS protects a team-signed app's container from other apps. Terminal (or an
agent's shell) touching files there may get a "would like to access data from
other apps" prompt, or a flat "Operation not permitted". The `make reset-*db`
targets hit this. **Settings → Data → Reset All Data** inside the app doesn't.

### Moving existing data in

`Config/container-migration.plist` is bundled as
`Contents/Resources/container-migration.plist`. When macOS creates the
container, on the first sandboxed launch and before any Cedar code runs, it
moves every listed path from `~/Library/Application Support/` to the same
place in the container. The list covers `cedar.sqlite`, `cedar-mock.sqlite`
and `cedar-sandbox.sqlite`, each with its `-journal`, `-wal` and `-shm`. Each
move is a rename on the same volume: no copy, and nothing is half written.
Missing paths are skipped.

It runs **once**, when the container is created. If the container already
exists, the manifest is ignored.

**How it was checked.** On 2026-12-09 a throwaway sandboxed app
(`dev.cedar-migration-probe`) was built with this exact manifest, every path
redirected into a temp folder. That folder held a copy of a real
`cedar.sqlite` (made with SQLite's online backup) and a copy of
`cedar-mock.sqlite` left as if after a crash, with one row that existed only
in its `-wal`. On first launch:

- all four files arrived in the container, and the temp folder was empty;
- `PRAGMA integrity_check` returned `ok` on both;
- row counts matched the originals table for table;
- the WAL-only row was there, so the sidecars had moved with their database;
- a UserDefaults key written before the first launch could be read inside the
  sandbox;
- the original folder could no longer be read from inside the sandbox.

The real `~/Library/Application Support/cedar.sqlite` was never involved.

**If the move didn't happen** (Cedar opens empty after the first sandboxed
launch), the old file is still where it was. Quit Cedar, then move
`cedar.sqlite` from `~/Library/Application Support/` into the container's
`Application Support/` folder above, replacing the empty one. Finder can do
this when Terminal is refused.

### Moving from the DMG to TestFlight

1. Quit the DMG Cedar.
2. Install Cedar from TestFlight and open it. Its first launch moves the
   ledger into the container.
3. Delete the DMG Cedar. If it opens again, it finds no
   `~/Library/Application Support/cedar.sqlite` and starts an empty one.
   Going back to the DMG isn't supported.

On a developer's Mac, the move comes from the first sandboxed launch, and
there are three ways to get one:

- **Run** in Xcode (Debug);
- **`make mock`**, which builds and launches the Debug build;
- installing the build from **TestFlight**.

Running the tests never does it. Quit any unsandboxed Cedar first: the
unsigned DMG, or an older build from before the sandbox. After the move, an
unsandboxed build opens an empty ledger in the old place. Don't tap **Start
with This Device** in that empty copy: it would replace the synced ledger on
every device with an empty one.

### Mixing signatures

Every sandboxed build of `com.oceanchen.Cedar` uses the one container. In the
probe above, two different ad-hoc builds shared a container without
complaint. But once a team-signed build had opened it, macOS guarded it:
another build's launch stalled on a consent prompt, and outside processes
were refused. A sandboxed ad-hoc DMG would hit that the moment someone also
ran a TestFlight or Xcode build. That's why the unsigned DMG keeps its
entitlements off and stays in the old folder.

Builds signed by the same team (Xcode's Apple Development, TestFlight's
Apple Distribution, Developer ID) are one developer to macOS. A contributor
who signs a debug build with their own team gets a container that a
TestFlight build signed by team BL28B363Z5 would have to ask to open.

## One-time setup on Apple's sites

Done for the iPhone app already: the App ID, the "Cedar Ledger" app record,
and the internal tester group. For the Mac:

1. **App Store Connect → Cedar Ledger → Add Platform → macOS.** This adds
   macOS to the existing record, so both share one bundle id.
2. **An App Store Connect API key** (Users and Access → Integrations → App
   Store Connect API), role **Admin**, saved as
   `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` on the Mac that
   uploads. Skip this if the iPhone uploads already use one there.
3. **Run** `PLATFORM=macos ASC_KEY_ID=… ASC_ISSUER_ID=… scripts/upload-testflight.sh`.
   `-allowProvisioningUpdates` creates the Mac App Store provisioning profile
   and uses Apple's cloud-managed distribution and installer certificates. If
   the export complains about a missing **Mac Installer Distribution**
   certificate, create one under Certificates, Identifiers & Profiles and
   run it again.
4. **TestFlight → the Mac build → Internal Testing**: add the group. The
   first Mac build may ask for export compliance; the build already declares
   `ITSAppUsesNonExemptEncryption = NO`, so it shouldn't.
5. **Install TestFlight** from the Mac App Store on each Mac, and accept the
   invite.
6. For **external testers**: create an external group, add the build, and
   submit it for Beta App Review. Apple asks for a description, a contact,
   and sign-in details. Cedar needs no sign-in; say so.
