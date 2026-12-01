//! The math layout of the Markdown core. RaTeX reads the LaTeX of one
//! formula and gives a list of what to draw; this file gives that list to
//! the core as bytes with a fixed form (no text to parse), and makes an
//! error of one formula of each fault.
//!
//! The form, all numbers little-endian and 4 bytes wide, lengths in em
//! (y goes down from the top of the box of the formula):
//!
//!   width, height, depth: f32      height is above the line of the text
//!   glyphs, rects, paths, commands: u32
//!                                  how many of each follow (a line is a
//!                                  rect; commands is of all paths)
//!   count: u32                     the items that follow
//!   item:  kind: u32, then
//!     0 glyph: font, char: u32; x, y, scale: f32; color: u32
//!     1 line:  x, y, width, thickness: f32; color: u32 (y is its middle)
//!     2 rect:  x, y, width, height: f32; color: u32
//!     3 path:  x, y: f32; fill, color, count: u32; then for each command
//!              op: u32 (0 move, 1 line, 2 cubic, 3 quad, 4 close) and
//!              six f32 (x1, y1, x2, y2, x, y; those that the op has not
//!              are 0)
//!
//! A color is R, G, B, A in its four bytes; 0 is the color of the text
//! around the formula. A font is its place in `FONTS`.

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::Once;

use ratex_layout::{layout, to_display_list, validate_layout, LayoutOptions};
use ratex_parser::parse;
use ratex_types::color::Color;
use ratex_types::display_item::{DisplayItem, DisplayList};
use ratex_types::math_style::MathStyle;
use ratex_types::path_command::PathCommand;

/// The fonts of a glyph, in the order of `Font` in src/formula/formula.odin.
/// A glyph of another font (a character that the fonts of KaTeX have not)
/// gets `OTHER_FONT`: the core draws it with a font of the system.
const FONTS: [&str; 20] = [
    "AMS-Regular",
    "Caligraphic-Regular",
    "Fraktur-Regular",
    "Fraktur-Bold",
    "Main-Bold",
    "Main-BoldItalic",
    "Main-Italic",
    "Main-Regular",
    "Math-BoldItalic",
    "Math-Italic",
    "SansSerif-Bold",
    "SansSerif-Italic",
    "SansSerif-Regular",
    "Script-Regular",
    "Size1-Regular",
    "Size2-Regular",
    "Size3-Regular",
    "Size4-Regular",
    "Typewriter-Regular",
    "Caligraphic-Bold",
];
const OTHER_FONT: u32 = 255;

/// The color that the layout gets for "no color given": no formula has
/// it by chance, so an item with it has the color of the text.
const TEXT_COLOR: Color = Color::new(0.2468, 0.1357, 0.8642, 0.9753);

fn color(c: Color) -> u32 {
    if c == TEXT_COLOR {
        return 0;
    }
    let byte = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u32;
    // Alpha 0 means "the color of the text": a color that is fully clear
    // keeps one step of alpha, which no eye sees.
    byte(c.r) | byte(c.g) << 8 | byte(c.b) << 16 | byte(c.a).max(1) << 24
}

struct Out(Vec<u8>);

impl Out {
    fn u(&mut self, v: u32) {
        self.0.extend_from_slice(&v.to_le_bytes());
    }
    fn f(&mut self, v: f64) {
        let v = if v.is_finite() { v as f32 } else { 0.0 };
        self.0.extend_from_slice(&v.to_le_bytes());
    }
}

