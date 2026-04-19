import Foundation

/// Picks what Ava says right now, based on current stat state + streak warmth.
///
/// **Tsundere warmth scales with streak days**:
///   - `.cold`  (streak 0\u20136):     sharp, dismissive, default mode
///   - `.warming` (streak 7\u201313):   still sassy but occasional grudging respect
///   - `.soft` (streak 14+):       sarcastic shell with real affection underneath
///
/// Line pools are grouped by situation. For each situation we have one array
/// per warmth level, so a high-streak user sees a different pool than a fresh
/// user in the same state.
///
/// Marked `@MainActor` because it reads the (main-actor-isolated) `AvaState`.
@MainActor
enum AvaDialog {

    enum Warmth { case cold, warming, soft }

    static func warmth(for streakDays: Int) -> Warmth {
        switch streakDays {
        case 0..<7:   .cold
        case 7..<14:  .warming
        default:      .soft
        }
    }

    /// Returns a single sass line appropriate for the current state.
    /// Called by ConversationManager on each idle tick and on event triggers.
    static func line(for state: AvaState, trigger: Trigger = .idle) -> String {
        let w = warmth(for: state.streakDays)
        let pool = pool(for: state, trigger: trigger, warmth: w)
        return pool.randomElement() ?? "..."
    }

    /// Why we're picking a line. Events jump the queue; `.idle` is the default
    /// chatter when nothing else happened.
    enum Trigger {
        case idle
        case appOpened
        case goalCompleted(name: String)
        case goalMissed(name: String)
        case streakMilestone(days: Int)
        case streakBroken
    }

    // MARK: - Pool selection

    private static func pool(for state: AvaState, trigger: Trigger, warmth w: Warmth) -> [String] {
        // Trigger-specific pools take priority over stat state.
        switch trigger {
        case .appOpened:
            return appOpenedLines[w] ?? []
        case .goalCompleted(let name):
            return goalCompletedLines(name: name, warmth: w)
        case .goalMissed(let name):
            return goalMissedLines(name: name, warmth: w)
        case .streakMilestone(let days):
            return streakMilestoneLines(days: days, warmth: w)
        case .streakBroken:
            return streakBrokenLines[w] ?? []
        case .idle:
            break
        }

        // State-aware idle chatter.
        let lowCount = state.countBelow(AvaState.criticalThreshold)
        let low = state.lowestStat
        let avg = state.stats.values.reduce(0, +) / Double(state.stats.count)

        if lowCount >= 2 {
            return multiCriticalLines[w] ?? []
        }

        if low.value < AvaState.criticalThreshold {
            switch low.stat {
            case .rest:      return tiredLines[w] ?? []
            case .nutrition: return hungryLines[w] ?? []
            case .fitness:   return lazyLines[w] ?? []
            case .focus:     return unfocusedLines[w] ?? []
            }
        }

        if avg >= 0.75 && state.streakDays >= 7 {
            return thrivingLines[w] ?? []
        }

        if low.value < AvaState.warningThreshold {
            // Mild grumble for the weakest stat — softer than critical.
            switch low.stat {
            case .rest:      return sleepyMildLines[w] ?? []
            case .nutrition: return peckishLines[w] ?? []
            case .fitness:   return sluggishLines[w] ?? []
            case .focus:     return distractedLines[w] ?? []
            }
        }

        return neutralLines[w] ?? []
    }

    // MARK: - Parameterised pools

    private static func goalCompletedLines(name: String, warmth w: Warmth) -> [String] {
        switch w {
        case .cold:
            return [
                "\(name). fine.",
                "you did \(name). don't expect a parade.",
                "\(name). took you long enough.",
            ]
        case .warming:
            return [
                "\(name). not bad.",
                "\(name). I'm keeping count.",
                "\(name) done. hmph.",
            ]
        case .soft:
            return [
                "\(name). I knew you could.",
                "proud of you. don't tell anyone I said that.",
                "\(name). this is a good look on you.",
            ]
        }
    }

    private static func goalMissedLines(name: String, warmth w: Warmth) -> [String] {
        switch w {
        case .cold:
            return [
                "still no \(name). cool.",
                "\(name). did it just vanish from your brain?",
                "about the \(name) thing. no? thought so.",
            ]
        case .warming:
            return [
                "\(name). fell off the list I see.",
                "you skipped \(name). I'll forget you said you would.",
                "\(name). maybe tomorrow?",
            ]
        case .soft:
            return [
                "\(name). off day. try again.",
                "skipped \(name). happens.",
                "I'll pretend I didn't see you miss \(name).",
            ]
        }
    }

    private static func streakMilestoneLines(days: Int, warmth w: Warmth) -> [String] {
        let base: [String]
        switch days {
        case 7:   base = ["seven days. a whole week. astonishing.", "one week streak. don't ruin it."]
        case 14:  base = ["two weeks. I'm almost impressed.", "fourteen days. huh."]
        case 30:  base = ["thirty days. show off.", "a month. I'd clap, but I'm busy."]
        case 100: base = ["one hundred days. who ARE you.", "100. okay, fine, I'm impressed."]
        default:  base = ["\(days) days. noted."]
        }
        return base
    }

    // MARK: - Line pools

