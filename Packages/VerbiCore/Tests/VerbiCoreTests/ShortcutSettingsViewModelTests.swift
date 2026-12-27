@testable import VerbiCore
import XCTest

@MainActor
final class ShortcutSettingsViewModelTests: XCTestCase {
    private var settings: AppSettingsStore!

    override func setUp() async throws {
        settings = .shared
        settings.resetToDefaults()
        ShortcutCaptureHealthStore.reset()
    }

    override func tearDown() async throws {
        ShortcutCaptureHealthStore.reset()
        settings.resetToDefaults()
        settings = nil
    }

    func testClearingDictationShortcutSetsPresetToNotSpecified() async {
        let viewModel = ShortcutSettingsViewModel()
        let shortcut = ShortcutDefinition(
            modifiers: [.command],
            primaryKey: .letter("K", keyCode: 0x28),
            trigger: .singleTap,
        )

        viewModel.dictationShortcutDefinition = shortcut
        await Task.yield()
        XCTAssertEqual(settings.dictationSelectedPresetKey, .custom)

        viewModel.dictationShortcutDefinition = nil
        await Task.yield()

        XCTAssertNil(settings.dictationShortcutDefinition)
        XCTAssertNil(settings.dictationModifierShortcutGesture)
        XCTAssertEqual(settings.dictationSelectedPresetKey, .notSpecified)
        XCTAssertEqual(viewModel.dictationSelectedPresetKey, .notSpecified)
    }

    func testClearingMeetingShortcutSetsPresetToNotSpecified() async {
        let viewModel = ShortcutSettingsViewModel()
        let shortcut = ShortcutDefinition(
            modifiers: [.control],
            primaryKey: .letter("J", keyCode: 0x26),
            trigger: .singleTap,
        )

        viewModel.meetingShortcutDefinition = shortcut
        await Task.yield()
        XCTAssertEqual(settings.meetingSelectedPresetKey, .custom)

        viewModel.meetingShortcutDefinition = nil
        await Task.yield()

        XCTAssertNil(settings.meetingShortcutDefinition)
        XCTAssertNil(settings.meetingModifierShortcutGesture)
        XCTAssertEqual(settings.meetingSelectedPresetKey, .notSpecified)
        XCTAssertEqual(viewModel.meetingSelectedPresetKey, .notSpecified)
    }

    func testShortcutCaptureHealthPresentationUpdatesWhenGlobalHealthBecomesDegraded() async {
        let viewModel = ShortcutSettingsViewModel()
        XCTAssertNil(viewModel.shortcutCaptureHealthPresentation)

        ShortcutCaptureHealthStore.updateHealth(
            scope: .global,
            result: "degraded",
            reasonToken: "accessibility_denied",
            requiresGlobalCapture: true,
            accessibilityTrusted: false,
            eventTapExpected: false,
            eventTapActive: false,
        )
        await Task.yield()

        XCTAssertEqual(
            viewModel.shortcutCaptureHealthPresentation?.messageKey,
            "settings.shortcuts.health.degraded.message.permissions_accessibility",
        )
        XCTAssertEqual(viewModel.shortcutCaptureHealthPresentation?.isFallback, false)
    }

    func testDictationShortcutRejectsEnterKey() async {
        let viewModel = ShortcutSettingsViewModel()
        let enterShortcut = ShortcutDefinition(
            modifiers: [.command],
            primaryKey: .symbol("↩", keyCode: 0x24),
            trigger: .singleTap,
        )

        viewModel.dictationShortcutDefinition = enterShortcut
        await Task.yield()

        XCTAssertEqual(settings.dictationShortcutDefinition, AppSettingsStore.defaultDictationShortcutDefinition)
        XCTAssertEqual(
            viewModel.dictationShortcutDefinition,
            AppSettingsStore.defaultDictationShortcutDefinition,
        )
        XCTAssertEqual(
            viewModel.dictationModifierConflictMessage,
            "settings.shortcuts.modifier.primary_key_required".localized,
        )
    }

    func testDictationRefusalWithNoSavedShortcutKeepsViewModelValueNil() async {
        settings.dictationShortcutDefinition = nil
        settings.dictationModifierShortcutGesture = nil
        let viewModel = ShortcutSettingsViewModel()
        let enterShortcut = ShortcutDefinition(
            modifiers: [.command],
            primaryKey: .symbol("↩", keyCode: 0x24),
            trigger: .singleTap,
        )

        viewModel.dictationShortcutDefinition = enterShortcut
        await Task.yield()

        XCTAssertNil(settings.dictationShortcutDefinition)
        XCTAssertNil(viewModel.dictationShortcutDefinition)
        XCTAssertEqual(
            viewModel.dictationModifierConflictMessage,
            "settings.shortcuts.modifier.primary_key_required".localized,
        )
    }

