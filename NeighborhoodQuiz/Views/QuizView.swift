import StoreKit
import SwiftUI

/// The game. A name at the top, the map below it, and three goes to put your finger on
/// the right place.
///
/// Nothing on the map says where anything is — the borders are drawn but no neighborhood
/// is named until the round has done with it — so the only way through is to know, or to
/// work it out from the streets, which is the same thing a block later.
struct QuizView: View {
    /// A state the screenshot runs need to see: a round played forward to a particular
    /// moment so the gallery shows the same thing every time.
    ///
    /// Only reachable by launch argument. A person playing gets `nil` and a round of
    /// ten drawn at random.
    enum Stage: String, CaseIterable {
        /// The menu a returning player opens on, with a wallet part-way to a first
        /// borough.
        case menu
        /// The same menu for a player who owns the whole city: all five boroughs and
        /// Anywhere on the row of choices, which is the most that row ever has to hold.
        case menuCity = "menu-city"
        /// A fresh question, nothing picked.
        case asking
        /// Somewhere picked, waiting on the button.
        case picked
        /// Two goes gone, two places crossed off, one go left.
        case narrowing
        /// Several found, the map filling in.
        case filling
        /// Three goes were not enough, and the round is showing where it was.
        case missed
        /// The end of it.
        case over
        /// A first-time player's first question, with the first tip up.
        case tutorial
        /// The same, something picked, and the tip about the Answer button.
        case tutorialPicked = "tutorial-picked"
        /// The end of that first round, with the last tip on its card.
        case tutorialOver = "tutorial-over"
        /// A first answer that missed, and the tip about tries with its Got it.
        case tutorialGoes = "tutorial-goes"
        /// The menu just after a first borough was bought, with the welcome still on.
        case menuNew = "menu-new"
        /// The end of a daily challenge.
        case dailyOver = "daily-over"
        /// The end of a friend's challenge, won.
        case challengeOver = "challenge-over"
        /// Practice, showing where a missed place is.
        case practice

        /// The tip a staged run shows, if it is one of the tutorial's.
        var tip: Tutorial.Step? {
            switch self {
            case .tutorial: return .pick
            case .tutorialPicked: return .answer
            case .tutorialOver: return .money
            case .tutorialGoes: return .goes(found: false)
            default: return nil
            }
        }
    }

    /// The places the gallery is played through, chosen to be recognisable rather than
    /// representative. A staged round always asks these, in this order. They are
    /// Manhattan's, which is why a staged run is pinned to Manhattan below.
    static let showcase = [
        "Greenwich Village", "SoHo", "Harlem", "Tribeca", "Chelsea",
        "Upper East Side", "East Village", "Times Square", "Chinatown", "Inwood",
    ]

    /// What the gallery's wallet holds before the staged round is paid for: part-way to
    /// a first borough, with a career behind it, so the rows have something to say.
    static let stagedWallet = Wallet(
        balance: 140, earned: 440, rounds: 11, best: [.borough(.manhattan): 46]
    )

    /// The gallery's wallet for the menu with every borough open.
    static let stagedCity = Wallet(
        balance: 90, earned: 4_090, rounds: 96, bought: Set(Borough.buyable),
        best: [
            .borough(.manhattan): 48, .borough(.brooklyn): 41, .borough(.queens): 33,
            .borough(.bronx): 29, .borough(.statenIsland): 22, .anywhere: 36,
        ]
    )

    /// The gallery's wallet for a player who has just moved to Brooklyn.
    static let stagedNewcomer: Wallet = {
        var wallet = Wallet(
            balance: 34, earned: 234, rounds: 6, bought: [.brooklyn], best: [.borough(.manhattan): 46]
        )
        wallet.play(.brooklyn)
        return wallet
    }()

    var stage: Stage?

    @Environment(\.colorScheme) private var colorScheme
    /// Apple's rating sheet. Asking is all this can do; whether it appears is Apple's.
    @Environment(\.requestReview) private var requestReview
    @Environment(\.openURL) private var openURL

    /// The money. A staged run gets one that remembers nothing, so the gallery shows the
    /// same numbers every time and a photograph of the game can never spend, add to or
    /// inherit what a real player has earned.
    @State private var bank: Bank
    /// The two screens that come up over the game. One piece of state rather than a
    /// flag each: stacking two `.sheet` modifiers on the same view is a long-standing
    /// way to have one of them quietly never appear.
    enum Overlay: String, Identifiable {
        case boroughs
        case settings
        var id: String { rawValue }
    }

    @State private var overlay: Overlay?

    /// Which tip is up, for a player being shown how to play.
    @State private var tutorial: Tutorial
    /// Where "has been shown how to play" is kept. A staged run's keeps nothing.
    private let record: TutorialRecord

    init(stage: Stage? = nil) {
        self.stage = stage
        let bank: Bank
        let record: TutorialRecord
        let tutorial: Tutorial
        if let stage {
            // A tutorial shot is a first-time player's round, so its wallet is empty;
            // every other shot has a career behind it.
            bank = .staged(
                stage == .menuCity ? QuizView.stagedCity
                    : stage == .menuNew ? QuizView.stagedNewcomer
                    : stage.tip == nil ? QuizView.stagedWallet : Wallet()
            )
            record = TutorialRecord(defaults: nil)
            tutorial = stage.tip.map { Tutorial.showing($0) } ?? Tutorial(coaching: false)
        } else {
            bank = Bank()
            record = TutorialRecord()
            tutorial = Tutorial(coaching: record.shouldCoach(bank.wallet))
        }
        self.record = record
        _bank = State(initialValue: bank)
        _tutorial = State(initialValue: tutorial)
    }

    @State private var round: QuizRound?
    /// Whether the round just finished beat the best there already was for its choice.
    /// Not set by a first round of a choice: there was nothing to beat, and "New best"
    /// on somebody's first go at Queens would be a compliment for turning up.
    @State private var beatBest = false
    /// What the round just finished paid on top of its score, for a borough still new.
    @State private var bonus = 0
    /// What kind of round is on the screen, and nothing when none is.
    enum Mode: Equatable {
        /// An ordinary round, and what it was started about — so a change of pick can
        /// tell a round of the old one from a round of the new.
        case round(Wallet.Pick)
        /// The daily challenge of a day.
        case daily(Int)
        /// A friend's round. Pays nothing.
        case challenge(Challenge)
        /// Places from the last round again, on the map it was on. Pays nothing.
        case practice(MapSheet)

        /// Whether finishing it does anything to the wallet.
        var isPaid: Bool {
            switch self {
            case .round, .daily: return true
            case .challenge, .practice: return false
            }
        }
    }

    @State private var mode: Mode?
    /// The places practice is showing before it asks for them, or nothing.
    @State private var lesson: Lesson?
    /// A challenge that has just come in, waiting on a yes.
    @State private var incoming: Challenge?
    /// Whether the last link opened could not be read.
    @State private var badLink = false

