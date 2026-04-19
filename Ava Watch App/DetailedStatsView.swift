import SwiftUI

/// Second page — swipe up from the main screen to see detailed stat values,
/// what each stat is computed from, and the current streak.
struct DetailedStatsView: View {
    let state: AvaState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                statList
                streakSection
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.black)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.name)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Today's gauges")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
        }
    }

    // MARK: Stat list

    private var statList: some View {
        VStack(spacing: 8) {
            ForEach(CoreStat.allCases) { stat in
                DetailedStatRow(stat: stat, value: state.value(for: stat))
            }
        }
    }

    // MARK: Streak

    private var streakSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Streak")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .textCase(.uppercase)
                .tracking(0.5)

            HStack(spacing: 8) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(colors: [.orange, .red], startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: .orange.opacity(0.7), radius: 4)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(state.streakDays)")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        Text(state.streakDays == 1 ? "day" : "days")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Text(streakBlurb)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
        }
    }

    private var streakBlurb: String {
        switch state.streakDays {
        case 0:       "hit all four gauges to start a streak"
        case 1...2:   "keep it up. don't embarrass us."
        case 3...6:   "getting somewhere. barely."
        case 7...13:  "a whole week. astonishing."
        case 14...29: "two weeks. I'm almost impressed."
        default:      "try not to ruin this now."
        }
    }
}

// MARK: - Detailed Stat Row

struct DetailedStatRow: View {
    let stat: CoreStat
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: stat.iconName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(stat.color)
                    .frame(width: 14)
                VStack(alignment: .leading, spacing: 0) {
                    Text(stat.displayName)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                    Text(stat.detailDescription)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Spacer()
                Text("\(Int(value * 100))%")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .monospacedDigit()
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Color.white.opacity(0.12))
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [stat.color.opacity(0.75), stat.color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(2, geo.size.width * value))
                }
            }
            .frame(height: 4)
        }
    }
}

#Preview {
    DetailedStatsView(state: AvaState())
}
