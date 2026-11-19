import SwiftUI

/// The ink drop at full size, acting out a state: leaning over a page with the pen ready,
/// pleased with a clean sentence, or asleep when the on-device model can't run. Everything is
/// drawn, nothing is an image.
struct GoutteScene: View {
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
        Goutte(mood: .writing)
          .frame(width: 120)
        BlankSheet()
          .frame(width: 76, height: 94)
          .padding(.leading, -14)
      case .clean:
        // Pleased, but no tick: nothing flagged is not a promise that nothing is wrong.
        Goutte(mood: .happy)
          .frame(width: 128)
      case .asleep:
        Goutte(mood: .asleep)
        VStack(alignment: .leading, spacing: -4) {
          Text("z").font(Theme.display(22))
          Text("z").font(Theme.display(16)).padding(.leading, 8)
        }
        .foregroundStyle(Theme.muted)
        .padding(.bottom, 40)
        .padding(.leading, -8)
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityHidden(true)
  }
}

/// A blank notebook page with its red margin, for the ink drop to write on.
struct BlankSheet: View {
  var body: some View {
    ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.page)
      RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.ink, lineWidth: 2.5)
      VStack(spacing: 13) {
        ForEach(0 ..< 5, id: \.self) { _ in
          // Neutral lines, so the page still reads on the dark desk.
          Rectangle().fill(Theme.ink.opacity(0.16)).frame(height: 1.5)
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
    GoutteScene(kind: .waiting)
    GoutteScene(kind: .clean)
    GoutteScene(kind: .asleep)
  }
  .padding()
  .background(Theme.desk)
}
