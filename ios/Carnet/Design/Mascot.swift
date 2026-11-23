import SwiftUI

/// What the mascot is acting out. Each one follows the check.
enum MascotMood: Hashable, CaseIterable {
  /// Text typed, waiting for Check.
  case idle
  /// Nothing written yet: pen ready over a page.
  case writing
  /// The model is running.
  case thinking
  /// Nothing flagged.
  case happy
  /// Mistakes found.
  case spotted
  /// Apple's on-device model is unavailable.
  case asleep
  /// The check didn't finish.
  case failed
  /// The dictionary corrected a grammar fact the model got wrong.
  case highlighting
}

/// Carnet's mascot, drawn in code from flat shapes with a heavy outline. The default is a drop of
/// blue ink holding a fountain pen. A young moose with the same moods is on the
/// shortlist and can be shown in debug builds with `-mascot moose`.
struct Mascot: View {
  typealias Mood = MascotMood

  enum Character: String {
    case inkDrop = "inkdrop"
    case moose
  }

  static var character: Character {
    #if DEBUG
      if let name = UserDefaults.standard.string(forKey: "mascot"), let picked = Character(rawValue: name) { return picked }
    #endif
    return .inkDrop
  }

  var mood: Mood = .idle
  /// Headphones over the drop, on the Listen tab.
  var headphones = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @State private var hop: CGFloat = 0

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: mood != .thinking || reduceMotion)) { timeline in
      let t = mood == .thinking && !reduceMotion ? timeline.date.timeIntervalSinceReferenceDate : 0
      Canvas { context, size in
        // The art is drawn in a 100 x 112 box with a margin, so a curl or a raised pen never touches the edge.
        let s = min(size.width / 110, size.height / 122)
        context.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 112 * s) / 2)
        context.scaleBy(x: s, y: s)
        // Below about 44 pt each state gets one bigger cue: a larger pen, highlighter or "!".
        let compact = size.width < 44
        let pieces = switch Self.character {
        case .inkDrop: InkDropArt.pieces(for: mood, time: t, compact: compact) + (headphones ? InkDropArt.headphones : [])
        case .moose: MooseArt.pieces(for: mood, time: t, compact: compact)
        }
        MascotPiece.render(pieces, in: &context, dark: colorScheme == .dark)
      }
    }
    .aspectRatio(100 / 112, contentMode: .fit)
    .offset(y: hop)
    .onChange(of: mood, initial: true) { _, new in
      // One small hop for a result worth reacting to. Skipped under Reduce Motion.
      guard !reduceMotion, [.spotted, .happy, .highlighting].contains(new) else { return }
      withAnimation(.easeOut(duration: 0.14)) { hop = -10 }
      withAnimation(.easeIn(duration: 0.22).delay(0.14)) { hop = 0 }
    }
    .accessibilityHidden(true)
  }
}

/// One flat shape of the mascot. Silhouette pieces share one outline: in dark mode a light edge is
/// drawn around all of them first, then the ink outline, then every fill, so outlines never show
/// where two pieces overlap.
struct MascotPiece {
  var path: Path
  var fill: Color?
  /// Ink outline drawn under every fill, so only its outer half shows and the shape merges with its neighbours.
  var under: CGFloat = 0
  /// Ink outline drawn over this piece's own fill (props and details).
  var over: CGFloat = 0
  var silhouette = true
  /// A different fill on the dark desk, for small marks that would vanish as ink.
  var darkFill: Color? = nil

  static let ink = Color(UIColor(hex: 0x111111))
  static let white = Color.white
  /// Blue ink: the drop's body, the "!" and the little page's margin.
  static let pen = Color(UIColor(hex: 0x1A4BDB))
  /// The same blue, brighter on the dark desk.
  static let penDark = Color(UIColor(hex: 0x2F62F0))
  /// Small blue marks on the dark desk (the "!"), light enough to read there.
  static let penMarkDark = Color(UIColor(hex: 0x4F8BFF))
  /// The fountain pen's steel nib.
  static let nibSteel = Color(UIColor(hex: 0xD9D9D9))
  static let highlighter = Color(UIColor(hex: 0xCFF24A))
  static let edge = Color(UIColor(hex: 0xF2F2F2))

