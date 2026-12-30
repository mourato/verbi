import Foundation
import VerbiCoreData
import VerbiCoreDomain

public final class PreviewStorageService: StorageService, @unchecked Sendable {
    public var recordingsDirectory: URL {
        URL(fileURLWithPath: "/tmp/verbi-preview/recordings", isDirectory: true)
    }

    private var metadata: [TranscriptionMetadata]
    private var transcriptions: [CaptureArtifact]

    public init(metadata: [TranscriptionMetadata] = [], transcriptions: [CaptureArtifact] = []) {
        self.metadata = metadata
        self.transcriptions = transcriptions
    }

    public static var preview: PreviewStorageService {
        PreviewStorageService(metadata: previewMetadata())
    }

    public func createRecordingURL(for meeting: CaptureSession, type: RecordingType) -> URL {
        recordingsDirectory.appendingPathComponent("preview-\(meeting.id.uuidString)-\(type.rawValue).m4a")
    }

    public func cleanupTemporaryFiles(urls _: [URL]) {}

    public func saveTranscription(_ transcription: CaptureArtifact) throws {
        if let existingIndex = transcriptions.firstIndex(where: { $0.id == transcription.id }) {
            transcriptions[existingIndex] = transcription
        } else {
            transcriptions.append(transcription)
        }
    }

    public func saveModelPerformanceAttempt(_: ModelPerformanceAttempt) throws {}

    public func loadTranscriptions() throws -> [CaptureArtifact] {
        transcriptions
    }

    public func loadAllMetadata() throws -> [TranscriptionMetadata] {
        metadata
    }

    public func loadMetadata(matching _: TranscriptionMetadataQuery) throws -> [TranscriptionMetadata] {
        metadata
    }

    public func loadModelPerformanceAttempts(matching _: ModelPerformanceAttemptQuery) throws -> [ModelPerformanceAttempt] {
        []
    }

    public func loadTranscription(by id: UUID) throws -> CaptureArtifact? {
        transcriptions.first(where: { $0.id == id })
    }

    public func deleteTranscription(by id: UUID) throws {
        transcriptions.removeAll(where: { $0.id == id })
        metadata.removeAll(where: { $0.id == id })
    }

    public func cleanupOldTranscriptions(olderThanDays _: Int) throws {}

    public func computeRetentionCleanupPreview(olderThanDays days: Int) throws -> RetentionCleanupPreview {
        RetentionCleanupPreview(retentionDays: days, audioFiles: [])
    }

    public func performRetentionCleanup(preview _: RetentionCleanupPreview) throws -> RetentionCleanupResult {
        RetentionCleanupResult(deletedAudioCount: 0)
    }

    private static func previewMetadata() -> [TranscriptionMetadata] {
        let now = Date()
        func item(
            daysAgo: TimeInterval,
            purpose: CapturePurpose,
            app: CaptureOrigin,
            wordCount: Int,
            duration: TimeInterval
        ) -> TranscriptionMetadata {
            let start = now.addingTimeInterval(-daysAgo)
            let appName = switch app {
            case .zoom: "Zoom"
            case .microsoftTeams: "Microsoft Teams"
            default: "Preview"
            }
            return TranscriptionMetadata(
                id: UUID(),
                meetingId: UUID(),
                meetingTitle: purpose == .meeting ? "Preview meeting" : nil,
                appName: appName,
                appRawValue: app.rawValue,
                capturePurpose: purpose,
                appBundleIdentifier: nil,
                startTime: start,
                createdAt: start,
                previewText: "Preview transcription text",
                wordCount: wordCount,
                language: "en",
                isPostProcessed: true,
                duration: duration,
                audioFilePath: nil,
                inputSource: nil
            )
        }

        return [
            item(daysAgo: 2 * 3600, purpose: .dictation, app: .unknown, wordCount: 120, duration: 60),
            item(daysAgo: 26 * 3600, purpose: .meeting, app: .zoom, wordCount: 480, duration: 1800),
            item(daysAgo: 3 * 24 * 3600, purpose: .dictation, app: .unknown, wordCount: 85, duration: 42),
            item(daysAgo: 5 * 24 * 3600, purpose: .meeting, app: .microsoftTeams, wordCount: 640, duration: 2700),
            item(daysAgo: 7 * 24 * 3600, purpose: .dictation, app: .unknown, wordCount: 210, duration: 120)
        ]
    }
}
