@preconcurrency import AVFoundation
import Combine
import Foundation
import VerbiCoreCommon
import VerbiCoreDomain
import VerbiCoreInfrastructure

@MainActor
public class BaseAudioRecorder: ObservableObject {
    enum Constants {
        static let validationInterval: TimeInterval = 4.0
        static let retryDelay: Duration = .milliseconds(500)
        static let maxRetries = 2
        static let meterUpdateInterval: TimeInterval = 0.05
        static let outputMuteDelayAfterStart: Duration = .milliseconds(200)
    }

    @Published public internal(set) var error: Error?
    @Published public internal(set) var currentAveragePower: Float = -160.0
    @Published public internal(set) var currentPeakPower: Float = -160.0
    @Published var latestMeterSnapshot: AudioRecordingWorker.MeterSnapshot?

    var validationInterval: TimeInterval = Constants.validationInterval
    var microphonePermissionValidator: (() throws -> Void)?

    let worker: AudioRecordingWorker
    public var onRecordingError: (@Sendable (Error) -> Void)?

    let muteController: any OutputDuckingControlling
    let mediaPlaybackController: any MediaPlaybackControlling
    var outputMuteSession: SystemAudioMuteController.OutputMuteSession?
    var pausedMediaSession: MediaPlaybackResumeSession?
    var outputDuckingLevelPercent: Int?
    var outputMuteTask: Task<Void, Never>?
    let deviceManager = AudioDeviceManager()
    let microphoneInputSelectionResolver: MicrophoneInputSelectionResolver
    var lastMeterSnapshotDate: Date?

    private final class MixedBufferCallbackStorage: @unchecked Sendable {
        private let lock = NSLock()
        private var callback: (@Sendable (AVAudioPCMBuffer) -> Void)?

        func get() -> (@Sendable (AVAudioPCMBuffer) -> Void)? {
            lock.lock()
            defer { lock.unlock() }
            return callback
        }

        func set(_ callback: (@Sendable (AVAudioPCMBuffer) -> Void)?) {
            lock.lock()
            self.callback = callback
            lock.unlock()
        }
    }

    private let mixedBufferCallbackStorage = MixedBufferCallbackStorage()

    public nonisolated var onMixedAudioBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)? {
        get { mixedBufferCallbackStorage.get() }
        set { mixedBufferCallbackStorage.set(newValue) }
    }

    init(
        kernelProvider: AudioKernelProvider = .live,
        muteController: any OutputDuckingControlling = SystemAudioMuteController.shared,
        mediaPlaybackController: any MediaPlaybackControlling = MediaPlaybackController.shared
    ) {
        worker = AudioRecordingWorker(energyMeterKernel: kernelProvider.makeEnergyMeterKernel())
        self.muteController = muteController
        self.mediaPlaybackController = mediaPlaybackController
        microphoneInputSelectionResolver = MicrophoneInputSelectionResolver(deviceManager: deviceManager)

        worker.setOnPowerUpdate { [weak self] avg, peak, spectrum in
            Task { @MainActor [weak self] in
                self?.publishMeterSnapshot(averagePower: avg, peakPower: peak, spectrum: spectrum)
            }
        }

        worker.setOnError { [weak self] error in
            Task { @MainActor [weak self] in
                self?.handleWorkerError(error)
            }
        }

        let mixedBufferCallbackStorage = mixedBufferCallbackStorage
        worker.setOnProcessedBuffer { buffer in
            mixedBufferCallbackStorage.get()?(buffer)
        }
    }

    var defaultRecordingSource: RecordingSource {
        .microphone
    }

    func prepareCaptureSource() {}

    func handleWorkerError(_ error: Error) {
        AppLogger.error("Worker error", category: .recordingManager, error: error)
        self.error = error
    }

    @MainActor
    func publishMeterSnapshot(averagePower: Float, peakPower: Float, spectrum: [Float] = []) {
        currentAveragePower = averagePower
        currentPeakPower = peakPower

        let now = Date()
        let deltaTime = if let lastMeterSnapshotDate {
            max(0.001, now.timeIntervalSince(lastMeterSnapshotDate))
        } else {
            Constants.meterUpdateInterval
        }
        lastMeterSnapshotDate = now
        latestMeterSnapshot = AudioRecordingWorker.MeterSnapshot(averagePowerDB: averagePower, peakPowerDB: peakPower, deltaTime: deltaTime, spectrum: spectrum)
    }
}
