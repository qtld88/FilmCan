import XCTest
@testable import FilmCan

/// An answer given for one drive's question never answers another drive's.
@MainActor
final class DuplicatePromptAnswerTests: XCTestCase {
    private func prompt(_ drive: String) -> DuplicatePrompt {
        DuplicatePrompt(sourcePath: "/s/a", destinationPath: "/Volumes/\(drive)/a", isDirectory: false,
                        counterTemplate: "_001")
    }

    private func waitUntil(_ done: () -> Bool) async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(nanoseconds: 5_000_000) }
    }

    func test_applyToAll_isAskedAgainForTheNextDrive() async throws {
        let c = DuplicatePromptCoordinator()
        let first = Task { await c.resolveDuplicate(prompt: self.prompt("SSD_A")) }
        try await waitUntil { c.activeDuplicatePrompt != nil }
        c.submitDuplicateResolution(action: .overwrite, applyToAll: true)
        _ = await first.value
        let second = Task { await c.resolveDuplicate(prompt: self.prompt("SSD_B")) }
        try await waitUntil { c.activeDuplicatePrompt != nil }
        let asked = c.activeDuplicatePrompt?.destinationPath
        c.close()
        _ = await second.value
        XCTAssertEqual(asked, "/Volumes/SSD_B/a")
    }

    func test_applyToAll_leavesTheQuestionAlreadyWaitingForTheNextDrive() async throws {
        let c = DuplicatePromptCoordinator()
        let first = Task { await c.resolveDuplicate(prompt: self.prompt("SSD_A")) }
        try await waitUntil { c.activeDuplicatePrompt != nil }
        let second = Task { await c.resolveDuplicate(prompt: self.prompt("SSD_B")) }
        try await Task.sleep(nanoseconds: 100_000_000)
        c.submitDuplicateResolution(action: .overwrite, applyToAll: true)
        _ = await first.value
        let asked = c.activeDuplicatePrompt?.destinationPath
        c.close()
        let answer = await second.value
        XCTAssertEqual(asked, "/Volumes/SSD_B/a")
        XCTAssertEqual(answer.action, .skip)
    }

    func test_cancelRun_answersEveryWaitingQuestion() async throws {
        let vm = TransferViewModel(isBackgroundWorker: true)
        let first = Task { await vm.resolveDuplicate(prompt: self.prompt("SSD_A")) }
        try await waitUntil { vm.activeDuplicatePrompt != nil }
        let second = Task { await vm.resolveDuplicate(prompt: self.prompt("SSD_B")) }
        try await Task.sleep(nanoseconds: 100_000_000)
        vm.cancelRunFromDuplicatePrompt()
        let a = await first.value, b = await second.value
        XCTAssertEqual([a.action, b.action], [.skip, .skip])
        XCTAssertNil(vm.activeDuplicatePrompt)
    }
}