    func testDictationConflictRevertsViewModelValueToSavedShortcut() async {
        let viewModel = ShortcutSettingsViewModel()

        viewModel.dictationShortcutDefinition = AppSettingsStore.defaultMeetingShortcutDefinition
        await Task.yield()

        XCTAssertEqual(settings.dictationShortcutDefinition, AppSettingsStore.defaultDictationShortcutDefinition)
        XCTAssertEqual(
            viewModel.dictationShortcutDefinition,
            AppSettingsStore.defaultDictationShortcutDefinition,
        )
        XCTAssertNotNil(viewModel.dictationModifierConflictMessage)
    }

    func testValidDictationShortcutAfterRefusalIsSavedAndClearsMessage() async {
        let viewModel = ShortcutSettingsViewModel()
        let enterShortcut = ShortcutDefinition(
            modifiers: [.command],
            primaryKey: .symbol("↩", keyCode: 0x24),
            trigger: .singleTap,
        )
        let validShortcut = ShortcutDefinition(
            modifiers: [.command, .option],
            primaryKey: .letter("K", keyCode: 0x28),
            trigger: .singleTap,
        )

        viewModel.dictationShortcutDefinition = enterShortcut
        await Task.yield()
        XCTAssertNotNil(viewModel.dictationModifierConflictMessage)

        viewModel.dictationShortcutDefinition = validShortcut
        await Task.yield()

        XCTAssertEqual(settings.dictationShortcutDefinition, validShortcut)
        XCTAssertEqual(settings.dictationModifierShortcutGesture, validShortcut.asModifierShortcutGesture)
        XCTAssertEqual(viewModel.dictationShortcutDefinition, validShortcut)
        XCTAssertEqual(settings.dictationSelectedPresetKey, .custom)
        XCTAssertEqual(viewModel.dictationSelectedPresetKey, .custom)
        XCTAssertNil(viewModel.dictationModifierConflictMessage)
    }

    func testClearingDictationShortcutAfterRefusalClearsMessage() async {
        let viewModel = ShortcutSettingsViewModel()
        let enterShortcut = ShortcutDefinition(
            modifiers: [.command],
            primaryKey: .symbol("↩", keyCode: 0x24),
            trigger: .singleTap,
        )

        viewModel.dictationShortcutDefinition = enterShortcut
        await Task.yield()
        XCTAssertNotNil(viewModel.dictationModifierConflictMessage)

        viewModel.dictationShortcutDefinition = nil
        await Task.yield()

        XCTAssertNil(settings.dictationShortcutDefinition)
        XCTAssertNil(settings.dictationModifierShortcutGesture)
        XCTAssertEqual(settings.dictationSelectedPresetKey, .notSpecified)
        XCTAssertEqual(viewModel.dictationSelectedPresetKey, .notSpecified)
        XCTAssertNil(viewModel.dictationShortcutDefinition)
        XCTAssertNil(viewModel.dictationModifierConflictMessage)
    }

    func testMeetingConflictRevertsViewModelValueToSavedShortcut() async {
        let viewModel = ShortcutSettingsViewModel()

        viewModel.meetingShortcutDefinition = AppSettingsStore.defaultDictationShortcutDefinition
        await Task.yield()

        XCTAssertEqual(settings.meetingShortcutDefinition, AppSettingsStore.defaultMeetingShortcutDefinition)
        XCTAssertEqual(
            viewModel.meetingShortcutDefinition,
            AppSettingsStore.defaultMeetingShortcutDefinition,
        )
        XCTAssertEqual(
            viewModel.meetingModifierConflictMessage,
            "settings.shortcuts.modifier.conflict".localized(with: "settings.shortcuts.dictation".localized),
        )
    }

    func testMeetingRefusalWithNoSavedShortcutKeepsViewModelValueNil() async {
        settings.meetingShortcutDefinition = nil
        settings.meetingModifierShortcutGesture = nil
        let viewModel = ShortcutSettingsViewModel()

        viewModel.meetingShortcutDefinition = AppSettingsStore.defaultDictationShortcutDefinition
        await Task.yield()

        XCTAssertNil(settings.meetingShortcutDefinition)
        XCTAssertNil(viewModel.meetingShortcutDefinition)
        XCTAssertNotNil(viewModel.meetingModifierConflictMessage)
    }

