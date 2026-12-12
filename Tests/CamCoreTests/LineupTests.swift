import Foundation
import Testing
@testable import CamCore

@Suite struct LineupTests {
    /// Made-up names; the shape is the timer's docs/api.md.
    static let answer = """
    {"v":951,"now":1765546000000,"clients":2,"state":{"show":{"name":"Comedy Brew 🍺","slug":"comedybrew"},
     "screen":"set","onStage":"s14","timer":{"startedAt":1765545000000,"limitSec":420},"something":"new",
     "slots":[{"id":"s13","name":"Bo Example","handle":"bo.example","role":"spot","half":1,"done":true},
              {"id":"s14","name":"Ann Sample","handle":"","slug":"ann-sample","role":"spot","half":1,"done":false}],
     "log":[{"id":"h1","name":"Max Host","handle":"maxhost","slug":"max","role":"host","startedAt":1765543000000,"endedAt":1765543600000},
            {"id":"s13","name":"Bo Example","handle":"bo.example","role":"spot","startedAt":1765543600000,"endedAt":1765544200000},
            {"id":"h2","name":"Max Host","handle":"maxhost","slug":"max","role":"host","startedAt":1765544200000,"endedAt":1765545000000},
            {"id":"s14","name":"Ann Sample","handle":"","slug":"ann-sample","role":"spot","startedAt":1765545000000,"endedAt":null},
            {"name":"no id"}]}}
    """

    @Test func readsWhatTheTimerPromises() throws {
        let read = try #require(TimerAnswer.read(Data(Self.answer.utf8)))
        #expect(read.v == 951)
        #expect(read.show == "Comedy Brew 🍺")
        #expect(read.screen == "set")
        #expect(read.slots == 2)
        #expect(read.log.count == 4)
        #expect(read.log[3].endedAt == nil)
        #expect(read.log[1].act == Act(slot: "s13", name: "Bo Example", handle: "bo.example", slug: nil, role: "spot"))
    }

    @Test func anAnswerWithoutAShowOrThatIsNoJsonReadsSafely() {
        #expect(TimerAnswer.read(Data(#"{"v":3,"now":5,"state":null}"#.utf8))?.log.isEmpty == true)
        #expect(TimerAnswer.read(Data("<html>401</html>".utf8)) == nil)
        #expect(TimerAnswer.read(Data(#"{"v":3}"#.utf8)) == nil)
    }

    @Test func theClockOffsetPutsAPhotoIntoTheRightSet() throws {
        let read = try #require(TimerAnswer.read(Data(Self.answer.utf8)))
        // This phone's clock runs 90 s behind the tablet's.
        let heard = Date(timeIntervalSince1970: 1_765_546_000 - 90)
        let offset = read.offset(heard: heard)
        #expect(abs(offset - 90_000) < 1)
        // Taken 30 s before Bo's set ended, on this phone's clock.
        let photo = Date(timeIntervalSince1970: 1_765_544_200 - 30 - 90)
        #expect(Onstage.who(read.log, at: photo, offset: offset)?.name == "Bo Example")
        // Without the offset it would have been the host.
        #expect(Onstage.who(read.log, at: photo.addingTimeInterval(90), offset: 0)?.name == "Bo Example")
        #expect(Onstage.who(read.log, at: photo.addingTimeInterval(31), offset: offset)?.name == "Max Host")
    }

    @Test func nobodyBeforeTheShowAndNobodyInASetLeftOpenForHours() throws {
        let log = try #require(TimerAnswer.read(Data(Self.answer.utf8))).log
        #expect(Onstage.who(log, at: 1_765_542_999_000) == nil)
        #expect(Onstage.who(log, at: 1_765_545_000_000 + 60_000)?.name == "Ann Sample")
        #expect(Onstage.who(log, at: 1_765_545_000_000 + Onstage.longest + 1) == nil)
    }

    @Test func tagsAndKeys() {
        #expect(Act(slot: "s1", name: "Bo Example", handle: "Bo.Example").tag == "bo.example")
        #expect(Act(slot: "s1", name: "Ann Sample", handle: "", slug: "ann-sample").tag == "ann-sample")
        #expect(Act(slot: "s1", name: "Zoë Müller-Šmit").tag == "zoe-muller-smit")
        #expect(Act(slot: "s1", name: "🎤").tag == "comedian")
        #expect(Act(slot: "s1", name: "../../x y").tag == "x-y")
        // A host is one performer over all spots; a double bill is two.
        #expect(Act(slot: "h1", name: "Max", handle: "maxhost", role: "host").key == Act(slot: "h2", name: "Max", handle: "maxhost", role: "host").key)
        #expect(Act(slot: "s1", name: "Bo").key != Act(slot: "s2", name: "Bo").key)
        #expect(Act(slot: "s1", name: "Bo Example", handle: "bo").credit == "Bo Example (@bo)")
    }

