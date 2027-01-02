---
name: release-process
description: Prepare complete release PRs, publish, tag, and roll back Markdown Preview releases — branch/PR naming, exactly what macos/scripts/release.sh and macos/scripts/rollback-release.sh do (including that release.sh publishes live), and the already-wired Amore distribution config (codesign identity, notary profile, EdDSA key). Use when the user asks to create a release PR, release, ship, cut a version, bump the version, tag a release, roll back or unpublish a release, or asks about this project's Amore-specific config (codesign identity, notary keychain profile, EdDSA key, custom domain).
---

## Two apps, two versions

The macOS app and the Linux app have their own version numbers, changelogs, tags, and GitHub releases, and one is released without the other.

| | macOS | Linux |
| --- | --- | --- |
| Version | `macos/Version.xcconfig` | `project(… VERSION X.Y.Z)` in `linux/CMakeLists.txt` |
| Changelog | `macos/CHANGELOG.md` | `linux/CHANGELOG.md` |
| Tag | `vX.Y.Z` | `linux-vX.Y.Z` |
| Branch and PR title | `release/X.Y.Z`, `Release X.Y.Z (N)` | `release/linux-X.Y.Z`, `Release Linux X.Y.Z` |
| Published with | the tag, or `macos/scripts/release.sh` on a Mac | the tag |

A change belongs in the changelog of each app whose readers notice it, in words for that app; a change in `markdown-core/` is often in both. The macOS app shows only releases whose tag starts with `v` in What's New, so never tag a Linux release `vX.Y.Z`.

To prepare a Linux release PR, start from latest `main`, set X.Y.Z in `linux/CMakeLists.txt` and as `pkgver` in `linux/packaging/arch/PKGBUILD`, and give the entry in `linux/CHANGELOG.md` the heading `## [X.Y.Z] – date – title` (the first release renames `[Unreleased]`). Change nothing else, and check that the version, the heading, and the PR title agree.

GitHub builds and publishes the Linux app. To publish Linux X.Y.Z, when that is requested and its release PR is merged, tag that commit `linux-vX.Y.Z` and push the tag. **Pushing the tag publishes.** `.github/workflows/linux-release.yml` then:

1. stops if the tag, `linux/CMakeLists.txt`, the PKGBUILD, and the changelog do not agree;
2. builds and tests the Arch package, builds the snap for x86_64 and aarch64 and opens a file in each, and builds the archive for both and opens a file with it on other distributions;
3. makes the GitHub release with the changelog entry as its body, `Linux X.Y.Z – <title>` as its name, and the packages attached. It is never the latest release of the repository, which stays the macOS one, and it is a pre-release while the app is a beta (the About box shows it);
4. pushes the recipe to the AUR if the repository variable `LINUX_AUR` is `true`, with the secret `AUR_SSH_KEY`;
5. uploads the snaps to the beta channel if `LINUX_SNAP` is `true`, with the secret `SNAPCRAFT_STORE_CREDENTIALS`.

The two secrets belong in the GitHub environment `linux-stores`. Never set them, or the variables, without being asked.

Package by format, not by distribution: the archive is for every recent distribution and is what `install.sh` of the website installs, the Arch package is for Arch and what is based on it, Omarchy too, and the snap is for those who prefer it. `install.sh` finds the archive by the end of its name (`linux-x86_64.tar.gz`, `linux-aarch64.tar.gz`), so keep that name. Add no recipe for a single distribution without being asked.

Flathub: not set up. Its rules forbid a manifest that AI wrote or helped to write and a submission that AI opens, and it takes no beta as a new app. A person writes and submits it, and says which parts of the app AI wrote. Do not write that manifest.

When the beta ends, remove the badge of the About box, `--prerelease` and `--release=beta` in the workflow, and the word in `snap/snapcraft.yaml` and the PKGBUILD.

The rest of this skill is about the macOS app.

## Release pipeline

### Branch and PR naming
Every release goes through a dedicated branch and PR — never push the version bump or changelog directly to `main`.
- **Branch name**: `release/X.Y.Z` — exactly the marketing version, no `v` prefix, no build number, no suffix. Examples: `release/0.0.10`, `release/1.2.0`. Beta cuts use `release/X.Y.Z-betaN` (e.g. `release/0.1.0-beta1`).
- **PR title**: `Release X.Y.Z (N)` where `N` is `CURRENT_PROJECT_VERSION`. Example: `Release 0.0.10 (14)`. This matches the commit message `macos/scripts/release.sh` writes for the version-bump commit, so the PR, the bump commit, and the eventual git tag all line up. For betas: `Release X.Y.Z-betaN (build)`.
- **PR body**: short Summary (version bump + changelog added), a "What's in X.Y.Z" section that mirrors the changelog bullets, and a Test plan.
- **One PR per release**. The branch contains only the bump (`macos/Version.xcconfig`, edited directly during PR preparation), and the new `macos/CHANGELOG.md` entry. Keep unrelated changes out so the release diff stays auditable.

