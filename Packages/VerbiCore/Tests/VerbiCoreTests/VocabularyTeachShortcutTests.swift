@testable import VerbiCore
import XCTest

@MainActor
final class VocabularyTeachShortcutTests: XCTestCase {
    private var settings: AppSettingsStore!

    override func setUp() async throws {
        settings = .shared
        settings.resetToDefaults()
    }

    override func tearDown() async throws {
        settings.resetToDefaults()
        settings = nil
    }

    func testNoDefaultShortcutIsAssigned() {
        XCTAssertNil(settings.vocabularyTeachShortcutDefinition)
    }

    private func drainMainQueue() async {
        let drained = expectation(description: "main queue drained")
        OperationQueue.main.addOperation {
            OperationQueue.main.addOperation {
                drained.fulfill()
            }
        }
        await fulfillment(of: [drained], timeout: 5)
    }

    private var validShortcut: ShortcutDefinition {
        ShortcutDefinition(
            modifiers: [.control, .option],
            primaryKey: .letter("T", keyCode: 0x11),
            trigger: .singleTap
        )
    }

    private var fnShortcut: ShortcutDefinition {
        ShortcutDefinition(
            modifiers: [.fn, .command],
            primaryKey: .letter("T", keyCode: 0x11),
            trigger: .singleTap
        )
    }

    func testShortcutConflictingWithNotesPanelIsRejected() async {
        let viewModel = VocabularyTeachShortcutSettingsViewModel()
        viewModel.vocabularyTeachShortcutDefinition = AppSettingsStore.defaultMeetingNotesShortcutDefinition
        await drainMainQueue()

        XCTAssertNil(settings.vocabularyTeachShortcutDefinition)
        XCTAssertNil(viewModel.vocabularyTeachShortcutDefinition)
        XCTAssertNotNil(viewModel.vocabularyTeachShortcutConflictMessage)
    }

    func testFnShortcutIsRejectedForVocabularyTeachHotkey() async {
        let viewModel = VocabularyTeachShortcutSettingsViewModel()

        viewModel.vocabularyTeachShortcutDefinition = fnShortcut
        await drainMainQueue()

        XCTAssertNil(settings.vocabularyTeachShortcutDefinition)
        XCTAssertNil(viewModel.vocabularyTeachShortcutDefinition)
        XCTAssertEqual(
            viewModel.vocabularyTeachShortcutConflictMessage,
            "settings.general.cancel_recording_shortcut_unsupported".localized,
        )
    }

    func testRefusalRevertsToPreviouslySavedShortcutAndKeepsMessage() async {
        let viewModel = VocabularyTeachShortcutSettingsViewModel()

        viewModel.vocabularyTeachShortcutDefinition = validShortcut
        await drainMainQueue()
        XCTAssertEqual(settings.vocabularyTeachShortcutDefinition, validShortcut)

        viewModel.vocabularyTeachShortcutDefinition = fnShortcut
        await drainMainQueue()

        XCTAssertEqual(settings.vocabularyTeachShortcutDefinition, validShortcut)
        XCTAssertEqual(viewModel.vocabularyTeachShortcutDefinition, validShortcut)
        XCTAssertEqual(
            viewModel.vocabularyTeachShortcutConflictMessage,
            "settings.general.cancel_recording_shortcut_unsupported".localized,
        )
    }

    func testValidShortcutAfterRefusalIsSavedAndClearsMessage() async {
        let viewModel = VocabularyTeachShortcutSettingsViewModel()

        viewModel.vocabularyTeachShortcutDefinition = fnShortcut
        await drainMainQueue()
        XCTAssertNotNil(viewModel.vocabularyTeachShortcutConflictMessage)

        viewModel.vocabularyTeachShortcutDefinition = validShortcut
        await drainMainQueue()

        XCTAssertEqual(settings.vocabularyTeachShortcutDefinition, validShortcut)
        XCTAssertEqual(viewModel.vocabularyTeachShortcutDefinition, validShortcut)
        XCTAssertNil(viewModel.vocabularyTeachShortcutConflictMessage)
    }

    func testValidShortcutChosenImmediatelyAfterRefusalBeforeDrainIsSaved() async {
        let viewModel = VocabularyTeachShortcutSettingsViewModel()

        viewModel.vocabularyTeachShortcutDefinition = fnShortcut
        viewModel.vocabularyTeachShortcutDefinition = validShortcut
        await drainMainQueue()

        XCTAssertEqual(settings.vocabularyTeachShortcutDefinition, validShortcut)
        XCTAssertEqual(viewModel.vocabularyTeachShortcutDefinition, validShortcut)
        XCTAssertNil(viewModel.vocabularyTeachShortcutConflictMessage)
    }

    func testClearingAfterRefusalClearsMessage() async {
        let viewModel = VocabularyTeachShortcutSettingsViewModel()

        viewModel.vocabularyTeachShortcutDefinition = validShortcut
        await drainMainQueue()

        viewModel.vocabularyTeachShortcutDefinition = fnShortcut
        await drainMainQueue()
        XCTAssertNotNil(viewModel.vocabularyTeachShortcutConflictMessage)

        viewModel.vocabularyTeachShortcutDefinition = nil
        await drainMainQueue()

        XCTAssertNil(settings.vocabularyTeachShortcutDefinition)
        XCTAssertNil(viewModel.vocabularyTeachShortcutDefinition)
        XCTAssertNil(viewModel.vocabularyTeachShortcutConflictMessage)
    }

    func testFreeShortcutPersistsAndJoinsConflictBindings() async {
        let shortcut = validShortcut
        let viewModel = VocabularyTeachShortcutSettingsViewModel()

        viewModel.vocabularyTeachShortcutDefinition = shortcut
        await drainMainQueue()

        XCTAssertEqual(settings.vocabularyTeachShortcutDefinition, shortcut)
        XCTAssertNil(viewModel.vocabularyTeachShortcutConflictMessage)
        XCTAssertTrue(
            settings.configuredShortcutBindings.contains { binding in
                binding.actionID == .vocabularyTeach && binding.shortcut == shortcut
            }
        )
    }
}
