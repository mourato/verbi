import AVFoundation
@testable import VerbiCoreAudio
@testable import VerbiCoreInfrastructure
import XCTest

@MainActor
final class DictationRecorderStateTests: XCTestCase {
    private var captures: [FakeMicrophoneCaptureSession] = []
    private var ownedURLs: [URL] = []

    override func setUp() async throws {
        try await super.setUp()
        try AppSettingsTestIsolationLock.acquire()
        AppSettingsStore.shared.resetToDefaults()
    }

    override func tearDown() async throws {
        AppSettingsStore.shared.resetToDefaults()
        AppSettingsTestIsolationLock.release()
        captures = []
        for url in ownedURLs {
            try? FileManager.default.removeItem(at: url)
        }
        ownedURLs = []
        try await super.tearDown()
    }

    func testFailedStartReleasesMicrophoneAndAllowsNewStart() async throws {
        let failing = try FakeMicrophoneCaptureSession()
        failing.failNextStarts(with: FakeMicrophoneCaptureSessionError.simulatedFailure)
        let working = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(captures: [failing, working])

        await assertStartFails(recorder)
        XCTAssertEqual(failing.stopCallCount, 1)
        XCTAssertFalse(recorder.isRecording)

        let url = makeTemporaryURL()
        try await recorder.startRecording(to: url, source: .microphone)
        XCTAssertTrue(recorder.isRecording)
        let stoppedURL = await recorder.stopRecording()
        XCTAssertEqual(stoppedURL, url)
        XCTAssertEqual(working.stopCallCount, 1)
    }

    private func assertStartFails(_ recorder: DictationRecorder) async {
        do {
            try await recorder.startRecording(to: makeTemporaryURL(), source: .microphone)
            XCTFail("The failed microphone should fail the start.")
        } catch {
            assertFailedToStartEngine(error)
        }
        assertFailedState(recorder)
    }

    private func assertFailedToStartEngine(_ error: Error?) {
        guard case .failedToStartEngine = error as? AudioRecorderError else {
            return XCTFail("Expected failedToStartEngine, got \(String(describing: error))")
        }
    }

    private func assertFailedState(_ recorder: DictationRecorder) {
        guard case .failed = recorder.state else {
            return XCTFail("Expected failed, got \(recorder.state)")
        }
    }

    func testLateMicrophoneFailureDoesNotAffectNewerSession() async throws {
        let old = try FakeMicrophoneCaptureSession()
        let new = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(captures: [old, new])
        try await recorder.startRecording(to: makeTemporaryURL(), source: .microphone)
        _ = await recorder.stopRecording()
        let url = makeTemporaryURL()
        try await recorder.startRecording(to: url, source: .microphone)

        old.fail(FakeMicrophoneCaptureSessionError.simulatedFailure)
        await drainMainActor()

        XCTAssertNil(recorder.error)
        XCTAssertEqual(recorder.currentRecordingURL, url)

        new.fail(FakeMicrophoneCaptureSessionError.simulatedFailure)
        await waitUntil(timeout: .seconds(5), message: "The current microphone failure should stop the capture.") {
            !recorder.isRecording
        }
        XCTAssertNotNil(recorder.error)
    }

    func testStartCancelledByStopDoesNotAffectNewerSession() async throws {
        let old = try FakeMicrophoneCaptureSession()
        old.closeStartGate()
        let new = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(captures: [old, new])
        let oldURL = makeTemporaryURL()
        let oldStart = Task { try await recorder.startRecording(to: oldURL, source: .microphone) }
        await waitUntil(timeout: .seconds(5), message: "The first microphone should be opening.") {
            old.recordedDeviceUIDs.count == 1
        }
        let stop = Task { await recorder.stopRecording() }
        await waitUntil(timeout: .seconds(5), message: "The stop should begin.") {
            if case .stopping = recorder.state { true } else { false }
        }
        let url = makeTemporaryURL()
        let newStart = Task { try await recorder.startRecording(to: url, source: .microphone) }
        await drainMainActor()
        XCTAssertTrue(new.recordedDeviceUIDs.isEmpty)

        old.openStartGate()
        let stoppedURL = await stop.value
        try await newStart.value
        do {
            try await oldStart.value
            XCTFail("The stopped start should be cancelled.")
        } catch is CancellationError {}

        XCTAssertEqual(stoppedURL, oldURL)
        XCTAssertEqual(old.stopCallCount, 1)
        XCTAssertEqual(new.stopCallCount, 0)
        XCTAssertEqual(recorder.currentRecordingURL, url)
        _ = await recorder.stopRecording()
    }