fn write(list: &DisplayList) -> Vec<u8> {
    let mut o = Out(Vec::with_capacity(16 + list.items.len() * 32));
    o.f(list.width);
    o.f(list.height);
    o.f(list.depth);
    let (mut glyphs, mut rects, mut paths, mut steps) = (0u32, 0u32, 0u32, 0u32);
    for item in &list.items {
        match item {
            DisplayItem::GlyphPath { .. } => glyphs += 1,
            DisplayItem::Line { .. } | DisplayItem::Rect { .. } => rects += 1,
            DisplayItem::Path { commands, .. } => {
                paths += 1;
                steps += commands.len() as u32;
            }
        }
    }
    o.u(glyphs);
    o.u(rects);
    o.u(paths);
    o.u(steps);
    o.u(list.items.len() as u32);
    for item in &list.items {
        match item {
            DisplayItem::GlyphPath { x, y, scale, font, char_code, color: c } => {
                o.u(0);
                o.u(FONTS.iter().position(|f| f == font).map_or(OTHER_FONT, |i| i as u32));
                o.u(*char_code);
                o.f(*x);
                o.f(*y);
                o.f(*scale);
                o.u(color(*c));
            }
            // A dashed line goes out as a line: the core has no dashes.
            DisplayItem::Line { x, y, width, thickness, color: c, .. } => {
                o.u(1);
                o.f(*x);
                o.f(*y);
                o.f(*width);
                o.f(*thickness);
                o.u(color(*c));
            }
            DisplayItem::Rect { x, y, width, height, color: c } => {
                o.u(2);
                o.f(*x);
                o.f(*y);
                o.f(*width);
                o.f(*height);
                o.u(color(*c));
            }
            DisplayItem::Path { x, y, commands, fill, color: c } => {
                o.u(3);
                o.f(*x);
                o.f(*y);
                o.u(*fill as u32);
                o.u(color(*c));
                o.u(commands.len() as u32);
                for command in commands {
                    let (op, n) = match *command {
                        PathCommand::MoveTo { x, y } => (0, [0.0, 0.0, 0.0, 0.0, x, y]),
                        PathCommand::LineTo { x, y } => (1, [0.0, 0.0, 0.0, 0.0, x, y]),
                        PathCommand::CubicTo { x1, y1, x2, y2, x, y } => (2, [x1, y1, x2, y2, x, y]),
                        PathCommand::QuadTo { x1, y1, x, y } => (3, [x1, y1, 0.0, 0.0, x, y]),
                        PathCommand::Close => (4, [0.0; 6]),
                    };
                    o.u(op);
                    for v in n {
                        o.f(v);
                    }
                }
            }
        }
    }
    o.0
}

fn run(latex: &[u8], display: bool) -> Result<Vec<u8>, String> {
    let latex = std::str::from_utf8(latex).map_err(|_| "the formula is no UTF-8 text".to_string())?;
    let nodes = parse(latex).map_err(|e| e.to_string())?;
    let style = if display { MathStyle::Display } else { MathStyle::Text };
    let options = LayoutOptions::default().with_style(style).with_color(TEXT_COLOR);
    let layout_box = layout(&nodes, &options);
    validate_layout(&layout_box)?;
    Ok(write(&to_display_list(&layout_box)))
}

/// Lays out one formula. 0: `out` has the list (the form at the top of
/// this file). 1: `out` has the words of the error, UTF-8. The caller
/// gives the bytes back with `mdcore_math_free`.
///
/// # Safety
/// `latex` has `len` bytes to read; `out` and `out_len` can be written.
#[no_mangle]
pub unsafe extern "C" fn mdcore_math_layout(
    latex: *const u8,
    len: usize,
    display: i32,
    out: *mut *mut u8,
    out_len: *mut usize,
) -> i32 {
    // A fault writes nothing to the error output of the app.
    static QUIET: Once = Once::new();
    QUIET.call_once(|| std::panic::set_hook(Box::new(|_| {})));

    let latex = if len == 0 { &[][..] } else { std::slice::from_raw_parts(latex, len) };
    let result = catch_unwind(AssertUnwindSafe(|| run(latex, display != 0)))
        .unwrap_or_else(|_| Err("the layout of the formula failed".to_string()));
    let (code, bytes) = match result {
        Ok(bytes) => (0, bytes),
        Err(words) => (1, words.into_bytes()),
    };
    let bytes = bytes.into_boxed_slice();
    *out_len = bytes.len();
    *out = Box::into_raw(bytes) as *mut u8;
    code
}

/// Frees the bytes of one `mdcore_math_layout`.
///
/// # Safety
/// `bytes` and `len` are what that call gave, and are given one time.
#[no_mangle]
pub unsafe extern "C" fn mdcore_math_free(bytes: *mut u8, len: usize) {
    if !bytes.is_null() {
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(bytes, len)));
    }
}
