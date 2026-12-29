# Markdown Preview — agent guide

A macOS app (AppKit, sandboxed, macOS 15 and later) that shows and edits
Markdown files, with a Quick Look extension. Sparkle updates it; Amore
distributes the releases.

A Linux app on the same core is in `linux/`: read `linux/README.md` for it. To
open it on this Mac ("spin the Linux version"), run `linux/bin/mac [file or folder]`.

## Keep this guide small

Every session reads this file in full, so each line costs context in every
session. Add a line only if an agent gets the work wrong without it. Leave out
what the code, the project files, or `git log` already say, and advice that an
agent follows anyway. A workflow goes in a skill, and a fact about the native
renderer goes in the file of its subject in `markdown-core/guide/`: those load
only when the work needs them. When you edit this file, also remove the lines that are obvious or stale
by now.

## No code comments

Do not write code comments. An agent reads the code and understands it, and a
comment is one more thing that goes stale. A fact that the code cannot show (a
decision, a trap, a measure) goes in the agent guide: this file, or
`markdown-core/AGENTS.md` and its `guide/` files for the native renderer. Leave the comments that are
there, unless your change makes one false; then correct or delete it.

## Workflow

- Do the work that the request authorizes, without asking for more approval. A
  request for a plan authorizes only the plan. If an instruction blocks the
  work, name the file and the instruction.
- The maintainer uses Nushell. Match the syntax to the shell that runs the
  command.
- Load the `pull-requests` skill before creating a branch or a PR.
- Read `markdown-core/AGENTS.md` before work on the native renderer, then the
  file of your subject in `markdown-core/guide/`, and keep them current. Its numbers over time are in `markdown-core/BENCHMARKS.md`.

## Build and verify

```bash
xcodebuild -project macos/md-preview.xcodeproj -scheme md-preview -configuration Debug build
```

The build compiles `markdown-core/` (Odin), so it needs `brew install odin`.
After a change in `markdown-core/`, run `markdown-core/test.sh`.

Match the check to the change: read the diff for config and documentation,
build the app for Swift, look at the app on screen for visible behavior. Do not
run the test suites while iterating or before pushing a review fix (CI runs
them on the push). Run them when the user asks, or before opening a PR: first
the classes that cover your change, then the full suite once.

```bash
swift test --package-path macos/tests/swift-tests --parallel --filter 'MarkdownHTMLRenderTests|MarkdownTOCTests'
```

Before you write a test, find the tests that cover the same behaviour: search
for the function or the behaviour in `macos/tests/swift-tests/Tests`, in the
`*_test.odin` files of `markdown-core/`, and in `linux/tests`. Add your case to
one of them, or change the one that your work made stale. Write a new test
only for behaviour that no test covers, and remove a test that another one
makes redundant. Every test runs on every push, and the maintainer waits for
all of them before the next push.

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

## Documentation that describes behaviour is part of the behaviour

If a change makes a documented claim false, correct the claim in the same
commit. This applies to `README.md`, sample and fixture files, and the agent
guides. A stale claim makes a correct result look like a bug, and a real
regression look like a known limit: Mermaid in Quick Look stayed broken for
several releases that way (#338).

```bash
grep -rn "<the behaviour you changed>" README.md samples/ tests/fixtures/ docs/
```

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
- `macos/scripts/release.sh` publishes. Run it only when the user asks for the
  release itself, not for a release PR.
- The version of the macOS app is in `macos/Version.xcconfig` for both targets. The
  Linux app has its own version, changelog, and tags (`linux-v*`), and
  `macos/scripts/release.sh` does not release it.
- The GitHub repository is `pluk-inc/markdown-preview`. An older remote can
  redirect from `pluk-inc/md-preview.app`.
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
