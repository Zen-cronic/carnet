import SwiftUI

/// The sparrow at full size, acting out a state: waiting to mark a page, pleased with a clean
/// sentence, or asleep when the on-device model can't run. Everything is drawn, nothing is an image.
struct PiafScene: View {
  enum Kind {
    /// Nothing written yet: pen ready over a blank page.
    case waiting
    /// Nothing flagged: pleased, pen down.
    case clean
    /// Apple's on-device model is unavailable: asleep.
    case asleep
  }

  let kind: Kind

  var body: some View {
    HStack(alignment: .bottom, spacing: 0) {
      switch kind {
      case .waiting:
        Piaf(mood: .writing)
          .frame(width: 128)
        BlankSheet()
          .frame(width: 76, height: 94)
          .padding(.leading, -18)
      case .clean:
        // Pleased, but no tick: nothing flagged is not a promise that nothing is wrong.
        Piaf(mood: .happy)
          .frame(width: 136)
      case .asleep:
        Piaf(mood: .asleep)
          .frame(width: 128)
        VStack(alignment: .leading, spacing: -4) {
          Text("z").font(Theme.display(34))
          Text("z").font(Theme.display(26)).padding(.leading, 14)
          Text("z").font(Theme.display(18)).padding(.leading, 26)
        }
        .foregroundStyle(Theme.muted)
        .padding(.bottom, 92)
        .padding(.leading, -6)
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityHidden(true)
  }
}

/// A blank notebook page with its red margin, for the sparrow to write on.
struct BlankSheet: View {
  var body: some View {
    ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.page)
      RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.ink, lineWidth: 2.5)
      VStack(spacing: 13) {
        ForEach(0 ..< 5, id: \.self) { _ in
          Rectangle().fill(Theme.ruling).frame(height: 1.5)
        }
      }
      .padding(.top, 18)
      .padding(.horizontal, 6)
      Rectangle().fill(Theme.pen).frame(width: 2).padding(.leading, 16).padding(.vertical, 2.5)
    }
  }
}

#Preview {
  VStack(spacing: 40) {
    PiafScene(kind: .waiting)
    PiafScene(kind: .clean)
    PiafScene(kind: .asleep)
  }
  .padding()
  .background(Theme.desk)
}
