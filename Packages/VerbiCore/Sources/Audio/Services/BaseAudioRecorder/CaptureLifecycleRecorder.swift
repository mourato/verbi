import Combine
import Foundation
import VerbiCoreCommon
import VerbiCoreDomain

@MainActor
public class CaptureLifecycleRecorder: BaseAudioRecorder {
    @Published public internal(set) var isRecording = false

    @Published var restartingCaptureURL: URL?

    var captureGeneration: UInt64 = 0

    public var isRecordingPublisher: AnyPublisher<Bool, Never> {
        $isRecording
            .combineLatest($restartingCaptureURL)
            .map { isRecording, restartingCaptureURL in isRecording || restartingCaptureURL != nil }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    @Published public internal(set) var currentRecordingURL: URL?
    @Published public internal(set) var activeMicrophoneDeviceName: String?
    @Published public internal(set) var activeMicrophoneDidFallBackToDefault = false

    var validationTimer: Timer?
    var activeValidationSessionID: UUID?
    var activeRecordingSource: RecordingSource?
    var recordingRestarter: (@MainActor (URL, RecordingSource, Int) async throws -> Void)?

    public func startRecording(to outputURL: URL, retryCount: Int) async throws {
        try await startRecording(to: outputURL, source: defaultRecordingSource, retryCount: retryCount)
    }

    func startRecording(to outputURL: URL, source: RecordingSource, retryCount: Int) async throws {
        let generation = captureGeneration
        activeValidationSessionID = UUID()
        await finalizeCapture()
        prepareForNewRecordingAttempt()
        activeRecordingSource = source
        try prepareRecordingAttempt(outputURL: outputURL, source: source)
        let shouldScheduleOutputInterruption = try await performCaptureStart(to: outputURL, source: source, retryCount: retryCount, generation: generation)
        try ensureCaptureGeneration(generation)
        if shouldScheduleOutputInterruption {
            scheduleOutputMuteIfNeeded()
        }
    }

    func performCaptureStart(to _: URL, source: RecordingSource, retryCount _: Int, generation _: UInt64) async throws -> Bool {
        await Task.yield()
        throw AudioRecorderError.unsupportedRecordingSource(source)
    }

    func prepareForNewRecordingAttempt() {}

    @discardableResult
    public func stopRecording() async -> URL? {
        let restartingURL = restartingCaptureURL
        captureGeneration &+= 1
        activeValidationSessionID = UUID()
        restartingCaptureURL = nil
        let url = await finalizeCapture()
        return url ?? restartingURL
    }

    func ensureCaptureGeneration(_ generation: UInt64) throws {
        guard captureGeneration == generation else { throw CancellationError() }
    }

    @discardableResult
    func finalizeCapture() async -> URL? {
        cancelCaptureSourceRecovery()
        activeRecordingSource = nil

        guard isRecording else {
            if hasPendingStartupResources {
                await cleanupAfterFailedStart()
            }
            return currentRecordingURL
        }

        AppLogger.info("Stopping recording...", category: .recordingManager)

        validationTimer?.invalidate()
        validationTimer = nil

        await stopCaptureSource()
        restoreOutputInterruptionIfNeeded()

        let url = await worker.stop()

        resetRecordingStateAfterStop()

        return finishCaptureFinalization(url)
    }

    func stopCaptureSource() async {
        await Task.yield()
    }

    func finishCaptureFinalization(_ url: URL?) -> URL? {
        url
    }

    var hasPendingCaptureSourceResources: Bool {
        false
    }

    var hasPendingStartupResources: Bool {
        currentRecordingURL != nil || hasPendingCaptureSourceResources
    }

    func cleanupAfterFailedStart() async {
        validationTimer?.invalidate()
        validationTimer = nil

        await stopCaptureSource()
        _ = await worker.stop()
        clearCaptureSourceBuffers()

        restoreOutputInterruptionIfNeeded()
        resetStateAfterFailedStart()
    }

    func clearCaptureSourceBuffers() {}

    func cancelCaptureSourceRecovery() {}

    func resetStateAfterFailedStart() {
        isRecording = false
        activeRecordingSource = nil
        cancelCaptureSourceRecovery()
        currentRecordingURL = nil
        currentAveragePower = -160.0
        currentPeakPower = -160.0
        latestMeterSnapshot = nil
        lastMeterSnapshotDate = nil
    }

    func resetRecordingStateAfterStop() {
        isRecording = false
        currentRecordingURL = nil
        activeMicrophoneDeviceName = nil
        activeMicrophoneDidFallBackToDefault = false
        currentAveragePower = -160.0
        currentPeakPower = -160.0
        latestMeterSnapshot = nil
        lastMeterSnapshotDate = nil
    }
}
