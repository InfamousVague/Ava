import SwiftUI

/// Renders the currently-playing Ava animation. Uses TimelineView to step the
/// frame index at the animation's native frame rate, and draws the previous
/// animation underneath during a crossfade.
struct AvaView: View {
    let animator: AvaAnimator

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / AvaAnimation.fps, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let currentFrames = animator.currentFrames
            let previousFrames = animator.previousFrames

            ZStack {
                // Previous animation fades OUT during transition.
                if let previous = animator.previous, !previousFrames.isEmpty {
                    let frameIdx = Self.frameIndex(t: t, count: previousFrames.count)
                    Image(uiImage: previousFrames[frameIdx])
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .opacity(1.0 - animator.transitionProgress)
                        .id("ava-previous-\(previous.rawValue)")
                }

                // Current animation fades IN during transition, then stays at 1.
                if !currentFrames.isEmpty {
                    let frameIdx = Self.frameIndex(t: t, count: currentFrames.count)
                    Image(uiImage: currentFrames[frameIdx])
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .opacity(animator.transitionProgress)
                        .id("ava-current-\(animator.current.rawValue)")
                }
            }
        }
    }

    /// Map wall-clock time to a frame index in the loop.
    private static func frameIndex(t: TimeInterval, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let scaled = t * AvaAnimation.fps
        let idx = Int(scaled.rounded(.down)) % count
        return idx < 0 ? idx + count : idx
    }
}
