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
    private var style = mdcore_style()

    /// The current reader settings, for a view with the given appearance.
    @MainActor
    init(appearance: NSAppearance, zoom: CGFloat) {
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let scheme: ThemeColorScheme = isDark ? .dark : .light
        let theme = ThemeColorsSetting.current
        let layout = ReaderLayoutSetting.current.effective
        let face = DocumentFontSetting.current
        let size = MarkdownHTML.bodyFontSize * zoom

        // "Bold text" in Customize Theme draws the body at weight 600.
        body = face.nsFont(size: size, weight: layout.boldText ? .semibold : .regular)
        bold = face.nsFont(size: size, weight: .bold)
        heading = face.nsFont(size: size, weight: .semibold)
        code = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)

        style.body_size = size
        style.line_height = layout.lineSpacing
        style.column_width = ContentWidthSetting.current == .normal ? Double(MarkdownHTML.contentColumnWidth) : 0
        // The Margins slider, as `ReaderLayoutSetting.cssVariables` gives it to
        // the page: above zero it narrows the text inside the column, below
        // zero it takes away from the padding around the column.
        style.page_padding = MarkdownHTML.pagePaddingHorizontal * (1 + min(0, layout.marginsPercent) / 100)
        style.column_inset = CGFloat(layout.pageInset)

        func resolved(_ color: NSColor) -> mdcore_color {
            var result = mdcore_color(r: 0, g: 0, b: 0, a: 255)
            appearance.performAsCurrentDrawingAppearance {
                guard let rgb = color.usingColorSpace(.sRGB) else { return }
                func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
                result = mdcore_color(r: byte(rgb.redComponent), g: byte(rgb.greenComponent),
                                      b: byte(rgb.blueComponent), a: byte(rgb.alphaComponent))
            }
            return result
        }
        func gray(_ light: CGFloat, _ dark: CGFloat) -> NSColor { NSColor(white: (isDark ? dark : light) / 255, alpha: 1) }

        // The same values as the page's style sheet (MarkdownHTML+Stylesheet).
        let textColor = theme.color(.textColor, scheme) ?? (isDark ? .labelColor : .black)
        style.text = resolved(textColor)
        style.secondary = resolved(.secondaryLabelColor)
        style.link = resolved(theme.color(.linkColor, scheme)
            ?? (isDark ? NSColor(srgbRed: 65 / 255, green: 156 / 255, blue: 1, alpha: 1)
                       : NSColor(srgbRed: 0, green: 104 / 255, blue: 218 / 255, alpha: 1)))
        let codeBackground = theme.color(.codeBlockBackground, scheme) ?? gray(0xf9, 0x26)
        style.code_background = resolved(codeBackground)
        style.code_border = resolved(gray(0xf0, 0x32))
        // The page color: the scroll view paints it (`NativeRendererView.applyStyle`).
        let page = theme.color(.windowBackground, scheme) ?? ThemeColorsSetting.defaultColor(.windowBackground, scheme)
        func channels(_ color: NSColor) -> [CGFloat] {
            var result: [CGFloat] = [0, 0, 0, 1]
            appearance.performAsCurrentDrawingAppearance {
                guard let rgb = color.usingColorSpace(.sRGB) else { return }
                result = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent]
            }
            return result
        }
        let fill = Self.codeBlockFill(text: channels(textColor), code: channels(codeBackground), page: channels(page))
        style.code_block = mdcore_color(r: fill[0], g: fill[1], b: fill[2], a: 255)
        style.rule = resolved(.separatorColor)
        style.quote_bar = resolved(.quaternaryLabelColor)
        style.selection = resolved(.selectedTextBackgroundColor)
        // The matches of Find. On a light page, the colors of the web
        // page's style sheet (`mark.md-search-highlight`). The native page
        // keeps the color of its text on a match, so a dark page has darker
        // ones, which light text shows on.
        func rgb(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                    blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        }
        style.find = resolved(rgb(isDark ? 0x6b5a12 : 0xffd84d))
        style.find_active = resolved(rgb(isDark ? 0xb07500 : 0xffbf00))
    }

    /// The fill of a fenced code block, in bytes, as the web page shows
    /// `MarkdownHTML.codeBlockFillCSS` (#F5F5F5 for the light default). The
    /// colors are sRGB channels from 0 to 1 with their alpha. The steps of
    /// the web page: `color-mix` of 5% text into the code background
    /// (premultiplied, as the text color can be translucent), at half
    /// opacity; the web view keeps that in premultiplied bytes, and the
    /// window puts it over the page color. A gray page gets the bytes of the
    /// web page; on a colored one the web view mixes in the display's color
    /// space, so a channel can be one step from it.
    static func codeBlockFill(text t: [CGFloat], code c: [CGFloat], page p: [CGFloat]) -> [UInt8] {
        let textWeight = 0.05 * t[3], codeWeight = 0.95 * c[3]
        let mixAlpha = textWeight + codeWeight
        let alpha = (mixAlpha * 0.5 * 255).rounded()
        return (0..<3).map { i in
            let premultiplied = ((textWeight * t[i] + codeWeight * c[i]) * 0.5 * 255).rounded()
            let over = premultiplied + p[i] * (255 - alpha)
            return UInt8(min(max(over.rounded(), 0), 255))
        }
    }

    /// Gives the style to a renderer of the core.
    func apply(to renderer: UnsafeMutableRawPointer?) {
        var style = style
        style.body_font = UnsafeRawPointer(Unmanaged.passUnretained(body).toOpaque())
        style.bold_font = UnsafeRawPointer(Unmanaged.passUnretained(bold).toOpaque())
        style.heading_font = UnsafeRawPointer(Unmanaged.passUnretained(heading).toOpaque())
        style.code_font = UnsafeRawPointer(Unmanaged.passUnretained(code).toOpaque())
        mdcore_set_style(renderer, &style)
    }
}
