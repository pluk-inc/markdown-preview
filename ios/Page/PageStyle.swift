import MDCore
import UIKit

struct PageStyle {
    let pageColor: UIColor
    private let body: UIFont
    private let bold: UIFont
    private let heading: UIFont
    private let code: UIFont
    private var style = mdcore_style()

    private static let bodySize: CGFloat = 17
    private static let padding: CGFloat = 20
    private static let columnWidth: CGFloat = 700

    static func paper(height: CGFloat) -> PageStyle {
        var style = PageStyle(traits: UITraitCollection {
            $0.userInterfaceStyle = .light
            $0.preferredContentSizeCategory = .large
        })
        style.style.paper = height
        style.style.column_width = 0
        style.style.page_padding = 0
        return style
    }

    init(traits: UITraitCollection) {
        let isDark = traits.userInterfaceStyle == .dark
        let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: Self.bodySize, compatibleWith: traits)
        let zoom = size / Self.bodySize
        let boldText = traits.legibilityWeight == .bold
        body = .systemFont(ofSize: size, weight: boldText ? .semibold : .regular)
        bold = .systemFont(ofSize: size, weight: boldText ? .heavy : .bold)
        heading = .systemFont(ofSize: size, weight: boldText ? .bold : .semibold)
        code = .monospacedSystemFont(ofSize: size, weight: boldText ? .semibold : .regular)
        pageColor = isDark ? Self.uiColor(0x1c1c1c) : .white

        func system(_ color: UIColor) -> mdcore_color { Self.color(color.resolvedColor(with: traits)) }
        func hex(_ light: Int, _ dark: Int) -> mdcore_color { Self.color(Self.uiColor(isDark ? dark : light)) }

        style.body_size = size
        style.zoom = zoom
        style.line_height = 1.6
        style.column_width = Self.columnWidth * zoom
        style.page_padding = Self.padding
        style.dark = isDark

        style.text = traits.accessibilityContrast == .high ? system(.label) : hex(0x454545, 0xdedede)
        style.secondary = system(.secondaryLabel)
        style.link = hex(0x0068da, 0x419cff)
        style.code_background = hex(0xf9f9f9, 0x262626)
        style.code_border = hex(0xf0f0f0, 0x323232)
        style.code_block = hex(0xf5f5f5, 0x282828)
        style.rule = system(.separator)
        style.quote_bar = system(.quaternaryLabel)
        style.selection = system(.clear)
        style.selection_edge = system(.systemBlue)
        style.token = hex(0xbfdcff, 0x1f3a5c)
        style.token_hover = hex(0x9bc0fa, 0x2a4f7d)
        style.find = hex(0xffd84d, 0x6b5a12)
        style.find_active = hex(0xffbf00, 0xb07500)
        style.highlight = hex(0xffd84d, 0xffd84d)
        style.highlight.a = isDark ? 77 : 140

        let keyword = hex(0x9b2393, 0xfc5fa3)
        let string = hex(0xc41a16, 0xfc6a5d)
        let comment = hex(0x5d6c79, 0x6c7986)
        let type = hex(0x3900a0, 0xd0a8ff)
        let variable = hex(0x326d74, 0x67b7a4)
        let preprocessor = hex(0x643820, 0xfd8f3f)
        let attribute = hex(0x815f03, 0xbf8555)
        style.code = (
            keyword, string, comment, hex(0x4a5560, 0x92a1b1), hex(0x1c00cf, 0xd0bf69), type,
            hex(0x6c36a9, 0xa167e6), hex(0x0b4f79, 0x5dd8ff), hex(0x0f68a0, 0x41a1c0), variable,
            preprocessor, attribute, hex(0x0e0eff, 0x5482ff)
        )
        style.chart = (style.link, keyword, variable, attribute, string, type, preprocessor, comment)
        style.critical = string
        style.alert = (
            hex(0x0969da, 0x4493f8), hex(0x1a7f37, 0x3fb950), hex(0x8250df, 0xab7df8), hex(0x9a6700, 0xd29922),
            hex(0xd1242f, 0xf85149), hex(0x1b7c83, 0x39c5cf), hex(0xbc4c00, 0xdb6d28)
        )
    }

    func apply(to core: UnsafeMutableRawPointer) {
        func pointer(_ font: UIFont) -> UnsafeRawPointer { UnsafeRawPointer(Unmanaged.passUnretained(font).toOpaque()) }
        var style = style
        style.body_font = pointer(body)
        style.bold_font = pointer(bold)
        style.heading_font = pointer(heading)
        style.code_font = pointer(code)
        withExtendedLifetime(self) { mdcore_set_style(core, &style) }
    }

    private static func uiColor(_ hex: Int) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    private static func color(_ color: UIColor) -> mdcore_color {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        return mdcore_color(r: byte(red), g: byte(green), b: byte(blue), a: byte(alpha))
    }
}