    /// Being shown the places one at a time.
    struct Lesson: Equatable {
        let places: [Place]
        let sheet: MapSheet
        var index = 0
        var current: Place { places[index] }
        var isLast: Bool { index == places.count - 1 }
    }

    /// The day of the daily challenge being played, or nothing for any other round.
    private var dailyDay: Int? {
        if case .daily(let day) = mode { return day }
        return nil
    }

    private var challenge: Challenge? {
        if case .challenge(let challenge) = mode { return challenge }
        return nil
    }

    private var isPractice: Bool {
        if case .practice = mode { return true }
        return false
    }
    /// Today, for the menu. Read again when the app comes back to the front, since a
    /// phone left overnight on the menu should offer the new day's.
    @State private var today = Daily.today()
    @Environment(\.scenePhase) private var scenePhase
    /// The place the round has just settled, held on the map with its name on for a
    /// moment before the next question. Also what stops a fast thumb from answering the
    /// next question before it has read it.
    @State private var showing: Shown?
    /// Picked out and waiting on the button. A tap on the map chooses; it is answering
    /// with it that spends a go, so a thumb landing somewhere careless is free to be
    /// taken back.
    @State private var candidate: Place?
    /// Bumped at the start of a round to send the map back to the whole borough. Not
    /// between questions: where you have got the map to is yours, and pulling it back
    /// out every time was undoing the player's own work.
    @State private var opening = 0
    /// Whether the map has been ready once this launch. The first time is the only
    /// time a round starts itself; a rotation builds the map again and must not.
    @State private var hasLaunched = false

    /// How a question ended, while it is still on screen.
    enum Shown: Equatable {
        case found(Place, worth: Int)
        case missed(Place)

        var place: Place {
            switch self {
            case .found(let place, _), .missed(let place): return place
            }
        }

        var isMiss: Bool {
            if case .missed = self { return true }
            return false
        }
    }

    private var palette: MapPalette { .of(colorScheme) }

    /// Where the map opens, and goes back to between rounds.
    ///
    /// The wallet's borough, checked against what it can actually play — see
    /// `Wallet.current` — and for the anywhere mode simply the borough the player was
    /// last in, since a menu has to be over some map or other. A staged run is pinned to
    /// Manhattan whatever its wallet says: the showcase names are Manhattan's, and a
    /// gallery shot of Brooklyn with "Find SoHo" over it would be a photograph of a
    /// bug. The staged wallet owns nothing anyway, so the pills that could move it never
    /// appear; this is the belt to that pair of braces.
    private var home: Borough {
        guard stage == nil || stage == .menuNew else { return .manhattan }
        switch bank.wallet.pick {
        case .borough(let borough): return borough
        case .anywhere: return bank.wallet.current
        }
    }

    /// What the map draws: the borough being played, or — in the anywhere mode — every
    /// open borough on one sheet, laid out as they sit.
    ///
    /// The anywhere mode used to draw one borough at a time and jump to whichever the
    /// question was in, so the map changed under the player between questions and
    /// finding Astoria after SoHo meant waiting for Queens to appear. Now the whole
    /// city is one map for the whole round, and getting from one to the other is a
    /// push across the river. The card still says which borough a question is in.
    ///
    /// A staged run is Manhattan whatever its wallet says; see `home`.
    private var sheet: MapSheet {
        if let lesson { return lesson.sheet }
        switch mode {
        case .daily: return .borough(Daily.borough)
        case .challenge(let challenge): return challenge.sheet
        case .practice(let sheet): return sheet
        case .round, nil: break
        }
        guard stage == nil, bank.wallet.pick == .anywhere else { return .borough(home) }
        return .city(Set(bank.wallet.playable))
    }

    /// Whether the map is of more than one borough.
    private var anywhere: Bool {
        if case .city = sheet { return true }
        return false
    }

