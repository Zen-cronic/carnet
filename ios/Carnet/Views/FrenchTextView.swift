import SwiftUI
import UIKit

/// A plain text editor for the learner's French. Autocorrect, spell check, predictive text and
/// Writing Tools are all off, so the model sees exactly what the learner typed and no other
/// system model touches the text. Keyboard dictation still works.
struct FrenchTextView: UIViewRepresentable {
  @Binding var text: String
  var accessibilityLabel = ""
  /// Grows with its text instead of scrolling inside itself (the Speak tab's transcript).
  var grows = false

  func makeUIView(context: Context) -> UITextView {
    let view = UITextView()
    view.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .systemFont(ofSize: 20, weight: .medium))
    view.adjustsFontForContentSizeCategory = true
    view.textColor = UIColor(Theme.ink)
    view.tintColor = UIColor(Theme.pen)
    view.autocorrectionType = .no
    view.spellCheckingType = .no
    view.autocapitalizationType = .sentences
    view.smartQuotesType = .no
    view.smartDashesType = .no
    view.smartInsertDeleteType = .no
    view.inlinePredictionType = .no
    view.writingToolsBehavior = .none
    view.backgroundColor = .clear
    view.textContainerInset = UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
    view.textContainer.lineFragmentPadding = 0
    view.accessibilityIdentifier = "learnerText"
    view.accessibilityLabel = accessibilityLabel
    view.delegate = context.coordinator
    if grows { view.isScrollEnabled = false }
    return view
  }

  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
    guard grows, let width = proposal.width, width.isFinite else { return nil }
    let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    return CGSize(width: width, height: fitted.height)
  }

  func updateUIView(_ view: UITextView, context: Context) {
    if view.text != text { view.text = text }
  }

  func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

  final class Coordinator: NSObject, UITextViewDelegate {
    var text: Binding<String>
    init(text: Binding<String>) { self.text = text }
    func textViewDidChange(_ textView: UITextView) { text.wrappedValue = textView.text }
  }
}
