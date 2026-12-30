import AVFoundation
@testable import VerbiCoreAudio

final class FakeMicrophoneCaptureSession: MicrophoneCaptureSessionProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var startedUIDs: [String?] = []
    private var stops = 0
    private var stopGateClosed = false
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []
    private var startGateClosed = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var startError: Error?
    private var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private var onFailure: (@Sendable (Error) -> Void)?
    let format: AVAudioFormat
    var simulatedDefaultDevice = FakeCaptureDevice(uid: "fake-default-uid", name: "Fake Default Microphone")
    var simulatedDevicesByUID: [String: FakeCaptureDevice] = [:]

    init() throws {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48000.0,
            channels: 2,
            interleaved: false
        ) else {
            throw FakeMicrophoneCaptureSessionError.unableToMakeFormat
        }
        self.format = format
    }

    var recordedDeviceUIDs: [String?] {
        lock.withLock { startedUIDs }
    }

    var stopCallCount: Int {
        lock.withLock { stops }
    }

    func setCallbacks(
        onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void,
        onFailure: @escaping @Sendable (Error) -> Void
    ) {
        lock.withLock {
            self.onBuffer = onBuffer
            self.onFailure = onFailure
        }
    }

    func start(deviceUID: String?) async throws -> MicrophoneCaptureStartResult {
        await withCheckedContinuation { continuation in
            let mustWait = lock.withLock {
                startedUIDs.append(deviceUID)
                if startGateClosed { startWaiters.append(continuation) }
                return startGateClosed
            }
            if !mustWait { continuation.resume() }
        }
        if let error = lock.withLock({ startError }) { throw error }
        let resolved = deviceUID.flatMap { simulatedDevicesByUID[$0] }
        let active = resolved ?? simulatedDefaultDevice
        return MicrophoneCaptureStartResult(
            requestedDeviceUID: deviceUID,
            activeDeviceName: active.name,
            didFallBackToDefault: deviceUID != nil && resolved == nil
        )
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            let mustWait = lock.withLock {
                stops += 1
                if stopGateClosed { stopWaiters.append(continuation) }
                return stopGateClosed
            }
            if !mustWait { continuation.resume() }
        }
    }

    func failNextStarts(with error: Error) {
        lock.withLock { startError = error }
    }

    func closeStartGate() {
        lock.withLock { startGateClosed = true }
    }

    func openStartGate() {
        let waiters = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            startGateClosed = false
            let waiters = startWaiters
            startWaiters = []
            return waiters
        }
        waiters.forEach { $0.resume() }
    }

    func closeStopGate() {
        lock.withLock { stopGateClosed = true }
    }

    func openStopGate() {
        let waiters = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            stopGateClosed = false
            let waiters = stopWaiters
            stopWaiters = []
            return waiters
        }
        waiters.forEach { $0.resume() }
    }

    func emitValidBuffer(frameCount: AVAudioFrameCount = 2048) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
        buffer.frameLength = frameCount
        lock.withLock { onBuffer }?(buffer)
    }

    func fail(_ error: Error) {
        lock.withLock { onFailure }?(error)
    }
}

enum FakeMicrophoneCaptureSessionError: Error {
    case unableToMakeFormat
    case simulatedFailure
}

struct FakeCaptureDevice: Sendable {
    let uid: String
    let name: String
}
