import SwiftUI

/// The ink drop ("goutte d'encre"): a drop of blue fountain-pen ink holding a fountain pen.
/// The tip always keeps its curl, so the outline stays one character. The pose carries each state:
/// the curl becomes a question and dots rise while the model runs, the tip stands tall at a mistake,
/// it holds up the lime highlighter when the dictionary corrects the model, slumps asleep when the
/// on-device model is off, and spills its ink when a check fails.
enum InkDropArt {
  private typealias P = MascotPiece

  private struct Shape {
    var tip = CGPoint(x: 50, y: 14)
    var curl: CGFloat = 1
    var curlDirection: CGFloat = 1
    var center = CGPoint(x: 50, y: 76)
    var radius = CGSize(width: 31, height: 30)
    /// Degrees, around the feet.
    var lean: Double = 0
  }

  private static func shape(_ mood: MascotMood, time: Double) -> Shape {
    switch mood {
    case .idle: Shape()
    case .writing: Shape(lean: 3)
    case .thinking: Shape(tip: CGPoint(x: 50 + 1.5 * sin(time * 1.6), y: 16), curl: 2)
    case .happy: Shape(tip: CGPoint(x: 50, y: 12), curl: 0.8)
    case .spotted: Shape(tip: CGPoint(x: 50, y: 8), curl: 0.7)
    case .highlighting: Shape(tip: CGPoint(x: 50, y: 9), curl: 0.7)
    // Asleep: the same drop, slumped down and wider, its curl drooping to one side.
    case .asleep: Shape(tip: CGPoint(x: 42, y: 36), curl: 1.2, curlDirection: -1, center: CGPoint(x: 50, y: 80), radius: CGSize(width: 33, height: 27))
    case .failed: Shape(tip: CGPoint(x: 46, y: 26), curl: 1.2, curlDirection: -1, center: CGPoint(x: 50, y: 82), radius: CGSize(width: 32, height: 25), lean: -9)
    }
  }

  static func pieces(for mood: MascotMood, time: Double, compact: Bool) -> [MascotPiece] {
    let s = shape(mood, time: time)
    let prop: CGFloat = compact ? 1.35 : 1
    let lean = CGAffineTransform(translationX: 50, y: 108).rotated(by: s.lean * .pi / 180).translatedBy(x: -50, y: -108)
    let leaned = { (p: Path) in p.applying(lean) }
    let leanedPoint = { (p: CGPoint) in p.applying(lean) }

    var pieces: [P] = []

    // A failed check spills ink at its feet, level with the ground.
    if mood == .failed {
      for rect in [CGRect(x: 14, y: 102, width: 70, height: 9), CGRect(x: 4, y: 104, width: 7, height: 5), CGRect(x: 87, y: 101, width: 6, height: 5)] {
        pieces.append(P(path: Path(ellipseIn: rect), fill: P.pen, under: 4, darkFill: P.penDark))
      }
    }
    if mood == .writing, compact {
      pieces += P.page(CGRect(x: 66, y: 92, width: 30, height: 18))
    }

    // The silhouette: a blue drop with an ink outline, then the curl, arms and feet in ink.
    pieces.append(P(path: leaned(dropPath(s)), fill: P.pen, under: 8, darkFill: P.penDark))
    pieces.append(P(path: leaned(curlPath(s).strokedPath(StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))), fill: P.ink))
    let (holding, other) = hands(mood)
    switch mood {
    case .asleep:
      // Arms folded in, feet out front.
      pieces.append(P(path: P.line([CGPoint(x: 22, y: 86), CGPoint(x: 34, y: 92)], width: 6), fill: P.ink))
      pieces.append(P(path: P.line([CGPoint(x: 78, y: 86), CGPoint(x: 66, y: 92)], width: 6), fill: P.ink))
    case .failed:
      pieces.append(P(path: leaned(P.line([CGPoint(x: 21, y: 84), CGPoint(x: 15, y: 98)], width: 6)), fill: P.ink))
      pieces.append(P(path: leaned(P.line([CGPoint(x: 79, y: 84), CGPoint(x: 85, y: 98)], width: 6)), fill: P.ink))
    default:
      pieces.append(P(path: leaned(P.line([CGPoint(x: 21, y: 82), other], width: 6)), fill: P.ink))
      pieces.append(P(path: leaned(P.dot(other, 4)), fill: P.ink))
      pieces.append(P(path: leaned(P.line([CGPoint(x: 78, y: 80), holding], width: 6)), fill: P.ink))
    }
    let feetY: CGFloat = mood == .asleep ? 103 : 101
    for rect in [CGRect(x: 34, y: feetY, width: 13, height: 8), CGRect(x: 53, y: feetY, width: 13, height: 8)] {
      pieces.append(P(path: leaned(Path(ellipseIn: rect)), fill: P.ink))
    }

