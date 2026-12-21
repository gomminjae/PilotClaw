#if os(WASI)
import Foundation
import SwiftOpenUI

public enum TimelineScheduleMode: Sendable {
    case normal, lowFrequency
}

public protocol TimelineSchedule {
    typealias Mode = TimelineScheduleMode
    associatedtype Entries: Sequence where Entries.Element == Date

    func entries(from startDate: Date, mode: Mode) -> Entries
}

public struct TimelineViewDefaultContext {
    public enum Cadence: Comparable, Sendable {
        case live, seconds, minutes
    }

    public let date: Date
    public let cadence: Cadence
}

private protocol PreviewTimelineSchedule {
    var previewTimelineKey: AnyHashable { get }
    var previewCadence: TimelineViewDefaultContext.Cadence { get }
}

public struct PeriodicTimelineSchedule: TimelineSchedule, Hashable, Sendable {
    private let start: Date
    private let interval: TimeInterval

    public init(from startDate: Date, by interval: TimeInterval) {
        start = startDate
        self.interval = interval
    }

    public func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        guard interval.isFinite, interval > 0 else { return AnySequence([start]) }
        let time = max(0, startDate.timeIntervalSince(start))
        let offset = (time / interval).rounded(.down) * interval
        guard offset.isFinite else { return AnySequence([start]) }
        return repeatingDates(start.addingTimeInterval(offset), interval: interval)
    }
}

extension PeriodicTimelineSchedule: PreviewTimelineSchedule {
    fileprivate var previewTimelineKey: AnyHashable { self }
    fileprivate var previewCadence: TimelineViewDefaultContext.Cadence {
        if interval >= 60 { return .minutes }
        return interval >= 1 ? .seconds : .live
    }
}

public struct EveryMinuteTimelineSchedule: TimelineSchedule, Sendable {
    public init() {}

    public func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        let minute = (startDate.timeIntervalSince1970 / 60).rounded(.down) * 60
        return repeatingDates(Date(timeIntervalSince1970: minute), interval: 60)
    }
}

extension EveryMinuteTimelineSchedule: PreviewTimelineSchedule {
    fileprivate var previewTimelineKey: AnyHashable { ObjectIdentifier(Self.self) }
    fileprivate var previewCadence: TimelineViewDefaultContext.Cadence { .minutes }
}

public struct ExplicitTimelineSchedule<Dates: Sequence>: TimelineSchedule where Dates.Element == Date {
    private let dates: [Date]

    public init(_ dates: Dates) {
        self.dates = Set(dates.filter { $0.timeIntervalSinceReferenceDate.isFinite }).sorted()
    }

    public func entries(from startDate: Date, mode: Mode) -> ArraySlice<Date> {
        dates[(dates.lastIndex { $0 <= startDate } ?? dates.startIndex)...]
    }
}

extension ExplicitTimelineSchedule: PreviewTimelineSchedule {
    fileprivate var previewTimelineKey: AnyHashable { dates }
    fileprivate var previewCadence: TimelineViewDefaultContext.Cadence { .live }
}

public struct AnimationTimelineSchedule: TimelineSchedule, Hashable, Sendable {
    private let interval: TimeInterval
    private let paused: Bool

    public init(minimumInterval: Double? = nil, paused: Bool = false) {
        let requested = minimumInterval ?? 0
        interval = requested.isFinite ? max(1.0 / 60, requested) : 1.0 / 60
        self.paused = paused
    }

    public func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        guard !paused else { return AnySequence([Date]()) }
        return repeatingDates(startDate, interval: interval)
    }
}

extension AnimationTimelineSchedule: PreviewTimelineSchedule {
    fileprivate var previewTimelineKey: AnyHashable { self }
    fileprivate var previewCadence: TimelineViewDefaultContext.Cadence { .live }
}

extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    public static func periodic(from startDate: Date, by interval: TimeInterval) -> Self {
        Self(from: startDate, by: interval)
    }
}

extension TimelineSchedule where Self == EveryMinuteTimelineSchedule {
    public static var everyMinute: Self { Self() }
}

extension TimelineSchedule {
    public static func explicit<Dates: Sequence>(_ dates: Dates) -> Self
    where Self == ExplicitTimelineSchedule<Dates>, Dates.Element == Date {
        Self(dates)
    }
}

extension TimelineSchedule where Self == AnimationTimelineSchedule {
    public static var animation: Self { Self() }

    public static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> Self {
        Self(minimumInterval: minimumInterval, paused: paused)
    }
}

@MainActor
public struct TimelineView<Schedule: TimelineSchedule, Content: View>: View {
    public typealias Context = TimelineViewDefaultContext

    private struct UpdateKey: Equatable {
        let schedule: AnyHashable
        let visible: Bool
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var currentDate: Date?
    private let schedule: Schedule
    private let content: @MainActor (Context) -> Content

    public init(_ schedule: Schedule, @ViewBuilder content: @escaping @MainActor (Context) -> Content) {
        self.schedule = schedule
        self.content = content
    }

    public var body: some View {
        let configuration = schedule as? any PreviewTimelineSchedule
        let cadence = configuration?.previewCadence ?? .live
        let key = UpdateKey(schedule: configuration?.previewTimelineKey ?? AnyHashable(ObjectIdentifier(Schedule.self)),
                            visible: scenePhase != .background)
        let now = Date()
        var entries = schedule.entries(from: now, mode: .normal).makeIterator()
        let first = entries.next().flatMap { $0 <= now ? $0 : nil }
        return content(Context(date: currentDate ?? first ?? now, cadence: cadence))
            .task(id: key) { @MainActor [visible = key.visible] in
                guard visible else { return }
                await update()
            }
    }

    private func update() async {
        var previous: Date?
        var mostRecent: Date?
        for date in schedule.entries(from: .now, mode: .normal) {
            guard !Task.isCancelled, date.timeIntervalSinceReferenceDate.isFinite,
                  previous.map({ date > $0 }) ?? true else { return }
            previous = date
            if date <= .now {
                mostRecent = date
                continue
            }
            if let mostRecent { currentDate = mostRecent }
            do {
                while date > .now {
                    let wait = min(date.timeIntervalSinceNow, 3600)
                    try await Task.sleep(for: .seconds(wait))
                }
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            currentDate = date
            mostRecent = nil
        }
        if let mostRecent { currentDate = mostRecent }
    }
}

private func repeatingDates(_ first: Date, interval: TimeInterval) -> AnySequence<Date> {
    AnySequence(sequence(first: first) { date in
        let next = date.addingTimeInterval(interval)
        return next > date && next.timeIntervalSinceReferenceDate.isFinite ? next : nil
    })
}
#endif
