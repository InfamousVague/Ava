import SwiftUI

struct ConversationView: View {
    let lines: [ConversationLine]

    /// Opacity fade amount per step away from the bottom.
    /// Newest line (bottom) = 1.0, each one up loses this much.
    private let fadePerStep: Double = 0.28

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                let stepsFromBottom = Double(lines.count - 1 - index)
                let opacity = max(0.05, 1.0 - stepsFromBottom * fadePerStep)

                Text(line.text)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .opacity(opacity)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    // Layered shadows for legibility on top of Ava
                    .shadow(color: .black.opacity(0.9), radius: 3, x: 0, y: 0)
                    .shadow(color: .black.opacity(0.8), radius: 6, x: 0, y: 1)
                    .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 2)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .bottom)),
                        removal: .opacity.combined(with: .move(edge: .top))
                    ))
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 4)
        // Keep the stack anchored to its bottom edge so new content pushes up
        .frame(maxWidth: .infinity, alignment: .bottom)
    }
}
