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
  /// Thin neutral lines between rows on a page, and page ruling.
  static let ruling = dynamic(0xE3E3E3, 0x3A3A3A)
  /// The teacher's red pen: struck words, corrections, the page margin. The one loud colour.
  /// Dark mode uses the same red as the button, so there is one red on screen. Red text in dark
  /// mode is always large and bold (the corrections), where 3.1 to 1 on the page passes.
  static let pen = dynamic(0xD7261E, 0xDD3329)
  /// Highlighter: only where the dictionary overruled the model.
  static let highlighter = Color(UIColor(hex: 0xFAC609))
  /// Text on the highlighter stays black in both modes.
  static let onHighlighter = Color(UIColor(hex: 0x111111))
  /// Primary action fill: the red pen, so the one loud colour is on every screen. White text on it
  /// is 5.0 to 1 in light mode and 4.6 to 1 in dark mode.
  static let action = dynamic(0xD7261E, 0xDD3329)
  static let onAction = Color.white
  /// A button that can't run yet: neutral grey, never a pale red. Muted text on it is 4.9 to 1 (light)
  /// and 4.8 to 1 (dark).
  static let disabled = dynamic(0xE0E0E0, 0x383838)
  /// Room under the last item of every scroll view, on top of the floating tab bar's own safe area.
  static let tabBarClearance: CGFloat = 96
  /// Room under the last item of a drill-down screen that hides the tab bar (My mistakes, the record, the plan).
  static let pageEndClearance: CGFloat = 32

  // Type: Gabarito (SIL Open Font License, bundled) for display and the quoted sentence;
  // the system text face for running English so Dynamic Type and accents stay native.
  //
  // A Gabarito `Font` is a fixed-size UIFont, so SwiftUI does not rescale it when the text size changes.
  // Views set it with `.displayFont(…)`, which reads the view's Dynamic Type size: the text follows a
  // change made while the screen is open, and a `.dynamicTypeSize(…)` limit on a part of the screen.
  // Code that builds a font outside a view modifier (an AttributedString run) passes `typeSize` itself.

  static func display(_ size: CGFloat, weight: CGFloat = 900, relativeTo style: Font.TextStyle = .largeTitle, typeSize: DynamicTypeSize? = nil) -> Font {
    Font(gabarito(size: size, weight: weight, style: style.uiKit, typeSize: typeSize))
  }

  /// The point size Gabarito gets at a Dynamic Type size (for tests).
  static func displayPointSize(_ size: CGFloat, relativeTo style: Font.TextStyle, typeSize: DynamicTypeSize) -> CGFloat {
    gabarito(size: size, weight: 900, style: style.uiKit, typeSize: typeSize).pointSize
  }

  private static func gabarito(size: CGFloat, weight: CGFloat, style: UIFont.TextStyle, typeSize: DynamicTypeSize? = nil) -> UIFont {
    registerFonts
    let wght = 0x7767_6874 // 'wght'
    let descriptor = UIFontDescriptor(fontAttributes: [
      .name: "Gabarito",
      UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight],
    ])
    let base = UIFont(descriptor: descriptor, size: size)
    let metrics = UIFontMetrics(forTextStyle: style)
    guard let typeSize else { return metrics.scaledFont(for: base) }
    let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
    return metrics.scaledFont(for: base, compatibleWith: traits)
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

/// A small outlined action on a card or in the header: Why?, Challenge, Explain this line, Another,
/// My mistakes. The outline stays compact, and the tap area is at least 44 pt tall, Apple's minimum.
/// The outline is ink at 60%, which keeps at least 3 to 1 against the page and the desk in both modes.
struct ChipButtonStyle: ButtonStyle {
  var font: Font = .subheadline.weight(.semibold)

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(font)
      .foregroundStyle(Theme.ink)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background(configuration.isPressed ? Theme.ruling : .clear, in: Capsule())
      .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.6), lineWidth: 1))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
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

/// Gabarito at a size that follows the view's Dynamic Type size (see `Theme.display`).
struct DisplayFont: ViewModifier {
  let size: CGFloat
  let weight: CGFloat
  let style: Font.TextStyle
  @Environment(\.dynamicTypeSize) private var typeSize

  func body(content: Content) -> some View {
    content.font(Theme.display(size, weight: weight, relativeTo: style, typeSize: typeSize))
  }
}

extension View {
  /// Sets Gabarito, scaled for this view's Dynamic Type size and updated when it changes.
  func displayFont(_ size: CGFloat, weight: CGFloat = 900, relativeTo style: Font.TextStyle = .largeTitle) -> some View {
    modifier(DisplayFont(size: size, weight: weight, style: style))
  }
}
