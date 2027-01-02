# Markdown Preview — agent guide

A macOS app, with a Quick Look extension, and a Linux app that show and edit
Markdown files, and an iOS app at its start. Read the guide of the part before you work on it:

- `macos/`: `macos/AGENTS.md`. It has the build, the look at the app on
  screen, the translations, signing, and the releases.
- `markdown-core/`, the native renderer of all the apps: `markdown-core/AGENTS.md`,
  then the file of your subject in `markdown-core/guide/`. Keep them current.
  Its numbers over time are in `markdown-core/BENCHMARKS.md`.
- `ios/`: `ios/AGENTS.md`.
- `linux/`: `linux/README.md`. To open the app on this Mac ("spin the Linux
  version"), run `linux/bin/mac [file or folder]`.
- `server/`: the Workers of the share links and of the update feed.
- `plugins/rex/`, a Markdown block for the Rex terminal:
  `plugins/rex/AGENTS.md`.

## Keep this guide small

Every session reads this file in full, so each line costs context in every
session. Add a line only if an agent gets the work wrong without it. Leave out
what the code, the project files, or `git log` already say, and advice that an
agent follows anyway. A workflow goes in a skill, and a fact about one part
goes in the guide of that part: those load only when the work needs them. When
you edit this file, also remove the lines that are obvious or stale by now.

## No code comments

Do not write code comments. An agent reads the code and understands it, and a
comment is one more thing that goes stale. A fact that the code cannot show (a
decision, a trap, a measure) goes in the agent guide of its part (the list at
the top). Leave the comments that are there, unless your change makes one
false; then correct or delete it.

## Workflow

- Do the work that the request authorizes, without asking for more approval. A
  request for a plan authorizes only the plan. If an instruction blocks the
  work, name the file and the instruction.
- The maintainer uses Nushell. Match the syntax to the shell that runs the
  command.
- Load the `pull-requests` skill before creating a branch or a PR.
- Never publish a release without a request for the release itself: a request
  for a release PR is not one. `macos/scripts/release.sh` publishes, and so
  does a pushed tag `v*` or `linux-v*`, or `rex-release.yml` with `publish`.
- Never change signing, entitlements, or secrets without asking, and never put
  a real token in a tracked file (`macos/AGENTS.md`, "Signing & secrets").
- The GitHub repository is `pluk-inc/markdown-preview`. An older remote can
  redirect from `pluk-inc/md-preview.app`.

## Checks and tests

Match the check to the change: read the diff for config and documentation,
build the app for Swift, look at the app on screen for visible behavior. Do not
run the test suites while iterating or before pushing a review fix (CI runs
them on the push). Run them when the user asks, or before opening a PR: first
the classes that cover your change, then the full suite once.

After a change in `markdown-core/`, run `markdown-core/test.sh`.

Before you write a test, find the tests that cover the same behaviour: search
for the function or the behaviour in `macos/tests/swift-tests/Tests`, in the
`*_test.odin` files of `markdown-core/`, and in `linux/tests`. Add your case to
one of them, or change the one that your work made stale. Write a new test
only for behaviour that no test covers, and remove a test that another one
makes redundant. Every test runs on every push, and the maintainer waits for
all of them before the next push.

## Documentation that describes behaviour is part of the behaviour

If a change makes a documented claim false, correct the claim in the same
commit. This applies to `README.md`, sample and fixture files, and the agent
guides. A stale claim makes a correct result look like a bug, and a real
regression look like a known limit: Mermaid in Quick Look stayed broken for
several releases that way (#338).

```bash
grep -rn "<the behaviour you changed>" README.md samples/ tests/fixtures/ docs/
```
