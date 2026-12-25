@preconcurrency import AVFoundation
import Combine
import Foundation
import VerbiCoreCommon
import VerbiCoreDomain
import VerbiCoreInfrastructure

@MainActor
public final class DictationRecorder: BaseAudioRecorder, AudioRecordingService {
    typealias State = DictationRecorderState

    static let maxRestarts = 1

    public static let shared = DictationRecorder()

    @Published private(set) var state = State.idle

    private let makeMicrophoneCaptureSession: MicrophoneCaptureSessionFactory

    public var isRecording: Bool {
        state.isRecording
    }

    public var isRecordingPublisher: AnyPublisher<Bool, Never> {
        $state
            .map(\.isRecording)
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    public var currentRecordingURL: URL? {
        state.recordingFile
    }

    public var activeMicrophoneDeviceName: String? {
        state.microphone?.deviceName
    }

    public var activeMicrophoneDidFallBackToDefault: Bool {
        state.microphone?.didFallBackToDefault ?? false
    }

    init(
        kernelProvider: AudioKernelProvider = .live,
        muteController: any OutputDuckingControlling = SystemAudioMuteController.shared,
        microphoneCaptureFactory: MicrophoneCaptureSessionFactory? = nil,
        mediaPlaybackController: any MediaPlaybackControlling = MediaPlaybackController.shared
    ) {
        makeMicrophoneCaptureSession = microphoneCaptureFactory ?? makeDefaultMicrophoneCaptureSession
        super.init(
            kernelProvider: kernelProvider,
            muteController: muteController,
            mediaPlaybackController: mediaPlaybackController
        )
    }

    public func startRecording(to outputURL: URL, retryCount: Int) async throws {
        try await startRecording(to: outputURL, source: defaultRecordingSource, retryCount: retryCount)
    }

    public func startRecording(to outputURL: URL, source: RecordingSource, retryCount: Int = 0) async throws {
        guard source == .microphone else {
            throw AudioRecorderError.unsupportedRecordingSource(source)
        }
        let opening = try await closeCapture(entering: State.starting, file: outputURL)
        do {
            try await openMicrophone(for: opening, in: State.starting, retryCount: retryCount)
        } catch {
            try ensureCurrent(opening.id)
            _ = try await closeCapture(entering: State.starting, file: outputURL)
            state = .failed(error)
            throw error
        }
    }

    @discardableResult
    public func stopRecording() async -> URL? {
        guard let stopping = releaseCapture() else { return nil }
        state = .stopping(stopping)
        await stopping.closing.value
        if state.id == stopping.id {
            finishStopping(stopping)
        }
        return stopping.file
    }

    private func finishStopping(_ finished: State.Stopping) {
        guard let earlierClosing = finished.earlierClosing else {
            state = .idle
            return
        }
        let stopping = State.Stopping(file: finished.file, closing: earlierClosing, earlierClosing: nil)
        state = .stopping(stopping)
        Task {
            await earlierClosing.value
            if state.id == stopping.id {
                state = .idle
            }
        }
    }

    private func ensureCurrent(_ id: UUID) throws {
        guard state.id == id else { throw CancellationError() }
    }
}

extension DictationRecorder {
    private func closeCapture(entering phase: (State.Opening) -> State, file: URL) async throws -> State.Opening {
        let closing = releaseCapture().map { stopping in
            Task {
                await stopping.closing.value
                await stopping.earlierClosing?.value
            }
        }
        var opening = State.Opening(file: file, earlierClosing: closing)
        state = phase(opening)
        await closing?.value
        try ensureCurrent(opening.id)
        opening.earlierClosing = nil
        return opening
    }

    private func releaseCapture() -> State.Stopping? {
        switch state {
        case .idle, .failed:
            return nil
        case let .stopping(stopping):
            return stopping
        case let .recording(recording):
            recording.validationTimer.invalidate()
            return State.Stopping(
                file: recording.file,
                closing: close(recording.microphone.capture),
                earlierClosing: nil
            )
        case let .starting(opening), let .restarting(opening):
            opening.microphone?.start.cancel()
            return State.Stopping(
                file: opening.file,
                closing: close(opening.microphone?.capture, after: opening.microphone?.start),
                earlierClosing: opening.earlierClosing
            )
        }
    }

    private func close(
        _ capture: (any MicrophoneCaptureSessionProtocol)?,
        after start: Task<MicrophoneCaptureStartResult, any Error>? = nil
    ) -> Task<Void, Never> {
        Task {
            _ = await start?.result
            await capture?.stop()
            restoreOutputInterruptionIfNeeded()
            _ = await worker.stop()
            resetMeters()
        }
    }

