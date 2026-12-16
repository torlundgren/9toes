import NineToesEngine

/// SplitMix64: a small seeded generator, so a run can be repeated exactly
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Results of one pairing, `first` level against `second` level
struct Tally: Equatable {
    var firstWins = 0
    var secondWins = 0
    var draws = 0
    var firstPoints = 0
    var secondPoints = 0
    /// Games won by whichever side moved first
    var openerWins = 0
    var declinedDoubles = 0
    var moves = 0

    var games: Int { firstWins + secondWins + draws }

    /// Win difference in standard errors, positive when `first` is ahead.
    /// If the levels were equal, this would rarely go past 3 either way.
    var margin: Double {
        let decided = firstWins + secondWins
        guard decided > 0 else { return 0 }
        return Double(firstWins - secondWins) / Double(decided).squareRoot()
    }
}

/// Play `games` games between two levels, which alternate moving first
func playPairing(
    _ first: Difficulty, _ second: Difficulty, games: Int, cube: Bool, seed: UInt64
) -> Tally {
    var rng = SeededGenerator(seed: seed)
    var tally = Tally()
    for game in 0..<games {
        playGame(first, second, firstOpens: game.isMultiple(of: 2), cube: cube, rng: &rng, tally: &tally)
    }
    return tally
}

private func playGame(
    _ first: Difficulty, _ second: Difficulty, firstOpens: Bool, cube: Bool,
    rng: inout SeededGenerator, tally: inout Tally
) {
    var state = initialState()
    let opener = state.turn
    let firstSide = firstOpens ? opener : opener.other

    while state.result == .undecided {
        if cube && shouldDouble(state, using: &rng) {
            state = offerDouble(state)
            guard shouldAcceptDouble(state) else {
                state = declineDouble(state)
                tally.declinedDoubles += 1
                break
            }
            state = acceptDouble(state)
        }
        let level = state.turn == firstSide ? first : second
        guard let move = pickMove(state, difficulty: level, using: &rng) else {
            fatalError("No legal move in an undecided game")
        }
        state = applyMove(state, move)
        tally.moves += 1
    }

    guard case .player(let winner) = state.result else {
        tally.draws += 1
        return
    }
    if winner == firstSide {
        tally.firstWins += 1
        tally.firstPoints += state.cubeValue
    } else {
        tally.secondWins += 1
        tally.secondPoints += state.cubeValue
    }
    if winner == opener { tally.openerWins += 1 }
}
