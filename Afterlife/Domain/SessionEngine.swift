import Foundation

/// Pure session transitions. Time is always recomputed from stored readings, so a force quit, a
/// locked phone or a changed clock cannot corrupt a session.
enum SessionEngine {
    /// Wall and monotonic time may drift slightly; more than this means the clock was changed.
    static let anomalyTolerance: Double = 90
    static let longGap: Double = 12 * 3600

    static func start(_ activity: ActivitySnapshot, minutes: Int, clock: AppClock,
                      planItemID: UUID? = nil, assignmentID: UUID? = nil) -> SessionRecord {
        let reading = clock.read()
        let zone = clock.timeZone()
        var session = SessionRecord(
            createdAt: reading.wall, modifiedAt: reading.wall, activity: activity,
            planItemID: planItemID, assignmentID: assignmentID, startedAt: reading.wall,
            timeZoneID: zone.identifier, day: LocalDay(reading.wall, in: zone),
            dayPart: DayPart(reading.wall, in: zone), plannedSeconds: clampMinutes(minutes) * 60)
        session.status = .running
        session.runningSince = reading
        return session
    }

    static func clampMinutes(_ minutes: Int) -> Int { min(180, max(1, minutes)) }

    struct Elapsed: Equatable, Sendable {
        var seconds: Double
        var anomaly: Bool
    }

    /// Active time so far. Never negative.
    static func elapsed(_ session: SessionRecord, at now: ClockReading) -> Elapsed {
        guard session.status == .running, let since = session.runningSince else {
            return Elapsed(seconds: max(0, session.accumulated), anomaly: session.clockAnomaly)
        }
        let stretch = measure(from: since, to: now)
        return Elapsed(seconds: max(0, session.accumulated) + stretch.seconds,
                       anomaly: session.clockAnomaly || stretch.anomaly)
    }

    static func measure(from start: ClockReading, to now: ClockReading) -> Elapsed {
        let wall = now.wall.timeIntervalSince(start.wall)
        let steady = now.monotonic - start.monotonic
        if steady >= 0 {
            // The steady clock survives a changed date, so it wins whenever they disagree.
            return Elapsed(seconds: steady, anomaly: abs(wall - steady) > anomalyTolerance)
        }
        // The phone restarted. Only the wall clock is left.
        return Elapsed(seconds: max(0, wall), anomaly: wall < 0 || wall > longGap)
    }

    /// Time that may be credited without the person changing it.
    static func credited(_ session: SessionRecord, at now: ClockReading) -> Int {
        min(session.budgetSeconds, Int(elapsed(session, at: now).seconds.rounded()))
    }

    static func remaining(_ session: SessionRecord, at now: ClockReading) -> Int {
        max(0, session.budgetSeconds - Int(elapsed(session, at: now).seconds.rounded(.down)))
    }

    static func pause(_ session: SessionRecord, at now: ClockReading) -> SessionRecord {
        guard session.status == .running else { return session }
        var next = session
        let time = elapsed(session, at: now)
        next.accumulated = min(time.seconds, Double(session.budgetSeconds))
        next.clockAnomaly = time.anomaly
        next.runningSince = nil
        next.pauses.append(PauseInterval(start: now.wall))
        next.status = .paused
        return next
    }

    static func resume(_ session: SessionRecord, at now: ClockReading) -> SessionRecord {
        guard session.status == .paused else { return session }
        var next = session
        closePause(&next, at: now.wall)
        next.runningSince = now
        next.status = .running
        return next
    }

    /// Adds time. From the review screen this also restarts the timer.
    static func extend(_ session: SessionRecord, minutes: Int, at now: ClockReading) -> SessionRecord {
        guard session.status.isOpen else { return session }
        var next = session
        if session.status == .awaitingReview {
            next.extraSeconds = Int(session.accumulated.rounded(.up)) - session.plannedSeconds + minutes * 60
            next.runningSince = now
            next.endedAt = nil
            next.endedWhileAway = false
            next.status = .running
        } else {
            next.extraSeconds += minutes * 60
        }
        next.extraSeconds = min(next.extraSeconds, 180 * 60 - next.plannedSeconds + 60 * 60)
        return next
    }

    /// Stops the timer and waits for the person to say what happened.
    static func finish(_ session: SessionRecord, at now: ClockReading, whileAway: Bool = false) -> SessionRecord {
        guard session.status == .running || session.status == .paused else { return session }
        var next = session
        let time = elapsed(session, at: now)
        next.accumulated = min(time.seconds, Double(session.budgetSeconds))
        next.clockAnomaly = time.anomaly
        closePause(&next, at: now.wall)
        next.runningSince = nil
        next.endedAt = now.wall
        next.endedWhileAway = whileAway
        next.status = .awaitingReview
        return next
    }

    /// Moves a session whose time ran out into review. Returns `nil` if nothing changed.
    static func settle(_ session: SessionRecord, at now: ClockReading, awayTolerance: Double = 5) -> SessionRecord? {
        guard session.status == .running else { return nil }
        let time = elapsed(session, at: now)
        guard time.seconds >= Double(session.budgetSeconds) else { return nil }
        return finish(session, at: now,
                      whileAway: time.seconds - Double(session.budgetSeconds) > awayTolerance)
    }

    static func cancel(_ session: SessionRecord, at now: ClockReading) -> SessionRecord {
        guard session.status.isOpen else { return session }
        var next = session
        closePause(&next, at: now.wall)
        next.runningSince = nil
        next.endedAt = now.wall
        next.confirmedSeconds = nil
        next.status = .canceled
        return next
    }

    /// Records what the person says happened. Calling it again only edits the same record.
    static func confirm(_ session: SessionRecord, outcome: Outcome, seconds: Int,
                        rating: WorthRating?, note: String) -> SessionRecord {
        guard session.status == .awaitingReview || session.status == .finished else { return session }
        var next = session
        next.status = .finished
        next.outcome = outcome
        next.confirmedSeconds = outcome == .skipped ? 0 : min(24 * 3600, max(0, seconds))
        next.rating = rating
        next.note = note
        next.runningSince = nil
        return next
    }

    /// An activity that happened away from the timer.
    static func manual(_ activity: ActivitySnapshot, day: LocalDay, minuteOfDay: Int?, seconds: Int,
                       outcome: Outcome, rating: WorthRating?, note: String, clock: AppClock) -> SessionRecord {
        let zone = clock.timeZone()
        let now = clock.now
        let start = minuteOfDay.map { day.date(minuteOfDay: $0, in: zone) }
            ?? (day == clock.today ? now : day.date(minuteOfDay: 12 * 60, in: zone))
        var session = SessionRecord(
            createdAt: now, modifiedAt: now, activity: activity, startedAt: start,
            timeZoneID: zone.identifier, day: day, dayPart: DayPart(start, in: zone),
            plannedSeconds: max(60, seconds))
        session.isManual = true
        session.status = .awaitingReview
        session.accumulated = Double(max(0, seconds))
        session.endedAt = start.addingTimeInterval(Double(max(0, seconds)))
        return confirm(session, outcome: outcome, seconds: seconds, rating: rating, note: note)
    }

    private static func closePause(_ session: inout SessionRecord, at date: Date) {
        guard let last = session.pauses.indices.last, session.pauses[last].end == nil else { return }
        session.pauses[last].end = max(date, session.pauses[last].start)
    }
}
