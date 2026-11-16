import SwiftUI
import UIKit

/// A plain text editor for the learner's French. Autocorrect, spell check, predictive text and
/// Writing Tools are all off, so the model sees exactly what the learner typed and no other
/// system model touches the text.
struct FrenchTextView: UIViewRepresentable {
  @Binding var text: String

  func makeUIView(context: Context) -> UITextView {
    let view = UITextView()
    view.font = .preferredFont(forTextStyle: .body)
    view.adjustsFontForContentSizeCategory = true
    view.autocorrectionType = .no
    view.spellCheckingType = .no
    view.autocapitalizationType = .sentences
    view.smartQuotesType = .no
    view.smartDashesType = .no
    view.smartInsertDeleteType = .no
    view.inlinePredictionType = .no
    view.writingToolsBehavior = .none
    view.backgroundColor = .secondarySystemBackground
    view.layer.cornerRadius = 10
    view.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
    view.accessibilityIdentifier = "learnerText"
    view.delegate = context.coordinator
    return view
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
