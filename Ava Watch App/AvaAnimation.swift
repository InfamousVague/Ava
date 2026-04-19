import Foundation

/// Which pre-rendered Ava animation to play.
///
/// Raw value matches the subdirectory name under `Resources/Animations/`.
/// Each animation is a loop of PNG frames captured at 30fps that loops seamlessly.
enum AvaAnimation: String, CaseIterable, Sendable {
    case idle
    case idleTalking = "idle_talking"
    case yes
    case no

    // Positive
    case happy, excited, love, laughing, sassy, smug, winking

    // Low energy
    case sad, crying, tired, sleeping, yawning, bored

    // Negative / reactive
    case angry, grumpy, surprised, confused, embarrassed, eating

    /// Frame rate the frames were captured at (matches render.js FPS).
    static let fps: Double = 30

    /// Number of frames in each loop (all animations are 8s at 30fps = 240 frames
    /// except the occasional 4s or 6s loop the frame-diff search picked). We
    /// look up the real count from the bundle at runtime — this is a fallback.
    static let defaultFrameCount: Int = 240
}