    func testLateValidationDoesNotRestartNewerSession() async throws {
        let old = try FakeMicrophoneCaptureSession()
        let new = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(captures: [old, new])
        recorder.validationInterval = 0.2
        try await recorder.startRecording(to: makeTemporaryURL(), source: .microphone)
        guard case let .recording(oldRecording) = recorder.state else {
            return XCTFail("Expected recording, got \(recorder.state)")
        }
        oldRecording.validationTimer.fire()
        _ = await recorder.stopRecording()
        recorder.validationInterval = 60
        let url = makeTemporaryURL()
        try await recorder.startRecording(to: url, source: .microphone)
        await drainMainActor()

        XCTAssertFalse(oldRecording.validationTimer.isValid)
        XCTAssertEqual(recorder.currentRecordingURL, url)
        XCTAssertEqual(new.recordedDeviceUIDs.count, 1)
        XCTAssertEqual(new.stopCallCount, 0)
        _ = await recorder.stopRecording()
    }

    func testRestartNeverPublishesTransientStopAndKeepsRecordingFile() async throws {
        let silent = try FakeMicrophoneCaptureSession()
        let recovered = try FakeMicrophoneCaptureSession()
        let recorder = makeRecorder(captures: [silent, recovered])
        recorder.validationInterval = 0.05
        var published: [Bool] = []
        let cancellable = recorder.isRecordingPublisher.sink { published.append($0) }
        defer { cancellable.cancel() }
        let url = makeTemporaryURL()

        try await recorder.startRecording(to: url, source: .microphone)
        await waitUntil(timeout: .seconds(5), message: "The recorder should restart.") {
            if case .restarting = recorder.state { true } else { false }
        }
        recorder.validationInterval = 60
        XCTAssertEqual(recorder.currentRecordingURL, url)
        await waitUntil(timeout: .seconds(5), message: "The second microphone should be recording.") {
            if case .recording = recorder.state { true } else { false }
        }

        XCTAssertEqual(published, [false, true])
        XCTAssertEqual(silent.stopCallCount, 1)

        silent.fail(FakeMicrophoneCaptureSessionError.simulatedFailure)
        await drainMainActor()
        XCTAssertNil(recorder.error)

        let stoppedURL = await recorder.stopRecording()
        XCTAssertEqual(stoppedURL, url)
        XCTAssertEqual(published, [false, true, false])
    }

    func testStopWhileRestartOpensMicrophoneClosesItAndReturnsFile() async throws {
        let silent = try FakeMicrophoneCaptureSession()
        let reopening = try FakeMicrophoneCaptureSession()
        reopening.closeStartGate()
        let recorder = makeRecorder(captures: [silent, reopening])
        recorder.validationInterval = 0.05
        let url = makeTemporaryURL()
        try await recorder.startRecording(to: url, source: .microphone)
        await waitUntil(timeout: .seconds(5), message: "The second microphone should be opening.") {
            reopening.recordedDeviceUIDs.count == 1
        }
        XCTAssertTrue(recorder.isRecording)

        let stop = Task { await recorder.stopRecording() }
        await waitUntil(timeout: .seconds(5), message: "The stop should begin.") {
            if case .stopping = recorder.state { true } else { false }
        }
        reopening.openStartGate()
        let stoppedURL = await stop.value
        await drainMainActor()

        XCTAssertEqual(stoppedURL, url)
        XCTAssertEqual(reopening.stopCallCount, 1)
        XCTAssertFalse(recorder.isRecording)
        XCTAssertNil(recorder.error)
    }

    func testFailedRestartReportsReasonAndReleasesMicrophone() async throws {
        let silent = try FakeMicrophoneCaptureSession()
        let failing = try FakeMicrophoneCaptureSession()
        failing.failNextStarts(with: FakeMicrophoneCaptureSessionError.simulatedFailure)
        let recorder = makeRecorder(captures: [silent, failing])
        recorder.validationInterval = 0.05
        let log = RecorderEventLog()
        recorder.onRecordingError = { error in
            MainActor.assumeIsolated { log.append(.error(error)) }
        }
        try await recorder.startRecording(to: makeTemporaryURL(), source: .microphone)
        let cancellable = recorder.isRecordingPublisher.sink { log.append(.isRecording($0)) }
        defer { cancellable.cancel() }

        await waitUntil(timeout: .seconds(5), message: "The failed restart should end the capture.") {
            if case .failed = recorder.state { true } else { false }
        }

        XCTAssertEqual(log.names, ["recording: true", "error", "recording: false"])
        assertFailedToStartEngine(log.errors.first)
        assertFailedToStartEngine(recorder.error)
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(failing.stopCallCount, 1)
    }

