@testable import VerbiCore
import XCTest

@MainActor
final class MeetingNotesShortcutVMTests: XCTestCase {
    private var settings: AppSettingsStore!

    override func setUp() async throws {
        settings = .shared
        settings.resetToDefaults()
    }

    override func tearDown() async throws {
        settings.resetToDefaults()
        settings = nil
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
            primaryKey: .letter("N", keyCode: 0x2d),
            trigger: .singleTap,
        )
    }

    private var fnShortcut: ShortcutDefinition {
        ShortcutDefinition(
            modifiers: [.fn, .command],
            primaryKey: .letter("N", keyCode: 0x2d),
            trigger: .singleTap,
        )
    }

    func testValidShortcutPersistsMeetingNotesShortcutDefinition() async {
        let viewModel = MeetingNotesShortcutSettingsViewModel()
        let shortcut = validShortcut

        viewModel.meetingNotesShortcutDefinition = shortcut
        await drainMainQueue()

        XCTAssertEqual(settings.meetingNotesShortcutDefinition, shortcut)
        XCTAssertNil(viewModel.meetingNotesShortcutConflictMessage)
    }

    func testClearingShortcutRemovesPersistedMeetingNotesShortcut() async {
        let viewModel = MeetingNotesShortcutSettingsViewModel()

        viewModel.meetingNotesShortcutDefinition = validShortcut
        await drainMainQueue()
        XCTAssertEqual(settings.meetingNotesShortcutDefinition, validShortcut)

        viewModel.meetingNotesShortcutDefinition = nil
        await drainMainQueue()

        XCTAssertNil(settings.meetingNotesShortcutDefinition)
        XCTAssertNil(viewModel.meetingNotesShortcutConflictMessage)
    }

    func testConfiguredShortcutBindingsIncludesMeetingNotesShortcut() {
        let shortcut = ShortcutDefinition(
            modifiers: [.control, .option],
            primaryKey: .letter("N", keyCode: 0x2d),
            trigger: .singleTap,
        )

        settings.meetingNotesShortcutDefinition = shortcut

        XCTAssertTrue(
            settings.configuredShortcutBindings.contains(where: { binding in
                binding.actionID == .meetingNotes && binding.shortcut == shortcut
            }),
        )
    }

    func testFnShortcutIsRejectedForMeetingNotesHotkey() async {
        let viewModel = MeetingNotesShortcutSettingsViewModel()

        viewModel.meetingNotesShortcutDefinition = fnShortcut
        await drainMainQueue()

        XCTAssertEqual(
            settings.meetingNotesShortcutDefinition,
            AppSettingsStore.defaultMeetingNotesShortcutDefinition,
        )
        XCTAssertEqual(
            viewModel.meetingNotesShortcutDefinition,
            AppSettingsStore.defaultMeetingNotesShortcutDefinition,
        )
        XCTAssertEqual(
            viewModel.meetingNotesShortcutConflictMessage,
            "settings.general.cancel_recording_shortcut_unsupported".localized,
        )
    }

    func testValidShortcutAfterRefusalIsSavedAndClearsMessage() async {
        let viewModel = MeetingNotesShortcutSettingsViewModel()

        viewModel.meetingNotesShortcutDefinition = fnShortcut
        await drainMainQueue()
        XCTAssertNotNil(viewModel.meetingNotesShortcutConflictMessage)

        viewModel.meetingNotesShortcutDefinition = validShortcut
        await drainMainQueue()

        XCTAssertEqual(settings.meetingNotesShortcutDefinition, validShortcut)
        XCTAssertEqual(viewModel.meetingNotesShortcutDefinition, validShortcut)
        XCTAssertNil(viewModel.meetingNotesShortcutConflictMessage)
    }

    func testValidShortcutChosenImmediatelyAfterRefusalBeforeDrainIsSaved() async {
        let viewModel = MeetingNotesShortcutSettingsViewModel()

        viewModel.meetingNotesShortcutDefinition = fnShortcut
        viewModel.meetingNotesShortcutDefinition = validShortcut
        await drainMainQueue()

        XCTAssertEqual(settings.meetingNotesShortcutDefinition, validShortcut)
        XCTAssertEqual(viewModel.meetingNotesShortcutDefinition, validShortcut)
        XCTAssertNil(viewModel.meetingNotesShortcutConflictMessage)
    }

    func testClearingAfterRefusalClearsMessage() async {
        let viewModel = MeetingNotesShortcutSettingsViewModel()

        viewModel.meetingNotesShortcutDefinition = fnShortcut
        await drainMainQueue()
        XCTAssertNotNil(viewModel.meetingNotesShortcutConflictMessage)

        viewModel.meetingNotesShortcutDefinition = nil
        await drainMainQueue()

        XCTAssertNil(settings.meetingNotesShortcutDefinition)
        XCTAssertNil(viewModel.meetingNotesShortcutConflictMessage)
    }
}
