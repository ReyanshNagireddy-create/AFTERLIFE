import Foundation
import Testing
import simd
#if CONNECTED
@testable import AfterlifeConnected
#else
@testable import AfterlifeLocal
#endif

@Suite("The landscape") struct SkyTests {
    @Test("Each of the six skies is itself at its own hour") func pure() {
        for phase in SkyPhase.allCases {
            #expect(SkyConfiguration.at(minute: Double(phase.minute)) == .pure(phase), "\(phase)")
            #expect(SkyConfiguration.phase(minute: phase.minute) == phase)
        }
        #expect(SkyPhase.allCases.count == 6)
    }

    /// The shader is text, so a mistake in it wouldn't stop a build. This compiles it and draws with it.
    @Test("The landscape really draws, brighter by day and the same every time") func draws() async throws {
        let renderer = try #require(await SkyRenderer.load(), "The shader didn't compile")
        func bytes(_ phase: SkyPhase) throws -> [UInt8] {
            let picture = try #require(renderer.still(SkyShot(configuration: .pure(phase)), width: 96, height: 200))
            return [UInt8](try #require(picture.dataProvider?.data as Data?))
        }
        var light: [SkyPhase: Double] = [:]
        for phase in SkyPhase.allCases {
            let data = try bytes(phase), values = stride(from: 0, to: data.count, by: 4).map { Double(data[$0]) + Double(data[$0 + 1]) + Double(data[$0 + 2]) }
            let mean = values.reduce(0, +) / Double(values.count)
            let spread = (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()
            #expect(spread > 8, "\(phase) is a picture, not a flat color")
            light[phase] = mean
        }
        #expect(try #require(light[.afternoon]) > 1.5 * (try #require(light[.midnight])))
        #expect(try bytes(.dawn) == bytes(.dawn))
    }

    @Test("The light never jumps, even across midnight") func smooth() {
        var last = SkyConfiguration.at(minute: 0)
        for minute in 1...1_440 {
            let next = SkyConfiguration.at(minute: Double(minute % 1_440))
            #expect(simd_distance(next.zenith, last.zenith) < 0.03 && simd_distance(next.horizon, last.horizon) < 0.05 && abs(next.exposure - last.exposure) < 0.03, "\(minute)")
            last = next
        }
    }

    @Test("It follows the phone's clock and time zone") @MainActor func clock() async {
        let time = TestClock(minute: 18 * 60), model = await makeModel(time, folder: scratchFolder())
        #expect(model.skyMinute == 1_080)
        time.travel(to: "America/Los_Angeles")
        #expect(model.skyMinute == 900)
    }

    @Test("Heat, Low Power Mode and Reduce Motion each ask for less") func quality() {
        func pick(_ thermal: ProcessInfo.ThermalState = .nominal, low: Bool = false, still: Bool = false, active: Bool = false, strain: Int = 0) -> SkyQuality {
            .choose(thermal: thermal, lowPower: low, reduceMotion: still, isActive: active, strain: strain)
        }
        let best = pick()
        #expect(!best.isStill && best.framesPerSecond == 24 && pick(active: true).framesPerSecond == 30)
        #expect(pick(still: true).isStill && pick(.serious).isStill && pick(.critical).isStill)
        #expect(pick(low: true).framesPerSecond == 15 && pick(.fair, active: true).framesPerSecond == 15)
        #expect(pick(strain: 1).scale < best.scale && pick(strain: 2).scale < pick(strain: 1).scale)
    }
}

@Suite("Moving through a day") struct ReplayLensTests {
    private var day: Range<Date> { fixtureDay.start(in: newYork)..<(fixtureDay + 1).start(in: newYork) }

    @Test("Zooming holds the moment under the fingers and stops at the ends") func zoom() {
        var lens = ReplayLens(day)
        #expect(lens.isWhole && lens.level == .day)
        let held = lens.date(at: 0.7)
        lens.zoom(to: 900, around: 0.7)
        #expect(abs(lens.date(at: 0.7).timeIntervalSince(held)) < 0.001 && lens.level == .minute)
        lens.zoom(to: 1, around: 0.5)
        #expect(lens.length == ReplayLens.shortest && lens.level == .second)
        lens.zoom(to: 1e9, around: 0.5)
        #expect(lens.isWhole && lens.start == day.lowerBound)
    }

    @Test("Panning never leaves the day") func pan() {
        var lens = ReplayLens(day)
        lens.zoom(to: 3_600, around: 0.5)
        lens.pan(to: day.upperBound.addingTimeInterval(9_000))
        #expect(lens.end == day.upperBound)
        lens.pan(to: .distantPast)
        #expect(lens.start == day.lowerBound)
    }

    @Test("Labels sit on round clock times, once each, on days of 23 and 25 hours") func ticks() {
        for (month, date, hours) in [(3, 8, 23), (11, 1, 25), (3, 4, 24)] {
            let day = LocalDay(year: 2026, month: month, day: date), lens = ReplayLens(day.start(in: newYork)..<(day + 1).start(in: newYork)), ticks = lens.ticks(zone: newYork)
            #expect(lens.length == Double(hours) * 3_600)
            #expect(Set(ticks).count == ticks.count && ticks == ticks.sorted() && (4...7).contains(ticks.count))
        }
    }

    @Test("Never draws more pieces than there are points, and never joins unlike things") func sampler() {
        let start = moment(12, 0)
        let spans = (0..<5_000).map { index in
            ReplaySpan(id: String(format: "%05d", index), lane: .phone, start: start.addingTimeInterval(Double(index) * 4), end: start.addingTimeInterval(Double(index) * 4 + 3), evidence: index < 2_500 ? Evidence.allCases[0] : Evidence.allCases[1], title: "")
        }
        let pieces = ReplaySampler.pieces(spans, lens: ReplayLens(day), width: 350)
        #expect(pieces.count < 350 && !pieces.isEmpty)
        #expect(Set(pieces.map(\.span.evidence)).count == 2)
    }
}

@Suite("Sample and first lines") struct SampleTests {
    @Test("The sample always has enough evenings to compare", arguments: 0..<7) func pairs(_ offset: Int) async {
        let time = TestClock(LocalDay(year: 2026, month: 3, day: 2) + offset, minute: 15 * 60)
        let ws = await SampleData.workspace(clock: time.clock, media: MediaStore(root: scratchFolder()))
        let found = SlipEngine.compare(ws, zone: newYork, now: time.now)
        #expect(found.pairs.count >= 6 && found.weeks >= 3 && found.isReady, "Day \(offset): \(found.pairs.count) pairs over \(found.weeks) weeks")
        #expect(!found.opposites.isEmpty, "Evenings that go the other way are part of it")
        #expect(!ws.events.contains { $0.occurredAt > time.now.wall && $0.kind != .coverageConfirmed }, "Nothing recorded in the future")
    }

    @Test("The line under the greeting is counted, never invented") func observation() {
        var ws = Workspace(now: moment(8, 0))
        #expect(TodayEngine.observation(ws, today: fixtureDay).contains("empty"))
        ws.sessions = [logged(day: fixtureDay)]
        #expect(TodayEngine.observation(ws, today: fixtureDay) == "1 moment today.")
        ws.sessions = [logged(day: fixtureDay), logged(day: fixtureDay), logged(day: fixtureDay - 1, minute: 9 * 60)]
        #expect(TodayEngine.observation(ws, today: fixtureDay) == "3 moments this week, 2 of them today.")
        ws.sessions = (0..<3).map { _ in logged(day: fixtureDay - 1, minute: 9 * 60) }
        #expect(!TodayEngine.observation(ws, today: fixtureDay).contains("most of them"), "Three isn't a pattern")
        ws.sessions = (0..<6).map { _ in logged(day: fixtureDay - 1, minute: 9 * 60) }
        #expect(TodayEngine.observation(ws, today: fixtureDay).contains("most of them in the morning"))
    }
}
