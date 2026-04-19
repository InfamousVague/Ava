import SwiftUI

struct ContentView: View {
    @State private var conversation = ConversationManager()
    @State private var avaState = AvaState()
    @State private var animator = AvaAnimator()
    @State private var healthKit = HealthKitProvider()

    var body: some View {
        TabView {
            MainView(conversation: conversation, state: avaState, animator: animator)
            DetailedStatsView(state: avaState)
        }
        .tabViewStyle(.verticalPage)
        .onAppear {
            conversation.connect(state: avaState)
            conversation.startCycle()
            startLiveUpdates()
        }
    }

    /// One task kicks off three loops:
    ///   1. Ask HealthKit for permission, then pull fitness + rest now.
    ///   2. Re-pull HealthKit every 5 minutes so gauges stay fresh.
    ///   3. Every 20\u201335s, pick the idle animation that matches current state.
    private func startLiveUpdates() {
        Task { @MainActor in
            try? await healthKit.requestAuthorization()
            await avaState.refreshFromHealthKit(healthKit)
            animator.play(avaState.idleAnimation)
        }

        // Stat refresh loop
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                await avaState.refreshFromHealthKit(healthKit)
            }
        }

        // Idle-animation re-roll loop \u2014 picks a fresh loop periodically so
        // the character feels alive (and switches if stats cross a threshold).
        Task { @MainActor in
            while !Task.isCancelled {
                let delay = Int.random(in: 20...35)
                try? await Task.sleep(for: .seconds(delay))
                animator.play(avaState.idleAnimation)
            }
        }
    }
}

/// Primary screen: HUD + Ava render + rolling conversation.
struct MainView: View {
    let conversation: ConversationManager
    let state: AvaState
    let animator: AvaAnimator

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
                .ignoresSafeArea()

            // Ava fills the screen behind the HUD/conversation.
            AvaView(animator: animator)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            // Top scrim — dark gradient fade so the HUD reads cleanly.
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.75),
                        Color.black.opacity(0.55),
                        Color.black.opacity(0.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 85)
                .ignoresSafeArea(.all, edges: .horizontal)
                .allowsHitTesting(false)
                Spacer()
            }

            // HUD pinned to top-leading; fits in the space left of the system time
            StatsHUD(state: state)

            // Conversation pinned to the bottom
            VStack {
                Spacer()
                ConversationView(lines: conversation.lines)
            }
        }
        .ignoresSafeArea()
    }
}

#Preview {
    ContentView()
}
