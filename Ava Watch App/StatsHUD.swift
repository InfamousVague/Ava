import SwiftUI

/// The top HUD: 4 stat gauges + name / streak indicator.
struct StatsHUD: View {
    let state: AvaState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            gauges
            identityRow
        }
        .padding(.horizontal, 18)
        .padding(.top, 15)
        .shadow(color: .black.opacity(0.85), radius: 2, x: 0, y: 0)
        .shadow(color: .black.opacity(0.7), radius: 5, x: 0, y: 1)
    }

    // MARK: Gauges

    private var gauges: some View {
        HStack(spacing: 10) {
            ForEach(CoreStat.allCases) { stat in
                StatGauge(stat: stat, value: state.value(for: stat))
            }
        }
    }

    // MARK: Identity Row

    private var identityRow: some View {
        HStack(spacing: 4) {
            Text(state.name)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))

            if state.streakDays > 0 {
                Text("·")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))

                StreakBadge(days: state.streakDays)
            }

            Spacer(minLength: 4)
        }
    }
}

// MARK: - Streak Badge

/// Small flame + day count shown in the HUD and detail view.
struct StreakBadge: View {
    let days: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.orange, .red],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            Text("\(days)")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .monospacedDigit()
            Text(days == 1 ? "day" : "days")
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
        }
    }
}

// MARK: - Stat Gauge (circle ring with icon centered)

struct StatGauge: View {
    let stat: CoreStat
    let value: Double

    private let diameter: CGFloat = 22
    private let lineWidth: CGFloat = 2.2
    private let iconSize: CGFloat = 9

    /// Toggles forever via `withAnimation(.repeatForever)` so the low-stat
    /// pulse runs without putting an `.animation(...)` on the whole view
    /// (which would leak onto the trim value and cause it to bounce).
    @State private var pulseDimmed = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: max(0.0001, value))
                .stroke(
                    LinearGradient(
                        colors: [stat.color.opacity(0.75), stat.color],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: stat.color.opacity(isLow ? 0.7 : 0.25), radius: isLow ? 2 : 0.5)

            Image(systemName: stat.iconName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(stat.color)
        }
        .frame(width: diameter, height: diameter)
        .opacity(isLow && pulseDimmed ? 0.55 : 1.0)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                pulseDimmed = true
            }
        }
    }

    private var isLow: Bool { value < 0.3 }
}