    private func resetMeters() {
        currentAveragePower = -160.0
        currentPeakPower = -160.0
        latestMeterSnapshot = nil
        lastMeterSnapshotDate = nil
    }
}

extension DictationRecorder {
    private func openMicrophone(
        for current: State.Opening,
        in phase: (State.Opening) -> State,
        retryCount: Int
    ) async throws {
        var opening = current
        let id = opening.id
        let file = opening.file
        try prepareRecordingAttempt(outputURL: file, source: .microphone)

        let worker = worker
        let capture = try makeMicrophoneCaptureSession(
            { buffer in worker.process(buffer) },
            { [weak self] error in
                Task { @MainActor in self?.handleMicrophoneCaptureFailure(error, sessionID: id) }
            }
        )
        let fileFormat = AppSettingsStore.shared.audioFormat
        let preferredUID = microphoneInputSelectionResolver.preferredCustomMicrophoneUID()
        let start = Task {
            try await worker.start(writingTo: file, format: capture.format, fileFormat: fileFormat)
            try Task.checkCancellation()
            do {
                return try await capture.start(deviceUID: preferredUID)
            } catch {
                throw AudioRecorderError.failedToStartEngine(error)
            }
        }
        opening.microphone = State.OpeningMicrophone(capture: capture, start: start)
        state = phase(opening)

        let result = try await start.value
        try ensureCurrent(id)
        state = .recording(State.Recording(
            id: id,
            microphone: State.OpenMicrophone(
                capture: capture,
                deviceName: result.activeDeviceName,
                didFallBackToDefault: result.didFallBackToDefault
            ),
            file: file,
            validationTimer: makeValidationTimer(sessionID: id, retryCount: retryCount)
        ))
        AppLogger.info("Microphone capture session started", category: .recordingManager)
        scheduleOutputMuteIfNeeded()
    }

    private func handleMicrophoneCaptureFailure(_ error: Error, sessionID: UUID) {
        guard state.id == sessionID else { return }
        AppLogger.error("Microphone capture session failed", category: .recordingManager, error: error)
        let failure = AudioRecorderError.microphoneCaptureInterrupted(error)
        self.error = failure
        if let onRecordingError {
            onRecordingError(failure)
        } else {
            Task {
                guard state.id == sessionID else { return }
                await stopRecording()
            }
        }
    }
}

extension DictationRecorder {
    private func makeValidationTimer(sessionID: UUID, retryCount: Int) -> Timer {
        Timer.scheduledTimer(withTimeInterval: validationInterval, repeats: false) { @Sendable [weak self] _ in
            Task { @MainActor in
                await self?.validateRecording(sessionID: sessionID, retryCount: retryCount)
            }
        }
    }

    private func validateRecording(sessionID: UUID, retryCount: Int) async {
        guard state.id == sessionID else { return }
        let hasReceivedAudio = await worker.getHasReceivedValidBuffer()
        guard let file = silentRecordingFile(sessionID: sessionID, hasReceivedAudio: hasReceivedAudio) else { return }

        if retryCount < Self.maxRestarts {
            await restartRecording(to: file, retryCount: retryCount + 1)
        } else {
            await abandonSilentRecording(at: file)
        }
    }

    private func silentRecordingFile(sessionID: UUID, hasReceivedAudio: Bool) -> URL? {
        guard case let .recording(recording) = state, recording.id == sessionID else { return nil }
        guard !hasReceivedAudio else {
            AppLogger.info("Recording validation successful", category: .recordingManager)
            return nil
        }
        AppLogger.error("Recording validation failed - no valid buffers received", category: .recordingManager)
        return recording.file
    }

    private func restartRecording(to file: URL, retryCount: Int) async {
        guard let opening = try? await closeCapture(entering: State.restarting, file: file) else { return }
        AppLogger.info(
            "Retrying recording",
            category: .recordingManager,
            extra: ["attempt": retryCount, "max": Self.maxRestarts]
        )
        do {
            try await Task.sleep(for: Constants.retryDelay)
            try ensureCurrent(opening.id)
            try await openMicrophone(for: opening, in: State.restarting, retryCount: retryCount)
        } catch {
            await abandonRestart(opening, reason: error)
        }
    }

    private func abandonRestart(_ opening: State.Opening, reason: Error) async {
        guard state.id == opening.id,
              await (try? closeCapture(entering: State.restarting, file: opening.file)) != nil
        else { return }
        AppLogger.error("Retry failed", category: .recordingManager, error: reason)
        fail(reason)
    }

    private func abandonSilentRecording(at file: URL) async {
        guard await (try? closeCapture(entering: State.restarting, file: file)) != nil else { return }
        AppLogger.fault("Recording failed after retries", category: .recordingManager)
        try? FileManager.default.removeItem(at: file)
        fail(AudioRecorderError.recordingValidationFailed)
    }

    private func fail(_ reason: Error) {
        error = reason
        onRecordingError?(reason)
        state = .failed(reason)
    }
}
