//
//  NativeRendererStyle.swift
//  md-preview
//
//  The reader style for the native renderer: the same settings and theme
//  colors the web page gets as CSS, resolved to fonts and colors for one
//  appearance.
//

import AppKit
import MDCore

/// Fonts and colors for one `mdcore_set_style` call. It owns the fonts, so
/// the pointers in `mdcore_style` stay valid while the call runs.
///
/// A value with no actor: the warm-up gives it to its own thread
/// (`NativeRendererWarmUp`). It is made on the main actor, which the
/// settings and the appearance need.
nonisolated struct NativeRendererStyle {
    private let body: NSFont
    private let bold: NSFont
    private let heading: NSFont
    private let code: NSFont
    private let title: NSFont?
    private let medium: NSFont?
    private var style = mdcore_style()
    /// The color of the page, which the host paints under the text.
    let pageColor: CGColor

    /// The padding of the reader's page at the sides, in points at no
    /// zoom: the Margins slider below zero takes away from it, as
    /// `ReaderLayoutSetting.cssVariables` gives it to the web page.
    @MainActor
    static var readerPadding: CGFloat {
        MarkdownHTML.pagePaddingHorizontal * (1 + min(0, ReaderLayoutSetting.current.effective.marginsPercent) / 100)
    }

    /// How much of the width of the view the text has.
    enum Width {
        /// The reader's column, padding, and margins.
        case column
        /// All of the width, with the padding of a page at the sides and
        /// at the top, and no margins (a window of one table).
        case fillsWidth
        /// All of the width, for a layout of paper whose pages have this
        /// height, in points (`mdcore_paper_lay_out`): the paper has its
        /// margins at the sides. The padding of the page is the room
        /// below the panel of front matter, as on the screen. With
        /// `inset`, the text is as much narrower as the column of the
        /// window makes it (Settings → Reading → Margins), for a look that
        /// fills the paper; an image also keeps the reader's column.
        case paper(height: CGFloat, look: PaperLook)
    }

    /// What the pages of a print or a PDF look like.
    enum PaperLook: Equatable {
        /// The page as the window shows it: its appearance and the
        /// colors of the theme, with the reader's font at the size of a
        /// page with no zoom (the "PDF Document" of Export).
        case window(dark: Bool)
        /// White paper, serif faces (with serif Chinese), and the body at
        /// the print's default size: "PDF Document (A4 Serif)".
        case serif
        /// The page as the window shows it now, at its text size and in
        /// its column, on one long page: the "PNG Image" of Export.
        case image(dark: Bool, zoom: CGFloat)

        var appearance: NSAppearance {
            switch self {
            case .window(dark: true), .image(dark: true, _): NSAppearance(named: .darkAqua)!
            default: NSAppearance(named: .aqua)!
            }
        }

        /// The faces of the serif PDF: the system's faces of the web
        /// path's list (`DocumentExportSession.serifFontFamily`), a face
        /// and a family for the characters that it does not have.
        static let serifFaces: (face: DocumentFontSetting, fallback: String?) = (.timesNewRoman, "Songti SC")

        /// The page of the window has its color on all of the paper that a
        /// print reaches, margins too; the others are white paper.
        var fillsPaper: Bool { self != .serif }
    }

    /// The style of paper, on pages of `height` points. White paper has
    /// the light colors of the app, not the theme's: a theme can have
    /// light text (as the web view's print stylesheet does).
    @MainActor
    static func paper(height: CGFloat, look: PaperLook, releaseNotes: Bool) -> NativeRendererStyle {
        var zoom: CGFloat = 1
        var theme = ThemeColorsSetting()
        var face = DocumentFontSetting.current
        var fallback: String?
        switch look {
        case .window:
            theme = .current
        case .image(_, let textZoom):
            theme = .current
            zoom = textZoom
        case .serif:
            zoom = CGFloat(MarkdownHTML.defaultPrintPointSize) / MarkdownHTML.bodyFontSize
            (face, fallback) = PaperLook.serifFaces
        }
        return NativeRendererStyle(appearance: look.appearance, zoom: zoom,
                                   width: .paper(height: height, look: look), theme: theme, face: face,
                                   fallback: fallback, releaseNotes: releaseNotes)
    }

    /// The current reader settings, for a view with the given appearance.
    /// A theme, a face, and a family for the characters that the face
    /// does not have, other than the reader's, are for paper.
    @MainActor
    init(appearance: NSAppearance, zoom: CGFloat, width: Width = .column,
         theme: ThemeColorsSetting = .current, face: DocumentFontSetting = .current, fallback: String? = nil,
         releaseNotes: Bool = false) {
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let scheme: ThemeColorScheme = isDark ? .dark : .light
        let layout = ReaderLayoutSetting.current.effective
        let size = MarkdownHTML.bodyFontSize * zoom

        func font(weight: NSFont.Weight) -> NSFont {
            let font = face.nsFont(size: size, weight: weight)
            guard let fallback else { return font }
            let cascade = font.fontDescriptor.addingAttributes([.cascadeList: [NSFontDescriptor(fontAttributes: [.family: fallback])]])
            return NSFont(descriptor: cascade, size: size) ?? font
        }
        // "Bold text" in Customize Theme draws the body at weight 600.
        body = font(weight: layout.boldText ? .semibold : .regular)
        bold = font(weight: .bold)
        heading = font(weight: .semibold)
        medium = releaseNotes ? font(weight: .medium) : nil
        title = releaseNotes ? DocumentFontSetting.newYork.nsFont(size: size) : nil
        code = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)

        style.body_size = size
        // A diagram is made at the sizes of a page with no zoom and drawn
        // this much larger, as the web page does.
        style.zoom = zoom
        style.line_height = layout.lineSpacing
        style.column_width = ContentWidthSetting.current == .normal ? Double(MarkdownHTML.contentColumnWidth) : 0
        // The Margins slider, as `ReaderLayoutSetting.cssVariables` gives it to
        // the page: above zero it narrows the text inside the column, below
        // zero it takes away from the padding around the column.
        style.page_padding = Self.readerPadding
        style.column_inset = CGFloat(layout.pageInset)
        switch width {
        case .column:
            break
        case .fillsWidth:
            style.column_width = 0
            style.page_padding = MarkdownHTML.pagePaddingHorizontal
            // The table is the first block: the room above it is the room
            // at its sides, not the smaller one above the text of a page.
            style.page_top = style.page_padding
            style.column_inset = 0
        case .paper(let height, let look):
            style.paper = height
            if case .image = look {} else { style.column_width = 0 }
            if !look.fillsPaper { style.column_inset = 0 }
        }
        // The zoom makes the column, its padding, and its inset larger
        // with the text, as the page zoom of the web view does: a line
        // keeps its words at each text size.
        style.column_width *= zoom
        style.page_padding *= zoom
        style.page_top *= zoom
        style.column_inset *= zoom
        // Settings → Reading → Text alignment, as the web page gives it
        // to paragraphs, headings, and list items (`TextAlignmentSetting`).
        style.text_align = switch TextAlignmentSetting.current {
        case .automatic: 0
        case .left: 1
        case .center: 2
        case .right: 3
        case .justified: 4
        }
        // Settings → Reading → Strict line breaks: off, a line break of the
        // source in a paragraph is a line break, as on the web page.
        style.strict_line_breaks = StrictLineBreaksSetting.current
        // Customize Theme → character and word spacing, in `em`, as
        // `ReaderLayoutSetting.cssVariables` gives them to the web page.
        style.letter_spacing = layout.characterSpacingPercent / 100
        style.word_spacing = layout.wordSpacingPercent / 100
        // The colors of alerts, light and dark, as the web page has them
        // (`.markdown-alert-*` in `MarkdownHTML+Stylesheet.swift`).
        let alert: [(light: Int, dark: Int)] = [
            (0x0969da, 0x4493f8), (0x1a7f37, 0x3fb950), (0x8250df, 0xab7df8), (0x9a6700, 0xd29922),
            (0xd1242f, 0xf85149), (0x1b7c83, 0x39c5cf), (0xbc4c00, 0xdb6d28),
        ]
        let a = alert.map { Self.color(hex: isDark ? $0.dark : $0.light) }
        style.alert = (a[0], a[1], a[2], a[3], a[4], a[5], a[6])

        /// The color's sRGB channels for this appearance; black if it has none.
        func srgb(_ color: NSColor) -> MarkdownHTML.SRGBColor {
            var result = MarkdownHTML.SRGBColor(red: 0, green: 0, blue: 0)
            appearance.performAsCurrentDrawingAppearance {
                guard let rgb = color.usingColorSpace(.sRGB) else { return }
                result = MarkdownHTML.SRGBColor(red: rgb.redComponent, green: rgb.greenComponent,
                                                blue: rgb.blueComponent, alpha: rgb.alphaComponent)
            }
            return result
        }
        func resolved(_ color: NSColor) -> mdcore_color {
            let rgb = srgb(color)
            func byte(_ value: Double) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
            return mdcore_color(r: byte(rgb.red), g: byte(rgb.green), b: byte(rgb.blue), a: byte(rgb.alpha))
        }
        func gray(_ light: CGFloat, _ dark: CGFloat) -> NSColor { NSColor(white: (isDark ? dark : light) / 255, alpha: 1) }

        // The same values as the page's style sheet (MarkdownHTML+Stylesheet).
        let textColor = theme.color(.textColor, scheme) ?? (isDark ? .labelColor : .black)
        style.text = resolved(textColor)
        style.secondary = resolved(.secondaryLabelColor)
        style.link = resolved(theme.color(.linkColor, scheme)
            ?? (isDark ? NSColor(srgbRed: 65 / 255, green: 156 / 255, blue: 1, alpha: 1)
                       : NSColor(srgbRed: 0, green: 104 / 255, blue: 218 / 255, alpha: 1)))
        // The series of a chart in a diagram and its critical part, as the
        // web page's `--pele-series-*` and `--pele-critical` give them: the
        // link color, then code colors.
        func codeColor(_ name: String) -> mdcore_color {
            guard let hex = MarkdownHTML.codeColor(name, dark: isDark) else { return mdcore_color() }
            return Self.color(hex: hex)
        }
        let s = [style.link] + MarkdownHTML.diagramSeriesCodeColors.map(codeColor)
        style.chart = (s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7])
        style.critical = codeColor(MarkdownHTML.diagramCriticalCodeColor)
        // The colors of code, in the order of the core's roles.
        let c = MarkdownHTML.nativeCodeRoles.map(codeColor)
        style.code = (c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12])
        let themeCode = theme.color(.codeBlockBackground, scheme)
        let codeBackground = themeCode ?? gray(0xf9, 0x26)
        style.code_background = resolved(codeBackground)
        style.code_border = resolved(gray(0xf0, 0x32))
        // The page color: the scroll view paints it (`NativeRendererView.applyStyle`).
        let page = theme.color(.windowBackground, scheme) ?? ThemeColorsSetting.defaultColor(.windowBackground, scheme)
        let fill = MarkdownHTML.codeBlockFill(text: srgb(textColor), code: srgb(codeBackground),
                                              themeCode: themeCode.map(srgb), page: srgb(page))
        style.code_block = mdcore_color(r: fill.red, g: fill.green, b: fill.blue, a: 255)
        let pageRGB = srgb(page)
        pageColor = CGColor(srgbRed: pageRGB.red, green: pageRGB.green, blue: pageRGB.blue, alpha: pageRGB.alpha)
        style.rule = resolved(.separatorColor)
        style.quote_bar = resolved(.quaternaryLabelColor)
        style.selection = resolved(.selectedTextBackgroundColor)
        // The line around selected cells of a table: the accent color
        // of the system, which the selection color is a soft form of.
        style.selection_edge = resolved(.controlAccentColor)
        // The token of an item of front matter: a soft blue on a light
        // page, the color of selected text on a dark one.
        // The token below the pointer is darker: on a dark page, a
        // quarter of the way to the accent color.
        if isDark {
            func part(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Double(a) + (Double(b) - Double(a)) * 0.25).rounded()) }
            let from = style.selection, to = style.selection_edge
            style.token = from
            style.token_hover = mdcore_color(r: part(from.r, to.r), g: part(from.g, to.g), b: part(from.b, to.b), a: 255)
        } else {
            style.token = mdcore_color(r: 0xbf, g: 0xdc, b: 0xff, a: 255)
            style.token_hover = mdcore_color(r: 0x9b, g: 0xc0, b: 0xfa, a: 255)
        }
        // The matches of Find. On a light page, the colors of the web
        // page's style sheet (`mark.md-search-highlight`). The native page
        // keeps the color of its text on a match, so a dark page has darker
        // ones, which light text shows on.
        func rgb(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                    blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        }
        style.find = resolved(rgb(isDark ? 0x6b5a12 : 0xffd84d))
        // A <picture> of raw HTML shows its source for this look.
        style.dark = isDark
        style.find_active = resolved(rgb(isDark ? 0xb07500 : 0xffbf00))
        // Text in <mark>: the web page's `mark.md-highlight` (an alpha,
        // which `rgb` does not give) on a light page, a weaker tint of it
        // behind the light text of a dark one.
        var mark = Self.color(hex: 0xffd84d)
        mark.a = isDark ? 77 : 140
        style.highlight = mark
    }

    /// An opaque color of the core from its sRGB hex number (0xRRGGBB).
    private static func color(hex: Int) -> mdcore_color {
        mdcore_color(r: UInt8((hex >> 16) & 0xff), g: UInt8((hex >> 8) & 0xff), b: UInt8(hex & 0xff), a: 255)
    }

    /// A color of the style, as the core has it.
    private static func color(_ color: mdcore_color) -> NSColor {
        NSColor(srgbRed: CGFloat(color.r) / 255, green: CGFloat(color.g) / 255, blue: CGFloat(color.b) / 255,
                alpha: CGFloat(color.a) / 255)
    }

    /// The colors of the text of the page, for a view of the host that
    /// stands in the place of text of the page.
    var textColor: NSColor { Self.color(style.text) }
    var secondaryColor: NSColor { Self.color(style.secondary) }
    /// The token of an item of front matter, and of the item below the
    /// pointer.
    var tokenColor: NSColor { Self.color(style.token) }
    var tokenHoverColor: NSColor { Self.color(style.token_hover) }

    /// Gives the style to a renderer of the core.
    func apply(to renderer: UnsafeMutableRawPointer?) {
        var style = style
        style.body_font = UnsafeRawPointer(Unmanaged.passUnretained(body).toOpaque())
        style.bold_font = UnsafeRawPointer(Unmanaged.passUnretained(bold).toOpaque())
        style.heading_font = UnsafeRawPointer(Unmanaged.passUnretained(heading).toOpaque())
        style.code_font = UnsafeRawPointer(Unmanaged.passUnretained(code).toOpaque())
        style.title_font = title.map { UnsafeRawPointer(Unmanaged.passUnretained($0).toOpaque()) }
        style.medium_font = medium.map { UnsafeRawPointer(Unmanaged.passUnretained($0).toOpaque()) }
        mdcore_set_style(renderer, &style)
    }
}