    func testSimultaneousStopsReturnSameFileAndCloseMicrophoneOnce() async throws {
        let fake = try FakeMicrophoneCaptureSession()
        fake.closeStopGate()
        let recorder = makeRecorder(captures: [fake])
        let url = makeTemporaryURL()
        try await recorder.startRecording(to: url, source: .microphone)

        let first = Task { await recorder.stopRecording() }
        let second = Task { await recorder.stopRecording() }
        await waitUntil(timeout: .seconds(5), message: "The microphone should be closing.") {
            fake.stopCallCount == 1
        }
        await drainMainActor()
        fake.openStopGate()
        let firstURL = await first.value
        let secondURL = await second.value

        XCTAssertEqual(firstURL, url)
        XCTAssertEqual(secondURL, url)
        XCTAssertEqual(fake.stopCallCount, 1)
    }

    func testDoubleStopDuringRestartReturnsSameFileWhileOldMicrophoneCloses() async throws {
        let silent = try FakeMicrophoneCaptureSession()
        silent.closeStopGate()
        defer { silent.openStopGate() }
        let recorder = makeRecorder(captures: [silent])
        recorder.validationInterval = 0.05
        let url = makeTemporaryURL()
        try await recorder.startRecording(to: url, source: .microphone)
        await waitUntil(timeout: .seconds(5), message: "The old microphone should be closing.") {
            silent.stopCallCount == 1
        }
        XCTAssertTrue(recorder.isRecording)

        await assertDoubleStop(of: recorder, returns: url, whileClosing: silent)
    }

    func testDoubleStopDuringStartReturnsSameFileWhileOldMicrophoneCloses() async throws {
        let old = try FakeMicrophoneCaptureSession()
        old.closeStopGate()
        defer { old.openStopGate() }
        let recorder = makeRecorder(captures: [old])
        try await recorder.startRecording(to: makeTemporaryURL(), source: .microphone)
        let url = makeTemporaryURL()
        let start = Task { try await recorder.startRecording(to: url, source: .microphone) }
        await waitUntil(timeout: .seconds(5), message: "The old microphone should be closing.") {
            old.stopCallCount == 1
        }

        await assertDoubleStop(of: recorder, returns: url, whileClosing: old)
        do {
            try await start.value
            XCTFail("The stopped start should be cancelled.")
        } catch is CancellationError {}
    }

    private func assertDoubleStop(
        of recorder: DictationRecorder,
        returns url: URL,
        whileClosing microphone: FakeMicrophoneCaptureSession
    ) async {
        let firstURL = await recorder.stopRecording()
        let second = Task { await recorder.stopRecording() }
        await drainMainActor()
        microphone.openStopGate()
        let secondURL = await second.value

        XCTAssertEqual(firstURL, url)
        XCTAssertEqual(secondURL, url)
        XCTAssertEqual(microphone.stopCallCount, 1)
        XCTAssertFalse(recorder.isRecording)
    }

    private func makeRecorder(captures: [FakeMicrophoneCaptureSession]) -> DictationRecorder {
        self.captures = captures
        let recorder = DictationRecorder(microphoneCaptureFactory: { onBuffer, onFailure in
            try MainActor.assumeIsolated {
                let capture = try XCTUnwrap(self.captures.first)
                self.captures.removeFirst()
                capture.setCallbacks(onBuffer: onBuffer, onFailure: onFailure)
                return capture
            }
        })
        recorder.validationInterval = 60
        recorder.microphonePermissionValidator = {}
        return recorder
    }

    private func makeTemporaryURL() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dictation-state-test-\(UUID().uuidString)")
            .appendingPathExtension("m4a")
        ownedURLs.append(url)
        return url
    }

    private func drainMainActor() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }
}

@MainActor
private final class RecorderEventLog {
    enum Event {
        case isRecording(Bool)
        case error(Error)
    }

    private var events: [Event] = []

    var names: [String] {
        events.map { event in
            switch event {
            case let .isRecording(value): "recording: \(value)"
            case .error: "error"
            }
        }
    }

    var errors: [Error] {
        events.compactMap { event in
            if case let .error(error) = event { error } else { nil }
        }
    }

    func append(_ event: Event) {
        events.append(event)
    }
}
