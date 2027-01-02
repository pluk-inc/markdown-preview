# Images and raw HTML — native renderer guide

A part of `markdown-core/AGENTS.md`; read that file first. This one has pictures of files and of the web, and raw HTML.

## Decisions

These came from the maintainer. Do not undo one without asking.

- **Pictures of the web load in each document** (2026-11-30), also in
  one of a received share link, where the web renderer loads none (its
  block stays: the web renderer is not changed). The maintainer: the
  sender of a link is a person that the reader knows. Animations (GIF)
  are to move, as a step of this work (done, see `TIMELINE.md`); an HTML
  `<img>` comes with raw HTML.
- **A block of HTML shows as its source at the caret** (2026-11-30).
  The maintainer first chose "the same as Read mode, the text typed in
  place, the tags not shown", saw it, and changed it the same day:
  "for html i want that whole row on edit mode to change to code
  instead of specialized handling you did for image and stuff. for
  html i want them to see raw html without any handling", "like how
  obsidian is doing". So in Edit Mode a block of HTML is what it says
  while the caret is out of it and its source, as code, while the
  caret is in it; nothing else changes raw HTML (no popover for an
  `<img>`, no typing in the text that shows). This is a layout rule of
  Edit Mode only, which the maintainer asked for.
- **Which raw HTML the native page shows** (2026-12-17). The target is
  not all of HTML: it is what GitHub shows for the tags that READMEs
  use. A renderer that draws in a browser gets each tag from the
  browser and only chooses what goes through (CommonMark lets raw HTML
  through and leaves the safety to the app; GitHub keeps it and takes
  out unsafe tags and the `style` and `class` attributes; markdown-it
  turns HTML off by default; marked and Python-Markdown let it all
  through). A native renderer draws each tag with its own code, so it
  has a list. This one keeps the rule of `html.odin`: a tag it knows
  shows, a tag it does not know is dropped and its text stays, and
  script, style, and the like are hidden. The order of the work comes
  from use: the maintainer said that the first survey (the files on
  one Mac) "does not explain the real use", so a second one read 8,017
  READMEs of GitHub (4,065 popular ones, more than 2,000 stars, 23
  languages; 3,952 ordinary ones, 10 to 100 stars, 2012 to 2025) and
  counted the share of FILES with a tag, with code blocks taken out.
  Popular / ordinary: `img` 58.9% / 21.1%, `a` 46.9 / 12.0, `p`
  34.8 / 10.4, `br` 27.8 / 9.8, `div` 20.4 / 5.5, comments 15.2 / 5.2,
  `details` 12.3 / 2.1, `picture` 12.0 / 0.5 (462 of 488 a logo for a
  dark page), tables 10.5 / 2.0 (`td align` 5.4, `td width` 5.0,
  `colspan` 0.6), `b` 10.6 / 2.5, `sub` 6.4 / 1.1, `kbd` 2.0 / 0.4,
  lists `ul`/`li` 1.0 / 0.5, `dl` 0.2 / 0.1, `==highlight==` 0.1 / 0.0;
  `#gh-dark-mode-only` on an `<img>` 0.8% of all files. So after
  phases 1–5 of `native-html-tags-plan.md` the maintainer chose
  `<picture>` for a dark page and HTML tables, and NOT lists, `<dl>`,
  or `==highlight==` (phases 6 and 8): do not start those without a
  new reason. The survey reads READMEs only, and shows what people
  write, not what the readers of this app open.
- **An image stays a picture in Edit Mode** (2026-11-30). The first
  form copied the web editor: an image showed as its source
  (`![text](address)`) while the caret was at it. The maintainer tried
  it and said no ("very non user friendly"), and chose: a click on the
  picture opens a popover (description, file name, Replace…, Show in
  Finder, Remove), and Replace… copies the new file to the pictures
  folder beside the document. So an image has no mark that shows and no
  pair of marks (`object_open`), and the host changes it by the range
  of its source (`mdcore_image_at`, `mdcore_replace_text`). This is an
  exception to the rule above that Edit Mode shows what the web editor
  shows. In Read mode a double click opens the picture in the system's
  preview panel, and the pointer over a picture is the arrow (the
  maintainer asked for the two).
