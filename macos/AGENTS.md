# macOS app: agent guide

Read this before you change `macos/`, build or run the app, translate a
string, or prepare a release. The root `AGENTS.md` has the rules for the full
repository. The native renderer has its own guide: `markdown-core/AGENTS.md`.

The app is AppKit, sandboxed, for macOS 15 and later. Sparkle updates it; Amore
distributes the releases. Run the commands here from the top of the repository.

## Build and verify

```bash
xcodebuild -project macos/md-preview.xcodeproj -scheme md-preview -configuration Debug build
```

The build compiles `markdown-core/` (Odin), so it needs `brew install odin`.

The Swift tests of some classes:

```bash
swift test --package-path macos/tests/swift-tests --parallel --filter 'MarkdownHTMLRenderTests|MarkdownTOCTests'
```

To look at the app without taking the user's screen, mouse, or focus, drive it
with Cua Driver (`brew install --cask cuadriver`; the `cua-driver` MCP server,
or `cua-driver call <tool> '<json>'`; `get_guide` has its own instructions).
What this app needs on top of them:

- Launch your own build with `launch_app` (`name` = the `.app` path,
  `creates_new_application_instance: true`) and keep the `pid`: other sessions
  run debug builds too.
- From a shell, pass the same `session` label on every call, or the element
  tokens of the last snapshot are refused as stale.
- Element numbers change between snapshots. Take the token from the snapshot
  you just read: an old number can be the window's close button.
- In Read mode the native page has accessibility elements for its blocks and
  for the links, footnote numbers, and pictures in a text, so you can press a
  task, a link, or an alert that folds. In Edit Mode the page is one
  `AXTextArea` of the Markdown source: set `AXSelectedTextRange` to move the
  caret or select, and click and scroll by `x, y` from the screenshot. The
  controls that show on hover have no elements.
- The driver reports these page actions as `unverifiable`: confirm each one
  with a new screenshot.

## App icon

`macos/md-preview/AppIcon.icon` (also the icon of the iOS app) has flat white
SVG shapes with no painted tile, shadow, or gradient: a painted tile stays
solid in the clear and tinted icon styles. The colors of each style are in
`icon.json`. The specular and the shadow of the `Glass` group are off on
purpose: they draw a hard gray line around the glass in the light style.
After a change, run `server/share-worker/viewer/icons/make-icons.py`.

## Translations go through Lokalise

The languages (`macos/md-preview/*.lproj`) are managed in the Lokalise project
`Markdown Preview`. For a new or reworded user-facing string, use the Lokalise
MCP server (`lokalise_sd`, or `lokalise_pm`):

1. Add the string to `en.lproj` and add the key to Lokalise. A key is named
   after its English text (or the object id, such as `tXI-mr-wws.title`, for
   `MainMenu.strings`), with platform `ios`, the `.strings` file as its `ios`
   filename, and a description that says where the string shows.
2. Start an AI translation task for the other languages and wait for it.
3. Copy the results into the other `.lproj` files.

If the server is not there or cannot sign in, write the translations by hand
and say in the PR description that the strings are not in Lokalise yet.

## Signing & secrets — do not touch without asking

- `DEVELOPMENT_TEAM = 5P3TSMNV42`, `CODE_SIGN_IDENTITY`, and
  `CODE_SIGN_STYLE = Automatic` in `project.pbxproj`: never change them. Xcode
  can rewrite the team to a personal one on save, so check `git diff` on
  `project.pbxproj` before a commit and revert that hunk.
- Secrets (`POSTHOG_PROJECT_TOKEN`) live in the gitignored `macos/Secrets.xcconfig`
  (copy `macos/Secrets.xcconfig.example`). Never put a real token in a tracked file.
- `SUPublicEDKey` in `Info.plist` and the `mach-lookup` names in the
  entitlements are paired with private material outside the repo. A change
  that does not match breaks Sparkle updates silently: read the
  `release-process` skill first.
- The `temporary-exception` entries in `md-preview.entitlements` and
  `quick-look.entitlements` are narrow on purpose and sensitive in
  notarization review. Do not broaden or clean them up.
- `macos/quick-look-web-pictures/` is an XPC service in the Quick Look extension. It
  is there because the system gives the extension no network, also with the
  entitlement. Its entitlements are the sandbox and outgoing network only: do
  not add file access.

## Releasing

Load the `release-process` skill. The rules and traps to know before that:

- Every release PR has the `release` GitHub label (`gh pr create --label
  release`; create the label if the repository does not have it). Check that
  it is there before handoff.
- `macos/scripts/release.sh` publishes, and so does a pushed tag `vX.Y.Z`
  (`.github/workflows/macos-release.yml`). Do either only when the user asks
  for the release itself, not for a release PR.
- The version of the macOS app is in `macos/Version.xcconfig` for both targets. The
  Linux app has its own version, changelog, and tags (`linux-v*`), and
  `macos/scripts/release.sh` does not release it.
- The Sparkle tools (`sign_update`, `generate_keys`, `generate_appcast`) are in
  `~/Library/Developer/Xcode/DerivedData/md-preview-*/SourcePackages/artifacts/sparkle/Sparkle/bin/`.
- The bundle id was `doc.md-preview` up to 0.0.74. Those copies read the feed
  at `/v1/apps/doc.md-preview/appcast.xml`, and a Workers Route on
  `release.md-preview.app` answers it with the feed of the new id
  (`server/share-worker/src/update-feed.ts`): without the route they never
  update. The first launch under the new id copies the old container
  (`BundleIdentifierMigration`). The app group, the exported type ids
  (`doc.md-preview.mdown` …), and the share-link Keychain service keep the old
  name on purpose: do not rename them.
- The Quick Look extension builds as `MarkdownPreviewQuickLook.appex`; the
  target and the source folder are still `quick-look`. A process that showed a
  preview keeps the extension's `Info.plist` in memory by file path. 0.0.75
  changed the extension id at the same path, and readers saw "Extension … not
  found" until that process restarted (#688, #723). If the extension id
  changes again, change `PRODUCT_NAME` of the `quick-look` target in the same
  release.
