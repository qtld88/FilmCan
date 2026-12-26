import Foundation

/// What a movie's Run is checking or asking before it starts. Kept outside the editor:
/// showing another movie closes the editor, and the question must not go with it.
@MainActor
final class RunPreparation: ObservableObject {
    static let shared = RunPreparation()

    enum Step: Hashable {
        case netflixNames, sameNames, previousDay, earlierCopy, space
    }

    struct Question: Identifiable, Equatable {
        let id = UUID()
        let configId: UUID
        let movie: String
        let step: Step
        let message: String
        /// Folders offered with the question.
        var folders: [String] = []
    }

    @Published private(set) var preparing: Set<UUID> = []
    @Published private var questions: [UUID: Question] = [:]
    /// Questions already answered for this Run: each is asked once.
    private var answered: [UUID: Set<Step>] = [:]
    private var resuming: Set<UUID> = []

    /// The question of the movie on screen, else another movie's.
    func question(selected: UUID?) -> Question? {
        selected.flatMap { questions[$0] }
            ?? questions.values.min { $0.movie.localizedStandardCompare($1.movie) == .orderedAscending }
    }

    func isPreparing(_ configId: UUID) -> Bool { preparing.contains(configId) || questions[configId] != nil }

    /// A click on Run: every question may be asked again.
    func startOver(_ configId: UUID) { answered[configId] = nil }

    func begin(_ configId: UUID) { preparing.insert(configId) }
    func end(_ configId: UUID) { preparing.remove(configId) }

    func ask(_ question: Question) {
        preparing.remove(question.configId)
        questions[question.configId] = question
    }

    func note(_ step: Step, answeredFor configId: UUID) { answered[configId, default: []].insert(step) }
    func isAnswered(_ step: Step, for configId: UUID) -> Bool { answered[configId]?.contains(step) == true }

    func cancel(_ question: Question) {
        guard questions[question.configId] == question else { return }
        questions[question.configId] = nil
        answered[question.configId] = nil
    }

    /// True once per question: a second click on a closing alert starts nothing.
    func goOn(_ question: Question) -> Bool {
        guard questions[question.configId] == question else { return false }
        questions[question.configId] = nil
        note(question.step, answeredFor: question.configId)
        return true
    }

    /// The movie goes on in its own editor, not on screen yet.
    func resumeLater(_ configId: UUID) { resuming.insert(configId) }
    func takeResume(_ configId: UUID) -> Bool { resuming.remove(configId) != nil }
}
