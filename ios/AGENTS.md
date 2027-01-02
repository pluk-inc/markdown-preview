# iOS app: agent guide

Read this before you change `ios/`. The page is drawn by the core: read
`markdown-core/AGENTS.md` too. The app is UIKit, for iPhone and iPad, iOS 26
and later.

## Build

```bash
xcodebuild -project ios/md-preview.xcodeproj -scheme md-preview -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The build compiles the core, so it needs `brew install odin`. The simulator
needs its runtime (`xcodebuild -downloadPlatform iOS`); a build does not.
GitHub builds the Release app for a device, not signed (`.github/workflows/ios.yml`);
it runs no tests. It starts for the files of `macos/` that the project uses by name:
add a new one to its paths.
`-document <name>` as a launch argument opens that file of the app's Documents
folder: `Documents` in the folder that
`xcrun simctl get_app_container <device> <bundle id> data` gives. In the simulator, New Document and the "+" of the list sometimes fail with
"DocumentManager error 1" after they made the file (also in Apple's Preview, iOS 27.3):
test them on a device.

Test builds are `sh.pluk.md-preview.ios.dev`, signed by the team of the Mac app.
The release build is `sh.pluk.md-preview.ios` (maintainer, 2026-12-31), for
TestFlight and the App Store. Ask before you sign or upload one.

App Store Connect refuses a build number that it has seen, so the archive gets the
count of commits. Make it only from `main` as it is on GitHub, in a clone with the
full history: a branch can have the count of an older build, and a shallow clone
counts 1.

```bash
xcodebuild archive -project ios/md-preview.xcodeproj -scheme md-preview -destination generic/platform=iOS -archivePath <path>.xcarchive CURRENT_PROJECT_VERSION=$(git rev-list --count HEAD)
```

`ios/App/PrivacyInfo.xcprivacy` gives Apple's reasons for the settings and the file
dates that the app reads. A new use of an API of that list, or an SDK that collects
data, needs an entry, or the upload is refused.

## Decisions

- Read mode is like Apple's Preview, and Edit Mode is like Apple's Notes, with
  a bar of actions above the keyboard. Only the Edit button starts Edit Mode, and a
  new document opens in it.
- The icon is the Mac's file, `macos/md-preview/AppIcon.icon` (maintainer, 2026-12-31):
  a change there changes both apps.
- The bars of the document screen are like those of Preview: back, the title in
  the center with its menu, and More at the top; two groups of glass buttons
  at the bottom. The sidebar button is before back, and the group at the right is
  Info, Share, Find (maintainer, 2026-12-31). Edit is alone at the left, with the
  highlighter icon of the Mac app.
- On an iPad all of these buttons are in the top bar, and there is no bottom bar:
  the sidebar button, back and the title at the left, and at the right the order of the
  Mac toolbar: Info, Share and Edit in one group, then Find, with More beside it.
  Edit alone in the center looks wrong (maintainer, 2026-12-31). A narrow iPad
  window has the two bars of the iPhone.
- On an iPhone Duo the system puts the buttons in a column at the side
  (`verticalBarEdge`), closed and open. As in Preview, Info, Share, Find and More are
  at its top and Edit is at its bottom. With the keyboard, a closed Duo has room for
  one button below back, and the system hides the others in its own "…": so in Edit
  Mode only Done is in the column, and Undo and "…" stay in the top bar
  (`axisBehavior`). Test it with `XCUIDevice.shared.hinge?.angle` (radians).
- The outline is a sidebar with the look of Preview's, with the headings in place of
  its pictures of pages (maintainer, 2026-12-31). The button is the split view's own.
  It is there for a document with no headings too: UIKit does not always show it when
  `displayModeButtonVisibility` changes with the page open.
- In a wide window the sidebar is beside the page in both modes, and the app keeps the
  choice (`showsOutline`). On an iPhone and in a narrow iPad window it is over the
  page: it starts closed, closes after a tap on a heading, and takes the keyboard away
  (maintainer, 2026-12-31, after a trial against a panel from the bottom).
- The split view always has a regular width, so it never collapses: a collapsed one
  has no sidebar over the page, only a second screen. The page has the true width.
  UIKit also opens and closes the column by itself while a window changes its size, so
  `DocumentSplitViewController` tells when that is, and only a change at another time
  is the reader's choice.
- The sidebar follows the page through `headingInView`, which never waits for a frame.
  An HTML heading is source in Edit Mode while the caret is in it, so the list goes by
  `mdcore_document_revision`: the revision of the source does not change then.
- In Edit Mode the title hides, Share and "…" are beside Done, and
  `FormatBar` is one glass capsule above the keyboard that scrolls to the side
  (maintainer, 2026-12-31).
- "Aa" in the bar opens `FormatPanel`, like the one of Notes (maintainer, 2027-01-01): a
  sheet in place of the keyboard on an iPhone, a popover at the button on an iPad. The
  page keeps the focus, so the caret and the selection stay; `panelHeight` takes the
  keyboard away and is the room that the sheet covers. `present` closes the panel
  first, because a controller shows only one other, and so does Find (`willFind`). Markdown has no underline and no
  color, so Code, Link and Table are in their place. In a code block only Code
  Block can be chosen, which takes it away: another style takes two edits of the core, so
  two steps of Undo, and "# text" in the code is a heading after the first. The content is fixed to the top,
  because the safe area of a sheet changes after it opens and moved it. The grays are
  system fills as `Color(...)`: `.fill` is darker on the glass than in Notes.
- "…" has the actions of the document, never a list of files (maintainer,
  2026-12-31).
- Undo is a button beside Share in Edit Mode, only when there is a change to
  take back; Redo is only in "…" (maintainer, 2026-12-31). `CoreUndoManager` gives
  the history of the core to the gestures and keys of the system.
- The menu of the title is like that of Preview: the file with its picture, type and
  size, then Duplicate, Move, Rename, Export and Print (maintainer, 2026-12-31). UIKit
  gives these entries and their translations for the actions that
  `DocumentViewController` has; Print also needs `UIApplicationSupportsPrintCommand`.
  `renameDocument` of the browser adds the extension, so the name goes to it without.
  The Share button of the menu cannot wait for a save, so a change in Read mode and
  the end of Edit Mode save at once.
- The text is dark gray, not black (maintainer, 2026-12-31), but for Increase
  Contrast.
- `PageTokenizer` gives the lines of the layout. With the tokenizer of the
  system, a tap after the end of a line goes to the next block.
- `SourcePosition` and `SourceRange` need `isEqual`: UIKit compares them, and
  walks to the end of the document without it. UIKit selects a character
  before it deletes it; `characterToDelete` holds that selection back, so the
  core makes its own delete and Undo takes back the whole run.
- UIKit asks for the place one line down and then selects it. The marks at the
  caret change with that selection, and so do the lines, so `setSelection` does
  such a step with `mdcore_caret_move`, which finds the line again.
- UIKit turns the caret on only after a tap in the text. Edit Mode starts with a button
  and the page has the focus already, so `beginEditing` sets `isActivated` of the
  selection display. To give the focus up and take it again does not do it.
- Files of the Mac app that need no AppKit are in the target by
  reference ("Shared with macos" in the project), not as copies.
- The page view is new code and not shared with the Mac app, whose view is
  AppKit all through. What both need goes in the core.

## Files

- The launch screen, the browser, Recents and Rename are the system's:
  `UIDocumentViewController` with its `launchOptions`. Give it a browser of our
  own: with the one that it makes, the delegate gets no call.
- The app opens only Markdown files (a decision of the maintainer), not `.txt` as
  the Mac app does: the type of plain text lets the reader pick CSV and code too.
- The bar of the browser is the system's (maintainer, 2026-12-31): the closed list has
  the grid button and no way to make a document, and the "+" comes when the list is
  open over the whole screen. `allowsDocumentCreation` gives this; a button in
  `additionalTrailingNavigationBarButtonItems` shows in both and hides the grid.
- The launch screen has no subtitle, and its second button makes a document from the
  text on the clipboard (maintainer, 2026-12-31).
  iOS asks for permission first. In a simulator that question fails and the text is
  nil, so test it on a device.
- The open list has the title "<app name> Recents". Another process draws it from
  `CFBundleDisplayName`: `CFBundleName` and `title` of the browser change nothing.
  The name stays "Markdown Preview", as on the Mac (maintainer, 2027-01-01): "Markdown"
  makes the title fit on an iPad, but an iPhone still cuts it off. A "+" of our own
  makes room for it there, but it needs a correction by hand to be in the center, so
  the maintainer chose the system's.
- `UIDocument` asks for the contents on the main queue or on another one when it
  saves, so `MarkdownDocument` reads the page through `onMain`. A document takes
  its text from the page before the next one shows (`leavePage`), so a late save
  does not write the text of the next file. The text is saved before the close,
  because a document whose save fails in `close` is closed all the same.
- No edit is possible while the file is read again (`isLocked`): the text of the
  file would take its place.
- `UIDocument` does not see a write that came while the app was in the
  background without file coordination; `readOutsideChange` looks at the date.

## The page

- The Metal layer is in the scroll view, and `layoutSubviews` keeps it over
  the part that shows. It does not move on the screen, so a frame that comes
  late shows older text and does not shake.
- The page of the core can start above or below 0 (`mdcore_page_area`), so
  `PageView` sets `contentInset` itself: the safe area less the top of the
  page. The automatic adjustment of UIKit is off for that reason.
- On an iPhone Duo the system slides the top bar away in step with the scroll, so the
  safe area changes with each step. Such a change must not move the page or lay it out
  (`barsDidChange`): the system counts the move as more scroll, and the bar snaps and
  flickers in place of following the finger.
- There is no display link: a scroll view scrolls one time for each refresh,
  and each step asks for a frame. `RenderLoop` draws the newest one on its
  queue. A frame for a new size or style is drawn on the main thread with its
  transaction, and the queue waits for the end of that transaction.
  The queue then draws it one time more: when a Duo opens or closes, the window goes
  to its other screen, and the system loses the frame of that transaction.
- iOS ends an app that uses the GPU in the background, and it changes the size
  of the views there for its pictures. So no frame and no layout runs between
  `didEnterBackground` and `willEnterForeground`.

- A long jump passes pictures that load on the way and change the heights, so
  `scroll(toPlace:)` keeps the question and asks again when the scroll ends.

## Reading

- Read mode has the selection of the system (`UITextInteraction` for text that
  is not editable), so the page is the first responder there too, with an empty
  `inputView` in place of the keyboard.
- Check boxes (`TaskBoxes`) and wide code blocks and tables (`BlockScrollers`)
  are system controls above the canvas. The core has their places and their
  state (checked, scrolled), and each control gives its change to the core.
- Search is the find bar of the system (`UIFindInteraction`) with a session over
  the core (`PageFindSession`). The bar asks for the next result by itself after
  each new text, and the core is at the first match by then, so that call moves
  nothing.
- The document picker gives access to the one file that the reader opened. For
  its pictures and for links to other files, `FolderAccess` asks for the folder
  and keeps a bookmark of it. It asks one time for each folder and launch, and
  not in Edit Mode.
- An SVG that the core cannot draw has no picture here: iOS has no public
  drawing of SVG, and the Mac draws such a file with the system. So a missing
  picture is repaired in `markdown-core/src/svg`; `open` there keeps the names of
  what it refused in `Svg.unknown`.

## Share

- The PDF has the pages, links, and outline of the Mac's PDF: `PaperPages` and
  `PaperMarks` are the Mac's files. `DocumentPDF` draws the pages off the main
  thread, and holds the pictures of a few pages at a time.
- A PDF takes about 25 bytes of memory for each byte of text: the records of the
  layout, and the shaped text of the paragraphs on one page. A document that is a few
  very long paragraphs takes up to 170. `DocumentPDF` asks for room for that first,
  because iOS ends an app that takes more.
- `PaperMarks.links` needs an entry for each page of the file from the start: a page
  with none counts as not in the file, and a link to a heading there is left out.
- A symbol image draws as a filled square in a PDF context, so the check boxes
  go in as bitmaps.

## Quick Look

`quick-look` is an extension that draws the preview of the system (Files, and the
screen that AirDrop opens) with the same `PageView`, read only.

- AirDrop always opens that preview first, also when the app is the default for
  Markdown files, and an app cannot change this.
- The code uses only a protocol of QuickLook, so the linker drops the framework and
  the extension crashes before its first line. `-needed_framework` keeps it.
- iOS ends the extension at 100 MB (iPhone 14 Pro, iOS 27). A short document takes 31 MB
  with a peak of 49, each MB of text about 10 more, and one paragraph of 280 KB is too
  much by itself. So a file over 2 MB, or with more than 100 KB and no blank line, is
  refused, and the system shows its own screen with the button that opens the app. The
  worst files below the limits had a peak of 75 MB. Measure it again after a change of
  the memory of the core.
- iOS gives the extension no network (`deny network-outbound`), so the preview does
  not ask for web pictures and shows only their box. The simulator gives it network: test
  such a thing on a device.
- The system gives no way to open a web link from here (`extensionContext.open` answers
  false), so only links inside the document work.
- The system places the view between its bars, so the page has the system's background:
  the dark gray of the app showed as a band against black.
- After an install, close the preview and the Files app: a Files that was open before
  does not use the new extension.

## Translations

- The texts are in `App/Localizable.xcstrings`, and the names of the document
  types in `App/InfoPlist.xcstrings`, for the languages of the Mac app. A text
  that the Mac has too has the same translation, but not the text styles: the
  Mac's "Heading" is the word for "Title" in French and Chinese. Add each new
  text in every language. `CoreWords` gives the core its own words. The extension has the
  same file through the membership of the `App` folder in the project.