### Create a release PR (prepare only)

A request to "create a release PR" includes **both** version fields and the changelog. It authorizes editing `macos/Version.xcconfig` directly; do not defer the bump to publication or open a changelog-only release PR.

1. Fetch latest `origin/main` and tags, and inspect existing release PRs before selecting the next version. Reuse an existing open release PR when appropriate. Start a new release branch from latest main; use an isolated worktree if the current checkout has unrelated work.
2. Use the requested version, or the next patch version in this project's existing release series when unspecified. Increment `CURRENT_PROJECT_VERSION` by one from the latest release metadata. Check open release PRs to avoid duplicating a version already being prepared.
3. Update **both** `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `macos/Version.xcconfig`, and add the matching `macos/CHANGELOG.md` entry using `changelog-maintenance`, including contributor credits.
4. Verify that the PR's complete diff includes the intended version/build values and matching changelog heading; the title must agree with those values. Check `git diff --check`, unchanged historical notes, and that only these two release metadata files changed. Do not claim app tests were run for metadata-only validation.
5. Commit, push, and open a **ready, non-draft** PR titled `Release X.Y.Z (N)`. A release PR is incomplete if the version bump is missing, unless the user explicitly requested changelog-only work.

Do not run `macos/scripts/release.sh`, including `--draft`, just to prepare the PR. Building, notarizing, uploading, tagging, and publishing are separate release execution steps; a release PR request alone does not request them.

### Release notes after an update

There is no announcement to prepare. After an update, the update capsule says "Updated to X.Y.Z" once, with a What's New button and a close button; left alone, it is gone at the next launch. While it shows, the app downloads the GitHub releases between the version the reader ran before and this one, so a reader who skipped releases sees all of them. What's New opens them as a read-only Markdown tab laid out like a changelog page (a date, the release title, the version, the intro, and the items in columns with "Shipped by" and their PR links); closing the capsule throws them away. Nothing ships in the app. Help › Release Notes and the page's "Previous releases" link open every release. The release bodies are the `macos/CHANGELOG.md` entries that the workflow and `macos/scripts/release.sh` pass to `gh release create`, so the changelog entry is what readers read, and a fix to a published entry is made on its GitHub release. Keep the entry's layout: an intro paragraph, then `### Added` / `### Changed` / `### Fixed` lists of `- **Title.** Text ([#123](…)).` bullets, then `### Contributors`. A `### Highlights` list before `### Added` is optional: the page gives each of its items the full width, above the columns.

Give each release a short title after the date in its heading: `## [0.0.71] – 2026-11-10 – Sharper tables, steadier search`. Two to five words of plain description, sentence case, no period, about the release's biggest changes. `release.sh` uses it as the GitHub release name, and the app shows it as the release's title; without one, the release is named `Markdown Preview X.Y.Z` and the app makes a title from the first item titles. Propose the title with the changelog entry and let the user confirm it.

A release published with `--draft` or `--skip-github` has no GitHub release, so it is missing from the notes; when What's New finds no release for the running version, it opens every release instead. The code is in `macos/md-preview/Features/Updates/` (`ReleaseNotes.swift`, `ReleaseNotesFormatter.swift`, `ReleaseNotesPolicy.swift`, and the `.updated` step of the capsule) and the page style in `markdown-core/src/layout/release.odin` and, for the classic renderer, `MarkdownHTML.releaseNotesCSS`.

### Publish from GitHub

`.github/workflows/macos-release.yml` does the work of `macos/scripts/release.sh` on a Blacksmith Mac (with the Xcode that the workflow selects: a version that the machine does not have fails that step), through Amore's `release-action`. The `amore-cli` skill says that Amore cannot run on CI: that is out of date (https://amore.computer/help/github-actions/).

This is the default way to release. Use `macos/scripts/release.sh` only when the maintainer asks for it or the workflow cannot build. When the maintainer asks for a release:

