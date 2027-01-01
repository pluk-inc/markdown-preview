import MDCore
import SwiftUI

@Observable
final class FormatPanelModel {
    var state = mdcore_formatting()
}

struct FormatPanel: View {
    let model: FormatPanelModel
    let page: PageView
    let close: () -> Void

    @ScaledMetric(relativeTo: .body) private var rowHeight = 44

    private struct TextStyle: Identifiable {
        let id: Int
        let title: String
        let font: Font
    }

    private static let codeBlock = -1
    private static let textStyles = [
        TextStyle(id: 1, title: String(localized: "Title"), font: .title2.bold()),
        TextStyle(id: 2, title: String(localized: "Heading"), font: .title3.bold()),
        TextStyle(id: 3, title: String(localized: "Subheading"), font: .subheadline.bold()),
        TextStyle(id: 0, title: String(localized: "Body"), font: .body),
        TextStyle(id: codeBlock, title: String(localized: "Code Block"), font: .subheadline.monospaced()),
    ]

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Format").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(role: .close, action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
            }
            styles
            CommandRow {
                group([.bold, .italic, .strikethrough, .code], symbols: .monochrome)
                group([.link, .table])
            }
            CommandRow {
                group([.bullets, .checklist, .numbers])
                group([.outdent, .indent])
                group([.quote])
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var current: Int? {
        let state = model.state
        return state.isCode ? Self.codeBlock : state.isText ? Int(state.heading) : nil
    }

    private var styles: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Self.textStyles) { style in
                        let isOn = current == style.id
                        Button { choose(style.id) } label: {
                            Text(style.title)
                                .font(style.font)
                                .padding(.horizontal, 16)
                                .frame(height: rowHeight - 8)
                                .highlighted(isOn, off: .clear, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.state.isTask && style.id > 0)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.hidden)
            .background(Color(.quaternarySystemFill))
            .clipShape(.capsule)
            .onAppear { if let current { reader.scrollTo(current, anchor: .center) } }
            .onChange(of: current) { if let current { withAnimation { reader.scrollTo(current, anchor: .center) } } }
        }
    }

    private func choose(_ style: Int) {
        let isCode = model.state.isCode
        page.format { core in
            var changed = false
            if isCode || style == Self.codeBlock {
                changed = mdcore_format_block(core, Int32((isCode ? MDCORE_BLOCK_NONE : MDCORE_BLOCK_PLAIN).rawValue), nil, 0)
            }
            if style != Self.codeBlock, mdcore_format_heading(core, Int32(style)) { changed = true }
            return changed
        }
    }

    private func group(_ commands: [FormatCommand], symbols: SymbolRenderingMode = .hierarchical) -> some View {
        HStack(spacing: 1.5) {
            ForEach(commands, id: \.symbol) { command in
                let isOn = command.isOn(model.state)
                Button { command.run(page) } label: {
                    Image(systemName: command.symbol)
                        .symbolRenderingMode(symbols)
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: rowHeight)
                        .highlighted(isOn, off: Color(.tertiarySystemFill), in: .rect)
                }
                .buttonStyle(.plain)
                .disabled(!command.isEnabled(model.state))
                .accessibilityLabel(command.title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .clipShape(.capsule)
        .layoutValue(key: CommandCount.self, value: commands.count)
    }
}

private extension View {
    func highlighted(_ isOn: Bool, off: Color, in shape: some Shape) -> some View {
        foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(off), in: shape)
            .contentShape(shape)
    }
}

nonisolated private struct CommandCount: LayoutValueKey {
    static let defaultValue = 1
}

nonisolated private struct CommandRow: Layout {
    private static let gap: CGFloat = 14

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = subviews.reduce(0) { $0 + $1[CommandCount.self] }
        let unit = (bounds.width - Self.gap * CGFloat(subviews.count - 1)) / CGFloat(count)
        var x = bounds.minX
        for group in subviews {
            let width = unit * CGFloat(group[CommandCount.self])
            group.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + Self.gap
        }
    }
}
