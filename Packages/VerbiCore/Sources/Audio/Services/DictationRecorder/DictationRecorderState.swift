import Foundation

enum DictationRecorderState {
    struct OpeningMicrophone {
        let capture: any MicrophoneCaptureSessionProtocol
        let start: Task<MicrophoneCaptureStartResult, any Error>
    }

    struct OpenMicrophone {
        let capture: any MicrophoneCaptureSessionProtocol
        let deviceName: String?
        let didFallBackToDefault: Bool
    }

    struct Opening {
        let id = UUID()
        let file: URL
        var earlierClosing: Task<Void, Never>?
        var microphone: OpeningMicrophone?
    }

    struct Recording {
        let id: UUID
        let microphone: OpenMicrophone
        let file: URL
        let validationTimer: Timer
    }

    struct Stopping {
        let id = UUID()
        let file: URL?
        let closing: Task<Void, Never>
        let earlierClosing: Task<Void, Never>?
    }

    case idle
    case starting(Opening)
    case recording(Recording)
    case restarting(Opening)
    case stopping(Stopping)
    case failed(any Error)

    var id: UUID? {
        switch self {
        case .idle, .failed: nil
        case let .starting(opening), let .restarting(opening): opening.id
        case let .recording(recording): recording.id
        case let .stopping(stopping): stopping.id
        }
    }

    var isRecording: Bool {
        switch self {
        case .recording, .restarting: true
        case .idle, .starting, .stopping, .failed: false
        }
    }

    var recordingFile: URL? {
        switch self {
        case let .recording(recording): recording.file
        case let .restarting(opening): opening.file
        case .idle, .starting, .stopping, .failed: nil
        }
    }

    var microphone: OpenMicrophone? {
        guard case let .recording(recording) = self else { return nil }
        return recording.microphone
    }
}
