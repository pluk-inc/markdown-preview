# The layout of formulas

The math of the core: [RaTeX](https://github.com/erweixin/RaTeX), a port
of the layout of KaTeX to Rust (MIT, `licenses/RaTeX-LICENSE.txt`), at
the commit that `Cargo.toml` names. It reads the LaTeX of one formula
and gives a list of what to draw: glyphs of the fonts of KaTeX, lines,
rectangles, and paths. It uses no web view and no JavaScript.

| File | What it is |
| --- | --- |
| `src/lib.rs` | The only Rust of this repository: two C functions around the library. The list is bytes of a fixed form (the top of the file says it), so the core parses no text, and a fault in the layout is an error of one formula, not the end of the app |
| `Cargo.toml`, `Cargo.lock` | The library and each package that it needs, at exact versions |
| `lib/linux_arm64/`, `lib/linux_amd64/` | The same library for Linux (glibc) |
| `lib/libmdcore_math.a` | The built library, for Apple silicon and Intel. `markdown-core/build.sh` puts it into `libmdcore.a`, so a build of the app needs no Rust |
| `lib/ios/`, `lib/ios_simulator/` | The same library for iOS, arm64: an iPhone or iPad, and the simulator |
| `build.sh` | Builds the libraries again, on a Mac |
| `licenses/` | The license of the library as its repository has it (its last lines name a file of that repository: here the notice of the fonts is `KaTeX-fonts-NOTICE.txt` and their license `SIL-OFL-1.1.txt`). The app has the three files in its resources |
| `fonts/` | The 20 fonts of KaTeX (SIL Open Font License, `licenses/`). The sizes in the layout are the sizes of these glyphs, so the core draws with these files: they are bytes of the core (`src/formula`) |

Only `markdown-core/src/formula` calls the two functions. The rest of
the core sees a `formula.Formula`.

## A new version

1. Change the commit in `Cargo.toml` (the three lines) and run
   `cargo update -p ratex-parser -p ratex-layout -p ratex-types`.
2. Run `./build.sh` (it names the targets of Rust that it needs).
3. Run `../../test.sh` (`markdown-core/test.sh` of the repository). `the_examples_of_katex_have_a_layout`
   has each example of the list of functions that KaTeX supports: it
   fails for a formula that had a layout and has none now, and for a
   command of its list of missing ones that has a layout now.
4. Copy the font files again if the library changed them
   (`fonts/` of its repository), and commit the libraries with the rest.

## What the library has not

Against the web renderer of the app (KaTeX 0.19.1), from the examples
of KaTeX's list: `\reflectbox`, `\mathreflectbox`, and `\mapsfrom`. The
native page shows such a formula as its source in the color of an
error. `\includegraphics` has no layout in the two renderers. The
library has what that KaTeX has not: chemistry (`\ce`, `\pu`) and proof
trees.

`Cargo.toml` keeps the symbols of the build scripts and macros
(`strip = "none"`): they run inside the compiler, and macOS 27 does not load a
stripped one ("mis-aligned LINKEDIT string pool").
