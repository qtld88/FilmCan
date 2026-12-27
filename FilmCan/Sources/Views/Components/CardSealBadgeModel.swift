import Foundation

/// What one source card's seal badge shows. Reads the card again on periodic refreshes,
/// not only when it is mounted: files can be added to it while it stays in.
@MainActor
final class CardSealBadgeModel: ObservableObject {
    @Published private(set) var state: SealState = .none
    @Published private(set) var notOnCard: CardSealService.UnwrittenReason?
    @Published private(set) var elsewhereText: String?

    /// A walk never takes more than 1/20 of the time, however many files the card holds.
    private static let minimumDelay: TimeInterval = 5
    private static let delayPerSecondRead: Double = 20

    private let clock: () -> TimeInterval
    private let evaluate: ((URL) async -> SealState)?
    private var requiring: [String] = []
    private var source = ""
    private var isCopying = false
    private var isReading = false
    private var readAgain = false
    /// Bumped when what is being read no longer answers the question.
    private var generation = 0
    private var lastEnd: TimeInterval?
    private var lastDuration: TimeInterval = 0

    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         evaluate: ((URL) async -> SealState)? = nil) {
        self.clock = clock
        self.evaluate = evaluate
    }

    func refresh(source: String, isCopying: Bool, forced: Bool, requiring: [String] = []) async {
        var forced = forced
        // A state computed for another set of drives is never shown.
        if source != self.source || requiring != self.requiring {
            self.source = source
            self.requiring = requiring
            forget()
            forced = true
        }
        // The seal is about an earlier backup: it must not come back by itself after this one.
        if isCopying {
            if !self.isCopying { forget() }
            self.isCopying = true
            return
        }
        if self.isCopying {
            self.isCopying = false
            forced = true
        }
        if isReading {
            if forced { readAgain = true }
            return
        }
        if !forced, let lastEnd,
           clock() - lastEnd < max(Self.minimumDelay, Self.delayPerSecondRead * lastDuration) {
            return
        }

        isReading = true
        defer { isReading = false }
        repeat {
            readAgain = false
            let asked = generation
            let card = URL(fileURLWithPath: self.source)
            let drives = self.requiring
            let start = clock()
            let result: SealState
            if let evaluate {
                result = await evaluate(card)
            } else {
                result = await CardSealService.evaluate(source: card, requiring: drives)
            }
            let end = clock()
            lastEnd = end
            lastDuration = end - start
            var text: String?
            if case .elsewhere(let on, let missing) = result {
                text = await Task.detached {
                    let drives = CardSealService.driveLists(on: on, missing: missing)
                    return LF("Backed up on %@, not on %@", drives.on, drives.missing)
                }.value
            }
            guard asked == generation else { continue }
            elsewhereText = text
            state = result
            notOnCard = CardSealService.whySealIsOnlyInMemory(source: card)
        } while readAgain && !self.isCopying
    }

    private func forget() {
        generation += 1
        lastEnd = nil
        state = .none
        notOnCard = nil
        elsewhereText = nil
    }
}
