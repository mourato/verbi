import AVFoundation
@testable import VerbiCore
@testable import VerbiCoreAudio
@testable import VerbiCoreInfrastructure
import XCTest

@MainActor
final class DictationRecorderMicrophoneCaptureTests: XCTestCase {
    private var recorder: DictationRecorder?
    private var ownedURLs: [URL] = []

    override func tearDown() async throws {
        if let recorder {
            _ = await recorder.stopRecording()
        }
        recorder = nil
        for url in ownedURLs {
            try? FileManager.default.removeItem(at: url)
        }
        ownedURLs = []
        try await super.tearDown()
    }

    func testMicrophoneCaptureStartDeliversBuffersAndStopReturnsFile() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)

        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(recorder.currentRecordingURL, url)
        XCTAssertEqual(fake.recordedDeviceUIDs.count, 1)

        fake.emitValidBuffer()
        await waitForValidBuffer(recorder)

        let stoppedURL = await recorder.stopRecording()

        XCTAssertEqual(stoppedURL, url)
        let writtenFile = try AVAudioFile(forReading: url)
        XCTAssertGreaterThan(writtenFile.length, 0)
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(fake.stopCallCount, 1)
    }

    func testMicrophoneCaptureValidationWithoutAudioReportsFailure() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        recorder.validationInterval = 0.05
        let reported = CapturedRecordingError()
        recorder.onRecordingError = { reported.set($0) }
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone, retryCount: DictationRecorder.maxRestarts)
        await waitUntil(timeout: .seconds(5), message: "Validation failure should be reported.") {
            reported.value != nil
        }

        guard case .recordingValidationFailed? = reported.value as? AudioRecorderError else {
            return XCTFail("Expected recordingValidationFailed, got \(String(describing: reported.value))")
        }
    }

    func testMicrophoneCaptureFailureMidRecordingReportsInterruption() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        let reported = CapturedRecordingError()
        recorder.onRecordingError = { reported.set($0) }
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)
        fake.emitValidBuffer()
        await waitForValidBuffer(recorder)
        fake.fail(FakeMicrophoneCaptureSessionError.simulatedFailure)

        await waitUntil(timeout: .seconds(5), message: "Capture failure should be reported.") {
            reported.value != nil
        }

        guard case .microphoneCaptureInterrupted? = reported.value as? AudioRecorderError else {
            return XCTFail("Expected microphoneCaptureInterrupted, got \(String(describing: reported.value))")
        }
        XCTAssertTrue(recorder.isRecording)
        XCTAssertNotNil(recorder.error)
    }

    func testStartRecordingMicrophoneWithoutForwarderUsesCaptureSession() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        recorder.microphonePermissionValidator = {}
        recorder.onMixedAudioBuffer = nil
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)

        XCTAssertEqual(fake.recordedDeviceUIDs.count, 1)
        XCTAssertTrue(recorder.isRecording)
        XCTAssertEqual(recorder.currentRecordingURL, url)
        guard case let .recording(recording) = recorder.state else {
            return XCTFail("Expected recording, got \(recorder.state)")
        }
        XCTAssertEqual(recording.file, url)
        XCTAssertEqual(recording.microphone.deviceName, fake.simulatedDefaultDevice.name)

        fake.emitValidBuffer()
        await waitForValidBuffer(recorder)

        let stoppedURL = await recorder.stopRecording()
        XCTAssertEqual(stoppedURL, url)
        let writtenFile = try AVAudioFile(forReading: url)
        XCTAssertGreaterThan(writtenFile.length, 0)
    }

    func testStartRecordingMicrophoneWithForwarderStillUsesCaptureSession() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        recorder.microphonePermissionValidator = {}
        let forwarded = LockedCounter()
        recorder.onMixedAudioBuffer = { _ in forwarded.increment() }
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)

        XCTAssertEqual(fake.recordedDeviceUIDs.count, 1)

        fake.emitValidBuffer()
        await waitForValidBuffer(recorder)
        await waitUntil(timeout: .seconds(5), message: "Forwarder should receive the captured buffer.") {
            !forwarded.isEmpty
        }

        _ = await recorder.stopRecording()
    }

    func testQuestionDictationRecordingUsesCaptureSession() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        recorder.microphonePermissionValidator = {}
        let url = makeTemporaryURL()

        try await startQuestionDictation(on: recorder, to: url)

        XCTAssertEqual(fake.recordedDeviceUIDs.count, 1)
        XCTAssertTrue(recorder.isRecording)

        _ = await recorder.stopRecording()
    }

    private func startQuestionDictation(
        on recorder: some MeetingQuestionDictationRecording,
        to url: URL
    ) async throws {
        try await recorder.startQuestionDictationRecording(to: url)
    }

    func testMicrophoneValidationFailureRestartsCaptureOnceThenReportsFailure() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        recorder.validationInterval = 0.05
        let reported = CapturedRecordingError()
        recorder.onRecordingError = { reported.set($0) }
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)
        let firstSessionID = try XCTUnwrap(recorder.state.id)
        await waitForRestart(of: recorder, file: url)
        recorder.validationInterval = 2

        await waitUntil(timeout: .seconds(5), message: "Restart should reopen the microphone.") {
            isRecordingState(recorder)
        }

        XCTAssertEqual(fake.recordedDeviceUIDs.count, 2)
        XCTAssertTrue(recorder.isRecording)
        XCTAssertNil(reported.value)
        XCTAssertNotEqual(firstSessionID, recorder.state.id)

        await waitUntil(timeout: .seconds(10), message: "Exhausted validation should be reported.") {
            reported.value != nil
        }

        XCTAssertEqual(fake.recordedDeviceUIDs.count, 2)
        guard case .recordingValidationFailed? = reported.value as? AudioRecorderError else {
            return XCTFail("Expected recordingValidationFailed, got \(String(describing: reported.value))")
        }
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(fake.stopCallCount, 2)
    }

    func testStopDuringMicrophoneCaptureRestartKeepsSessionUntilStop() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        fake.closeStopGate()
        defer { fake.openStopGate() }
        let recorder = makeRecorder(capture: fake)
        recorder.validationInterval = 0.05
        let reported = CapturedRecordingError()
        recorder.onRecordingError = { reported.set($0) }
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)
        var published: [Bool] = []
        let cancellable = recorder.isRecordingPublisher.sink { published.append($0) }
        defer { cancellable.cancel() }

        await waitForRestart(of: recorder, file: url)
        XCTAssertEqual(published, [true])

        let stoppedURL = await recorder.stopRecording()
        fake.openStopGate()
        await waitForIdle(recorder)

        XCTAssertEqual(stoppedURL, url)
        XCTAssertEqual(published, [true, false])
        XCTAssertFalse(recorder.isRecording)
        XCTAssertNil(recorder.currentRecordingURL)
        XCTAssertNil(reported.value)
        XCTAssertEqual(fake.recordedDeviceUIDs.count, 1)
    }

    func testMissingPreferredMicrophoneFallsBackToDefault() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)

        try AppSettingsTestIsolationLock.acquire()
        defer { AppSettingsTestIsolationLock.release() }
        let settings = AppSettingsStore.shared
        settings.resetToDefaults()
        settings.useSystemDefaultInput = false
        settings.microphoneWhenChargingUID = "missing-device"
        settings.microphoneOnBatteryUID = "missing-device"
        defer { settings.resetToDefaults() }
        try await recorder.startRecording(to: makeTemporaryURL(), source: .microphone)

        XCTAssertEqual(recorder.activeMicrophoneDeviceName, fake.simulatedDefaultDevice.name)
        XCTAssertTrue(recorder.activeMicrophoneDidFallBackToDefault)
        XCTAssertEqual(fake.recordedDeviceUIDs, ["missing-device"])
    }

    func testMissingStoredPreferenceFallsBackThroughRecordingStart() async throws {
        try AppSettingsTestIsolationLock.acquire()
        defer { AppSettingsTestIsolationLock.release() }
        let settings = AppSettingsStore.shared
        settings.resetToDefaults()
        settings.useSystemDefaultInput = false
        settings.microphoneWhenChargingUID = "unplugged-mic-uid"
        settings.microphoneOnBatteryUID = "unplugged-mic-uid"
        defer { settings.resetToDefaults() }
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        recorder.validationInterval = 60
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)

        XCTAssertEqual(recorder.activeMicrophoneDeviceName, fake.simulatedDefaultDevice.name)
        XCTAssertTrue(recorder.activeMicrophoneDidFallBackToDefault)
        XCTAssertEqual(fake.recordedDeviceUIDs, ["unplugged-mic-uid"])
    }

    func testResolvedPreferredMicrophoneReportsNoFallback() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        fake.simulatedDevicesByUID = ["usb-mic": FakeCaptureDevice(uid: "usb-mic", name: "Fake USB Microphone")]
        let recorder = makeRecorder(capture: fake)

        try AppSettingsTestIsolationLock.acquire()
        defer { AppSettingsTestIsolationLock.release() }
        let settings = AppSettingsStore.shared
        settings.resetToDefaults()
        settings.useSystemDefaultInput = false
        settings.microphoneWhenChargingUID = "usb-mic"
        settings.microphoneOnBatteryUID = "usb-mic"
        defer { settings.resetToDefaults() }
        try await recorder.startRecording(to: makeTemporaryURL(), source: .microphone)

        XCTAssertEqual(recorder.activeMicrophoneDeviceName, "Fake USB Microphone")
        XCTAssertFalse(recorder.activeMicrophoneDidFallBackToDefault)
    }

    func testActiveMicrophoneStateClearsAfterStop() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(capture: fake)
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)
        XCTAssertEqual(recorder.activeMicrophoneDeviceName, fake.simulatedDefaultDevice.name)
        XCTAssertFalse(recorder.activeMicrophoneDidFallBackToDefault)

        _ = await recorder.stopRecording()
        XCTAssertNil(recorder.activeMicrophoneDeviceName)
        XCTAssertFalse(recorder.activeMicrophoneDidFallBackToDefault)
    }

    func testMicrophoneCaptureFileExtensionMatchesConfiguredAudioFormat() async throws {
        try AppSettingsTestIsolationLock.acquire()
        defer { AppSettingsTestIsolationLock.release() }
        let settings = AppSettingsStore.shared
        let originalFormat = settings.audioFormat
        defer { settings.audioFormat = originalFormat }

        for format in [AppSettingsStore.AudioFormat.m4a, AppSettingsStore.AudioFormat.wav] {
            settings.audioFormat = format
            let url = format.temporaryRecordingURL(prefix: "mic-format-test")
            ownedURLs.append(url)
            XCTAssertEqual(url.pathExtension, format.fileExtension)

            let fake = try FakeMicrophoneCaptureSession()
            let recorder = makeRecorder(capture: fake)
            try await recorder.startRecording(to: url, source: .microphone)
            fake.emitValidBuffer()
            await waitForValidBuffer(recorder)

            let stoppedURL = await recorder.stopRecording()
            XCTAssertEqual(stoppedURL?.pathExtension, format.fileExtension)
            let writtenFile = try AVAudioFile(forReading: url)
            XCTAssertGreaterThan(writtenFile.length, 0)
        }
    }

    func testStopDuringMicrophoneStartupClosesTheCaptureSession() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        fake.closeStartGate()
        let recorder = makeRecorder(capture: fake)
        let url = makeTemporaryURL()
        let start = Task { try await recorder.startRecording(to: url, source: .microphone) }
        await waitUntil(timeout: .seconds(5), message: "The microphone should be opening.") {
            fake.recordedDeviceUIDs.count == 1
        }

        let stop = Task { await recorder.stopRecording() }
        await waitUntil(timeout: .seconds(5), message: "The stop should begin during startup.") {
            if case .stopping = recorder.state { true } else { false }
        }
        fake.openStartGate()
        let stoppedURL = await stop.value

        do {
            try await start.value
            XCTFail("A stop during startup should cancel the start.")
        } catch is CancellationError {}

        XCTAssertEqual(stoppedURL, url)
        XCTAssertEqual(fake.recordedDeviceUIDs.count, 1)
        XCTAssertEqual(fake.stopCallCount, 1)
        XCTAssertFalse(recorder.isRecording)
        XCTAssertNil(recorder.currentRecordingURL)
    }

    private func isRecordingState(_ recorder: DictationRecorder) -> Bool {
        if case .recording = recorder.state { true } else { false }
    }

    private func waitForRestart(of recorder: DictationRecorder, file: URL) async {
        await waitUntil(timeout: .seconds(5), message: "Restart should become visible.") {
            if case let .restarting(opening) = recorder.state { opening.file == file } else { false }
        }
    }

    private func waitForIdle(_ recorder: DictationRecorder) async {
        await waitUntil(timeout: .seconds(5), message: "Recorder should become idle.") {
            if case .idle = recorder.state { true } else { false }
        }
    }

    private func makeRecorder(capture fake: FakeMicrophoneCaptureSession) -> DictationRecorder {
        let recorder = DictationRecorder(microphoneCaptureFactory: { onBuffer, onFailure in
            fake.setCallbacks(onBuffer: onBuffer, onFailure: onFailure)
            return fake
        })
        self.recorder = recorder
        recorder.validationInterval = 60
        recorder.microphonePermissionValidator = {}
        return recorder
    }

    private func makeTemporaryURL() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mic-capture-test-\(UUID().uuidString)")
            .appendingPathExtension("m4a")
        ownedURLs.append(url)
        return url
    }

    private func waitForValidBuffer(_ recorder: DictationRecorder) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while await !recorder.worker.getHasReceivedValidBuffer() {
            guard clock.now < deadline else {
                XCTFail("Timed out waiting for a valid buffer.")
                return
            }
            await Task.yield()
        }
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storedCount = 0

    var count: Int {
        lock.withLock { storedCount }
    }

    var isEmpty: Bool {
        lock.withLock { storedCount == 0 }
    }

    func increment() {
        lock.withLock { storedCount += 1 }
    }
}

private final class CapturedRecordingError: @unchecked Sendable {
    private let lock = NSLock()
    private var storedError: Error?

    var value: Error? {
        lock.withLock { storedError }
    }

    func set(_ error: Error) {
        lock.withLock { storedError = error }
    }
}
