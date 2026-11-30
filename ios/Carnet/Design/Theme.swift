import CoreText
import SwiftUI
import UIKit

/// Carnet's colours and type. The world is a French school notebook: grey desk, white page, the blue
/// ink French pupils write in as the loud colour (corrections, the header band, the main button and the
/// "things to fix" banner), and lime from the app icon for the dictionary (its ticks, what it changed,
/// and the "nothing to fix" banner). The same two colours as the Chrome extension.
enum Theme {
  private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
  }

  /// The desk behind the pages.
  static let desk = dynamic(0xEFEFEF, 0x121212)
  /// A notebook page (cards).
  static let page = dynamic(0xFFFFFF, 0x1F1F1F)
  static let ink = dynamic(0x0D0D0D, 0xF4F4F4)
  static let muted = dynamic(0x5C5C5C, 0xA8A8A8)
  /// Thin neutral lines between rows on a page, and page ruling.
  static let ruling = dynamic(0xE2E2E2, 0x333333)
  /// Blue ink: struck words, corrections, chips, section labels and the selected tab. 6.8 to 1 on the page in light mode, 5.1 to 1 in dark mode (a saturated blue, not a pale
  /// one), so small blue text passes in both.
  static let pen = dynamic(0x1A4BDB, 0x4F8BFF)
  /// Lime highlighter: where the dictionary overruled the model, its ticks, and the "nothing to fix" banner.
  static let highlighter = Color(UIColor(hex: 0xCFF24A))
  /// Text on the highlighter stays black in both modes (15.2 to 1).
  static let onHighlighter = Color(UIColor(hex: 0x0D0D0D))
  /// Blue surfaces with white text, as in the Chrome extension: the header band, the main button and
  /// the "things to fix" banner. White on it is 6.8 to 1 in light mode and 5.1 to 1 in dark mode.
  static let fill = dynamic(0x1A4BDB, 0x2F62F0)
  static let onFill = Color(UIColor(hex: 0xFFFFFF))
  /// Primary action fill: the blue fill, with white text in both modes.
  static let action = fill
  static let onAction = onFill
  /// A button that can't run yet: neutral grey. Muted text on it is 5.0 to 1 (light) and 4.9 to 1 (dark).
  static let disabled = dynamic(0xDEDEDE, 0x383838)
  /// Room under the last item of every scroll view, on top of the floating tab bar's own safe area.
  static let tabBarClearance: CGFloat = 96
  /// Room under the last item of a drill-down screen that hides the tab bar (My mistakes, the record, the plan).
  static let pageEndClearance: CGFloat = 32

  // Type: Schibsted Grotesk (SIL Open Font License, bundled) for display and the quoted sentence;
  // the system text face for running English so Dynamic Type and accents stay native.
  //
  // A display `Font` is a fixed-size UIFont, so SwiftUI does not rescale it when the text size changes.
  // Views set it with `.displayFont(…)`, which reads the view's Dynamic Type size: the text follows a
  // change made while the screen is open, and a `.dynamicTypeSize(…)` limit on a part of the screen.
  // Code that builds a font outside a view modifier (an AttributedString run) passes `typeSize` itself.

  static func display(_ size: CGFloat, weight: CGFloat = 900, relativeTo style: Font.TextStyle = .largeTitle, typeSize: DynamicTypeSize? = nil) -> Font {
    Font(displayUIFont(size, weight: weight, style: style.uiKit, typeSize: typeSize))
  }

  /// The point size the display face gets at a Dynamic Type size (for tests).
  static func displayPointSize(_ size: CGFloat, relativeTo style: Font.TextStyle, typeSize: DynamicTypeSize) -> CGFloat {
    displayUIFont(size, weight: 900, style: style.uiKit, typeSize: typeSize).pointSize
  }

  /// The display face as a UIFont, scaled for Dynamic Type (also used to measure lines for the ruling).
  static func displayUIFont(_ size: CGFloat, weight: CGFloat, style: UIFont.TextStyle, typeSize: DynamicTypeSize? = nil) -> UIFont {
    registerFonts
    let wght = 0x7767_6874 // 'wght'
    let descriptor = UIFontDescriptor(fontAttributes: [
      .family: "Schibsted Grotesk",
      UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight],
    ])
    let base = UIFont(descriptor: descriptor, size: size)
    let metrics = UIFontMetrics(forTextStyle: style)
    guard let typeSize else { return metrics.scaledFont(for: base) }
    let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
    return metrics.scaledFont(for: base, compatibleWith: traits)
  }

  /// Navigation bar titles in the display face and ink, for every screen that shows one (the Listen tab, Measure).
  static func styleNavigationBars() {
    let appearance = UINavigationBarAppearance()
    appearance.configureWithTransparentBackground()
    appearance.backgroundColor = UIColor(desk)
    appearance.largeTitleTextAttributes = [.font: displayUIFont(34, weight: 900, style: .largeTitle), .foregroundColor: UIColor(ink)]
    appearance.titleTextAttributes = [.font: displayUIFont(17, weight: 800, style: .headline), .foregroundColor: UIColor(ink)]
    let bar = UINavigationBar.appearance()
    bar.standardAppearance = appearance
    bar.scrollEdgeAppearance = appearance
    bar.compactAppearance = appearance
  }

  /// Registers the bundled font once (the variable font carries every weight).
  private static let registerFonts: Void = {
    if let url = Bundle.main.url(forResource: "SchibstedGrotesk-Variable", withExtension: "ttf") {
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
/// Blue ink text and outline (6.8 to 1 on the page in light mode, 5.1 to 1 in dark mode).
struct ChipButtonStyle: ButtonStyle {
  var font: Font = .subheadline.weight(.semibold)
  /// On the blue header band the chip is white; everywhere else it is blue ink on the page.
  var onFill = false

  func makeBody(configuration: Configuration) -> some View {
    let color = onFill ? Theme.onFill : Theme.pen
    configuration.label
      .font(font)
      .foregroundStyle(color)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background(configuration.isPressed ? (onFill ? Theme.onFill.opacity(0.2) : Theme.ruling) : .clear, in: Capsule())
      .overlay(Capsule().strokeBorder(color.opacity(onFill ? 0.75 : 0.85), lineWidth: onFill ? 1 : 1.25))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
  }
}

/// A white notebook page with a margin line set in from the left edge.
struct NotebookPage<Content: View>: View {
  var ruled = false
  /// Only the page that quotes the learner's sentence carries the margin.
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
          // The margin is set in from the edge, as on a real page, so it doesn't read as a border. It is a
          // neutral hairline: blue is kept for the corrections.
          if margin {
            Rectangle().fill(Theme.ink.opacity(0.3)).frame(width: 1.5).padding(.leading, 22)
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

/// The display face at a size that follows the view's Dynamic Type size (see `Theme.display`).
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
  /// Sets the display face, scaled for this view's Dynamic Type size and updated when it changes.
  func displayFont(_ size: CGFloat, weight: CGFloat = 900, relativeTo style: Font.TextStyle = .largeTitle) -> some View {
    modifier(DisplayFont(size: size, weight: weight, style: style))
  }
}

/// Seyès-style ruling under a block of display text: one faint line under each line of text, spaced
/// from the font's own metrics so the words sit on the lines at every Dynamic Type size.
struct BaselineRuling: ViewModifier {
  let size: CGFloat
  let weight: CGFloat
  let style: Font.TextStyle
  var lineSpacing: CGFloat = 0
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.colorScheme) private var colorScheme

  func body(content: Content) -> some View {
    let font = Theme.displayUIFont(size, weight: weight, style: style.uiKit, typeSize: typeSize)
    let step = font.lineHeight + lineSpacing
    let first = font.ascender + 3
    content.background(alignment: .topLeading) {
      Canvas { context, canvas in
        var y = first
        while y < canvas.height + 1 {
          context.fill(Path(CGRect(x: -6, y: y, width: canvas.width + 12, height: 1)), with: .color(Theme.ruling))
          y += step
        }
      }
      .opacity(colorScheme == .dark ? 0.7 : 1)
      .accessibilityHidden(true)
    }
  }
}

extension View {
  /// Rules the lines under display text set with the same size, weight and style.
  func baselineRuling(_ size: CGFloat, weight: CGFloat, relativeTo style: Font.TextStyle, lineSpacing: CGFloat = 0) -> some View {
    modifier(BaselineRuling(size: size, weight: weight, style: style, lineSpacing: lineSpacing))
  }
}

/// The dictionary's tick on a lime disc, as in the Chrome extension: where the dictionary agreed.
struct LimeTick: View {
  var body: some View {
    Image(systemName: "checkmark")
      .fontWeight(.bold)
      .foregroundStyle(Theme.onHighlighter)
      .background { Circle().fill(Theme.highlighter).frame(width: 20, height: 20) }
      .padding(.horizontal, 3)
  }
}
