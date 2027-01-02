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
            .frame(maxWidth: 340)
    }
}

final class NotePopover: UIHostingController<NoteView>, UIPopoverPresentationControllerDelegate {
    init(_ text: String, on page: PageView, at rect: CGRect) {
        super.init(rootView: NoteView(text: text))
        sizingOptions = .preferredContentSize
        modalPresentationStyle = .popover
        popoverPresentationController?.sourceView = page
        popoverPresentationController?.sourceRect = rect
        popoverPresentationController?.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
}
