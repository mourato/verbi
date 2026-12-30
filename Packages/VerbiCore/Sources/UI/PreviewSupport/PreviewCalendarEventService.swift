import Combine
import Foundation
import VerbiCoreDomain
import VerbiCoreInfrastructure

public final class PreviewCalendarEventService: CalendarEventServiceProtocol, @unchecked Sendable {
    public var eventStoreChanges: AnyPublisher<Void, Never> {
        Empty<Void, Never>(completeImmediately: false).eraseToAnyPublisher()
    }

    private let authorization: PermissionState
    private let events: [MeetingCalendarEventSnapshot]

    public init(authorization: PermissionState = .granted, events: [MeetingCalendarEventSnapshot] = []) {
        self.authorization = authorization
        self.events = events
    }

    public static var preview: PreviewCalendarEventService {
        let now = Date()
        return PreviewCalendarEventService(
            authorization: .granted,
            events: [
                MeetingCalendarEventSnapshot(
                    eventIdentifier: "preview-event-design-review",
                    title: "Design review",
                    startDate: now.addingTimeInterval(3600),
                    endDate: now.addingTimeInterval(5400)
                ),
                MeetingCalendarEventSnapshot(
                    eventIdentifier: "preview-event-sprint-planning",
                    title: "Sprint planning",
                    startDate: now.addingTimeInterval(3 * 3600),
                    endDate: now.addingTimeInterval(4 * 3600)
                )
            ]
        )
    }

    public func authorizationState() -> PermissionState {
        authorization
    }

    public func requestAccess() -> PermissionState {
        authorization
    }

    public func openSystemSettings() {}

    public func refreshSources() {}

    public func fetchUpcomingEvents(
        limit: Int,
        now _: Date,
        window _: TimeInterval,
        ignoredEventIdentifiers: Set<String>
    ) throws -> [MeetingCalendarEventSnapshot] {
        events
            .filter { !ignoredEventIdentifiers.contains($0.eventIdentifier) }
            .sorted { $0.startDate < $1.startDate }
            .prefix(limit)
            .map(\.self)
    }

    public func bestMatchingEvent(
        at startDate: Date,
        in events: [MeetingCalendarEventSnapshot]
    ) -> MeetingCalendarEventSnapshot? {
        events.first { $0.startDate <= startDate && startDate <= $0.endDate }
    }
}