- **A small picture keeps its own corners** (2027-01-02, #899). A
  picture whose shorter side is less than 64 points is not rounded: 8
  points made an icon of 22 points almost a circle. The size is the one
  that the picture or its tag asks for, before the zoom and the width of
  the text, so a zoom or a narrow window does not change the corners. A
  width in percent counts as a large one. The maintainer chose this over a setting. The web renderer
  still rounds each picture.

## Local image changes

The native document view shares one watch per path across image
addresses. For a symbolic link it watches both the link itself
(`O_SYMLINK`) and the resolved file. Each watch needs a descriptor.
Across windows the app keeps only image descriptors below 256 and
below half the process limit. Other pictures still load. Switching to
the classic renderer or closing the window releases all watches.

After a rename or deletion the view requests the image again after
200 ms. Only `MarkdownAssetResolution.servableFile` can offer paths
for a new watch. Before subscribing, the app checks that the opened
file has the device and inode of the approved file or link. On reload
it keeps only watches that still match the path and identity. If the file
changed before opening or old descriptors are still closing at the limit,
the store resolves the affected addresses once more after the closes.
A rejected path loses its watch. A decode failure alone keeps it so an unfinished
write to an image file can complete. A change during a read schedules
one more read. Giving the core the size again drops
old pixels even when the dimensions match.

When a block with images goes away, the core checks both themes of each
remaining image. Requests borrow address keys, so the core drops stale
requests before handing removed keys to the host. Drain
`mdcore_image_removed` before `mdcore_image_wanted`. Copy the address
before the next address call. The Linux app drops the file metadata
for each removed address and ignores late pixels from its previous
generation. The core accepts pixels only after the new size is known.
The Mac view drops watches, animations and
pending answers for removed addresses. New size requests wait for cache
eviction, including when Undo restores a link immediately.

## Open work

- **Pictures of the web, the open parts** (from the review of the first
  form): a load that fails (no network, a timeout) is "no picture" for
  the core until the document is opened again, the same as an address
  with no picture; a call that forgets one address
  (`mdcore_forget_image`) would let the host try again when the network
  is back. The store reads a picture of the web with a loop of its own, beside the
  one of Share as Link (`ShareLinkAssets.fetchWebImage`), which has
  another limit and no cache: one function with the session and the
  limit as its inputs would serve the two. An SVG has the size that the
  system reads from it; one with no size of its own was not tried.
- **Images, the open parts** (`README.md` has the list for a reader):
  the alternative text in the box of an image with no picture, a click
  and a menu on a picture, a pasted picture for a document with no file,
  the picture of a nearby device (Services). In Edit Mode: no
  key opens the popover of an image (the maintainer chose the click;
  a reviewer asked for a key for readers who use no mouse). Not measured: the
  memory of a document that is full of pictures after a scroll through
  all of it, and how much of its memory is the decoder's
  (`BENCHMARKS.md`, "Images"). In the core, from the review of the
  first form: the answers of the host
  (`mdcore_set_image_sizes`) find the blocks with their pictures by a
  pass of all blocks of the document, one pass for a call; an answer
  and its ask go together by the address, and the host counts the
  folders so that an answer for the folder before is dropped (a number
  that the core gives with each ask would take that from each host,
  and an address that is no valid UTF-8 comes back as another one and
  stays a box); the address and the alternative text of an image are
  in the list of the links of the document, which keeps the ones of
  each edit until a parse of all, and a comparison of two blocks needs
  the two lists (`layout_equal`) where the text itself could have
  them; the decorations of the text of a line with a picture (the box
  of code, the line through text) are placed from the font of the
  paragraph, not from the fonts of the line (`place_para`); a frame
  with pictures has a small piece of memory of its own for their list
  and a reference to each texture (`frame_begin`), where one counted
  list for each display list would do; `pictures_trim` goes through
  all textures for each display list; the render loop asks the core
  after each frame if it wants pictures (`mdcore_wants_images`), one
  more take of its lock.
- A drag of a picture over the page moves the caret, which shows
  only while the view has the keys: with the keys in another view (a
  search field) or in another app (a drag from Finder to a window
  behind), nothing shows where the picture goes in. A mark for the
  drag that does not need the keys would show it.
- The blur of an SVG is not cut at the default bounds of its filter (10 % around
  the element): the size of a text or a group is not known before it is drawn.
  Bounds in the units of the drawing are applied, and others are refused. A blur
  and a mask take a picture of all of the drawing, so each has a limit
  (`BLURS_MOST`, `MASKED_MOST`): without the one of blurs, a file of 1 KB took
  seconds for each draw.
