import SwiftUI

/// Carnet's mascot: a drop of black ink ("goutte d'encre") holding the teacher's red pen.
/// Its silhouette carries each state, so it reads even at 58 pt: the tip curls into a question and a
/// trail of dots rises while the model runs, stands straight up when it spots a mistake, the drop slumps into a
/// on its side when the on-device model is asleep and spills when a check fails. When the dictionary
/// overrules the model it holds up the yellow highlighter. Drawn from curves, no image files.
struct Goutte: View {
  enum Mood: Hashable {
    /// Text typed, waiting for Check.
    case idle
    /// Nothing written yet: leaning over a page with the pen ready.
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

  var mood: Mood = .idle
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @State private var hop: CGFloat = 0

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: mood != .thinking || reduceMotion)) { timeline in
      let t = timeline.date.timeIntervalSinceReferenceDate
      Canvas { context, size in
        let s = min(size.width / 100, size.height / 112)
        context.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 112 * s) / 2)
        context.scaleBy(x: s, y: s)
        draw(in: &context, time: mood == .thinking && !reduceMotion ? t : 0)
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

  // Illustration colours. Ink and pen match Theme in light mode. The drop stays black in dark mode
  // and gets a light edge instead, so it keeps its identity on the dark desk.
  private static let ink = Color(UIColor(hex: 0x111111))
  private static let white = Color.white
  private static let pen = Color(UIColor(hex: 0xD7261E))
  private static let highlighter = Color(UIColor(hex: 0xFAC609))
  private static let edge = Color(UIColor(hex: 0xF2F2F2))

  /// Where the drop's tip sits and how it curls: 0 is a straight point, 1 a small curl,
  /// 2 a question-mark hook. A negative direction curls it to the left.
  private struct Shape {
    var tip = CGPoint(x: 50, y: 14)
    var curl: CGFloat = 1
    var curlDirection: CGFloat = 1
    var center = CGPoint(x: 50, y: 76)
    var radius = CGSize(width: 31, height: 30)
    /// Degrees, around the feet.
    var lean: Double = 0
  }

  private func shape(time: Double) -> Shape {
    switch mood {
    case .idle: Shape()
    case .writing: Shape(curl: 1, lean: 3)
    case .thinking: Shape(tip: CGPoint(x: 50 + 1.5 * sin(time * 1.6), y: 16), curl: 2)
    case .happy: Shape(tip: CGPoint(x: 50, y: 12), curl: 0.6)
    case .spotted: Shape(tip: CGPoint(x: 50, y: 6), curl: 0.7)
    case .highlighting: Shape(tip: CGPoint(x: 50, y: 8), curl: 0.7)
    case .asleep: Shape()
    case .failed: Shape(tip: CGPoint(x: 46, y: 26), curl: 1.2, curlDirection: -1, center: CGPoint(x: 50, y: 82), radius: CGSize(width: 32, height: 25), lean: -9)
    }
  }

  private func draw(in context: inout GraphicsContext, time: Double) {
    let dark = colorScheme == .dark
    let s = shape(time: time)

    // Spilled ink and the dropped pen stay level on the ground when the drop leans.
    if mood == .failed {
      drawSpill(in: &context, dark: dark)
    }

    var body = context
    if mood == .asleep {
      // Asleep: the same drop, lying on its side with its tip on the ground.
      body.translateBy(x: 58, y: 84)
      body.rotate(by: .degrees(-72))
      body.scaleBy(x: 0.82, y: 0.82)
      body.translateBy(x: -50, y: -76)
    } else {
      body.translateBy(x: 50, y: 108)
      body.rotate(by: .degrees(s.lean))
      body.translateBy(x: -50, y: -108)
    }

    // Everything black is one silhouette: drop, curl, arms and feet. Each part is filled on its own,
    // so overlapping parts never cancel each other out.
    let parts = [dropPath(s), curlPath(s).strokedPath(StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))] + limbParts(s)
    if dark {
      for part in parts {
        body.stroke(part, with: .color(Self.edge), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
      }
    }
    for part in parts {
      body.fill(part, with: .color(Self.ink))
    }

    // The face stays level, even when the drop lies down.
    if mood == .asleep {
      drawFace(in: &context, shape: Shape(center: CGPoint(x: 62, y: 84)), time: time)
    } else {
      drawFace(in: &body, shape: s, time: time)
    }

    // Thinking: a trail of three dots rises from its head, lighting up in turn.
    if mood == .thinking {
      let dots: [(CGPoint, CGFloat)] = [(CGPoint(x: 80, y: 30), 2.8), (CGPoint(x: 88, y: 20), 3.6), (CGPoint(x: 95, y: 8), 4.4)]
      for (i, dot) in dots.enumerated() {
        let pulse = time == 0 ? 1 : 0.45 + 0.55 * max(0, sin(time * 3 - Double(i) * 0.9))
        let r = dot.1
        let circle = Path(ellipseIn: CGRect(x: dot.0.x - r, y: dot.0.y - r, width: 2 * r, height: 2 * r))
        if dark { context.stroke(circle, with: .color(Self.edge), style: StrokeStyle(lineWidth: 3)) }
        context.fill(circle, with: .color(Self.ink.opacity(pulse)))
      }
    }

    switch mood {
    case .asleep:
      break
    case .failed:
      // The pen it dropped, lying in front of the spill.
      drawPen(in: &context, at: CGPoint(x: 86, y: 108), angle: -94, held: false)
    case .highlighting:
      drawHighlighter(in: &body, at: CGPoint(x: 90, y: 56), angle: 200)
    default:
      let tap = mood == .thinking ? 7 * sin(time * 6) : 0
      let (hand, angle): (CGPoint, Double) = switch mood {
      case .writing: (CGPoint(x: 90, y: 96), -28)
      case .happy: (CGPoint(x: 84, y: 92), 22)
      case .spotted: (CGPoint(x: 90, y: 56), 200)
      case .thinking: (CGPoint(x: 84, y: 86), 12 + tap)
      default: (CGPoint(x: 84, y: 86), 6)
      }
      drawPen(in: &body, at: hand, angle: angle)
    }

    // Spotted a mistake: a red "!" by its head.
    if mood == .spotted {
      context.fill(Path(roundedRect: CGRect(x: 14, y: 6, width: 6.5, height: 18), cornerRadius: 3.25), with: .color(Self.pen))
      context.fill(Path(ellipseIn: CGRect(x: 14, y: 27, width: 6.5, height: 6.5)), with: .color(Self.pen))
    }
  }

  /// A teardrop from the tip down to a round bulb.
  private func dropPath(_ s: Shape) -> Path {
    let t = s.tip, c = s.center, rx = s.radius.width, ry = s.radius.height
    let rise = c.y - t.y
    var p = Path()
    p.move(to: t)
    p.addCurve(to: CGPoint(x: c.x + rx, y: c.y), control1: CGPoint(x: t.x + 0.22 * rx, y: t.y + 0.42 * rise), control2: CGPoint(x: c.x + rx, y: c.y - 0.8 * ry))
    p.addCurve(to: CGPoint(x: c.x, y: c.y + ry), control1: CGPoint(x: c.x + rx, y: c.y + 0.56 * ry), control2: CGPoint(x: c.x + 0.56 * rx, y: c.y + ry))
    p.addCurve(to: CGPoint(x: c.x - rx, y: c.y), control1: CGPoint(x: c.x - 0.56 * rx, y: c.y + ry), control2: CGPoint(x: c.x - rx, y: c.y + 0.56 * ry))
    p.addCurve(to: t, control1: CGPoint(x: c.x - rx, y: c.y - 0.8 * ry), control2: CGPoint(x: t.x - 0.22 * rx, y: t.y + 0.42 * rise))
    p.closeSubpath()
    return p
  }

  /// The curl at the tip: a small flick, or a question-mark hook while thinking.
  private func curlPath(_ s: Shape) -> Path {
    var p = Path()
    guard s.curl > 0 else { return p }
    let k = s.curl, d = s.curlDirection, t = s.tip
    p.move(to: CGPoint(x: t.x, y: t.y + 2))
    p.addCurve(to: CGPoint(x: t.x + d * 7 * k, y: t.y - 5 * k), control1: CGPoint(x: t.x, y: t.y - 4 * k), control2: CGPoint(x: t.x + d * 3 * k, y: t.y - 6 * k))
    p.addQuadCurve(to: CGPoint(x: t.x + d * 6 * k, y: t.y + 1.5 * k), control: CGPoint(x: t.x + d * 11 * k, y: t.y - 2 * k))
    return p
  }

  /// The hand that holds the pen or highlighter, and the other hand.
  private var hands: (holding: CGPoint, other: CGPoint) {
    let raised = mood == .happy || mood == .highlighting
    let holding: CGPoint = switch mood {
    case .spotted, .highlighting: CGPoint(x: 90, y: 56)
    case .writing: CGPoint(x: 90, y: 96)
    case .happy: CGPoint(x: 84, y: 92)
    default: CGPoint(x: 84, y: 86)
    }
    return (holding, raised ? CGPoint(x: 11, y: 70) : CGPoint(x: 13, y: 94))
  }

  private func limbParts(_ s: Shape) -> [Path] {
    let arm = StrokeStyle(lineWidth: 6, lineCap: .round)
    func line(_ a: CGPoint, _ b: CGPoint) -> Path {
      var p = Path()
      p.move(to: a)
      p.addLine(to: b)
      return p.strokedPath(arm)
    }
    func dot(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
    let feet = [Path(ellipseIn: CGRect(x: 34, y: 101, width: 13, height: 8)), Path(ellipseIn: CGRect(x: 53, y: 101, width: 13, height: 8))]
    switch mood {
    case .asleep:
      // Lying down, arms and feet tucked in.
      return []
    case .failed:
      // Arms hang down, empty-handed.
      return [line(CGPoint(x: 21, y: 84), CGPoint(x: 15, y: 98)), line(CGPoint(x: 79, y: 84), CGPoint(x: 85, y: 98))] + feet
    default:
      let (holding, other) = hands
      return [line(CGPoint(x: 21, y: 82), other), dot(other, 4), line(CGPoint(x: 78, y: 80), holding), dot(holding, 4.5)] + feet
    }
  }

  private func drawFace(in context: inout GraphicsContext, shape s: Shape, time: Double) {
    let eyeY = s.center.y - (mood == .asleep ? -2 : 4)
    let eyes = [CGPoint(x: s.center.x - 10.5, y: eyeY), CGPoint(x: s.center.x + 10.5, y: eyeY)]
    let w = Self.white
    let lid = StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round)

    switch mood {
    case .happy:
      // Eyes closed in two smile arcs.
      for c in eyes {
        var arc = Path()
        arc.move(to: CGPoint(x: c.x - 6, y: c.y + 2))
        arc.addQuadCurve(to: CGPoint(x: c.x + 6, y: c.y + 2), control: CGPoint(x: c.x, y: c.y - 7))
        context.stroke(arc, with: .color(w), style: lid)
      }
    case .asleep:
      for c in eyes {
        var line = Path()
        line.move(to: CGPoint(x: c.x - 6, y: c.y))
        line.addLine(to: CGPoint(x: c.x + 6, y: c.y))
        context.stroke(line, with: .color(w), style: lid)
      }
    case .failed:
      for c in eyes {
        var x = Path()
        x.move(to: CGPoint(x: c.x - 4.5, y: c.y - 4.5)); x.addLine(to: CGPoint(x: c.x + 4.5, y: c.y + 4.5))
        x.move(to: CGPoint(x: c.x + 4.5, y: c.y - 4.5)); x.addLine(to: CGPoint(x: c.x - 4.5, y: c.y + 4.5))
        context.stroke(x, with: .color(w), style: lid)
      }
    default:
      let look: CGPoint = switch mood {
      case .thinking: CGPoint(x: 2.6 * sin(time * 2.2), y: -3.6)
      case .writing: CGPoint(x: 2.8, y: 3.6)
      case .highlighting: CGPoint(x: 2.8, y: -3.2)
      case .spotted: .zero
      default: CGPoint(x: 0.8, y: 0.8)
      }
      let size = mood == .spotted ? CGSize(width: 16, height: 19) : CGSize(width: 14, height: 17)
      for c in eyes {
        context.fill(Path(ellipseIn: CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)), with: .color(w))
        let p = CGPoint(x: c.x + look.x, y: c.y + look.y)
        let r = mood == .spotted ? 3.6 : 4.2
        context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(Self.ink))
      }
      if mood == .spotted {
        // Raised brows, white on the ink.
        var brows = Path()
        for c in eyes {
          brows.move(to: CGPoint(x: c.x - 6, y: c.y - 14))
          brows.addQuadCurve(to: CGPoint(x: c.x + 6, y: c.y - 14), control: CGPoint(x: c.x, y: c.y - 19))
        }
        context.stroke(brows, with: .color(w), style: StrokeStyle(lineWidth: 3, lineCap: .round))
      }
    }

    // Mouth
    let m = CGPoint(x: s.center.x, y: eyeY + 15)
    switch mood {
    case .happy, .highlighting:
      var smile = Path()
      smile.move(to: CGPoint(x: m.x - 6.5, y: m.y - 2))
      smile.addQuadCurve(to: CGPoint(x: m.x + 6.5, y: m.y - 2), control: CGPoint(x: m.x, y: m.y + 7))
      smile.closeSubpath()
      context.fill(smile, with: .color(w))
    case .spotted:
      context.fill(Path(ellipseIn: CGRect(x: m.x - 3, y: m.y - 3, width: 6, height: 7)), with: .color(w))
    case .failed:
      var frown = Path()
      frown.move(to: CGPoint(x: m.x - 5, y: m.y + 1))
      frown.addQuadCurve(to: CGPoint(x: m.x + 5, y: m.y + 1), control: CGPoint(x: m.x, y: m.y - 4))
      context.stroke(frown, with: .color(w), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
    case .asleep:
      break
    case .thinking:
      var dash = Path()
      dash.move(to: CGPoint(x: m.x - 3, y: m.y)); dash.addLine(to: CGPoint(x: m.x + 3, y: m.y))
      context.stroke(dash, with: .color(w), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
    default:
      var smile = Path()
      smile.move(to: CGPoint(x: m.x - 4, y: m.y - 1))
      smile.addQuadCurve(to: CGPoint(x: m.x + 4, y: m.y - 1), control: CGPoint(x: m.x, y: m.y + 4))
      context.stroke(smile, with: .color(w), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
    }
  }

  /// The red ballpoint, nib down at angle 0. The hand is drawn over the barrel so the drop holds it.
  private func drawPen(in context: inout GraphicsContext, at hand: CGPoint, angle: Double, held: Bool = true) {
    var pen = context
    pen.translateBy(x: hand.x, y: hand.y)
    pen.rotate(by: .degrees(angle))
    let outline = Self.ink
    let barrel = Path(roundedRect: CGRect(x: -3.5, y: -30, width: 7, height: 32), cornerRadius: 3.5)
    pen.fill(barrel, with: .color(Self.pen))
    pen.stroke(barrel, with: .color(outline), style: StrokeStyle(lineWidth: 2.2))
    var tip = Path()
    tip.move(to: CGPoint(x: -3.5, y: 2))
    tip.addLine(to: CGPoint(x: 3.5, y: 2))
    tip.addLine(to: CGPoint(x: 0, y: 9))
    tip.closeSubpath()
    pen.fill(tip, with: .color(Self.white))
    pen.stroke(tip, with: .color(outline), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
    var clip = Path()
    clip.move(to: CGPoint(x: 3.5, y: -26))
    clip.addLine(to: CGPoint(x: 6, y: -26))
    clip.addLine(to: CGPoint(x: 6, y: -12))
    pen.stroke(clip, with: .color(outline), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    if held {
      context.fill(Path(ellipseIn: CGRect(x: hand.x - 4.5, y: hand.y - 4.5, width: 9, height: 9)), with: .color(Self.ink))
    }
  }

  /// The yellow highlighter, chisel tip up, for "Corrected by dictionary".
  private func drawHighlighter(in context: inout GraphicsContext, at hand: CGPoint, angle: Double) {
    var h = context
    h.translateBy(x: hand.x, y: hand.y)
    h.rotate(by: .degrees(angle))
    let outline = Self.ink
    let barrel = Path(roundedRect: CGRect(x: -6, y: -26, width: 12, height: 28), cornerRadius: 3)
    h.fill(barrel, with: .color(Self.highlighter))
    h.stroke(barrel, with: .color(outline), style: StrokeStyle(lineWidth: 2.2))
    h.fill(Path(roundedRect: CGRect(x: -5, y: 2, width: 10, height: 4), cornerRadius: 1), with: .color(outline))
    var nib = Path()
    nib.move(to: CGPoint(x: -3.5, y: 6))
    nib.addLine(to: CGPoint(x: 3.5, y: 6))
    nib.addLine(to: CGPoint(x: 3.5, y: 10))
    nib.addLine(to: CGPoint(x: -3.5, y: 13))
    nib.closeSubpath()
    h.fill(nib, with: .color(Self.highlighter))
    h.stroke(nib, with: .color(outline), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
    context.fill(Path(ellipseIn: CGRect(x: hand.x - 4.5, y: hand.y - 4.5, width: 9, height: 9)), with: .color(Self.ink))
  }

  /// A failed check: a puddle and two drops of spilled ink under the drop.
  private func drawSpill(in context: inout GraphicsContext, dark: Bool) {
    var spill = Path()
    spill.addEllipse(in: CGRect(x: 14, y: 102, width: 70, height: 9))
    spill.addEllipse(in: CGRect(x: 4, y: 104, width: 7, height: 5))
    spill.addEllipse(in: CGRect(x: 87, y: 101, width: 6, height: 5))
    if dark {
      context.stroke(spill, with: .color(Self.edge), style: StrokeStyle(lineWidth: 4))
    }
    context.fill(spill, with: .color(Self.ink))
  }
}

#Preview {
  let moods: [Goutte.Mood] = [.idle, .writing, .thinking, .happy, .spotted, .asleep, .failed, .highlighting]
  VStack {
    HStack { ForEach(moods.prefix(4), id: \.self) { Goutte(mood: $0).frame(width: 70) } }
    HStack { ForEach(moods.suffix(4), id: \.self) { Goutte(mood: $0).frame(width: 70) } }
  }
  .padding()
  .background(Theme.desk)
}

#if DEBUG
  /// Every mood at the sizes the app uses, for screenshots: launch with -mascotSheet.
  struct GoutteSheet: View {
    private let moods: [(Goutte.Mood, String)] = [
      (.idle, "idle"), (.writing, "writing"), (.thinking, "thinking"), (.happy, "happy"),
      (.spotted, "spotted"), (.asleep, "asleep"), (.failed, "failed"), (.highlighting, "highlighting"),
    ]

    var body: some View {
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 12) {
          ForEach(moods, id: \.1) { mood, name in
            VStack(spacing: 10) {
              Goutte(mood: mood).frame(width: 84)
              HStack(alignment: .bottom, spacing: 14) {
                Goutte(mood: mood).frame(width: 46)
                Goutte(mood: mood).frame(width: 28)
              }
              Text(name).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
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