    func testValidMeetingShortcutAfterRefusalIsSavedAndClearsMessage() async {
        let viewModel = ShortcutSettingsViewModel()
        let validShortcut = ShortcutDefinition(
            modifiers: [.control],
            primaryKey: .letter("J", keyCode: 0x26),
            trigger: .singleTap,
        )

        viewModel.meetingShortcutDefinition = AppSettingsStore.defaultDictationShortcutDefinition
        await Task.yield()
        XCTAssertNotNil(viewModel.meetingModifierConflictMessage)

        viewModel.meetingShortcutDefinition = validShortcut
        await Task.yield()

        XCTAssertEqual(settings.meetingShortcutDefinition, validShortcut)
        XCTAssertEqual(settings.meetingModifierShortcutGesture, validShortcut.asModifierShortcutGesture)
        XCTAssertEqual(viewModel.meetingShortcutDefinition, validShortcut)
        XCTAssertEqual(settings.meetingSelectedPresetKey, .custom)
        XCTAssertEqual(viewModel.meetingSelectedPresetKey, .custom)
        XCTAssertNil(viewModel.meetingModifierConflictMessage)
    }

    func testClearingMeetingShortcutAfterRefusalClearsMessage() async {
        let viewModel = ShortcutSettingsViewModel()

        viewModel.meetingShortcutDefinition = AppSettingsStore.defaultDictationShortcutDefinition
        await Task.yield()
        XCTAssertNotNil(viewModel.meetingModifierConflictMessage)

        viewModel.meetingShortcutDefinition = nil
        await Task.yield()

        XCTAssertNil(settings.meetingShortcutDefinition)
        XCTAssertNil(settings.meetingModifierShortcutGesture)
        XCTAssertEqual(settings.meetingSelectedPresetKey, .notSpecified)
        XCTAssertEqual(viewModel.meetingSelectedPresetKey, .notSpecified)
        XCTAssertNil(viewModel.meetingShortcutDefinition)
        XCTAssertNil(viewModel.meetingModifierConflictMessage)
    }

    func testResetShortcutsRestoresDefaultDictationAndMeetingShortcuts() async {
        let viewModel = ShortcutSettingsViewModel()
        let customDictationShortcut = ShortcutDefinition(
            modifiers: [.command, .option],
            primaryKey: .letter("K", keyCode: 0x28),
            trigger: .singleTap,
        )
        let customMeetingShortcut = ShortcutDefinition(
            modifiers: [.control],
            primaryKey: .letter("J", keyCode: 0x26),
            trigger: .singleTap,
        )

        viewModel.dictationShortcutDefinition = customDictationShortcut
        viewModel.meetingShortcutDefinition = customMeetingShortcut
        await Task.yield()
        XCTAssertEqual(settings.dictationShortcutDefinition, customDictationShortcut)
        XCTAssertEqual(settings.meetingShortcutDefinition, customMeetingShortcut)

        viewModel.resetShortcuts()
        await Task.yield()

        XCTAssertEqual(settings.dictationShortcutDefinition, AppSettingsStore.defaultDictationShortcutDefinition)
        XCTAssertEqual(viewModel.dictationShortcutDefinition, AppSettingsStore.defaultDictationShortcutDefinition)
        XCTAssertEqual(
            settings.dictationModifierShortcutGesture,
            AppSettingsStore.defaultDictationShortcutDefinition.asModifierShortcutGesture,
        )
        XCTAssertEqual(settings.dictationSelectedPresetKey, .custom)
        XCTAssertEqual(viewModel.dictationSelectedPresetKey, .custom)
        XCTAssertNil(viewModel.dictationModifierConflictMessage)
        XCTAssertEqual(settings.meetingShortcutDefinition, AppSettingsStore.defaultMeetingShortcutDefinition)
        XCTAssertEqual(viewModel.meetingShortcutDefinition, AppSettingsStore.defaultMeetingShortcutDefinition)
        XCTAssertEqual(
            settings.meetingModifierShortcutGesture,
            AppSettingsStore.defaultMeetingShortcutDefinition.asModifierShortcutGesture,
        )
        XCTAssertEqual(settings.meetingSelectedPresetKey, .custom)
        XCTAssertEqual(viewModel.meetingSelectedPresetKey, .custom)
        XCTAssertNil(viewModel.meetingModifierConflictMessage)
        XCTAssertEqual(viewModel.selectedPresetKey, .custom)
        XCTAssertFalse(viewModel.isRecordingCustomShortcut)
    }
}
