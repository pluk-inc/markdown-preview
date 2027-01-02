import SwiftUI

struct NoteView: View {
    let text: String

    var body: some View {
        ViewThatFits(in: .vertical) {
            note
            ScrollView { note }
        }
    }

    private var note: some View {
        Text(text)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
    }
}

final class NotePopover: UIHostingController<NoteView>, UIPopoverPresentationControllerDelegate {
    private static let mostWidth: CGFloat = 340
    private static let margin: CGFloat = 16

    init(_ text: String, on page: PageView, at rect: CGRect) {
        super.init(rootView: NoteView(text: text))
        let width = min(Self.mostWidth, page.bounds.width - 2 * Self.margin)
        preferredContentSize = sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        modalPresentationStyle = .popover
        popoverPresentationController?.sourceView = page
        popoverPresentationController?.sourceRect = rect
        popoverPresentationController?.permittedArrowDirections = rect.midY < page.bounds.midY ? .up : .down
        popoverPresentationController?.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
}
