import CoreText
import SwiftUI
import UIKit

/// Carnet's colours and type. The world is a French school notebook: grey desk, white page,
/// the teacher's red pen as the one loud colour, and a yellow highlighter for what the dictionary changed.
enum Theme {
  private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
  }

  /// The desk behind the pages.
  static let desk = dynamic(0xEDEDED, 0x1E1E1E)
  /// A notebook page (cards).
  static let page = dynamic(0xFFFFFF, 0x2A2A2A)
  static let ink = dynamic(0x111111, 0xF2F2F2)
  static let muted = dynamic(0x5E5E5E, 0xA6A6A6)
  /// Thin page ruling, decoration only.
  static let ruling = dynamic(0xDCDAF2, 0x2F2D44)
  /// The teacher's red pen: struck words, corrections, the page margin. The one loud colour.
  static let pen = dynamic(0xD7261E, 0xFF6157)
  /// Highlighter: only where the dictionary overruled the model.
  static let highlighter = Color(UIColor(hex: 0xFAC609))
  /// Text on the highlighter stays black in both modes.
  static let onHighlighter = Color(UIColor(hex: 0x111111))
  /// Primary action fill: the red pen, so the one loud colour is on every screen.
  /// In dark mode the button keeps a saturated red with white text, not the lighter pen red.
  static let action = dynamic(0xD7261E, 0xD9302A)
  static let onAction = Color.white

  // Type: Gabarito (SIL Open Font License, bundled) for display and the quoted sentence;
  // the system text face for running English so Dynamic Type and accents stay native.

  static func display(_ size: CGFloat, weight: CGFloat = 900, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
    Font(gabarito(size: size, weight: weight, style: style.uiKit))
  }

  private static func gabarito(size: CGFloat, weight: CGFloat, style: UIFont.TextStyle) -> UIFont {
    registerFonts
    let wght = 0x7767_6874 // 'wght'
    let descriptor = UIFontDescriptor(fontAttributes: [
      .name: "Gabarito",
      UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight],
    ])
    let base = UIFont(descriptor: descriptor, size: size)
    return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
  }

  /// Navigation bar titles in Gabarito and ink, for every screen that shows one (the Listen tab, Measure).
  static func styleNavigationBars() {
    let appearance = UINavigationBarAppearance()
    appearance.configureWithTransparentBackground()
    appearance.backgroundColor = UIColor(desk)
    appearance.largeTitleTextAttributes = [.font: gabarito(size: 34, weight: 900, style: .largeTitle), .foregroundColor: UIColor(ink)]
    appearance.titleTextAttributes = [.font: gabarito(size: 17, weight: 800, style: .headline), .foregroundColor: UIColor(ink)]
    let bar = UINavigationBar.appearance()
    bar.standardAppearance = appearance
    bar.scrollEdgeAppearance = appearance
    bar.compactAppearance = appearance
  }

  /// Registers the bundled font once (the variable font carries every weight).
  private static let registerFonts: Void = {
    if let url = Bundle.main.url(forResource: "Gabarito-Variable", withExtension: "ttf") {
      CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
  }()
}

extension Font.TextStyle {
  var uiKit: UIFont.TextStyle {
    switch self {
    case .largeTitle: .largeTitle
    case .title: .title1
    case .title2: .title2
    case .title3: .title3
    case .headline: .headline
    case .subheadline: .subheadline
    case .callout: .callout
    case .footnote: .footnote
    case .caption: .caption1
    case .caption2: .caption2
    default: .body
    }
  }
}

extension UIColor {
  convenience init(hex: UInt32) {
    self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
  }
}

/// A white notebook page with the red margin line set in from the left edge.
struct NotebookPage<Content: View>: View {
  var ruled = false
  /// Only the page that quotes the learner's sentence carries the red margin.
  var margin = true
  @ViewBuilder var content: Content

  var body: some View {
    content
      .padding(.leading, margin ? 36 : 18)
      .padding([.trailing, .vertical], 18)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        ZStack(alignment: .leading) {
          Theme.page
          if ruled {
            Canvas { context, size in
              var y: CGFloat = 34
              while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(Theme.ruling))
                y += 32
              }
            }
          }
          // The margin is set in from the edge, as on a real page, so it doesn't read as a border.
          if margin {
            Rectangle().fill(Theme.pen.opacity(0.8)).frame(width: 1.5).padding(.leading, 22)
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}