    private static let neutralLines: [Warmth: [String]] = [
        .cold: [
            "oh. you again.",
            "what.",
            "ugh.",
            "pet me or leave.",
            "don't just stare.",
            "yes? hello?",
            "I was busy.",
            "make it quick.",
        ],
        .warming: [
            "hey, loser.",
            "present and accounted for.",
            "back for more, huh.",
            "go on then.",
            "do something useful.",
        ],
        .soft: [
            "oh, it's you.",
            "hey.",
            "missed me?",
            "do your thing. I'll judge.",
            "good to see you. sort of.",
        ],
    ]

    private static let appOpenedLines: [Warmth: [String]] = [
        .cold: [
            "oh cool, you opened the app.",
            "wow, a whole tap. thanks.",
            "back already?",
        ],
        .warming: [
            "hey. miss me?",
            "there you are.",
            "checking in? fine.",
        ],
        .soft: [
            "hey. about time.",
            "you came back.",
            "glad you opened it. don't tell anyone.",
        ],
    ]

    private static let tiredLines: [Warmth: [String]] = [
        .cold: [
            "you look like I feel.",
            "go to sleep. seriously.",
            "did you sleep? at all?",
            "you're a ghost today.",
            "zero hours of sleep. impressive.",
        ],
        .warming: [
            "please sleep tonight.",
            "your eyes are doing a thing.",
            "go to bed. I'll wait.",
        ],
        .soft: [
            "you need rest. real rest.",
            "please, get some sleep.",
            "I'll be here in the morning. bed. now.",
        ],
    ]

    private static let sleepyMildLines: [Warmth: [String]] = [
        .cold: [
            "bedtime's on the horizon.",
            "looking a bit tired.",
        ],
        .warming: [
            "rest up tonight, yeah?",
            "early night, maybe?",
        ],
        .soft: [
            "take it easy tonight.",
            "wind down soon.",
        ],
    ]

    private static let hungryLines: [Warmth: [String]] = [
        .cold: [
            "feed me. I'm not asking.",
            "you're ignoring your calories again.",
            "eat something. anything.",
            "your daily target isn't a suggestion.",
        ],
        .warming: [
            "you're under, you know.",
            "go find food.",
            "eat, weirdo.",
        ],
        .soft: [
            "please eat. just a little.",
            "nutrition's low. take care of it.",
        ],
    ]

    private static let peckishLines: [Warmth: [String]] = [
        .cold: [
            "could eat more.",
            "halfway to your target. barely.",
        ],
        .warming: [
            "a snack would help.",
            "eat something balanced?",
        ],
        .soft: [
            "top up when you can.",
        ],
    ]

    private static let lazyLines: [Warmth: [String]] = [
        .cold: [
            "you walked today. barely.",
            "the move ring is crying.",
            "motion? never heard of her.",
            "your watch thinks you're a statue.",
        ],
        .warming: [
            "go for a walk. please.",
            "stretch at least.",
            "close a ring, any ring.",
        ],
        .soft: [
            "a small walk would help.",
            "let's close a ring together.",
        ],
    ]

    private static let sluggishLines: [Warmth: [String]] = [
        .cold: [
            "below target. as per.",
            "a few more steps wouldn't kill you.",
        ],
        .warming: [
            "nearly there, slacker.",
            "push the move ring.",
        ],
        .soft: [
            "a bit more movement today.",
        ],
    ]

    private static let unfocusedLines: [Warmth: [String]] = [
        .cold: [
            "no commits. no notes. vacation?",
            "what have you been DOING.",
            "output: zero. vibes: poor.",
            "nothing got shipped. embarrassing.",
        ],
        .warming: [
            "let's get one thing done.",
            "pick a task. any task.",
            "focus. please. for me.",
        ],
        .soft: [
            "you've got this. one thing at a time.",
            "take a breath, then go.",
        ],
    ]

    private static let distractedLines: [Warmth: [String]] = [
        .cold: [
            "drifting, I see.",
            "focus is fading.",
        ],
        .warming: [
            "one more task then break.",
            "lock in for a bit.",
        ],
        .soft: [
            "small step, big effect.",
        ],
    ]

    private static let multiCriticalLines: [Warmth: [String]] = [
        .cold: [
            "you are a disaster today.",
            "all stats down. cool cool cool.",
            "is this a bit?",
            "we are in shambles.",
        ],
        .warming: [
            "rough day. come on.",
            "pick one thing and fix it.",
            "it's bad. but not unfixable.",
        ],
        .soft: [
            "hey. one thing at a time.",
            "I know it's a lot. breathe.",
            "we'll handle it. slowly.",
        ],
    ]

    private static let thrivingLines: [Warmth: [String]] = [
        .cold: [
            "don't let it go to your head.",
            "you're. on. fire. but whatever.",
            "impressive. disturbing.",
        ],
        .warming: [
            "this is your best self. note it.",
            "keep it up, hotshot.",
            "on a roll.",
        ],
        .soft: [
            "you're glowing today.",
            "this is you at your best.",
            "I'm so proud. ugh, forget I said that.",
        ],
    ]

    private static let streakBrokenLines: [Warmth: [String]] = [
        .cold: [
            "streak. dead. typical.",
            "we had a thing going. you ruined it.",
            "back to zero. congrats.",
        ],
        .warming: [
            "streak broke. we'll start over.",
            "we had a good run. try again.",
        ],
        .soft: [
            "streak's done. it's okay.",
            "start a new one tomorrow.",
        ],
    ]
}