    @Test func photosGetTheirNamesAfterTheShowAndKeepAGivenOne() throws {
        let log = try #require(TimerAnswer.read(Data(Self.answer.utf8))).log
        func photo(_ id: String, _ s: Double, who: Int? = nil) -> PhotoRecord {
            PhotoRecord(id: id, laugh: 0, taken: Date(timeIntervalSince1970: s), score: 0.5, laughing: 0, faces: [], who: who, cut: .close)
        }
        var photos = [photo("comedian-01_203001-120_close", 1_765_543_700, who: 1), photo("stage_190000-000_wide", 1_765_540_000),
                      photo("comedian-02_204500-000_wide", 1_765_545_100, who: 2)]
        photos[2].act = Act(slot: "x", name: "Kept")
        #expect(Onstage.fill(&photos, log: log, offset: 0) == 1)
        #expect(photos[0].act?.name == "Bo Example")
        #expect(photos[1].act == nil)
        #expect(photos[2].act?.name == "Kept")
        #expect(Roster.stem(photos[0]) == "bo.example_203001-120_close")
        #expect(Roster.stem(photos[1]) == "stage_190000-000_wide")
        #expect(Roster.label(photos[0]) == "bo.example")
        // A photo from before the timer link reads as before.
        let old = try JSONDecoder().decode(PhotoRecord.self, from: Data(#"{"id":"a","laugh":1,"taken":0,"score":1,"laughing":2,"faces":[]}"#.utf8))
        #expect(old.act == nil)
    }

    @Test func billingCountsTimerPerformersAndClothingActsTogether() {
        var billing = Billing(before: 2)
        #expect(billing.bill(key: "s13") == 3)
        #expect(billing.bill(4) == 4)
        #expect(billing.bill(key: "s13") == 3)
        #expect(billing.number(key: "s14") == nil)
        #expect(billing.number(of: 4) == 4)
        #expect(billing.count == 2)
    }

    @Test func aPerformerNamedByTheTimerIsWeededAsOneWhateverTheNumber() {
        func photo(_ id: String, _ s: Double, who: Int, score: Double, slot: String?) -> PhotoRecord {
            var p = PhotoRecord(id: id, laugh: 1, taken: Date(timeIntervalSince1970: s), score: score, laughing: 0, faces: [], who: who, cut: .close)
            if let slot { p.act = Act(slot: slot, name: "Bo") }
            return p
        }
        // The same slot under two numbers (a show started twice): one allowance.
        let named = [photo("a", 0, who: 1, score: 0.9, slot: "s1"), photo("b", 100, who: 1, score: 0.8, slot: "s1"),
                     photo("c", 200, who: 4, score: 0.7, slot: "s1"), photo("d", 300, who: 4, score: 0.6, slot: "s1")]
        #expect(Roster.over(named, each: 2, limit: 100) == ["c", "d"])
        // Without the timer the numbers decide, as before.
        let plain = named.map { photo($0.id, $0.taken.timeIntervalSince1970, who: $0.who ?? 0, score: $0.score, slot: nil) }
        #expect(Roster.over(plain, each: 2, limit: 100).isEmpty)
    }

    @Test func onlyHostAndPortAreKeptOfAnAddress() {
        #expect(TimerAddress.parse("192.168.1.37") == "192.168.1.37:8080")
        #expect(TimerAddress.parse(" 192.168.1.37:9000 ") == "192.168.1.37:9000")
        #expect(TimerAddress.parse("http://192.168.1.37:8080/host.html?k=SECRETKEY#k=SECRETKEY") == "192.168.1.37:8080")
        #expect(TimerAddress.parse("http://Tablet.local/") == "tablet.local:8080")
        #expect(TimerAddress.parse("") == nil)
        #expect(TimerAddress.parse("fe80::1") == nil)
        #expect(TimerAddress.parse("host:port") == nil)
        #expect(TimerAddress.parse("WIFI:S:Net;P:pass;;") == nil)
    }

    @Test func aTimerNamedShowCarriesOnInTheSameFolderTheSameNight() {
        let now = Date(timeIntervalSince1970: 1_765_546_000)
        var first = ShowRecord(id: "x", started: now.addingTimeInterval(-3600), mode: .comedian)
        first.title = "Comedy Brew"; first.showStart = now.addingTimeInterval(-3600)
        #expect(ShowName.carried([first], title: "Comedy Brew", mode: .comedian, now: now) == first.showStart)
        #expect(ShowName.carried([first], title: "Comedy Brew", mode: .crowd, now: now) == nil)
        #expect(ShowName.carried([first], title: "Tall Order", mode: .comedian, now: now) == nil)
        #expect(ShowName.carried([first], title: "Comedy Brew", mode: .comedian, now: now.addingTimeInterval(86_400)) == nil)
    }
}
