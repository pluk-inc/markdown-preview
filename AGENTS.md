# Markdown Preview — agent guide

A macOS app for previewing Markdown files. AppKit, sandboxed, ships with a Quick Look extension. Updates via Sparkle, distributed via Amore.

## Project facts

| Thing             | Value                                                       |
| ----------------- | ----------------------------------------------------------- |
| Bundle id         | `sh.pluk.md-preview`                                        |
| Product name      | `Markdown Preview`                                          |
| Scheme            | `md-preview`                                                |
| Quick Look target | `quick-look` (embedded extension)                           |
| Min macOS         | 15.0                                                        |
| Sandboxed         | yes — uses Sparkle XPC services for updates                 |
| Auto-updater      | Sparkle 2.x (Swift package)                                 |
| Distribution      | Amore (managed); appcast at `release.md-preview.app` |

Version is managed centrally in `Version.xcconfig` (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`). Both the app and the quick-look extension inherit from it.

## Codex development workflow

- `.codex/config.toml` pins `gpt-6-astra` with `medium` reasoning for trusted project sessions. Explicit session overrides can take precedence. This config controls the coding agent; the app's Open in LLM action delegates to external apps.
- Open PRs ready for review, never as drafts. Never use a `codex/` branch prefix.
- The maintainer uses Nushell and has `gh` authentication available. Match shell syntax to the actual execution shell.
- Complete work authorized by the user's request, making reasonable routine implementation choices. A request for a plan authorizes planning only.
- Apply skills within their stated scope. If an instruction blocks authorized work, identify the exact file and instruction rather than inferring an extra approval requirement.
- Keep verification proportional: config and documentation changes need validation and diff review; Swift changes need an app build; visible behavior changes need runtime verification. Tests run only before opening a PR; review fixes are pushed after an app build, and CI runs the tests on the push (`pull-requests` skill).

## While iterating: build and run, no tests

For a small fix, a UI tweak, or a design round, build the app and launch it to
check the change on screen. Do not run the test suites at this stage — they are
slow and the change will move again. Run them only when the user asks, or
before opening a PR. Push fixes for review findings after an app build, without
running the suites first: CI runs them on the push, and a red check gets fixed
in the next push.

When you do run tests before the PR step, run only the test classes that cover
the code you changed, in parallel:

```bash
swift test --package-path tests/swift-tests --parallel --filter 'EditorFormattingTests|EditorScrollAnchorTests'
```

`--filter` takes a regular expression over `Class/testName`. Find the classes
with `grep -rl <changed type or function> tests/swift-tests/Tests`. The full
suite runs once, before opening the PR.

To check the app on screen without taking over the user's screen, mouse, or
focus, drive it in the background with Cua Driver (`brew install --cask
cuadriver`; the `cua-driver` MCP server, or `cua-driver call <tool> '<json>'`
from a shell). It launches the app without bringing it to the front, takes a
screenshot of one window, and sends clicks, scrolls, and keys to that window
only. `cua-driver call get_guide '{}'` lists its own instructions. What this
app needs on top of them:

- Launch your own build with `launch_app` (`name` = the `.app` path,
  `creates_new_application_instance: true`) and keep the `pid` it returns:
  other sessions run debug builds too.
- From a shell, pass the same `session` label on every call. Without it the
  element tokens of the last snapshot are refused as stale.
- Element numbers change between snapshots. Take the token from the snapshot
  you just read, never from an earlier one: an old number can be the window's
  close button.
- The native renderer's page has accessibility elements for its blocks
  (headings, paragraphs, list items, tasks, alerts, code, table rows) and
  for the links, footnote numbers, and pictures in a text, with their
  frames, so you can find them in the tree and press a task, a link, or an
  alert that folds. Edit Mode shows the same elements, but the page itself
  has no text field and no caret (the field of a front matter value that
  is open is a real one): to type in the page or to put its caret, click
  and scroll by `x, y` from the screenshot, and pass
  `x, y` to `type_text` (it refuses to type with no text field in focus).
  Links in table cells have no elements (their text is in the row's).
  There are no elements for the controls that show on hover.
  The driver reports these page actions as `unverifiable`, so confirm each
  one with a new screenshot.

## Pull requests

Branch naming, PR titles and descriptions, what to run before opening a PR
(`/simplify`, then the CI checks), and how to wait for and handle the
CodeRabbit and Greptile reviews are in the `pull-requests` skill. Load it
before creating a branch or a PR.

## Documentation that describes behaviour is part of the behaviour

**If a change makes a documented claim false, updating that claim is part of the
change — same commit, not a follow-up.** This applies to `README.md`, sample and
fixture files, and any comment that tells a reader what to expect on screen.

The reason is not tidiness. A stale claim asserts the *opposite* of what the
code does, and people trust it, so it is worse than saying nothing at all. It
produces two specific failures:

- A correct result gets reported as a bug, because the documentation says
  something else should happen.
- A real regression gets waved through as a known limitation, because the
  documentation says it never worked.

The second one is not hypothetical here. `README.md` said Mermaid diagrams
render in both the app and Quick Look previews. They had stopped rendering in
Quick Look, and the mismatch was read as documentation drift rather than as the
bug it was — which is part of why it survived several releases before anyone
chased it (#338, fixed in #343).

So when you change what the reader sees, grep for what says otherwise:

```bash
grep -rn "<the behaviour you changed>" README.md samples/ tests/fixtures/ docs/
```

## Translations go through Lokalise

The app's languages (`md-preview/*.lproj`) are managed in the Lokalise project
`Markdown Preview`. When a change adds or rewords a user-facing string, use the
Lokalise MCP server (`lokalise_sd`, or `lokalise_pm`) rather than writing the
translations yourself:

1. Add the string to `en.lproj` and add the key to Lokalise. A key is named
   after its English text (or the object id, such as `tXI-mr-wws.title`, for
   `MainMenu.strings`), with platform `ios`, the `.strings` file as its `ios`
   filename, and a description that says where the string shows.
2. Start an AI translation task for the other languages and wait for it.
3. Copy the results into the other `.lproj` files.

If the session has no Lokalise MCP server, or it cannot sign in, skip this:
write the translations by hand, and say in the PR description that the new
strings are not in Lokalise yet.

## Signing & secrets — do not touch without asking

- `DEVELOPMENT_TEAM = 5P3TSMNV42` (`project.pbxproj`, both targets) is the
  maintainer's Apple Developer Team ID, hardcoded in the shared Xcode project.
  Never change it, regenerate signing, or let Xcode "fix" it automatically —
  building locally without the team's certificates can make Xcode silently
  rewrite `DEVELOPMENT_TEAM` to your own personal team on save. Check
  `git diff` on `project.pbxproj` before committing anything and revert that
  hunk if it shows up.
- `CODE_SIGN_IDENTITY` / `CODE_SIGN_STYLE = Automatic` — same story, leave as-is.
- Secrets (currently `POSTHOG_PROJECT_TOKEN`) live in `Secrets.xcconfig`,
  gitignored — copy `Secrets.xcconfig.example` to `Secrets.xcconfig` locally.
  Never hardcode a real token into a tracked file, Info.plist, or a commit.
- The Sparkle/Amore signing material (EdDSA key, notary keychain profile) is
  documented in the `release-process` skill. Don't touch `SUPublicEDKey` in
  `Info.plist` or the entitlements' `mach-lookup` names without reading that
  skill first — they're paired with private material outside the repo (login
  Keychain / Amore), so an unmatched change breaks Sparkle updates silently.
- `md-preview.entitlements` / `quick-look.entitlements` — the sandbox
  `temporary-exception` entries (Sparkle XPC mach-lookup names, the read-only
  filesystem exception) are narrowly scoped, notarization-review-sensitive
  capabilities. Don't broaden or "clean up" them without understanding why
  they're there (see the inline comments in each file).
- `quick-look-web-pictures/` is an XPC service inside the Quick Look extension
  (`MarkdownPreviewWebPictures.xpc`). The system gives a Quick Look extension
  no network, also with the entitlement, so this service loads the pictures of
  the web for a preview in the native page. Its entitlements are the sandbox
  and outgoing network only: do not add file access to it.
- A release PR must update **both** `MARKETING_VERSION` and
  `CURRENT_PROJECT_VERSION` in `Version.xcconfig`, together with the matching
  `CHANGELOG.md` entry. Edit the version file directly during PR preparation.
  `scripts/release.sh` builds and publishes; run it only when release execution
  is requested, not merely to create the PR.

## Releasing

Every release PR must have the `release` GitHub label. Apply it when creating
the PR (`gh pr create --label release`), or add it to an existing release PR
with `gh pr edit <PR> --add-label release`. If the label does not exist in the
repository, create it first. Verify the label is present before handing off
the release PR.

See the `release-process` skill for branch/PR naming, exactly what `scripts/release.sh` and `scripts/rollback-release.sh` do, and the Amore config already wired for this project.

## Release references

- `Info.plist` currently sets `SUFeedURL` to `https://release.md-preview.app/v1/apps/sh.pluk.md-preview/appcast.xml`. Check the current plist and Amore configuration before releasing; do not assume an old hostname or mismatch still applies.
- The bundle id was `doc.md-preview` up to 0.0.74. Copies from before the move read the old feed path, `/v1/apps/doc.md-preview/appcast.xml`, and a Workers Route on `release.md-preview.app` answers it with the feed at the path above (`server/share-worker/src/update-feed.ts`): without that route those copies never update. The first launch under the new id copies the old container's settings and files (`BundleIdentifierMigration`). The app group, the exported type ids (`doc.md-preview.mdown` …), and the share-link Keychain service keep the old name on purpose; do not rename them.
- The Quick Look extension builds as `MarkdownPreviewQuickLook.appex` (the target and the source folder are still `quick-look`). Up to 0.0.75 the file was `quick-look.appex`. 0.0.75 changed the extension id at the same path, and readers then saw "Extension … not found" in Quick Look (#688, #723). The cause was found with a test preview host, not with Finder itself: a process that showed a preview before the update keeps the extension's `Info.plist` in memory by file path, asks for the old id's service, and fails until it restarts. A file name that the process has never read does not have this problem. If the extension id changes again, change `PRODUCT_NAME` of the `quick-look` target in the same release.
- The canonical GitHub repository is `pluk-inc/markdown-preview`. Older remotes may redirect from `pluk-inc/md-preview.app`; check `git remote -v` and `gh repo view` before publishing.

## Common Xcode tasks
```bash
xcodebuild -project md-preview.xcodeproj -scheme md-preview -configuration Debug build
xcodebuild -resolvePackageDependencies -project md-preview.xcodeproj
```
The app build compiles `markdown-core/` (the experimental native renderer,
written in Odin) in its "Build Markdown Core" phase, so it needs the Odin
compiler: `brew install odin`. See `markdown-core/README.md`.
After a change in `markdown-core/`, run its unit tests: `markdown-core/test.sh`.
Its main numbers over time (first frame, CPU, memory) and the programs that
measure them are in `markdown-core/BENCHMARKS.md`.
The state, the decisions, and the open work of the native renderer are in
`markdown-core/AGENTS.md`. Read it first and keep it current.
Sparkle helper tools (sign_update / generate_keys / generate_appcast) live at:
`~/Library/Developer/Xcode/DerivedData/md-preview-*/SourcePackages/artifacts/sparkle/Sparkle/bin/`
