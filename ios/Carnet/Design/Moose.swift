import SwiftUI

/// The young Québec moose ("orignal"), the shortlisted second mascot. Drawn for small sizes: flat
/// paddle antlers, a long drooping muzzle and a heavy outline, pale fur, and the red pen as the
/// only accent. It acts out the same moods as the ink drop.
enum MooseArt {
  private typealias P = MascotPiece

  private static let fur = Color(UIColor(hex: 0xD6D0C6))
  private static let muzzle = Color(UIColor(hex: 0x8F887E))
  private static let outline: CGFloat = 6

  static func pieces(for mood: MascotMood, time: Double, compact: Bool) -> [MascotPiece] {
    let prop: CGFloat = compact ? 1.35 : 1
    // The head drops a little when asleep or after a failed check.
    let headDrop: CGFloat = mood == .asleep ? 5 : mood == .failed ? 4 : 0
    let head = CGAffineTransform(translationX: 0, y: headDrop)
    // Antlers droop when asleep or after a failed check, and lift a little at a mistake.
    let antlerTilt: Double = switch mood {
    case .failed: 26
    case .asleep: 14
    case .spotted, .highlighting: -6
    default: 0
    }
    let earTilt: Double = switch mood {
    case .spotted: -38
    case .failed, .asleep: 22
    default: 0
    }

    var base: [P] = []
    func furPiece(_ path: Path) -> P { P(path: path, fill: fur, under: outline) }

    if mood == .writing, compact {
      base += P.page(CGRect(x: 66, y: 92, width: 30, height: 18))
    }

    // Legs, body and arms
    base.append(furPiece(Path(roundedRect: CGRect(x: 35, y: 92, width: 12, height: 16), cornerRadius: 4)))
    base.append(furPiece(Path(roundedRect: CGRect(x: 53, y: 92, width: 12, height: 16), cornerRadius: 4)))
    base.append(furPiece(Path(ellipseIn: CGRect(x: 25, y: 56, width: 50, height: 44))))
    let (holding, other) = hands(mood)
    switch mood {
    case .asleep:
      base.append(furPiece(P.line([CGPoint(x: 30, y: 76), CGPoint(x: 40, y: 88)], width: 10)))
      base.append(furPiece(P.line([CGPoint(x: 70, y: 76), CGPoint(x: 60, y: 88)], width: 10)))
    case .failed:
      base.append(furPiece(P.line([CGPoint(x: 29, y: 72), CGPoint(x: 22, y: 94)], width: 10)))
      base.append(furPiece(P.line([CGPoint(x: 71, y: 72), CGPoint(x: 78, y: 94)], width: 10)))
    default:
      base.append(furPiece(P.line([CGPoint(x: 30, y: 72), other], width: 10)))
      base.append(furPiece(P.line([CGPoint(x: 70, y: 72), holding], width: 10)))
    }

    // Antlers: a stem and a flat paddle with three rounded points, mirrored.
    for side in [CGFloat(-1), 1] {
      var antler = Path()
      antler.addPath(P.line([CGPoint(x: 41, y: 25), CGPoint(x: 30, y: 17)], width: 7))
      antler.addEllipse(in: CGRect(x: 9, y: 8, width: 26, height: 14))
      for c in [CGPoint(x: 12, y: 9), CGPoint(x: 20, y: 5.5), CGPoint(x: 28, y: 5)] {
        antler.addPath(P.dot(c, 4.3))
      }
      let pivot = CGPoint(x: 41, y: 25)
      var t = CGAffineTransform(translationX: pivot.x, y: pivot.y).rotated(by: antlerTilt * .pi / 180).translatedBy(x: -pivot.x, y: -pivot.y)
      if side > 0 { t = t.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 100, ty: 0)) }
      // Each part is its own piece so overlapping parts never cancel out.
      for part in parts(of: antler) {
        base.append(furPiece(part.applying(t).applying(head)))
      }
    }

    // Ears and head
    for side in [CGFloat(-1), 1] {
      let ear = Path(ellipseIn: CGRect(x: -8, y: -4.5, width: 16, height: 9))
      var t = CGAffineTransform(rotationAngle: (-22 + earTilt) * .pi / 180).concatenating(CGAffineTransform(translationX: 26, y: 33))
      if side > 0 { t = t.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 100, ty: 0)) }
      base.append(furPiece(ear.applying(t).applying(head)))
    }
    base.append(furPiece(Path(ellipseIn: CGRect(x: 30, y: 20, width: 40, height: 38)).applying(head)))

    var pieces = base
    // The long drooping muzzle, outlined on its own so it reads against the head.
    // Narrow at the bridge and wide at the end, hanging below the jaw like a moose's nose.
    var nose = Path()
    nose.move(to: CGPoint(x: 43, y: 38))
    nose.addLine(to: CGPoint(x: 57, y: 38))
    nose.addCurve(to: CGPoint(x: 67, y: 62), control1: CGPoint(x: 62, y: 44), control2: CGPoint(x: 68, y: 52))
    nose.addCurve(to: CGPoint(x: 50, y: 73), control1: CGPoint(x: 66, y: 70), control2: CGPoint(x: 58, y: 73))
    nose.addCurve(to: CGPoint(x: 33, y: 62), control1: CGPoint(x: 42, y: 73), control2: CGPoint(x: 34, y: 70))
    nose.addCurve(to: CGPoint(x: 43, y: 38), control1: CGPoint(x: 32, y: 52), control2: CGPoint(x: 38, y: 44))
    nose.closeSubpath()
    pieces.append(P(path: nose.applying(head), fill: muzzle, over: 3))
    for x in [40.0, 55.0] {
      pieces.append(P(path: Path(ellipseIn: CGRect(x: x, y: 59, width: 5, height: 6.5)).applying(head), fill: P.ink, silhouette: false))
    }
    pieces += face(mood, time: time, compact: compact).map { P(path: $0.path.applying(head), fill: $0.fill, over: $0.over, silhouette: false) }

    // Props, held in a fur hoof.
    switch mood {
    case .asleep:
      pieces += P.sleepMarks(at: CGPoint(x: 76, y: 52), scale: compact ? 1.3 : 1)
    case .failed:
      pieces += P.pen(at: CGPoint(x: 86, y: 108), angle: -94, scale: prop, hand: nil)
    case .highlighting:
      pieces += P.highlighter(at: holding, angle: 200, scale: compact ? 1.5 : 1, hand: fur, handRadius: 6)
    default:
      let tap = mood == .thinking ? 7 * sin(time * 6) : 0
      let angle: Double = switch mood {
      case .writing: -28
      case .happy: 22
      case .spotted: 200
      case .thinking: 12 + tap
      default: 6
      }
      pieces += P.pen(at: holding, angle: angle, scale: prop, hand: fur, handRadius: 6)
    }
    if mood != .asleep, mood != .failed {
      pieces.append(P(path: P.dot(other, 6), fill: fur, under: outline))
    }
    if mood == .thinking {
      pieces += P.thoughtDots([CGPoint(x: 84, y: 50), CGPoint(x: 91, y: 41), CGPoint(x: 97, y: 31)], time: time, scale: compact ? 1.3 : 1)
    }
    if mood == .spotted {
      pieces += P.bang(at: CGPoint(x: 5, y: 32), scale: compact ? 1.4 : 1)
    }
    return pieces
  }

  private static func hands(_ mood: MascotMood) -> (holding: CGPoint, other: CGPoint) {
    let holding: CGPoint = switch mood {
    case .spotted, .highlighting: CGPoint(x: 88, y: 58)
    case .writing: CGPoint(x: 88, y: 92)
    case .happy: CGPoint(x: 84, y: 90)
    default: CGPoint(x: 82, y: 84)
    }
    let other = mood == .happy || mood == .highlighting ? CGPoint(x: 14, y: 62) : CGPoint(x: 18, y: 90)
    return (holding, other)
  }

  /// Splits a combined path back into its closed parts.
  private static func parts(of path: Path) -> [Path] {
    var out: [Path] = []
    var current = Path()
    path.forEach { element in
      switch element {
      case let .move(to: p):
        if !current.isEmpty { out.append(current) }
        current = Path()
        current.move(to: p)
      case let .line(to: p): current.addLine(to: p)
      case let .quadCurve(to: p, control: c): current.addQuadCurve(to: p, control: c)
      case let .curve(to: p, control1: c1, control2: c2): current.addCurve(to: p, control1: c1, control2: c2)
      case .closeSubpath: current.closeSubpath()
      }
    }
    if !current.isEmpty { out.append(current) }
    return out
  }

  /// Eyes, brows and mouth, in ink on the fur and muzzle.
  private static func face(_ mood: MascotMood, time: Double, compact: Bool) -> [(path: Path, fill: Color, over: CGFloat)] {
    let ink = MascotPiece.ink, white = MascotPiece.white
    let eyes = [CGPoint(x: 40, y: 32), CGPoint(x: 60, y: 32)]
    let stroke = { (p: Path, width: CGFloat) in p.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)) }
    var out: [(Path, Color, CGFloat)] = []

    switch mood {
    case .happy:
      for c in eyes {
        var arc = Path()
        arc.move(to: CGPoint(x: c.x - 4.5, y: c.y + 1.5))
        arc.addQuadCurve(to: CGPoint(x: c.x + 4.5, y: c.y + 1.5), control: CGPoint(x: c.x, y: c.y - 5))
        out.append((stroke(arc, 2.8), ink, 0))
      }
    case .asleep:
      for c in eyes {
        var arc = Path()
        arc.move(to: CGPoint(x: c.x - 4.5, y: c.y - 1))
        arc.addQuadCurve(to: CGPoint(x: c.x + 4.5, y: c.y - 1), control: CGPoint(x: c.x, y: c.y + 4.5))
        out.append((stroke(arc, 2.8), ink, 0))
      }
    case .failed:
      for c in eyes {
        var x = Path()
        x.move(to: CGPoint(x: c.x - 3.5, y: c.y - 3.5)); x.addLine(to: CGPoint(x: c.x + 3.5, y: c.y + 3.5))
        x.move(to: CGPoint(x: c.x + 3.5, y: c.y - 3.5)); x.addLine(to: CGPoint(x: c.x - 3.5, y: c.y + 3.5))
        out.append((stroke(x, compact ? 3.6 : 2.8), ink, 0))
      }
    default:
      let look: CGPoint = switch mood {
      case .thinking: CGPoint(x: 1.8 * sin(time * 2.2), y: -2.4)
      case .writing: CGPoint(x: 1.8, y: 2.4)
      case .highlighting: CGPoint(x: 1.8, y: -2.2)
      case .spotted: .zero
      default: CGPoint(x: 0.5, y: 0.5)
      }
      let grow: CGFloat = (compact ? 1.15 : 1) * (mood == .spotted ? 1.15 : 1)
      for c in eyes {
        out.append((Path(ellipseIn: CGRect(x: c.x - 5 * grow, y: c.y - 6 * grow, width: 10 * grow, height: 12 * grow)), white, 2))
        out.append((MascotPiece.dot(CGPoint(x: c.x + look.x, y: c.y + look.y), 2.9 * grow), ink, 0))
      }
      if mood == .spotted {
        var brows = Path()
        for c in eyes {
          brows.move(to: CGPoint(x: c.x - 5, y: c.y - 11))
          brows.addQuadCurve(to: CGPoint(x: c.x + 5, y: c.y - 11), control: CGPoint(x: c.x, y: c.y - 15))
        }
        out.append((stroke(brows, 2.6), ink, 0))
      }
    }

    // Mouth on the muzzle, under the nostrils.
    let m = CGPoint(x: 50, y: 69)
    switch mood {
    case .happy, .highlighting:
      var smile = Path()
      smile.move(to: CGPoint(x: m.x - 6, y: m.y - 1.5))
      smile.addQuadCurve(to: CGPoint(x: m.x + 6, y: m.y - 1.5), control: CGPoint(x: m.x, y: m.y + 4.5))
      out.append((stroke(smile, 2.6), ink, 0))
    case .spotted:
      out.append((Path(ellipseIn: CGRect(x: m.x - 2.5, y: m.y - 2.5, width: 5, height: 5.5)), ink, 0))
    case .failed:
      var frown = Path()
      frown.move(to: CGPoint(x: m.x - 5, y: m.y + 1.5))
      frown.addQuadCurve(to: CGPoint(x: m.x + 5, y: m.y + 1.5), control: CGPoint(x: m.x, y: m.y - 3))
      out.append((stroke(frown, 2.4), ink, 0))
    case .asleep, .thinking:
      var dash = Path()
      dash.move(to: CGPoint(x: m.x - 3, y: m.y)); dash.addLine(to: CGPoint(x: m.x + 3, y: m.y))
      out.append((stroke(dash, 2.4), ink, 0))
    default:
      var smile = Path()
      smile.move(to: CGPoint(x: m.x - 4, y: m.y - 1))
      smile.addQuadCurve(to: CGPoint(x: m.x + 4, y: m.y - 1), control: CGPoint(x: m.x, y: m.y + 3))
      out.append((stroke(smile, 2.4), ink, 0))
    }
    return out
  }
}
