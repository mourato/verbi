import Combine
import Foundation
import VerbiCoreDomain

@MainActor
public final class PreviewRecordingService: MetricsRecordingServiceProtocol {
    public private(set) var currentMeeting: CaptureSession?
    public private(set) var isRecording = false

    private let currentMeetingSubject = PassthroughSubject<CaptureSession?, Never>()
    private let isRecordingSubject = PassthroughSubject<Bool, Never>()

    public var currentMeetingPublisher: AnyPublisher<CaptureSession?, Never> {
        currentMeetingSubject.eraseToAnyPublisher()
    }

    public var isRecordingPublisher: AnyPublisher<Bool, Never> {
        isRecordingSubject.eraseToAnyPublisher()
    }

    public static var preview: PreviewRecordingService {
        PreviewRecordingService()
    }

    public init() {}

    public func linkCurrentMeeting(to _: MeetingCalendarEventSnapshot?) {}

    public func loadCalendarEventNotesContent(for _: String) -> MeetingNotesContent {
        .empty
    }

    public func updateCalendarEventNotes(_: MeetingNotesContent, for _: String) {}
}
