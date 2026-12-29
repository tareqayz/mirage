import Foundation
import Testing
@testable import Mirage

private let start = Date(timeIntervalSince1970: 1_800_000_000)

private func session(_ state: Agents.Session.State, since: Double, id: String = "a") -> Agents.Session {
    Agents.Session(id: id, icon: "Claude", product: "Claude Code", title: "Portfolio site", state: state, since: start + since)
}

@Test func anAgentThatNeedsYouBeatsMusic() {
    var state = IslandState()
    state.update(isPlaying: true, hasTrack: true, at: start)
    #expect(state.live(at: start) == .music)
    let waiting = session(.needsYou, since: 0)
    state.update([waiting], at: start)
    #expect(state.live(at: start + 500) == .needsYou(waiting))
    state.update([session(.working, since: 501)], at: start + 501)
    #expect(state.live(at: start + 501) == .music)
}

@Test func fullScreenShowsEachRequestOnce() {
    var state = IslandState()
    state.update(isPlaying: true, hasTrack: true, at: start)
    #expect(state.alert(at: start) == nil)
    state.update([session(.needsYou, since: 0)], at: start)
    #expect(state.alert(at: start + 5) != nil)
    #expect(state.nextChange(after: start) == start + 6)
    state.update([session(.needsYou, since: 0)], at: start + 7)
    #expect(state.alert(at: start + 7) == nil)
    state.update([session(.needsYou, since: 20)], at: start + 20)
    #expect(state.alert(at: start + 21) != nil)
}

@Test func onlyLongWorkReportsThatItFinished() {
    var state = IslandState()
    state.update([session(.idle, since: -900)], at: start)
    #expect(state.live(at: start) == nil) // it was idle before Mirage started
    state.update([session(.working, since: 0)], at: start)
    state.update([session(.idle, since: 30)], at: start + 30)
    #expect(state.live(at: start + 30) == nil)
    // Waiting for you in between doesn't start the count anew.
    state.update([session(.working, since: 100)], at: start + 100)
    state.update([session(.needsYou, since: 140)], at: start + 140)
    state.update([session(.working, since: 150)], at: start + 150)
    let done = session(.idle, since: 170)
    state.update([done], at: start + 170)
    #expect(state.live(at: start + 171) == .finished(done))
    #expect(state.live(at: start + 176) == nil)
}

@Test func pausedMusicLeavesAfterAWhile() {
    var state = IslandState()
    state.update(isPlaying: false, hasTrack: true, at: start)
    #expect(state.live(at: start) == nil) // paused all along
    state.update(isPlaying: true, hasTrack: true, at: start)
    state.update(isPlaying: false, hasTrack: true, at: start + 60)
    #expect(state.live(at: start + 69) == .music)
    #expect(state.live(at: start + 71) == nil)
}

@Test func theIslandKeepsClearOfTheBar() {
    #expect(IslandShape.wing(leftGap: 400, rightGap: 250) == 40)
    #expect(IslandShape.wing(leftGap: 30, rightGap: 250) == 0)
    // Under the menu bar only the notch and the part below it take clicks.
    let shape = IslandShape(top: CGSize(width: 185, height: 32), body: CGSize(width: 380, height: 284))
    #expect(shape.contains(CGPoint(x: 0, y: 10)))
    #expect(!shape.contains(CGPoint(x: 150, y: 10)))
    #expect(shape.contains(CGPoint(x: 150, y: 100)))
    #expect(!shape.contains(CGPoint(x: 0, y: 300)))
}

@Test func readsWhatIsPlaying() throws {
    let line = #"{"app":"com.apple.Music","artist":"The Dunes","artwork":"AAEC","duration":228,"elapsedtime":84,"isPlaying":true,"timestamp":1800000000,"title":"Night Drive"}"#
    let update = try #require(NowPlaying.update(Data(line.utf8)))
    let track = try #require(update.track)
    #expect(track.title == "Night Drive" && track.artist == "The Dunes" && track.isPlaying)
    #expect(update.artwork == Data([0, 1, 2]))
    #expect(track.position(at: start + 10) == 94)
    #expect(track.position(at: start + 900) == 228)
    let stopped = try #require(NowPlaying.update(Data("{}".utf8)))
    #expect(stopped.track == nil && stopped.artwork == nil)
    #expect(NowPlaying.update(Data("not json".utf8)) == nil)
}