1. Open the release PR. Merging it publishes nothing.
2. When it is merged, push the tag on the merge commit (**Publish**). Offer a draft first if the signing, the packaging, or the workflow changed since the last release.
3. Give the link of the run. The approval of the maintainer publishes to every reader.
4. Afterwards, check that the live feed has the build, that its `sparkle:edSignature` is valid for `SUPublicEDKey` and the DMG, and that the GitHub release has the same DMG and the two files of the Rex plugin. The plugin tools read only the latest release, so a release without them breaks the install of the plugin.

- **Check the keys**: start the workflow by hand on `main` (`gh workflow run macos-release.yml`). It stops after `macos/scripts/check-release-keys`, which also runs before each build: the update key belongs to `SUPublicEDKey`, the certificate opens, has not expired, and Apple confirms it, and Apple's notary service accepts the API key. Do this after a secret changes.
- **Draft**: the same with `-f draft=true`, and only for a build number that is not published: Amore's download address has the version and the build in it, so a draft of a published build could replace the live DMG. It signs, notarizes, and uploads the version of `macos/Version.xcconfig` as an Amore draft, and attaches the DMG to the run. Readers do not get it.
- **Publish a tested draft**, when that is requested: `amore releases update <release ID> -b sh.pluk.md-preview --published true`, with the ID from `amore releases list` (the version is refused). Do step 4 above, then push the tag on the commit that the run built, and make the GitHub release by hand with `gh release create`, the title and `notes.md` of `macos/scripts/release-info`, the same DMG, and the files of the artifact `rex-plugin` of that run (`markdown-rex-vX.Y.Z-macos.tar.gz` and `SHA256SUMS`): the run of the tag skips a build that is already in the feed. 0.0.80 was released this way.
- **Publish**, when that is requested and the release PR is merged: tag that commit `vX.Y.Z` and push the tag. **Pushing the tag publishes**, after the maintainer approves the run in the environment `macos-release`. Never approve it for them.

The run stops if the tag, `macos/Version.xcconfig`, and `macos/CHANGELOG.md` do not agree, or if the tag is not on `main`. It publishes nothing if the build number is already in the live update feed: `macos/scripts/release.sh` pushes the same tag after it publishes, and starts the workflow too. A version with a `-` goes to the beta channel and is a GitHub pre-release. The check of the app in the DMG comes after Amore has the release, so a failure there on a tag means a rollback, not a retry.

If only the job `macos github release` fails, run that job again: the update is already out. The secrets are in the environment `macos-release`: `AMORE_TOKEN` (scope Release), `ASC_API_ISSUER`, `ASC_API_KEY`, `ASC_API_KEY_ID`, `DEV_ID_CERT_P12`, `DEV_ID_CERT_PASSWORD`, `SENTRY_AUTH_TOKEN` (an organization token, for the dSYM upload), and `SPARKLE_PRIVATE_KEY` (the existing key: a new one breaks every update). The Developer ID certificate expires on 2027-02-01: replace its two secrets with a new certificate before that, and do not revoke the old one. `POSTHOG_PROJECT_TOKEN` is a repository secret. Never set or read them for the maintainer.

### How `macos/scripts/release.sh` actually works
Read this before running it — the script ships the update, it doesn't just prepare a PR.

**Preflight** (checked in this order, before anything is changed):
- the working tree must be **clean** — commit everything, including the `macos/CHANGELOG.md` entry, before running the script;
- a `## [X.Y.Z]` entry must already exist in `macos/CHANGELOG.md` for the version being released (the script only validates it and extracts it with `macos/scripts/release-info` — it never writes the entry itself; that's the `changelog-maintenance` skill's job, see below);
- the Xcode project and a `macos/Secrets.xcconfig` with a `POSTHOG_PROJECT_TOKEN` must be there: git ignores that file and the build includes it only if it exists, so a release without it would have no usage analytics and no error;
- `amore` must be logged in (`amore whoami`);
- unless `--skip-github` or `--draft`, the `gh` CLI must be installed and authenticated, and an `origin` remote must exist — if there's no `origin`, the script falls back to `--skip-github` on its own with a warning.

