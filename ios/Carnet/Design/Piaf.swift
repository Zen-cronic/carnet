import SwiftUI

/// Carnet's mascot: a house sparrow ("piaf") holding the teacher's red pen.
/// Drawn from circles and ellipses so it scales cleanly and follows the check:
/// it waits, thinks while the model runs, smiles at a clean sentence, points at mistakes,
/// and sleeps when the on-device model is not available.
struct Piaf: View {
  enum Mood: Equatable {
    case idle
    /// Looking down at a page with the pen ready to write (the empty state).
    case writing
    case thinking
    case happy
    case spotted
    case asleep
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
      // A small hop when it finds something, or when the sentence is clean. Skipped under Reduce Motion.
      guard !reduceMotion, new == .spotted || new == .happy else { return }
      withAnimation(.easeOut(duration: 0.14)) { hop = -10 }
      withAnimation(.easeIn(duration: 0.22).delay(0.14)) { hop = 0 }
    }
    .accessibilityHidden(true)
  }

  private static let outline = Color(UIColor(hex: 0x111111))
  private static let feather = Color(UIColor(hex: 0x8A5A3B))
  private static let wingFeather = Color(UIColor(hex: 0x6E4128))
  private static let belly = Color(UIColor(hex: 0xF3DFB8))
  private static let beak = Color(UIColor(hex: 0xF29A1F))
  /// A house sparrow's grey crown and pale cheeks: what tells it apart from an owl.
  private static let crown = Color(UIColor(hex: 0x8E8E8E))
  private static let cheek = Color(UIColor(hex: 0xF7F1E6))
  private static let eyeWhite = Color.white
  private static let pen = Color(UIColor(hex: 0xD7261E))
  /// On a dark desk the bird gets a light sticker edge so its black outline and legs stay visible.
  private static let stickerEdge = Color(UIColor(hex: 0xF2F2F2))

  private func draw(in context: inout GraphicsContext, time: Double) {
    let line = StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
    let o = Self.outline

    let dark = colorScheme == .dark
    if dark {
      let edge = StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)
      for shape in [Path(ellipseIn: CGRect(x: 14, y: 12, width: 72, height: 88)), Path(ellipseIn: CGRect(x: 8, y: 50, width: 22, height: 36)), Path(ellipseIn: CGRect(x: 70, y: 50, width: 22, height: 36))] {
        context.stroke(shape, with: .color(Self.stickerEdge), style: edge)
      }
    }

    // Legs
    var legs = Path()
    for x in [40.0, 60.0] {
      legs.move(to: CGPoint(x: x, y: 98))
      legs.addLine(to: CGPoint(x: x, y: 106))
      legs.move(to: CGPoint(x: x - 4, y: 107))
      legs.addLine(to: CGPoint(x: x + 4, y: 107))
    }
    context.stroke(legs, with: .color(dark ? Self.stickerEdge : o), style: line)

    // Tail: a short wedge behind the body, low on the left, the way a sparrow perches.
    var tail = Path()
    tail.move(to: CGPoint(x: 24, y: 80))
    tail.addLine(to: CGPoint(x: 2, y: 98))
    tail.addLine(to: CGPoint(x: 12, y: 102))
    tail.addLine(to: CGPoint(x: 32, y: 88))
    tail.closeSubpath()
    if dark { context.stroke(tail, with: .color(Self.stickerEdge), style: StrokeStyle(lineWidth: 8, lineJoin: .round)) }
    context.fill(tail, with: .color(Self.wingFeather))
    context.stroke(tail, with: .color(o), style: line)

    // Wings sit behind the body.
    let leftWing = Path(ellipseIn: CGRect(x: 8, y: 50, width: 22, height: 36))
    let rightWing = Path(ellipseIn: CGRect(x: 70, y: 50, width: 22, height: 36))
    for wing in [leftWing, rightWing] {
      context.fill(wing, with: .color(Self.wingFeather))
      context.stroke(wing, with: .color(o), style: line)
    }

    // Body and belly
    let body = Path(ellipseIn: CGRect(x: 14, y: 12, width: 72, height: 88))
    context.fill(body, with: .color(Self.feather))
    var bellyContext = context
    bellyContext.clip(to: body)
    bellyContext.fill(Path(ellipseIn: CGRect(x: 22, y: 62, width: 56, height: 46)), with: .color(Self.belly))
    // Grey crown over the top of the head, pale cheeks behind the eyes.
    bellyContext.fill(Path(ellipseIn: CGRect(x: 22, y: 4, width: 56, height: 26)), with: .color(Self.crown))
    bellyContext.fill(Path(ellipseIn: CGRect(x: 14, y: 34, width: 16, height: 18)), with: .color(Self.cheek))
    bellyContext.fill(Path(ellipseIn: CGRect(x: 70, y: 34, width: 16, height: 18)), with: .color(Self.cheek))
    context.stroke(body, with: .color(o), style: line)

    // Black bib under the beak
    context.fill(Path(ellipseIn: CGRect(x: 40, y: 55, width: 20, height: 13)), with: .color(o))

    // Eyes: two big round eyes set apart, the mascot's signature.
    let eyes = [CGPoint(x: 37, y: 40), CGPoint(x: 63, y: 40)]
    let r = 10.5
    switch mood {
    case .happy:
      for c in eyes {
        let w = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        context.fill(w, with: .color(Self.eyeWhite))
        context.stroke(w, with: .color(o), style: line)
        var arc = Path()
        arc.addArc(center: CGPoint(x: c.x, y: c.y + 4), radius: 6, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
        context.stroke(arc, with: .color(o), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
      }
    case .asleep:
      for c in eyes {
        let w = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        context.fill(w, with: .color(Self.belly))
        context.stroke(w, with: .color(o), style: line)
        var lid = Path()
        lid.move(to: CGPoint(x: c.x - 7, y: c.y + 1))
        lid.addLine(to: CGPoint(x: c.x + 7, y: c.y + 1))
        context.stroke(lid, with: .color(o), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
      }
    default:
      let look: CGPoint = switch mood {
      case .thinking: CGPoint(x: 3.5 * sin(time * 2.2), y: -3.5)
      case .spotted: CGPoint(x: 0, y: 0)
      case .writing: CGPoint(x: 3.5, y: 4)
      default: CGPoint(x: 1.2, y: 1)
      }
      for c in eyes {
        let w = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        context.fill(w, with: .color(Self.eyeWhite))
        context.stroke(w, with: .color(o), style: line)
        let p = CGPoint(x: c.x + look.x, y: c.y + look.y)
        context.fill(Path(ellipseIn: CGRect(x: p.x - 4.8, y: p.y - 4.8, width: 9.6, height: 9.6)), with: .color(o))
        context.fill(Path(ellipseIn: CGRect(x: p.x - 3.2, y: p.y - 3.4, width: 2.8, height: 2.8)), with: .color(.white))
      }
    }

    // Spotted a mistake: raised brows and a red "!" by its head.
    if mood == .spotted {
      var brows = Path()
      for c in eyes {
        brows.move(to: CGPoint(x: c.x - 7, y: c.y - 15))
        brows.addQuadCurve(to: CGPoint(x: c.x + 7, y: c.y - 15), control: CGPoint(x: c.x, y: c.y - 20))
      }
      context.stroke(brows, with: .color(o), style: StrokeStyle(lineWidth: 3, lineCap: .round))
      let bang = Path(roundedRect: CGRect(x: 6, y: 2, width: 6, height: 16), cornerRadius: 3)
      context.fill(bang, with: .color(Self.pen))
      context.fill(Path(ellipseIn: CGRect(x: 6, y: 21, width: 6, height: 6)), with: .color(Self.pen))
    }

    // Beak
    var beak = Path()
    beak.move(to: CGPoint(x: 43, y: 50))
    beak.addLine(to: CGPoint(x: 57, y: 50))
    beak.addLine(to: CGPoint(x: 50, y: 61))
    beak.closeSubpath()
    context.fill(beak, with: .color(Self.beak))
    context.stroke(beak, with: .color(o), style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))

    // The red pen, held by the right wing. Raised when it found a mistake, tapping while thinking.
    guard mood != .asleep else { return }
    let tap = mood == .thinking ? 4 * sin(time * 6) : 0
    let angle: Double = switch mood {
    case .spotted: 12
    case .writing: -40
    case .happy: -15
    default: 24 + tap
    }
    var penContext = context
    // Raised, the pen sits outside the body so it never crosses the face.
    penContext.translateBy(x: mood == .spotted ? 89 : mood == .writing ? 86 : 84, y: mood == .spotted ? 50 : mood == .writing ? 80 : 74)
    penContext.rotate(by: .degrees(angle))
    let barrel = Path(roundedRect: CGRect(x: -3.5, y: -30, width: 7, height: 32), cornerRadius: 3.5)
    penContext.fill(barrel, with: .color(Self.pen))
    penContext.stroke(barrel, with: .color(o), style: StrokeStyle(lineWidth: 2.4))
    var tip = Path()
    tip.move(to: CGPoint(x: -3.5, y: 2))
    tip.addLine(to: CGPoint(x: 3.5, y: 2))
    tip.addLine(to: CGPoint(x: 0, y: 9))
    tip.closeSubpath()
    penContext.fill(tip, with: .color(.white))
    penContext.stroke(tip, with: .color(o), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
    var clip = Path()
    clip.move(to: CGPoint(x: 3.5, y: -26))
    clip.addLine(to: CGPoint(x: 6, y: -26))
    clip.addLine(to: CGPoint(x: 6, y: -12))
    penContext.stroke(clip, with: .color(o), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    // The wing tip over the pen, so the bird holds it.
    let hand = Path(ellipseIn: mood == .spotted ? CGRect(x: 80, y: 42, width: 14, height: 12) : CGRect(x: 76, y: 66, width: 14, height: 12))
    context.fill(hand, with: .color(Self.wingFeather))
    context.stroke(hand, with: .color(o), style: StrokeStyle(lineWidth: 2.6))
  }
}

#Preview {
  HStack {
    ForEach([Piaf.Mood.idle, .thinking, .happy, .spotted, .asleep], id: \.self) { Piaf(mood: $0).frame(width: 70) }
  }
  .padding()
  .background(Theme.desk)
}

extension Piaf.Mood: Hashable {}
