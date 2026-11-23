import SwiftUI

/// Small everyday objects from a French learner's desk, drawn like the mascot: flat fills, the same ink
/// outline at the same weight (about 0.75 pt per drawing unit at the sizes used), and a light edge on
/// the dark desk. They decorate; they never carry meaning, so they are hidden from VoiceOver and at the
/// accessibility text sizes.
enum PropKind {
  /// A metro ticket, for the welcome example ("Je prends le bus.").
  case ticket
  /// A bottle of blue ink, beside the dictionary record's count.
  case inkBottle
  /// A paperclip holding the top of a page, on My mistakes.
  case paperclip

  /// The drawing box, in units.
  var box: CGSize {
    switch self {
    case .ticket: CGSize(width: 124, height: 68)
    case .inkBottle: CGSize(width: 60, height: 78)
    case .paperclip: CGSize(width: 34, height: 84)
    }
  }

  var pieces: [MascotPiece] {
    typealias P = MascotPiece
    switch self {
    case .ticket:
      var band = Path(roundedRect: CGRect(x: 6, y: 6, width: 24, height: 56), cornerRadius: 5)
      band.addRect(CGRect(x: 18, y: 6, width: 12, height: 56))
      return [
        P(path: Path(roundedRect: CGRect(x: 6, y: 6, width: 112, height: 56), cornerRadius: 5), fill: P.white, under: 8),
        P(path: band, fill: P.pen, silhouette: false, darkFill: P.penDark),
        // The magnetic stripe along the bottom, and two printed lines.
        P(path: Path(CGRect(x: 30, y: 44, width: 88, height: 8)), fill: P.ink, silhouette: false),
        P(path: Path(roundedRect: CGRect(x: 40, y: 16, width: 46, height: 5), cornerRadius: 2.5), fill: P.ink, silhouette: false),
        P(path: Path(roundedRect: CGRect(x: 40, y: 27, width: 28, height: 5), cornerRadius: 2.5), fill: P.ink, silhouette: false),
        // A small bus on the blue band, so it reads as a transit ticket, not a card.
        P(path: Path(roundedRect: CGRect(x: 9, y: 24, width: 18, height: 13), cornerRadius: 3), fill: P.white, silhouette: false),
        P(path: Path(CGRect(x: 11, y: 27, width: 14, height: 4)), fill: P.pen, silhouette: false, darkFill: P.penDark),
        P(path: P.dot(CGPoint(x: 13.5, y: 39), 2.6), fill: P.white, silhouette: false),
        P(path: P.dot(CGPoint(x: 22.5, y: 39), 2.6), fill: P.white, silhouette: false),
        // The validation punch: a small hole near the right edge.
        P(path: P.dot(CGPoint(x: 104, y: 22), 4.5), fill: P.ink, silhouette: false),
      ]
    case .inkBottle:
      return [
        // Cap, neck, then the bottle of blue ink with a white label.
        P(path: Path(roundedRect: CGRect(x: 18, y: 6, width: 24, height: 16), cornerRadius: 4), fill: P.ink, under: 8),
        P(path: Path(CGRect(x: 22, y: 20, width: 16, height: 10)), fill: P.ink, under: 8),
        P(path: Path(roundedRect: CGRect(x: 6, y: 28, width: 48, height: 44), cornerRadius: 10), fill: P.pen, under: 8, darkFill: P.penDark),
        P(path: Path(roundedRect: CGRect(x: 15, y: 40, width: 30, height: 20), cornerRadius: 3), fill: P.white, over: 2.5),
        P(path: Path(roundedRect: CGRect(x: 21, y: 48, width: 18, height: 4), cornerRadius: 2), fill: P.ink, silhouette: false),
      ]
    case .paperclip:
      var wire = Path()
      wire.move(to: CGPoint(x: 11, y: 62))
      wire.addLine(to: CGPoint(x: 11, y: 20))
      wire.addArc(center: CGPoint(x: 17, y: 20), radius: 6, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
      wire.addLine(to: CGPoint(x: 23, y: 70))
      wire.addArc(center: CGPoint(x: 15, y: 70), radius: 8, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
      wire.addLine(to: CGPoint(x: 7, y: 14))
      wire.addArc(center: CGPoint(x: 17, y: 14), radius: 10, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
      wire.addLine(to: CGPoint(x: 27, y: 56))
      return [P(path: wire.strokedPath(StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)), fill: P.nibSteel, under: 3)]
    }
  }
}

/// One prop at the width it is given, drawn with the mascot's renderer.
struct Prop: View {
  let kind: PropKind
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let box = kind.box
    Canvas { context, size in
      let s = min(size.width / box.width, size.height / box.height)
      context.translateBy(x: (size.width - box.width * s) / 2, y: (size.height - box.height * s) / 2)
      context.scaleBy(x: s, y: s)
      MascotPiece.render(kind.pieces, in: &context, dark: colorScheme == .dark)
    }
    .aspectRatio(box.width / box.height, contentMode: .fit)
    .accessibilityHidden(true)
  }
}
