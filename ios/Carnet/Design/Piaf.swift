import SwiftUI

/// Carnet's mascot: a house sparrow ("piaf") holding the teacher's red pen.
/// Drawn from circles and ellipses so it scales cleanly and follows the check:
/// it waits, thinks while the model runs, smiles at a clean sentence, points at mistakes,
/// and sleeps when the on-device model is not available.
struct Piaf: View {
  enum Mood: Equatable {
    case idle
    case thinking
    case happy
    case spotted
    case asleep
  }

  var mood: Mood = .idle
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme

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
    .accessibilityHidden(true)
  }

  private static let outline = Color(UIColor(hex: 0x111111))
  private static let feather = Color(UIColor(hex: 0x8A5A3B))
  private static let wingFeather = Color(UIColor(hex: 0x6E4128))
  private static let belly = Color(UIColor(hex: 0xF3DFB8))
  private static let beak = Color(UIColor(hex: 0xF29A1F))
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
    context.stroke(body, with: .color(o), style: line)

    // Black bib under the beak
    context.fill(Path(ellipseIn: CGRect(x: 43, y: 52, width: 14, height: 11)), with: .color(o))

    // Eyes: two big touching circles, the sparrow's signature.
    let eyes = [CGPoint(x: 37, y: 38), CGPoint(x: 63, y: 38)]
    let r = 13.0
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
      case .thinking: CGPoint(x: 4 * sin(time * 2.2), y: -4.5)
      case .spotted: CGPoint(x: 3.5, y: 4.5)
      default: CGPoint(x: 1.5, y: 1)
      }
      for c in eyes {
        let w = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        context.fill(w, with: .color(Self.eyeWhite))
        context.stroke(w, with: .color(o), style: line)
        let p = CGPoint(x: c.x + look.x, y: c.y + look.y)
        context.fill(Path(ellipseIn: CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11)), with: .color(o))
        context.fill(Path(ellipseIn: CGRect(x: p.x - 3.6, y: p.y - 3.8, width: 3, height: 3)), with: .color(.white))
      }
    }

    // Beak
    var beak = Path()
    beak.move(to: CGPoint(x: 44, y: 49))
    beak.addLine(to: CGPoint(x: 56, y: 49))
    beak.addLine(to: CGPoint(x: 50, y: 57))
    beak.closeSubpath()
    context.fill(beak, with: .color(Self.beak))
    context.stroke(beak, with: .color(o), style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))

    // The red pen, held by the right wing. Raised when it found a mistake, tapping while thinking.
    guard mood != .asleep else { return }
    let tap = mood == .thinking ? 4 * sin(time * 6) : 0
    let angle: Double = switch mood {
    case .spotted: 12
    case .happy: -15
    default: 24 + tap
    }
    var penContext = context
    // Raised, the pen sits outside the body so it never crosses the face.
    penContext.translateBy(x: mood == .spotted ? 89 : 84, y: mood == .spotted ? 50 : 74)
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
