import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Drives the currently-playing animation and manages smooth crossfades
/// when switching between animations.
///
/// Usage:
/// ```
/// @State var animator = AvaAnimator()
/// AvaView(animator: animator)
/// animator.play(.laughing)  // crossfades from whatever was playing
/// ```
@MainActor
@Observable
final class AvaAnimator {
    /// The animation currently in the foreground.
    private(set) var current: AvaAnimation

    /// The animation we're crossfading AWAY from, or nil when no transition
    /// is in progress. When set, the view draws `previous` underneath `current`
    /// and cross-fades to `current` via `transitionProgress`.
    private(set) var previous: AvaAnimation?

    /// 0 = showing previous, 1 = fully on current. SwiftUI animates this.
    var transitionProgress: Double = 1.0

    /// Pre-loaded frames for current + previous animations. Using UIImage
    /// refs only — decoding is lazy, so the memory cost is just the file
    /// handles (small) until rendered.
    private(set) var currentFrames: [UIImage] = []
    private(set) var previousFrames: [UIImage] = []

    /// Duration of the crossfade between animations, in seconds.
    static let transitionDuration: Double = 0.25

    init(initial: AvaAnimation = .idle) {
        self.current = initial
        self.currentFrames = Self.loadFrames(for: initial)
    }

    /// Switch to a new animation, crossfading from the current one.
    /// No-op if the requested animation is already playing.
    func play(_ animation: AvaAnimation) {
        guard animation != current else { return }
        previous = current
        previousFrames = currentFrames
        current = animation
        currentFrames = Self.loadFrames(for: animation)
        transitionProgress = 0
        withAnimation(.easeInOut(duration: Self.transitionDuration)) {
            transitionProgress = 1.0
        }
        // Drop the previous-frames reference once the fade completes so we
        // aren't holding two animations' worth of UIImages forever.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.transitionDuration * 1.1 * 1_000_000_000))
            guard let self else { return }
            if self.transitionProgress >= 1.0 {
                self.previous = nil
                self.previousFrames = []
            }
        }
    }

    /// Load all frame images for an animation from the bundle.
    /// Frames are expected at `Animations/<slug>/frame_NNN.png`.
    private static func loadFrames(for animation: AvaAnimation) -> [UIImage] {
        let bundle = Bundle.main
        let subdir = "Animations/\(animation.rawValue)"

        // Enumerate instead of counting: the loop length varies per animation
        // (the frame-diff search picks whatever length gives the seamless loop).
        guard let urls = bundle.urls(forResourcesWithExtension: "png", subdirectory: subdir) else {
            return []
        }
        let sortedUrls = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return sortedUrls.compactMap { UIImage(contentsOfFile: $0.path) }
    }
}
