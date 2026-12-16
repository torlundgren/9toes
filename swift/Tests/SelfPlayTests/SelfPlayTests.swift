import NineToesEngine
import XCTest
@testable import selfplay

final class SelfPlayTests: XCTestCase {
    func testSameSeedRepeatsTheSameGames() {
        let run = { playPairing(.medium, .easy, games: 50, cube: true, seed: 7) }
        XCTAssertEqual(run(), run())
    }

    func testDifferentSeedsPlayDifferentGames() {
        let one = playPairing(.medium, .easy, games: 50, cube: true, seed: 1)
        let two = playPairing(.medium, .easy, games: 50, cube: true, seed: 2)
        XCTAssertNotEqual(one, two)
    }

    func testEveryGameIsCountedAndWorthOnePointWithoutTheCube() {
        let tally = playPairing(.medium, .easy, games: 51, cube: false, seed: 3)
        XCTAssertEqual(tally.games, 51)
        XCTAssertEqual(tally.firstPoints, tally.firstWins)
        XCTAssertEqual(tally.secondPoints, tally.secondWins)
        XCTAssertEqual(tally.declinedDoubles, 0)
    }

    func testMediumBeatsEasy() {
        let tally = playPairing(.medium, .easy, games: 300, cube: false, seed: 1)
        XCTAssertGreaterThan(tally.margin, 3)
    }

    func testHardBeatsMedium() {
        let tally = playPairing(.hard, .medium, games: 20, cube: false, seed: 1)
        XCTAssertGreaterThan(tally.margin, 3)
    }

    func testOptions() throws {
        let options = try Options(["hard", "medium", "--games", "20", "--seed", "9", "--cube"])
        XCTAssertEqual(options.pairings.count, 1)
        XCTAssertEqual(options.pairings[0].0, .hard)
        XCTAssertEqual(options.pairings[0].1, .medium)
        XCTAssertEqual(options.games, 20)
        XCTAssertEqual(options.seed, 9)
        XCTAssertTrue(options.cube)
        XCTAssertEqual(try Options([]).pairings.count, 3)
    }

    func testBadOptionsAreRejected() {
        for bad in [["hard"], ["expert", "easy"], ["--games", "0"], ["--games"], ["--seed", "-1"]] {
            XCTAssertThrowsError(try Options(bad), "\(bad)") { XCTAssertTrue($0 is UsageError) }
        }
    }
}
