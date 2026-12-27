import Foundation

struct RollNumbering: Codable, Equatable {
    var enabled = false
    var cameraPrefix = "A"
    var soundPrefix = "S"
    var digits = 3
    var cameraStart = 1
    var soundStart = 1
    /// ARRI / RED cards keep their own reel name.
    var keepCameraReelNames = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        cameraPrefix = try c.decodeIfPresent(String.self, forKey: .cameraPrefix) ?? "A"
        soundPrefix = try c.decodeIfPresent(String.self, forKey: .soundPrefix) ?? "S"
        digits = try c.decodeIfPresent(Int.self, forKey: .digits) ?? 3
        cameraStart = try c.decodeIfPresent(Int.self, forKey: .cameraStart) ?? 1
        soundStart = try c.decodeIfPresent(Int.self, forKey: .soundStart) ?? 1
        keepCameraReelNames = try c.decodeIfPresent(Bool.self, forKey: .keepCameraReelNames) ?? true
    }
}

enum CardRole: String, Codable { case camera, sound, notACard }

/// A new shoot day starts after a long break, not at midnight: a night shoot stays on its day.
enum ShootDayCounter {
    static let longBreak: TimeInterval = 12 * 3600
    static let shortBreak: TimeInterval = 8 * 3600

    /// The shoot day a backup of `movie` started now would use.
    static func day(of movie: BackupConfiguration, state: RollNumberingStore.ConfigState,
                    now: Date = Date()) -> String {
        guard movie.dayAutoAdvance else { return movie.day }
        let day = state.currentDay ?? movie.day
        return day.trimmingCharacters(in: .whitespaces).isEmpty || isNewDay(state, now: now) ? next(day) : day
    }

    /// True when a copy started now opens a new shoot day.
    static func isNewDay(_ state: RollNumberingStore.ConfigState, now: Date, calendar: Calendar = .current) -> Bool {
        guard let last = state.lastRunDate else { return false }
        let first = state.dayStartedAt ?? last
        // Typed when the new day was already due: it names that new day.
        if let typed = state.dayTypedAt, isDue(last: last, first: first, now: typed, calendar: calendar) { return false }
        return isDue(last: last, first: first, now: now, calendar: calendar)
    }

    /// The day after `day` when `now` opens a new one (`lastRun`: end of the last copy).
    static func advance(day: String, lastRun: Date?, now: Date, calendar: Calendar) -> String {
        var state = RollNumberingStore.ConfigState()
        state.lastRunDate = lastRun
        return day.trimmingCharacters(in: .whitespaces).isEmpty || isNewDay(state, now: now, calendar: calendar)
            ? next(day) : day
    }

    /// `last`: end of the last copy. `first`: first copy of the shoot day under way.
    private static func isDue(last: Date, first: Date, now: Date, calendar: Calendar) -> Bool {
        let gap = now.timeIntervalSince(last)
        if gap >= longBreak { return true }
        return gap >= shortBreak && !calendar.isDate(first, inSameDayAs: now)
    }

    /// The day the Catalog has for these cards (their clip keys) when each was copied for
    /// this movie, no clip more or less, all on one day. A roll dated instead of numbered
    /// was copied before the movie had shoot days.
    static func dayAlreadyCopied(cards: [[String]], movie: UUID, named name: String, rolls: [CatalogRoll]) -> String? {
        guard !cards.isEmpty else { return nil }
        let own = rolls.filter { $0.belongs(toMovie: movie, named: name) }
        var days = Set<String>()
        for card in cards {
            let clips = Set(card).count
            guard clips > 0, let roll = own.last(where: { roll in
                guard let keys = roll.clipKeys, Set(keys).count == clips else { return false }
                return CardFingerprint.matchingClipCount(keys, card) == clips
            }) else { return nil }
            days.insert(roll.shootDay)
        }
        guard days.count == 1, let day = days.first,
              day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil else { return nil }
        return day
    }

    /// The next day, its number as wide as before ("Day01"→"Day02", "D9"→"D10",
    /// "Day099"→"Day100"). Empty ⇒ "Day01". No number at the end ⇒ unchanged.
    static func next(_ day: String) -> String {
        let trimmed = day.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "Day01" }
        let digits = trimmed.reversed().prefix { $0.isNumber }
        guard !digits.isEmpty else { return day }
        let numberString = String(digits.reversed())
        guard let value = Int(numberString) else { return day }
        let prefix = String(trimmed.dropLast(numberString.count))
        let next = String(value + 1)
        let padded = String(repeating: "0", count: max(0, numberString.count - next.count)) + next
        return prefix + padded
    }
}
