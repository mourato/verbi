@testable import VerbiCoreCommon
@testable import VerbiCoreData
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
        _ = AppSettingsStore.shared
        let migrationFlagBefore = UserDefaults.standard.object(forKey: AppIdentity.userDefaultsDomainMigrationFlag)
        let remindersBefore = UserDefaults.standard.object(forKey: AppSettingsStore.Keys.meetingRemindersEnabled)
        let leadMinutesBefore = UserDefaults.standard.object(forKey: AppSettingsStore.Keys.meetingReminderLeadMinutes)
        let autoStartBefore = UserDefaults.standard.object(forKey: AppSettingsStore.Keys.autoStartRecording)

        let preview = AppSettingsStore.makePreviewInstance()
        XCTAssertFalse(preview === AppSettingsStore.shared)

        preview.meetingRemindersEnabled = false
        preview.meetingReminderLeadMinutes = 42
        preview.meetingDetectionMode = .auto

        assertStandardValue(AppIdentity.userDefaultsDomainMigrationFlag, unchangedFrom: migrationFlagBefore)
        assertStandardValue(AppSettingsStore.Keys.meetingRemindersEnabled, unchangedFrom: remindersBefore)
        assertStandardValue(AppSettingsStore.Keys.meetingReminderLeadMinutes, unchangedFrom: leadMinutesBefore)
        assertStandardValue(AppSettingsStore.Keys.autoStartRecording, unchangedFrom: autoStartBefore)
        XCTAssertEqual(preview.meetingRemindersEnabled, true)
        XCTAssertEqual(preview.meetingReminderLeadMinutes, 42)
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

    func testPreviewAwareDefaults_SelectFictitiousServicesOnlyForPreviews() {
        XCTAssertTrue(MetricsDashboardViewModel.defaultStorage(isPreview: true) is PreviewStorageService)
        XCTAssertTrue(MetricsDashboardViewModel.defaultStorage(isPreview: false) is FileSystemStorageService)
        XCTAssertTrue(MetricsDashboardViewModel.defaultCalendarEventService(isPreview: true) is PreviewCalendarEventService)
        XCTAssertTrue(MetricsDashboardViewModel.defaultCalendarEventService(isPreview: false) is CalendarEventService)
        XCTAssertTrue(MetricsDashboardViewModel.defaultRecordingService(isPreview: true) is PreviewRecordingService)
        XCTAssertTrue(MetricsDashboardViewModel.defaultRecordingService(isPreview: false) is RecordingManager)
        XCTAssertTrue(ServiceSettingsViewModel.defaultKeychainProvider(isPreview: true) is PreviewKeychainProvider)
        XCTAssertTrue(ServiceSettingsViewModel.defaultKeychainProvider(isPreview: false) is DefaultKeychainProvider)
    }

    private func assertStandardValue(_ key: String, unchangedFrom before: Any?) {
        let after = UserDefaults.standard.object(forKey: key)
        if let before {
            XCTAssertEqual(after as? NSObject, before as? NSObject)
        } else {
            XCTAssertNil(after)
        }
    }
}