    var body: some View {
        ZStack {
            palette.water.ignoresSafeArea()

            // Stacked rather than layered, so the map is drawn into what is left over
            // after the question has had its share. Over the top, the card hid the
            // northern end of the island — which was fine until the question was Inwood
            // and the answer was underneath it.
            VStack(spacing: 0) {
                if let round, !round.isFinished || showing != nil {
                    prompt(for: round)
                } else if let lesson {
                    lessonCard(lesson)
                }

                ZStack {
                    MapBoard(
                        palette: palette,
                        sheet: sheet,
                        selected: id(of: lesson?.current ?? showing?.place),
                        ruledOut: ids(of: round?.ruledOut ?? []),
                        settled: ids(of: round?.found ?? []),
                        givenAway: ids(of: round?.missed ?? []),
                        candidate: id(of: candidate),
                        resetToken: opening,
                        // The answer a round has just given away, brought into view if
                        // it is off the glass — on the city it can be a borough away.
                        reveal: id(of: lesson?.current ?? showing?.place),
                        onTap: pick,
                        onReady: { _ in start() }
                    )
                    PaperTexture(palette: palette)

                    if lesson != nil || round?.isFinished == false {
                        quitButton
                    }

                    // In a layer of its own so the fade is the tip's alone: the same
                    // modifier on the stack above would animate the map as well.
                    ZStack {
                        if let round, let step = tutorial.step, step != .money,
                           !round.isFinished || showing != nil {
                            tip(step)
                        }
                    }
                    .animation(.easeInOut(duration: 0.25), value: tutorial.step)
                }
            }

            if let lesson {
                lessonButton(lesson)
            } else if round == nil {
                menu
            } else if let round, round.isFinished, showing == nil {
                // As it is where it fits, and scrolling where it does not: with a best
                // and a bonus on it, the card is taller than the smallest phones.
                ViewThatFits(in: .vertical) {
                    summary(of: round)
                    ScrollView { summary(of: round) }
                }
            } else if candidate != nil, showing == nil {
                answerButton
            }
        }
        .background(palette.water)
        .sheet(item: $overlay) { which in
            switch which {
            case .boroughs:
                BoroughsView(bank: bank, onUnlock: {
                    overlay = nil
                    startRound()
                }) { overlay = nil }
            case .settings:
                SettingsView(bank: bank, tutorialRecord: record, onHowToPlay: { replayTutorial() }) {
                    overlay = nil
                }
            }
        }
        // Changing what the next round is about is only offered from the menu and from
        // the ladder, and the ladder can be opened over the end of a round. A finished
        // round has been paid and its summary is all that is left of it — but it was
        // the old pick's round, and the player has just asked for something else. So
        // the summary goes, and the player lands on the menu of what they asked for.
        //
        // The *borough* on the map is not what this watches, and must not be: in the
        // anywhere mode it changes mid-round on purpose, every time the question moves
        // from one borough to the other.
        //
        // A borough just bought starts its own round before this hears of the move, so a
        // round that is already the new pick's is left alone.
        .onChange(of: bank.wallet.pick) { _, pick in
            if round != nil || lesson != nil, mode != .round(pick) { leave() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = Daily.today() }
        }
        .onOpenURL(perform: open)
        .alert(
            "You have been challenged",
            isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }),
            presenting: incoming
        ) { challenge in
            Button("Play") { accept(challenge) }
            Button("Not now", role: .cancel) { count(.challengeOpened(accepted: false)) }
        } message: { challenge in
            Text(invitation(to: challenge))
        }
        .alert("That challenge did not open", isPresented: $badLink) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The link may have been cut short, or made by a different version of the app. "
                + "Update the app, or ask for it to be sent again.")
        }
        // A wallet only ever goes back to empty one way: "Delete all saved data", which
        // erases the tips' record with it. So the tips are asked again, from the record,
        // and the next round is coached the way a fresh install's would be.
        .onChange(of: bank.wallet.isEmpty) { _, empty in
            guard empty, stage == nil else { return }
            tutorial = Tutorial(coaching: record.shouldCoach(bank.wallet))
        }
        // Holding the settled place on screen, then moving along. `task(id:)` rather
        // than a Task started by hand: it is cancelled for us if the view goes away or
        // if `showing` changes underneath it, which is the whole of what could go wrong.
        .task(id: showing) {
            // A staged screen is a photograph and must not move while it is being taken.
            guard showing != nil, stage == nil else { return }
            // Longer for a miss: being told where it was is something to read, not just
            // something to confirm.
            try? await Task.sleep(for: showing?.isMiss == true ? .seconds(2) : .seconds(1.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { showing = nil }
        }
    }

    // MARK: - What the map is handed

    /// The places on the map being shown, by the id the map draws them under — which
    /// the sheet decides: a place's own index on one borough, and the borough folded in
    /// on the city. A place not on the sheet has no id and is left out.
    private func ids(of places: some Collection<Place>) -> Set<Int> {
        Set(places.compactMap(sheet.id(of:)))
    }

    /// One place's id, if it is on the map being shown.
    private func id(of place: Place?) -> Int? {
        place.flatMap(sheet.id(of:))
    }

    // MARK: - The question

    private func prompt(for round: QuizRound) -> some View {
        let lead: String
        let name: String
        let ink: Color
        let said = whereItIs(round)

        switch showing {
        case .found(let place, _):
            lead = "FOUND"
            name = place.name
            ink = palette.highlightInk
        case .missed(let place):
            lead = "IT WAS"
            name = place.name
            ink = palette.ruledOutInk
        case nil:
            // In the anywhere mode the map hops between boroughs and a name on its own
            // does not say which one you are looking at, so the card does.
            lead = said.map { "FIND · \($0.uppercased())" } ?? "FIND"
            name = round.current?.name ?? ""
            ink = palette.ink
        }

        return VStack(spacing: 3) {
            HStack {
                Text(lead)
                    .font(.system(size: 10, weight: .semibold))
                    .kerning(2.2)
                Spacer()
                Text(standing(of: round))
                    .font(.system(size: 10, weight: .semibold))
                    .kerning(1.2)
                    .monospacedDigit()
            }
            .foregroundStyle(palette.inkSoft)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(name)
                    .font(MapFont.chrome(size: 30))
                    .foregroundStyle(ink)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Spacer(minLength: 0)
                verdict(for: round)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.land.opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(palette.inkSoft.opacity(0.6), lineWidth: 1.4)
                )
        )
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken(name: name, in: said, round: round))
    }

    /// Which borough the question is on, when that is worth saying — which is only in
    /// the anywhere mode. A round of one borough has its name on the menu already, and
    /// repeating it over ten questions would be noise.
    private func whereItIs(_ round: QuizRound) -> String? {
        anywhere ? round.current?.borough.name : nil
    }

    /// What the goes look like: three tally strokes that fade as they are spent, and in
    /// their place, once a question has ended, what it was worth.
    ///
    /// Tally marks rather than dots. Three little circles in a row are, on a phone, a
    /// "more" button, and a player who taps the question card expecting a menu has been
    /// told the wrong thing by the drawing. Strokes read as goes — a count kept by hand
    /// — and they suit a map drawn by one. A spent stroke goes faint rather than going
    /// altogether, so the count of three is still there to be read against.
    @ViewBuilder
    private func verdict(for round: QuizRound) -> some View {
        switch showing {
        case .found(_, let worth):
            Text("+" + Money.text(worth))
                .font(MapFont.chrome(size: 22))
                .foregroundStyle(palette.highlightInk)
        case .missed:
            Text(Money.text(0))
                .font(MapFont.chrome(size: 22))
                .foregroundStyle(palette.ruledOutInk)
        case nil:
            HStack(spacing: 5) {
                ForEach(0..<QuizRound.tries, id: \.self) { index in
                    Capsule()
                        .fill(index < round.triesLeft ? palette.ink : palette.inkSoft.opacity(0.35))
                        .frame(width: 2.5, height: 13)
                        // Each leans a little differently, as strokes made by hand do.
                        .rotationEffect(.degrees([8.0, 6, 9][index % 3]))
                }
            }
        }
    }

    /// How far through, and what it is worth so far. The score only appears once there
    /// is one, so a round opens without a nought staring at you.
    private func standing(of round: QuizRound) -> String {
        let progress = "\(asked(of: round)) of \(round.questions.count)"
        guard round.score > 0 else { return progress }
        return "\(progress)   \(Money.text(round.score))"
    }

    /// Which question the card is talking about.
    ///
    /// Not simply where the round has got to. A question that ends moves the round on
    /// straight away, but its answer stays on screen for a moment afterwards — and while
    /// "IT WAS Harlem" is being read, saying "4 of 10" over the top of it is counting
    /// the question nobody has been asked yet.
    private func asked(of round: QuizRound) -> Int {
        showing == nil
            ? min(round.index + 1, round.questions.count)
            : max(round.index, 1)
    }

    private func spoken(name: String, in borough: String?, round: QuizRound) -> String {
        switch showing {
        case .found(_, let worth): return "Found \(name), worth \(Money.text(worth))."
        case .missed: return "Out of tries. It was \(name)."
        case nil:
            let there = borough.map { " in \($0)" } ?? ""
            return "Find \(name)\(there). "
                + "Question \(asked(of: round)) of \(round.questions.count), "
                + "\(round.triesLeft) \(round.triesLeft == 1 ? "try" : "tries") left."
        }
    }

    /// The only way to answer. It appears when something is picked and goes when it is
    /// answered with, so there is never a button on screen with nothing behind it — and
    /// it says "Answer" rather than the name of the place, because the name is the
    /// question.
    private var answerButton: some View {
        Button(action: answer) {
            Text("Answer")
                .font(MapFont.chrome(size: 22))
                .foregroundStyle(palette.labelHalo)
                .padding(.horizontal, 34)
                .padding(.vertical, 12)
                .background(
                    Capsule()
                        .fill(palette.ink)
                        .overlay(Capsule().strokeBorder(palette.labelHalo.opacity(0.5), lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                )
        }
        .buttonStyle(.plain)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
        .accessibilityLabel("Answer with the neighborhood you have picked")
    }

    // MARK: - The end of it

    private func summary(of round: QuizRound) -> some View {
        VStack(spacing: 14) {
            Text(title)
                .font(MapFont.chrome(size: 30))
                .foregroundStyle(palette.ink)

            VStack(spacing: 2) {
                Text(Money.text(round.score))
                    .font(MapFont.chrome(size: 56))
                    .foregroundStyle(palette.highlightInk)
                Text(round.score == round.perfectScore
                     ? "out of \(Money.text(round.perfectScore)) — a perfect round"
                     : "out of \(Money.text(round.perfectScore))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.inkSoft)
                switch mode {
                case .daily: streakLine
                case .challenge(let challenge): verdict(on: round, against: challenge)
                case .practice: EmptyView()
                case .round, nil: roundBest
                }
                if bonus > 0 {
                    Text("+\(Money.text(bonus)) new borough bonus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.highlightInk)
                        .padding(.top, 3)
                }
            }

            breakdown(of: round)

            if mode?.isPaid != false { takings }

            // The last tip, on the card rather than over the map: it is about the money
            // on this card, and the round it would otherwise sit over is finished.
            if tutorial.step == .money {
                TipCard(step: .money, wallet: bank.wallet, palette: palette)
            }

            VStack(spacing: 10) {
                practiceButton(after: round)
                HStack(spacing: 10) {
                    // Only an ordinary round has an again; after the others this goes on
                    // to one.
                    pill(isOrdinary ? "Play again" : "Play on", action: startRound)
                    pill("Menu", action: leave)
                }
                HStack(spacing: 10) {
                    pill("Boroughs") {
                        count(.boroughsOpened(from: "summary"))
                        overlay = .boroughs
                    }
                    if !isPractice { share(round) }
                }
            }

            rateLink
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 28)
        .background(card)
        .padding(28)
    }

    /// A quiet way to the review form, under the pills rather than one of them: rating
    /// the app is not what anybody came to the end of a round to do next.
    ///
    /// Apple's own sheet is asked for as well — see `askForARating` — but the phone
    /// decides whether that appears, and this always works. It waits until somebody has
    /// played enough to have an opinion, and stays away while the last tip is on the
    /// card, which is one thing to read already.
    @ViewBuilder
    private var rateLink: some View {
        if AppStore.offersRating(afterRounds: bank.wallet.rounds),
           tutorial.step != .money, stage != .dailyOver,
           let url = AppStore.reviewURL {
            Button {
                count(.ratingPageOpened(from: "summary"))
                openURL(url)
            } label: {
                Text("Rate the app")
                    .font(.system(size: 13, weight: .medium))
                    .underline()
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The room a thumb needs, without the card growing by all of it.
            .padding(.vertical, -10)
            .accessibilityHint("Opens the App Store")
        }
    }

    private var isOrdinary: Bool {
        if case .round = mode { return true }
        return mode == nil
    }

    private var title: String {
        switch mode {
        case .daily(let day): return "Daily #\(Daily.number(of: day))"
        case .challenge: return "Challenge"
        case .practice: return "Practice over"
        case .round, nil: return "Round over"
        }
    }

    /// Who won.
    private func verdict(on round: QuizRound, against challenge: Challenge) -> some View {
        let theirs = Money.text(challenge.score)
        let line = round.score > challenge.score ? "YOU BEAT \(theirs)!"
            : round.score == challenge.score ? "A TIE AT \(theirs)" : "\(theirs) STILL STANDS"
        return Text(line)
            .font(.system(size: 11, weight: .bold))
            .kerning(1.6)
            .foregroundStyle(palette.highlightInk)
            .padding(.top, 5)
    }

    /// Going over the places the round did not find first try. Not while the last tip is
    /// on the card, which is already asking for something to be read.
    @ViewBuilder
    private func practiceButton(after round: QuizRound) -> some View {
        let shaky = round.shaky
        if !shaky.isEmpty, tutorial.step != .money {
            pill(shaky.count == 1 ? "Practice the one you missed" : "Practice \(shaky.count) places") {
                startLesson(shaky)
            }
        }
    }

    /// The score, handed to whatever the phone can send it with. Every round but the
    /// daily goes as a challenge, with the same ten places in the link; the daily is the
    /// same ten for everybody already. Dressed as a pill so
    /// it sits beside "Boroughs" as one of the things you can do next rather than as
    /// a system button that wandered onto the card.
    private func share(_ round: QuizRound) -> some View {
        let line = dailyDay.map { AppStore.dailyText(day: $0, round: round) }
            ?? challengeText(for: round)
        return ShareLink(item: line) {
            pillLabel(dailyDay == nil ? "Challenge" : "Share")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dailyDay == nil ? "Challenge a friend to the same ten places" : "Share")
    }

    private func challengeText(for round: QuizRound) -> String {
        let sent = Challenge(round)
        return AppStore.shareText(
            score: round.score, of: round.perfectScore, borough: sent.whereabouts, url: sent.url
        )
    }

    // MARK: - Practice

    /// The place being shown: its name, where the question would be, and how to find it.
    private func lessonCard(_ lesson: Lesson) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("PRACTICE")
                    .kerning(2.2)
                Spacer()
                Text("\(lesson.index + 1) of \(lesson.places.count)")
                    .kerning(1.2)
                    .monospacedDigit()
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(palette.inkSoft)

            Text(lesson.current.name)
                .font(MapFont.chrome(size: 30))
                .foregroundStyle(palette.highlightInk)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            // Three lines whether or not it needs them, so the map under the card keeps
            // its size: a new size is a new drawing.
            Text(Whereabouts.text(for: lesson.current))
                .font(.system(size: 13))
                .foregroundStyle(palette.ink.opacity(0.82))
                .lineLimit(3, reservesSpace: true)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.land.opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(palette.inkSoft.opacity(0.6), lineWidth: 1.4)
                )
        )
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
    }

    private func lessonButton(_ lesson: Lesson) -> some View {
        pill(lesson.isLast ? "Now find them" : "Next", action: nextInLesson)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    /// Shows the places, and then asks for them.
    private func startLesson(_ places: [Place]) {
        // Read before anything is cleared: practice stays on the map the round was on.
        let sheet = sheet
        count(.practiceStarted(places: places.count))
        withAnimation(.easeOut(duration: 0.25)) {
            round = nil
            mode = nil
            lesson = Lesson(places: places, sheet: sheet)
        }
        opening += 1
    }

    private func nextInLesson() {
        guard var next = lesson else { return }
        if next.isLast {
            begin(QuizRound(askingAbout: next.places), as: .practice(next.sheet))
        } else {
            next.index += 1
            withAnimation(.easeInOut(duration: 0.25)) { lesson = next }
        }
    }

    // MARK: - A friend's challenge

    /// A link opened, from the page or by way of it.
    private func open(_ url: URL) {
        guard stage == nil else { return }
        // Neither alert can come up under a sheet.
        let wait = overlay != nil
        overlay = nil
        let sent = Challenge(url: url)
        Task {
            if wait { try? await Task.sleep(for: .seconds(0.6)) }
            if let sent { incoming = sent } else { badLink = true }
        }
    }

    private func invitation(to challenge: Challenge) -> String {
        let ask = "Ten places in \(challenge.whereabouts == "across the city" ? "the city" : challenge.whereabouts), "
            + "and \(Money.text(challenge.score)) to beat. It is for fun, so it does not pay."
        // The daily keeps its place, and a round that pays nothing loses nothing.
        guard let round, !round.isFinished, case .round = mode else { return ask }
        return ask + " The round you are on will end."
    }

    private func accept(_ challenge: Challenge) {
        count(.challengeOpened(accepted: true))
        if let round, !round.isFinished { leave() }
        begin(QuizRound(asking: challenge.places), as: .challenge(challenge))
        coach(.roundStarted)
    }

    /// The paper a card is on. The menu and the end of a round are the same kind of
    /// moment — the map behind, the money on it, one thing to press — so they wear the
    /// same thing.
    private var card: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(palette.land.opacity(0.97))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(palette.inkSoft, lineWidth: 2)
            )
    }

    // MARK: - The menu

    /// Where a returning player opens, and where quitting a round puts you back.
    private var menu: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                // The full name, which wraps after the colon on a phone. Two lines of
                // hand lettering read as a title; one line squeezed to fit reads as a
                // label that ran out of room.
                Text(AppStore.name)
                    .font(MapFont.chrome(size: 26))
                    .foregroundStyle(palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                whereabouts
                menuBest
                welcomeLine
            }

            VStack(spacing: 1) {
                Text(Money.text(bank.wallet.balance))
                    .font(MapFont.chrome(size: 46))
                    .foregroundStyle(palette.highlightInk)
                    .monospacedDigit()
                Text("TO SPEND")
                    .font(.system(size: 9, weight: .semibold))
                    .kerning(1.3)
                    .foregroundStyle(palette.inkSoft)
            }

            savingBar

            VStack(spacing: 10) {
                pill("Start", action: startRound)
                dailyRow
                HStack(spacing: 10) {
                    pill("Boroughs") {
                        count(.boroughsOpened(from: "menu"))
                        overlay = .boroughs
                    }
                    pill("Settings") {
                        count(.settingsOpened)
                        overlay = .settings
                    }
                }
            }
            .padding(.top, 2)

            Text(career)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.inkSoft.opacity(0.9))
                .monospacedDigit()
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 28)
        .background(card)
        .padding(28)
    }

    /// What the next round will be about.
    ///
    /// One quiet line while there is only Manhattan to play — a choice of one is not a
    /// choice, and a single pill would look like a button that does nothing. Once a
    /// second borough is open it becomes a row of pills, one per borough in the order
    /// they were bought and then "Anywhere", which draws the ten from all of them; the
    /// one being played is filled in. Only on the menu: mid-round the map is the
    /// round's, and a staged run never sees the row unless it is the one photographing
    /// it, `-quiz-menu-city`.
    ///
    /// A flowing row rather than an `HStack`: three pills already overran a phone's
    /// width, and an `HStack` answers that by squeezing each pill until "Manhattan"
    /// breaks after the "a". Each pill keeps its name on one line, and whatever does not
    /// fit goes on the next line, centred.
    @ViewBuilder
    private var whereabouts: some View {
        let wallet = bank.wallet

        if wallet.playable.count > 1 {
            FlowRow(spacing: 8, lineSpacing: 8) {
                ForEach(wallet.playable) { borough in
                    choice(borough.name, chosen: wallet.pick == .borough(borough)) {
                        if bank.play(borough) {
                            count(.boroughPicked(.borough(borough), from: "menu"))
                        }
                    }
                }
                choice("Anywhere", chosen: wallet.pick == .anywhere) {
                    if bank.playAnywhere() {
                        count(.boroughPicked(.anywhere, from: "menu"))
                    }
                }
            }
        } else {
            Text(home.name.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .kerning(1.3)
                .foregroundStyle(palette.inkSoft)
        }
    }

    /// The best round there has been for whatever the menu has picked — Manhattan,
    /// Brooklyn, Anywhere — which changes as the pills are pressed, so each choice shows
    /// its own. Nothing until a round of it has been played to the end and scored.
    @ViewBuilder
    private var menuBest: some View {
        if let best = bank.wallet.best(for: bank.wallet.pick), best > 0 {
            Text("BEST ROUND  \(Money.text(best))")
                .font(.system(size: 10, weight: .semibold))
                .kerning(1.3)
                .foregroundStyle(palette.highlightInk)
                .monospacedDigit()
                .accessibilityLabel("Best round \(Money.text(best))")
        }
    }

    /// That the borough picked is new and pays double, while it does.
    @ViewBuilder
    private var welcomeLine: some View {
        let left = bank.wallet.welcomeLeft(bank.wallet.pick)
        if left > 0 {
            Text(left == 1 ? "New here: double money for 1 more round"
                 : "New here: double money for \(left) more rounds")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.highlightInk)
        }
    }

    /// The daily challenge, on the menu: a way in until it is played, and afterwards the
    /// score and a way to send it, since there is nothing else to do with it until
    /// tomorrow.
    @ViewBuilder
    private var dailyRow: some View {
        let log = bank.wallet.daily
        if log.isFinished(on: today) {
            if let done = log.round(on: today) {
                ShareLink(item: AppStore.dailyText(day: today, round: done)) {
                    pillLabel("Share daily: \(Money.text(done.score))")
                }
                .buttonStyle(.plain)
            }
        } else {
            pill(log.round(on: today) == nil ? "Daily challenge" : "Finish the daily", action: startDaily)
        }
        if log.streak(on: today) > 1 {
            Text("\(log.streak(on: today)) days in a row")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.highlightInk)
                .monospacedDigit()
        }
    }

    /// Under the daily's score: the days running, once there is more than one, and that
    /// everybody had the same ten, which is the reason to send it to somebody.
    @ViewBuilder
    private var streakLine: some View {
        let streak = dailyDay.map { bank.wallet.daily.streak(on: $0) } ?? 0
        Text(streak > 1 ? "\(streak) DAYS IN A ROW" : "THE SAME TEN FOR EVERYBODY")
            .font(.system(size: 10, weight: .semibold))
            .kerning(1.3)
            .foregroundStyle(palette.highlightInk)
            .padding(.top, 5)
    }

    /// Under the score at the end of a round: that it was a new best, or what the best
    /// still is. Nothing for a first round of a choice, where the score *is* the best
    /// and saying so twice would say nothing.
    @ViewBuilder
    private var roundBest: some View {
        if beatBest {
            Text("NEW BEST!")
                .font(.system(size: 11, weight: .bold))
                .kerning(1.6)
                .foregroundStyle(palette.highlightInk)
                .padding(.top, 5)
        } else if let best = bank.wallet.best(for: bank.wallet.pick), best > 0,
                  let round, best > round.score {
            Text("BEST  \(Money.text(best))")
                .font(.system(size: 10, weight: .semibold))
                .kerning(1.3)
                .foregroundStyle(palette.inkSoft)
                .monospacedDigit()
                .padding(.top, 5)
                .accessibilityLabel("Your best is \(Money.text(best))")
        }
    }

    /// One thing on the row. The one being played is ink with the paper showing through
    /// the name, the way the answer button is; the others are outlined like every other
    /// pill, and pressing one makes it the pick.
    private func choice(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button {
            // Pressing the one you are on is not a change, and should not write anything.
            guard !chosen else { return }
            action()
        } label: {
            Text(title)
                .font(MapFont.chrome(size: 15))
                .foregroundStyle(chosen ? palette.labelHalo : palette.ink)
                // A borough's name is one word to the eye even when it is two, and
                // never breaks: the row makes room by wrapping pills, not letters.
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(chosen ? palette.ink : palette.land)
                        .overlay(Capsule().strokeBorder(chosen ? palette.ink : palette.inkSoft, lineWidth: 1.5))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chosen ? "Playing \(title)" : "Play \(title)")
    }

    /// What the wallet has to say about itself when there is no round to talk about.
    private var career: String {
        let wallet = bank.wallet
        guard wallet.rounds > 0 else { return "no rounds played yet" }
        let rounds = wallet.rounds == 1 ? "1 round" : "\(wallet.rounds) rounds"
        return "\(rounds) · \(Money.text(wallet.earned)) earned in all"
    }

    /// Leaving a round part-way.
    ///
    /// In the same hand as the zoom buttons and tucked into the opposite corner, so it
    /// reads as part of the map's furniture rather than as part of the question.
    private var quitButton: some View {
        Button(action: leave) {
            Text("\u{00D7}")
                .font(MapFont.chrome(size: 22))
                .foregroundStyle(palette.ink)
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(palette.land.opacity(0.92))
                        .overlay(Circle().strokeBorder(palette.inkSoft, lineWidth: 1.8))
                )
        }
        .buttonStyle(.plain)
        .padding(.leading, 14)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityLabel("Leave this round")
    }

    /// A tip during the round, at the top of the map: under the question it is about,
    /// and below the quit button rather than over it. Always in the same place, so after
    /// the first one a player knows where to look for the next. The space around the
    /// card is not the card's, so the map under it still takes a tap.
    private func tip(_ step: Tutorial.Step) -> some View {
        let skip: (() -> Void)? = step.isDismissible ? nil : { coach(.skipped) }
        let dismiss: (() -> Void)? = step.isDismissible ? { coach(.dismissed) } : nil
        return TipCard(step: step, wallet: bank.wallet, palette: palette, onSkip: skip, onDismiss: dismiss)
        .padding(.horizontal, 14)
        .padding(.top, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .transition(.opacity)
    }

    /// What the round did to the wallet.
    ///
    /// The money has already moved by the time this is on screen — it was paid the
    /// moment the last question was answered — so this is not a receipt to approve, it
    /// is the bar going up, which is the whole reason to play another one.
    @ViewBuilder
    private var takings: some View {
        let wallet = bank.wallet

        VStack(spacing: 7) {
            Rectangle()
                .fill(palette.inkSoft.opacity(0.28))
                .frame(height: 1)
                .padding(.bottom, 1)

            HStack(spacing: 8) {
                Text("WALLET")
                    .font(.system(size: 9, weight: .semibold))
                    .kerning(1.4)
                    .foregroundStyle(palette.inkSoft)
                Spacer(minLength: 8)
                Text(Money.text(wallet.balance))
                    .font(MapFont.chrome(size: 24))
                    .foregroundStyle(palette.ink)
                    .monospacedDigit()
            }

            savingBar
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Wallet, \(Money.text(wallet.balance))."
                + (wallet.nextPrice == nil ? "" : " \(savedLine)")
        )
    }

    /// How far along to the next borough, and what it costs. On the menu and again at
    /// the end of a round, which are the two moments anybody looks at it. Nothing at
    /// all once the whole city is bought: a full bar with nothing left to fill it for
    /// would be a bar for its own sake.
    @ViewBuilder
    private var savingBar: some View {
        let wallet = bank.wallet

        if let price = wallet.nextPrice {
            VStack(spacing: 7) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.inkSoft.opacity(0.22))
                        Capsule()
                            .fill(palette.highlight)
                            .frame(width: max(geometry.size.width * wallet.progress,
                                              wallet.progress > 0 ? 6 : 0))
                    }
                }
                .frame(height: 8)

                Text(savedLine)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(wallet.balance >= price ? palette.highlightInk : palette.inkSoft)
            }
        }
    }

    /// The one line under the bar. Three things it can say, and the third is the honest
    /// one: the money is there and no map is. With the whole city drawn nobody sits
    /// there today, but it is kept for the next map that is not drawn yet, whichever
    /// that turns out to be. No borough is named, because the price is not any
    /// borough's — it is the next rung, and which borough goes on it is picked on the
    /// Boroughs screen, not here.
    private var savedLine: String {
        let wallet = bank.wallet
        guard let price = wallet.nextPrice else { return "" }
        guard wallet.balance >= price else { return "Next borough at \(Money.text(price))" }
        return Borough.buyable.contains(where: { wallet.canBuy($0) })
            ? "\(Money.text(price)) saved — pick a borough"
            : "\(Money.text(price)) saved — the next maps are still being drawn"
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            pillLabel(title)
        }
        .buttonStyle(.plain)
    }

    /// The pill itself, apart from the button, so the share link can wear one too.
    private func pillLabel(_ title: String) -> some View {
        Text(title)
            .font(MapFont.chrome(size: 20))
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(palette.land)
                    .overlay(Capsule().strokeBorder(palette.inkSoft, lineWidth: 1.8))
            )
    }

    /// Where the score came from, a line per go.
    ///
    /// Every question asked is on exactly one of these lines, so the counts add up to
    /// ten and the points add up to the number above them — which is the whole point of
    /// showing it: a score with no working is a number somebody has to take on trust.
    ///
    /// A go nobody managed is still listed, greyed rather than left out. "Never found:
    /// none" is worth reading, and a list whose rows come and go depending on how the
    /// round went is a list you have to re-read every time.
    private func breakdown(of round: QuizRound) -> some View {
        VStack(spacing: 5) {
            ForEach(0..<QuizRound.tries, id: \.self) { go in
                tally(
                    QuizRound.tryName(go),
                    count: round.foundOn[go],
                    points: round.foundOn[go] * QuizRound.points[min(go, QuizRound.points.count - 1)],
                    ink: palette.highlightInk.opacity(1 - Double(go) * 0.2)
                )
            }
            tally(
                "Never found",
                count: round.missed.count,
                points: 0,
                ink: palette.ruledOutInk
            )
        }
        .padding(.top, 2)
    }

    private func tally(_ label: String, count: Int, points: Int, ink: Color) -> some View {
        let spent = count > 0
        return HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(spent ? palette.ink : palette.inkSoft.opacity(0.55))
            Spacer(minLength: 14)
            Text("\(count)")
                .font(MapFont.chrome(size: 20))
                .foregroundStyle(spent ? ink : palette.inkSoft.opacity(0.45))
                .monospacedDigit()
                .frame(minWidth: 16, alignment: .trailing)
            Text(points > 0 ? Money.text(points) : "—")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.inkSoft.opacity(spent ? 0.9 : 0.45))
                .monospacedDigit()
                .frame(minWidth: 42, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(label): \(count) \(count == 1 ? "place" : "places")"
                + (points > 0 ? ", \(Money.text(points))" : "")
        )
    }

    // MARK: - Playing

    /// The map is ready — the first time, and again whenever a borough is drawn that
    /// was not before. Nothing is taken from the drawing any more: a round's places
    /// come from the data, and their names with them. What matters here is the moment.
    ///
    /// On the first one, a fresh wallet goes straight into a round. A new player has
    /// nothing to read on the menu — no money, no ladder worth looking at — and the map
    /// with a question over it is the whole pitch, so that is what they get. A returning
    /// player has a balance and a ladder to look at, and opens on the menu as before.
    /// The gallery's `-quiz-menu` run has money, so its shot is unchanged.
    private func start() {
        guard round == nil else { return }

        if let stage {
            // Nothing is a round until Start is pressed, and the gallery's shot of the
            // menu is a shot of exactly that.
            guard stage != .menu, stage != .menuCity, stage != .menuNew else { return }
            var staged = QuizRound(asking: QuizView.showcase.compactMap(QuizView.place(named:)))
            play(&staged, to: stage)
            // A staged round that reached the end is paid like any other, so the wallet
            // on the card agrees with the breakdown above it. The bank is a throwaway,
            // so this goes nowhere near a real player's money.
            if stage == .dailyOver {
                // The first challenge there was, so the shot has the same number on it
                // whatever day it is taken.
                let day = Daily.dayOne
                bank.keepDaily(staged, on: day)
                mode = .daily(day)
            } else if stage == .challengeOver {
                mode = .challenge(Challenge(places: staged.questions, score: 31))
            } else if stage == .practice {
                lesson = Lesson(places: staged.questions, sheet: .borough(.manhattan))
                return
            } else if staged.isFinished {
                bank.earn(staged.score, on: bank.wallet.pick)
            }
            round = staged
            return
        }

        guard !hasLaunched else { return }
        hasLaunched = true
        if bank.wallet.isEmpty { startRound() }
    }

    /// A tap on the map. It picks a place out and costs nothing — a go is only spent
    /// when you answer with it.
    ///
    /// Water, the parks, and anywhere the round has already settled all put the pick
    /// down again. There is nothing to be gained by choosing a place that is done with,
    /// and leaving it selectable would only invite somebody to answer with it and wonder
    /// why nothing happened.
    private func pick(_ id: Int?) {
        guard showing == nil, let round, !round.isFinished else { return }

        // The map reports an id on the sheet it is drawing; the round wants to know
        // which borough's place that was.
        let place = id.flatMap(sheet.place(for:))
        let next: Place?
        if let place, !round.ruledOut.contains(place),
           !round.found.contains(place), !round.missed.contains(place) {
            next = (place == candidate) ? nil : place
        } else {
            next = nil
        }
        withAnimation(.easeOut(duration: 0.15)) { candidate = next }
        coach(next == nil ? .unpicked : .picked)
    }

    /// Answering with what is picked. This is the only thing that spends a go.
    private func answer() {
        guard showing == nil, let picked = candidate,
              var playing = round, !playing.isFinished
        else { return }

        // Unwrapped and put back rather than mutated through the optional, so that what
        // the round did and what the screen does next are two plain steps.
        let go = playing.triesUsed
        let worth = QuizRound.points[min(go, QuizRound.points.count - 1)]
        let wanted = playing.current
        let outcome = playing.guess(picked)
        if let wanted, outcome == .wrong || outcome == .missed {
            count(.placeMistaken(wanted, for: picked, go: go))
        }

        // What the card will say about the question that just ended, decided before any
        // of it reaches the screen — and, for a question that did end, what the charts
        // are told about it: which place, and which go it took.
        let settled: Shown?
        switch outcome {
        case .right:
            settled = .found(picked, worth: worth)
            count(.placeSettled(picked, go: go, worth: worth))
        case .missed:
            settled = playing.missed.last.map(Shown.missed)
            if let given = playing.missed.last {
                count(.placeSettled(given, go: nil, worth: 0))
            }
        case .wrong, .ignored:
            settled = nil
        }
        coach(.answered(outcome))

        // Paid here rather than where the summary is drawn. This runs once, when the
        // last question is answered; a view body runs whenever SwiftUI feels like it,
        // and paying from one would pay again on every redraw. Counted after it is paid,
        // so the round count on the signal includes this one.
        if mode?.isPaid == false {
            // No money, no best and no round to the career, and the tip about money
            // being kept would not be true of it.
            if playing.isFinished {
                if let challenge {
                    count(.challengeFinished(playing, against: challenge.score))
                } else {
                    count(.practiceFinished(playing))
                }
            }
        } else if let dailyDay {
            // After every answer, not only the last, so that putting it down half-way
            // and coming back finds it as it was left.
            let done = bank.keepDaily(playing, on: dailyDay)
            if done {
                count(.dailyFinished(playing, streak: bank.wallet.daily.streak(on: dailyDay)))
            }
            if playing.isFinished {
                coach(.roundFinished)
                if done { askForARating() }
            }
        } else if playing.isFinished {
            let pick = bank.wallet.pick
            let welcome = bank.wallet.isNewHere(pick)
            bonus = bank.wallet.bonus(for: playing.score, on: pick)
            let standing = bank.wallet.best(for: pick)
            let record = bank.earn(playing.score, on: pick)
            beatBest = record && standing != nil
            count(.roundFinished(
                playing, pick: pick, rounds: bank.wallet.rounds, newBest: beatBest, welcome: welcome
            ))
            coach(.roundFinished)
            askForARating()
        }

        // One change, not three.
        //
        // `guess` has already moved the round on to the next question, and `showing` is
        // what holds the last one on screen while its answer is read. Set apart, there
        // is a frame in between where the round has moved and nothing is explaining why,
        // and the screen drew it: mid-round the card read out the *next* place before
        // you had been told you found the last one, and on the tenth answer the card
        // went altogether and the end-of-round summary flashed up underneath it.
        //
        // Both were the same frame. Neither can happen while these land together.
        withAnimation(.easeOut(duration: 0.2)) {
            round = playing
            candidate = nil
            showing = settled
        }
    }

    /// Whether to ask for a rating, and when.
    ///
    /// After the third round and after the tenth: the third is the first moment
    /// somebody has played enough to have an opinion, and the tenth is somebody who
    /// stayed. Apple throttles the sheet itself — a few asks a year at most, and none if
    /// the phone has been told not to — so this is a suggestion to the system rather
    /// than a nag to the player, and most of the time it shows nothing. A second and a
    /// half later, so the summary card is on the screen before anything is put over it.
    /// Never on a staged run: a photograph of the game must not have a system sheet in
    /// it, and the staged wallet's round count is whatever the gallery needed anyway.
    private func askForARating() {
        guard stage == nil,
              bank.wallet.rounds == AppStore.roundsBeforeRating || bank.wallet.rounds == 10
        else { return }
        count(.ratingAsked(afterRounds: bank.wallet.rounds))
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            requestReview()
        }
    }

    /// A round from what the wallet asked for — see `Landmarks.round`. Read at the
    /// moment of starting, so a pick made on the menu is what the next round is about.
    private func startRound() {
        let pick = bank.wallet.pick
        begin(Landmarks.round(for: bank.wallet), as: .round(pick))
        count(.roundStarted(
            pick, open: bank.wallet.playable.count, welcome: bank.wallet.isNewHere(pick)
        ))
        coach(.roundStarted)
    }

    /// Today's challenge, from the start or from where it was put down. The day is read
    /// afresh, and stays the round's own if midnight passes while it is being played.
    private func startDaily() {
        let day = Daily.today()
        today = day
        let log = bank.wallet.daily
        guard !log.isFinished(on: day) else { return }
        let kept = log.round(on: day)
        begin(kept ?? QuizRound(asking: Daily.places(on: day)), as: .daily(day))
        count(.dailyStarted(resumed: kept != nil))
        coach(.roundStarted)
    }

    /// Puts a round on the screen.
    private func begin(_ next: QuizRound, as kind: Mode) {
        // A challenge can start a round before the map is ready to; it has been started.
        hasLaunched = true
        // Play again is a way off the end-of-round card as much as Menu is.
        if let round, round.isFinished { coach(.summaryLeft) }
        beatBest = false
        bonus = 0
        showing = nil
        candidate = nil
        lesson = nil
        mode = kind
        round = next
        // A fresh round starts on the whole borough. Mid-round it never does.
        opening += 1
    }

    /// Back to the menu, from the end of a round or from the middle of one.
    ///
    /// A round part-way through is simply dropped, and nothing it had earned is banked.
    /// A round pays when it is played out — paying for an abandoned one would make
    /// answering the three you knew and walking away a better rate than finishing,
    /// which is the opposite of what the money is for.
    ///
    /// The daily is the exception: it is kept where it was, because there is only one of
    /// it and starting it again would be a second go at the same ten.
    private func leave() {
        // A round left part-way is worth a line on a chart; a finished one has already
        // had its say, and leaving its summary for the menu is not leaving the round.
        if let round {
            if round.isFinished {
                coach(.summaryLeft)
            } else {
                switch mode {
                case .daily: count(.dailyLeft(round))
                case .challenge: count(.unpaidLeft("Challenge", round))
                case .practice: count(.unpaidLeft("Practice", round))
                case .round, nil: count(.roundLeft(round, pick: bank.wallet.pick))
                }
                coach(.roundLeft)
            }
        }
        withAnimation(.easeOut(duration: 0.25)) {
            round = nil
            showing = nil
            candidate = nil
            mode = nil
            lesson = nil
        }
        opening += 1
    }

    /// Everything this screen counts goes through here, so that a staged run — which is
    /// the camera, not a player — counts nothing at all rather than relying on the sink
    /// downstream to throw it away.
    private func count(_ signal: AnalyticsSignal) {
        guard stage == nil else { return }
        Analytics.record(signal)
    }

    // MARK: - Showing a first-time player how to play

    /// Tells the tips what happened. Every tip that comes up is counted, which makes the
    /// four of them a funnel on a chart; and the moment the tips end — read to the end,
    /// or skipped — it is written down so they do not come back next launch.
    ///
    /// A staged run is shown one tip and never moves off it: its record keeps nothing and
    /// its counting counts nothing, and a photograph must not change under the camera.
    private func coach(_ event: Tutorial.Event) {
        guard stage == nil else { return }
        let before = tutorial
        tutorial.handle(event)

        if let step = tutorial.step, step != before.step {
            count(.tutorialTip(step))
        }
        if before.isCoaching, !tutorial.isCoaching {
            record.finish()
            count(event == .skipped ? .tutorialSkipped(at: before.step) : .tutorialFinished)
        }
    }

    /// "How to play", from Settings: the tips again, over a round started for them.
    /// Settings only opens from the menu, so there is never a round in the way.
    private func replayTutorial() {
        overlay = nil
        record.replay()
        tutorial = Tutorial(coaching: true)
        count(.tutorialReplayed)
        startRound()
    }

    // MARK: - Staging, for the gallery

    /// A Manhattan place by name, for the staging. Looked up in the data rather than on
    /// a drawing, so the round can be built before the map is.
    private static func place(named name: String) -> Place? {
        BoroughMap.of(.manhattan).neighborhoods
            .firstIndex { $0.name == name }
            .map { Place(.manhattan, $0) }
    }

    /// Plays a round forward to the moment a screenshot wants. Everything here goes
    /// through `guess` like anybody else's round would, so a staged screen is a real
    /// state of the game rather than a picture of one.
    private func play(_ round: inout QuizRound, to stage: Stage) {
        // The same places a player would be allowed to pick: not the answer, not already
        // tried this question, and not one the round has settled. Anything else would put
        // a neighborhood into two of the map's lists at once and draw it twice.
        func elsewhere(_ count: Int) {
            var made = 0
            for place in Place.all(in: .manhattan) {
                guard made < count else { return }
                guard place != round.current, !round.ruledOut.contains(place),
                      !round.found.contains(place), !round.missed.contains(place)
                else { continue }
                _ = round.guess(place)
                made += 1
            }
        }

        switch stage {
        case .menu, .menuCity, .menuNew, .asking, .tutorial, .practice:
            break
        case .picked, .tutorialPicked:
            candidate = QuizView.place(named: "SoHo")
        case .tutorialGoes:
            // One wrong answer on the first question: crossed off, two tries left.
            elsewhere(1)
        case .narrowing:
            elsewhere(2)
            candidate = QuizView.place(named: "West Village")
        case .filling:
            for _ in 0..<4 { if let wanted = round.current { _ = round.guess(wanted) } }
        case .missed:
            for _ in 0..<2 { if let wanted = round.current { _ = round.guess(wanted) } }
            elsewhere(QuizRound.tries)
            if let given = round.missed.last { showing = .missed(given) }
        case .over, .tutorialOver, .dailyOver, .challengeOver:
            var asked = 0
            while let wanted = round.current {
                if asked == 4 || asked == 7 {
                    elsewhere(QuizRound.tries)
                } else {
                    if asked % 3 == 1 { elsewhere(1) }
                    _ = round.guess(wanted)
                }
                asked += 1
            }
        }
    }
}

#Preview {
    QuizView()
}
