# Quick Look — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has the native page in the Quick Look extension.

## Decisions

These came from the maintainer. Do not undo one without asking.

### Quick Look previews use the native page (2026-12-15)

With the renderer setting on native, the Quick Look extension shows a
preview in `NativeRendererView`, not in a web view. The setting is in
the app group, which the extension reads (`RendererSetting`; the app
moves an older value at its launch). No Metal device, or the setting on
web: the web page, as before, and the web view is made only then.

- The page of a preview only shows. It has no owner that saves, so the
  view gives no table menus and no language list, and a task box is
  off. The view decides this from its callbacks
  (`documentChangedInReadMode`, `taskCheckboxToggled`), not from a flag.
- The parts of the app around the page (items of the menu bar, the
  window of a table, the window of a diagram) are behind
  `NativeRendererAppParts`, which `AppDelegate` gives. The extension has
  none, so Expand Table and the window button of a diagram do not show.
- A window of the extension is in another process and never reports
  that it shows: `windowIsInAnotherProcess`.
- The system gives a Quick Look extension no network, also with the
  entitlement (`deny network-outbound`). The pictures of the web load in
  an XPC service of the extension, `quick-look-web-pictures`, with a
  sandbox of its own: network, no files. The view takes the loader as a
  parameter (`webPictureLoader`); the app loads in its own process. A
  hidden web view for the loads was refused by the maintainer.
- The extension compiles the whole view, with its editor. A split of
  the view into a reader and the editor parts is open work.
