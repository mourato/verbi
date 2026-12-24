import VerbiCoreDomain

public enum MenuBarRecordingSectionState: Equatable, Sendable {
    case idle
    case dictationActive
    case meetingActive
    case assistantActive

    public init(
        isRecordingManagerActive: Bool,
        recordingSource: RecordingSource,
        capturePurpose: CapturePurpose? = nil,
        isAssistantRecording: Bool,
        isAssistantProcessing: Bool = false
    ) {
        if isAssistantRecording || isAssistantProcessing {
            self = .assistantActive
            return
        }

        guard isRecordingManagerActive else {
            self = .idle
            return
        }

        if let capturePurpose {
            switch capturePurpose {
            case .dictation:
                self = .dictationActive
            case .meeting:
                self = .meetingActive
            }
            return
        }

        switch recordingSource {
        case .microphone:
            self = .dictationActive
        case .system, .all:
            self = .meetingActive
        }
    }

    @MainActor
    public static func derive(
        recordingManager: RecordingManager,
        assistantService: AssistantVoiceCommandService
    ) -> MenuBarRecordingSectionState {
        MenuBarRecordingSectionState(
            isRecordingManagerActive: recordingManager.isRecording
                || recordingManager.isStartingRecording
                || recordingManager.isForegroundTranscribing,
            recordingSource: recordingManager.recordingSource,
            capturePurpose: recordingManager.currentCapturePurpose,
            isAssistantRecording: assistantService.isRecording,
            isAssistantProcessing: assistantService.isProcessing
        )
    }
}
