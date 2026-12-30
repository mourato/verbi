@testable import VerbiCoreInfrastructure
@testable import VerbiCoreUI
import XCTest

@MainActor
final class SettingsPreviewIsolationTests: XCTestCase {
    override func setUp() async throws {
        try AppSettingsTestIsolationLock.acquire()
        try await super.setUp()
    }

    override func tearDown() async throws {
        AppSettingsTestIsolationLock.release()
        try await super.tearDown()
    }

    func testPreviewSettingsInstance_DoesNotTouchStandardPreferences() {
        let preview = AppSettingsStore.makePreviewInstance()
        XCTAssertFalse(preview === AppSettingsStore.shared)

        let remindersBefore = AppSettingsStore.shared.meetingRemindersEnabled
        let leadMinutesBefore = AppSettingsStore.shared.meetingReminderLeadMinutes

        preview.meetingRemindersEnabled = !remindersBefore
        preview.meetingReminderLeadMinutes = leadMinutesBefore == 42 ? 7 : 42

        XCTAssertEqual(AppSettingsStore.shared.meetingRemindersEnabled, remindersBefore)
        XCTAssertEqual(AppSettingsStore.shared.meetingReminderLeadMinutes, leadMinutesBefore)
        XCTAssertEqual(preview.meetingRemindersEnabled, !remindersBefore)
        XCTAssertEqual(preview.meetingReminderLeadMinutes, leadMinutesBefore == 42 ? 7 : 42)
    }

    func testPreviewMetricsViewModel_UsesFictitiousDependencies() async {
        let previewSettings = AppSettingsStore.makePreviewInstance()
        let sharedBefore = AppSettingsStore.shared.isMeetingTranscriptionEnabled

        let viewModel = MetricsDashboardViewModel(
            storage: PreviewStorageService.preview,
            calendarEventService: PreviewCalendarEventService.preview,
            recordingManager: PreviewRecordingService.preview,
            settingsStore: previewSettings
        )
        viewModel.showMeetings = true

        await viewModel.load()

        XCTAssertEqual(viewModel.summary.sessionsRecorded, 5)
        XCTAssertEqual(viewModel.upcomingEvents.count, 2)
        XCTAssertEqual(viewModel.calendarPermissionState, .granted)
        XCTAssertEqual(AppSettingsStore.shared.isMeetingTranscriptionEnabled, sharedBefore)
    }

    func testPreviewServiceViewModel_UsesFictitiousKeychain() {
        let previewSettings = AppSettingsStore.makePreviewInstance()
        let keychain = PreviewKeychainProvider()
        let realKeyBefore = DefaultKeychainProvider().existsTranscriptionAPIKey(for: .openai)
        let sharedSelectionBefore = AppSettingsStore.shared.transcriptionDictationSelection

        let viewModel = ServiceSettingsViewModel(settings: previewSettings, keychain: keychain)
        viewModel.updateDictationProvider(rawValue: TranscriptionProvider.openai.rawValue)
        viewModel.saveTranscriptionAPIKey("preview-openai-key", for: .openai)

        XCTAssertTrue(keychain.existsTranscriptionAPIKey(for: .openai))
        XCTAssertEqual(DefaultKeychainProvider().existsTranscriptionAPIKey(for: .openai), realKeyBefore)
        XCTAssertEqual(AppSettingsStore.shared.transcriptionDictationSelection, sharedSelectionBefore)
        XCTAssertEqual(previewSettings.transcriptionDictationSelection.provider, .openai)
    }
}