    // Props
    switch mood {
    case .asleep:
      pieces += P.sleepMarks(at: CGPoint(x: 56, y: 26), scale: compact ? 1.3 : 1)
    case .failed:
      pieces += P.pen(at: CGPoint(x: 86, y: 108), angle: -94, scale: prop, hand: nil)
    case .highlighting:
      pieces += P.highlighter(at: leanedPoint(holding), angle: 200, scale: compact ? 1.5 : 1)
    default:
      let tap = mood == .thinking ? 7 * sin(time * 6) : 0
      let angle: Double = switch mood {
      case .writing: -28
      case .happy: 22
      case .spotted: 200
      case .thinking: 12 + tap
      default: 6
      }
      pieces += P.pen(at: leanedPoint(holding), angle: angle, scale: prop)
    }
    if mood == .thinking {
      pieces += P.thoughtDots([CGPoint(x: 80, y: 30), CGPoint(x: 88, y: 20), CGPoint(x: 95, y: 9)], time: time, scale: compact ? 1.3 : 1)
    }
    if mood == .spotted {
      pieces += P.bang(at: CGPoint(x: 14, y: 8), scale: compact ? 1.5 : 1)
    }

    pieces += face(mood, shape: s, time: time, compact: compact).map { P(path: leaned($0.path), fill: $0.fill, silhouette: false) }
    return pieces
  }

  /// Headphones for the idle drop: a band over the top of the drop and a cup on each side.
  static var headphones: [MascotPiece] {
    var band = Path()
    band.move(to: CGPoint(x: 17, y: 70))
    band.addQuadCurve(to: CGPoint(x: 83, y: 70), control: CGPoint(x: 50, y: 6))
    return [
      MascotPiece(path: band.strokedPath(StrokeStyle(lineWidth: 5, lineCap: .round)), fill: MascotPiece.ink),
      MascotPiece(path: Path(roundedRect: CGRect(x: 9, y: 64, width: 13, height: 24), cornerRadius: 5), fill: MascotPiece.ink),
      MascotPiece(path: Path(roundedRect: CGRect(x: 78, y: 64, width: 13, height: 24), cornerRadius: 5), fill: MascotPiece.ink),
      MascotPiece(path: Path(roundedRect: CGRect(x: 18, y: 68, width: 4, height: 16), cornerRadius: 2), fill: MascotPiece.nibSteel, silhouette: false),
      MascotPiece(path: Path(roundedRect: CGRect(x: 78, y: 68, width: 4, height: 16), cornerRadius: 2), fill: MascotPiece.nibSteel, silhouette: false),
    ]
  }

  private static func hands(_ mood: MascotMood) -> (holding: CGPoint, other: CGPoint) {
    let raised = mood == .happy || mood == .highlighting
    let holding: CGPoint = switch mood {
    case .spotted, .highlighting: CGPoint(x: 90, y: 56)
    case .writing: CGPoint(x: 90, y: 96)
    case .happy: CGPoint(x: 84, y: 92)
    default: CGPoint(x: 84, y: 86)
    }
    return (holding, raised ? CGPoint(x: 11, y: 70) : CGPoint(x: 13, y: 94))
  }

  /// A teardrop from the tip down to a round bulb.
  private static func dropPath(_ s: Shape) -> Path {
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
  private static func curlPath(_ s: Shape) -> Path {
    var p = Path()
    let k = s.curl, d = s.curlDirection, t = s.tip
    p.move(to: CGPoint(x: t.x, y: t.y + 2))
    p.addCurve(to: CGPoint(x: t.x + d * 7 * k, y: t.y - 5 * k), control1: CGPoint(x: t.x, y: t.y - 4 * k), control2: CGPoint(x: t.x + d * 3 * k, y: t.y - 6 * k))
    p.addQuadCurve(to: CGPoint(x: t.x + d * 6 * k, y: t.y + 1.5 * k), control: CGPoint(x: t.x + d * 11 * k, y: t.y - 2 * k))
    return p
  }

  /// White eyes and mouth on the blue ink.
  private static func face(_ mood: MascotMood, shape s: Shape, time: Double, compact: Bool) -> [(path: Path, fill: Color)] {
    let w = MascotPiece.white, ink = MascotPiece.ink
    let eyeY = s.center.y - 4
    let eyes = [CGPoint(x: s.center.x - 10.5, y: eyeY), CGPoint(x: s.center.x + 10.5, y: eyeY)]
    let stroke = { (p: Path, width: CGFloat) in p.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)) }
    var out: [(Path, Color)] = []

    switch mood {
    case .happy:
      for c in eyes {
        var arc = Path()
        arc.move(to: CGPoint(x: c.x - 6, y: c.y + 2))
        arc.addQuadCurve(to: CGPoint(x: c.x + 6, y: c.y + 2), control: CGPoint(x: c.x, y: c.y - 7))
        out.append((stroke(arc, 3.4), w))
      }
    case .asleep:
      // Closed eyes: two downward arcs.
      for c in eyes {
        var arc = Path()
        arc.move(to: CGPoint(x: c.x - 6, y: c.y - 1))
        arc.addQuadCurve(to: CGPoint(x: c.x + 6, y: c.y - 1), control: CGPoint(x: c.x, y: c.y + 6))
        out.append((stroke(arc, 3.4), w))
      }
    case .failed:
      for c in eyes {
        var x = Path()
        x.move(to: CGPoint(x: c.x - 4.5, y: c.y - 4.5)); x.addLine(to: CGPoint(x: c.x + 4.5, y: c.y + 4.5))
        x.move(to: CGPoint(x: c.x + 4.5, y: c.y - 4.5)); x.addLine(to: CGPoint(x: c.x - 4.5, y: c.y + 4.5))
        out.append((stroke(x, compact ? 4.4 : 3.4), w))
      }
    default:
      let look: CGPoint = switch mood {
      case .thinking: CGPoint(x: 2.6 * sin(time * 2.2), y: -3.6)
      case .writing: CGPoint(x: 2.8, y: 3.6)
      case .highlighting: CGPoint(x: 2.8, y: -3.2)
      case .spotted: .zero
      default: CGPoint(x: 0.8, y: 0.8)
      }
      let grow: CGFloat = compact ? 1.15 : 1
      let size = mood == .spotted ? CGSize(width: 16 * grow, height: 19 * grow) : CGSize(width: 14 * grow, height: 17 * grow)
      for c in eyes {
        out.append((Path(ellipseIn: CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)), w))
        let r = (mood == .spotted ? 3.6 : 4.2) * grow
        out.append((MascotPiece.dot(CGPoint(x: c.x + look.x, y: c.y + look.y), r), ink))
      }
      if mood == .spotted {
        var brows = Path()
        for c in eyes {
          brows.move(to: CGPoint(x: c.x - 6, y: c.y - 14))
          brows.addQuadCurve(to: CGPoint(x: c.x + 6, y: c.y - 14), control: CGPoint(x: c.x, y: c.y - 19))
        }
        out.append((stroke(brows, 3), w))
      }
    }

    let m = CGPoint(x: s.center.x, y: eyeY + 15)
    switch mood {
    case .happy, .highlighting:
      var smile = Path()
      smile.move(to: CGPoint(x: m.x - 6.5, y: m.y - 2))
      smile.addQuadCurve(to: CGPoint(x: m.x + 6.5, y: m.y - 2), control: CGPoint(x: m.x, y: m.y + 7))
      smile.closeSubpath()
      out.append((smile, w))
    case .spotted:
      out.append((Path(ellipseIn: CGRect(x: m.x - 3, y: m.y - 3, width: 6, height: 7)), w))
    case .failed:
      var frown = Path()
      frown.move(to: CGPoint(x: m.x - 5, y: m.y + 1))
      frown.addQuadCurve(to: CGPoint(x: m.x + 5, y: m.y + 1), control: CGPoint(x: m.x, y: m.y - 4))
      out.append((stroke(frown, 2.6), w))
    case .asleep:
      out.append((Path(ellipseIn: CGRect(x: m.x - 2.5, y: m.y - 2, width: 5, height: 5)), w))
    case .thinking:
      var dash = Path()
      dash.move(to: CGPoint(x: m.x - 3, y: m.y)); dash.addLine(to: CGPoint(x: m.x + 3, y: m.y))
      out.append((stroke(dash, 2.6), w))
    default:
      var smile = Path()
      smile.move(to: CGPoint(x: m.x - 4, y: m.y - 1))
      smile.addQuadCurve(to: CGPoint(x: m.x + 4, y: m.y - 1), control: CGPoint(x: m.x, y: m.y + 4))
      out.append((stroke(smile, 2.6), w))
    }
    return out
  }
}