  static func render(_ pieces: [MascotPiece], in context: inout GraphicsContext, dark: Bool) {
    let round = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
    if dark {
      for p in pieces where p.silhouette {
        context.stroke(p.path, with: .color(edge), style: round(max(p.under, p.over) + 5))
      }
    }
    for p in pieces where p.under > 0 {
      context.stroke(p.path, with: .color(ink), style: round(p.under))
    }
    for p in pieces {
      if let fill = dark ? (p.darkFill ?? p.fill) : p.fill { context.fill(p.path, with: .color(fill)) }
      if p.over > 0 { context.stroke(p.path, with: .color(ink), style: round(p.over)) }
    }
  }

  // Shared props

  static func line(_ points: [CGPoint], width: CGFloat) -> Path {
    var p = Path()
    p.addLines(points)
    return p.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
  }

  static func dot(_ c: CGPoint, _ r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
  }

  private static func placed(_ path: Path, at point: CGPoint, angle: Double, scale: CGFloat) -> Path {
    path.applying(CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(rotationAngle: angle * .pi / 180)).concatenating(CGAffineTransform(translationX: point.x, y: point.y)))
  }

  /// A black fountain pen, nib down at angle 0: barrel, a short grip, and a steel nib with its slit
  /// and breather hole. The holding hand is drawn over it.
  static func pen(at hand: CGPoint, angle: Double, scale: CGFloat = 1, hand handFill: Color? = ink, handRadius: CGFloat = 4.5) -> [MascotPiece] {
    let barrel = Path(roundedRect: CGRect(x: -4, y: -30, width: 8, height: 28), cornerRadius: 4)
    let grip = Path(roundedRect: CGRect(x: -3.2, y: -4, width: 6.4, height: 6), cornerRadius: 1.5)
    var nib = Path()
    nib.move(to: CGPoint(x: -3.6, y: 2))
    nib.addQuadCurve(to: CGPoint(x: 0, y: 13), control: CGPoint(x: -3.8, y: 8.5))
    nib.addQuadCurve(to: CGPoint(x: 3.6, y: 2), control: CGPoint(x: 3.8, y: 8.5))
    nib.closeSubpath()
    var slit = Path()
    slit.move(to: CGPoint(x: 0, y: 6.4))
    slit.addLine(to: CGPoint(x: 0, y: 12))
    var pieces = [
      MascotPiece(path: placed(barrel, at: hand, angle: angle, scale: scale), fill: ink),
      MascotPiece(path: placed(grip, at: hand, angle: angle, scale: scale), fill: ink),
      MascotPiece(path: placed(nib, at: hand, angle: angle, scale: scale), fill: nibSteel, over: 2),
    ]
    // The slit and breather hole only where they can be seen; at small sizes they smudge the nib.
    if scale <= 1 {
      pieces.append(MascotPiece(path: placed(slit.strokedPath(StrokeStyle(lineWidth: 1.3, lineCap: .round)), at: hand, angle: angle, scale: scale), fill: ink, silhouette: false))
      pieces.append(MascotPiece(path: placed(dot(CGPoint(x: 0, y: 5.6), 1.3), at: hand, angle: angle, scale: scale), fill: ink, silhouette: false))
    }
    if let handFill {
      pieces.append(MascotPiece(path: dot(hand, handRadius), fill: handFill, under: handFill == ink ? 0 : 5))
    }
    return pieces
  }

  /// The lime highlighter, chisel tip up when held at about 200 degrees.
  static func highlighter(at hand: CGPoint, angle: Double, scale: CGFloat = 1, hand handFill: Color = ink, handRadius: CGFloat = 4.5) -> [MascotPiece] {
    let barrel = Path(roundedRect: CGRect(x: -6, y: -26, width: 12, height: 28), cornerRadius: 3)
    let collar = Path(roundedRect: CGRect(x: -5, y: 2, width: 10, height: 4), cornerRadius: 1)
    var nib = Path()
    nib.move(to: CGPoint(x: -3.5, y: 6))
    nib.addLine(to: CGPoint(x: 3.5, y: 6))
    nib.addLine(to: CGPoint(x: 3.5, y: 10))
    nib.addLine(to: CGPoint(x: -3.5, y: 13))
    nib.closeSubpath()
    return [
      MascotPiece(path: placed(barrel, at: hand, angle: angle, scale: scale), fill: highlighter, over: 2.2),
      MascotPiece(path: placed(collar, at: hand, angle: angle, scale: scale), fill: ink),
      MascotPiece(path: placed(nib, at: hand, angle: angle, scale: scale), fill: highlighter, over: 2),
      MascotPiece(path: dot(hand, handRadius), fill: handFill, under: handFill == ink ? 0 : 5),
    ]
  }

  /// A blue "!" by the head when it spots a mistake.
  static func bang(at origin: CGPoint, scale: CGFloat = 1) -> [MascotPiece] {
    let w = 6.5 * scale
    return [
      MascotPiece(path: Path(roundedRect: CGRect(x: origin.x, y: origin.y, width: w, height: 18 * scale), cornerRadius: w / 2), fill: pen, silhouette: false, darkFill: penMarkDark),
      MascotPiece(path: Path(ellipseIn: CGRect(x: origin.x, y: origin.y + 21 * scale, width: w, height: w)), fill: pen, silhouette: false, darkFill: penMarkDark),
    ]
  }

  /// Three solid dots rising beside the head while the model runs.
  static func thoughtDots(_ points: [CGPoint], time: Double, scale: CGFloat = 1) -> [MascotPiece] {
    let radii: [CGFloat] = [2.8, 3.6, 4.4]
    return points.enumerated().map { i, c in
      let pulse = time == 0 ? 1 : 1 + 0.14 * sin(time * 3 - Double(i) * 0.9)
      return MascotPiece(path: dot(c, radii[min(i, 2)] * scale * pulse), fill: ink, silhouette: false, darkFill: edge)
    }
  }

  /// Two small "z" marks for sleep.
  static func sleepMarks(at origin: CGPoint, scale: CGFloat = 1) -> [MascotPiece] {
    func z(_ o: CGPoint, _ size: CGFloat) -> Path {
      line([o, CGPoint(x: o.x + size, y: o.y), CGPoint(x: o.x, y: o.y + size), CGPoint(x: o.x + size, y: o.y + size)], width: 2.6 * scale)
    }
    return [
      MascotPiece(path: z(origin, 7 * scale), fill: ink, silhouette: false, darkFill: edge),
      MascotPiece(path: z(CGPoint(x: origin.x + 10 * scale, y: origin.y - 12 * scale), 9 * scale), fill: ink, silhouette: false, darkFill: edge),
    ]
  }

  /// A small blank page with its blue margin, under the pen when writing at small sizes.
  static func page(_ rect: CGRect) -> [MascotPiece] {
    [
      MascotPiece(path: Path(roundedRect: rect, cornerRadius: 1.5), fill: white, over: 2),
      MascotPiece(path: Path(CGRect(x: rect.minX + rect.width * 0.25, y: rect.minY + 1.5, width: 1.6, height: rect.height - 3)), fill: pen, silhouette: false),
    ]
  }
}

#if DEBUG
  /// Every mood at the sizes the app uses, for screenshots: launch with -mascotSheet
  /// (and -mascot moose for the moose).
  struct MascotSheet: View {
    var body: some View {
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
          ForEach(MascotMood.allCases, id: \.self) { mood in
            VStack(spacing: 10) {
              Mascot(mood: mood).frame(width: 84)
              HStack(alignment: .bottom, spacing: 14) {
                Mascot(mood: mood).frame(width: 46)
                Mascot(mood: mood).frame(width: 28)
              }
              Text(String(describing: mood)).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
          }
        }
        .padding(16)
      }
      .background(Theme.desk.ignoresSafeArea())
    }
  }
#endif

#if DEBUG
  #Preview {
    MascotSheet()
  }
#endif