`jq` (used to parse `amore`'s JSON output) is checked later, right before the `amore release` call — **after** `macos/Version.xcconfig` may already have been bumped and committed. If `jq` is missing when a version bump was needed, you're left with a local "Release X.Y.Z (N)" commit and no actual release; re-running the script once `jq` is installed is safe, since `macos/Version.xcconfig` already matches and the sync step becomes a no-op.

**What it does, once preflight passes:**
1. Resolves the version and build number (see the flag reference below).
2. If `macos/Version.xcconfig` doesn't already match the resolved version/build, updates it and commits **directly on whatever branch is currently checked out**, as `Release X.Y.Z (N)`.
3. Extracts that version's release notes from `macos/CHANGELOG.md`.
4. Runs `amore release` — archives, signs, builds the DMG, notarizes, uploads, and — unless `--draft` was passed — **publishes the update to Amore's live appcast** (check the current `SUFeedURL` and Amore configuration as described in the Releasing section of `macos/AGENTS.md`). This is the actual "ship it" step.
5. Unless `--skip-github` or `--draft`: downloads the DMG, creates and pushes the `vX.Y.Z` tag, and creates the GitHub release (or, if a release for that tag already exists, uploads the DMG to it as an asset).

**The script never pushes the branch itself and never opens or merges the PR.** That remains a separate, manual step.

### Publish a prepared release

When publication is requested, use the prepared release commit with a clean working tree and run `./macos/scripts/release.sh`. It reads the already-bumped version/build and matching changelog; the version sync becomes a no-op. If a version is supplied with `--version` and the file already matches, the script also retains the prepared build number.

Running the script before opening a PR publishes first unless `--draft` is passed. Follow the preparation workflow above when the request is for a review PR. If publication creates a tag before the release PR is merged, merge with a regular merge, **not squash**, to keep the tagged commit in main's ancestry.

### Commands
```bash
./macos/scripts/release.sh                            # release current macos/Version.xcconfig
./macos/scripts/release.sh --version 0.0.2            # bump marketing version (auto-bumps build)
./macos/scripts/release.sh --version 0.0.2 --build 7  # bump marketing version, force build 7 instead of auto-bumping
./macos/scripts/release.sh --build 7                  # keep current marketing version, force build 7
./macos/scripts/release.sh --beta                     # amore --beta + GH prerelease (still publishes live)
./macos/scripts/release.sh --draft                    # amore --draft, no GH release — the only mode that doesn't publish
./macos/scripts/release.sh --skip-github              # local amore release only (still publishes live; skips tag + GH release)
```

Before running, **add a `macos/CHANGELOG.md` entry** for the version being shipped **and commit it** — the script refuses to run on a dirty working tree. **Always invoke the `changelog-maintenance` skill** by reading its `SKILL.md` and following its instructions whenever the user asks you to write, generate, or update a changelog entry — do not draft freeform. The skill enforces the project's house format, the Keep-a-Changelog category split (Added / Changed / Fixed / Security), and contributor crediting (it always inspects `git log` and `gh pr list` for non-maintainer authors and adds a `### Contributors` block with `@username` GitHub tags when any are found).

Entry shape:
```md
## [0.0.2] – 2026-05-01
Short narrative summary.
- **Bullet for each change.**
- Bug fix bullet.
```
The en dash (`–`) between the version and the date matches the project's house style (used in the script's own help text and error messages) — follow it for consistency. The script's parser only checks that the line starts with `## [X.Y.Z]`; the date and dash aren't validated, so this is a style convention, not something tooling enforces.

Source of truth: `macos/Version.xcconfig` for the version numbers, `macos/CHANGELOG.md` for the notes.

## Rolling back a release
```bash
./macos/scripts/rollback-release.sh --latest             # unpublish latest, delete GH release+tag
./macos/scripts/rollback-release.sh 0.0.2                # unpublish specific version
./macos/scripts/rollback-release.sh 0.0.2 --delete       # permanently delete on Amore
./macos/scripts/rollback-release.sh 0.0.2 --keep-github  # leave GitHub release in place
./macos/scripts/rollback-release.sh --latest --yes       # skip the confirmation prompt
```
Default is **unpublish** (reversible — flips `published=false` on Amore so it disappears from the appcast). Use `--delete` only when you're sure; it permanently removes the release. To re-publish after a non-destructive rollback: `amore releases update <version> -b sh.pluk.md-preview --published true`.

## Amore configuration (already wired)
- **Hosting**: Amore-managed; `Info.plist` currently uses `https://release.md-preview.app/v1/apps/sh.pluk.md-preview/appcast.xml`. Verify the current Amore hosting configuration before releasing.
- **Codesign identity**: `Developer ID Application: Mohamed Fauzaan (5P3TSMNV42)`
- **Notary keychain profile**: `md-preview-notary`
- **EdDSA public key** (in Info.plist `SUPublicEDKey`): `gIQjgqfjkIR+egQ4S1oBLxE/NCDxpXXGdZXSpn04VAY=` — private key in login Keychain

To inspect or change: `amore config show --bundle-id sh.pluk.md-preview` / `amore config set ...`. CLI lives at `/usr/local/bin/amore`.
