import Foundation

// MARK: - Scoring Helpers

/// Count how many lines a player can still win on a board
private func countOpenLines(_ cells: [Cell], _ player: Player) -> Int {
    let opp = player.other
    var count = 0
    for line in lines {
        let (a, b, c) = (line[0], line[1], line[2])
        if cells[a] != opp && cells[b] != opp && cells[c] != opp {
            count += 1
        }
    }
    return count
}

/// Count pieces in a line for a player
private func countInLine(_ cells: [Cell], _ line: [Int], _ player: Player) -> Int {
    line.filter { cells[$0] == player }.count
}

// MARK: - Move Scoring

/// Score a potential move using heuristics (exported for golden tests)
public func scoreMove(_ state: GameState, _ move: Move) -> Double {
    let bi = move.bi
    let ci = move.ci
    let boards = state.boards
    let local = state.local
    let turn = state.turn
    let opp = turn.other
    var score: Double = 0

    // Simulate placing the piece
    var newBoard = boards[bi]
    newBoard[ci] = turn

    // 1. WIN THE GAME (+1000)
    var localAfter = local
    if evalWinner9(newBoard) == turn {
        localAfter[bi] = .player(turn)
        if case .player(turn) = computeBigResult(localAfter) {
            return 1000  // Immediate win - take it!
        }
    }

    // 2. WIN A LOCAL BOARD (+100)
    if evalWinner9(newBoard) == turn {
        score += 100

        // Bonus if this board is on a big-board winning line
        let bigCells: [Cell] = localAfter.map { result in
            if case .player(let p) = result { return p }
            return nil
        }
        for line in lines {
            let myCount = countInLine(bigCells, line, turn)
            if myCount == 2 && line.contains(bi) {
                score += 50  // Getting 2-in-a-row on big board
            }
        }
    }

    // 3. BLOCK OPPONENT FROM WINNING LOCAL BOARD (+90)
    var oppBoard = boards[bi]
    oppBoard[ci] = opp
    if evalWinner9(oppBoard) == opp {
        score += 90
    }

    // 4. BLOCK OPPONENT FROM WINNING THE GAME (+500)
    var oppLocalAfter = local
    if evalWinner9(oppBoard) == opp {
        oppLocalAfter[bi] = .player(opp)
        if case .player(opp) = computeBigResult(oppLocalAfter) {
            score += 500
        }
    }

    // 5. CREATE TWO-IN-A-ROW on local board (+15)
    for line in lines {
        guard line.contains(ci) else { continue }
        let before = countInLine(boards[bi], line, turn)
        let after = countInLine(newBoard, line, turn)
        let oppInLine = countInLine(boards[bi], line, opp)
        if before == 1 && after == 2 && oppInLine == 0 {
            score += 15
        }
    }

    // 6. BLOCK OPPONENT TWO-IN-A-ROW (+12)
    for line in lines {
        guard line.contains(ci) else { continue }
        let oppCount = countInLine(boards[bi], line, opp)
        let myCount = countInLine(boards[bi], line, turn)
        if oppCount == 2 && myCount == 0 {
            score += 12
        }
    }

    // 7. POSITIONAL: center (+6), corners (+3)
    if ci == 4 {
        score += 6
    } else if [0, 2, 6, 8].contains(ci) {
        score += 3
    }

    // 8. WHERE DOES THIS SEND THE OPPONENT?
    let targetBoard = ci
    if local[targetBoard] != .undecided {
        // Sending to decided board = opponent gets free choice (bad)
        score -= 20
    } else {
        let targetCells = boards[targetBoard]
        // Penalty for sending them where they can win a board
        for line in lines {
            let oppCount = countInLine(targetCells, line, opp)
            let myCount = countInLine(targetCells, line, turn)
            if oppCount == 2 && myCount == 0 {
                score -= 25
            }
        }
        // Bonus for sending to a board where we threaten
        for line in lines {
            let myCount = countInLine(targetCells, line, turn)
            let oppCount = countInLine(targetCells, line, opp)
            if myCount == 2 && oppCount == 0 {
                score += 8  // They must block us
            }
        }
    }

    // 9. Prefer boards with more open lines for us
    score += Double(countOpenLines(newBoard, turn)) * 0.5

    return score
}

// MARK: - Move Selection

/// Scored move for internal sorting
private struct ScoredMove {
    let move: Move
    let score: Double
}

/// How many moves ahead hard looks, counting its own. Keep in step with ai.ts.
private let hardDepth = 4

/// Hard picks at random among moves this close to its best, so games vary
private let hardMargin = 3

/// Pick a move for the current player: easy and medium score one move at a time,
/// hard looks ahead
public func pickMove(_ state: GameState, difficulty: Difficulty = .medium) -> Move? {
    var rng = SystemRandomNumberGenerator()
    return pickMove(state, difficulty: difficulty, using: &rng)
}

/// `pickMove` with the caller's random source, so a seeded game can be replayed
public func pickMove<R: RandomNumberGenerator>(
    _ state: GameState, difficulty: Difficulty = .medium, using rng: inout R
) -> Move? {
    let moves = legalMoves(state)
    if moves.isEmpty { return nil }

    // Easy: 15% chance of random move (blunder)
    if difficulty == .easy && Double.random(in: 0..<1, using: &rng) < 0.15 {
        return moves.randomElement(using: &rng)
    }

    // Hard: look ahead, then pick among the moves that come out near-equal
    if difficulty == .hard {
        let scored = lookaheadScores(state, depth: hardDepth, margin: hardMargin)
        let best = scored.map(\.score).max() ?? 0
        return scored.filter { $0.score >= best - hardMargin }.randomElement(using: &rng)?.move
    }

    // Score all moves
    var scored = moves.map { ScoredMove(move: $0, score: scoreMove(state, $0)) }

    // Sort descending by score
    scored.sort { $0.score > $1.score }

    let best = scored[0].score

    // Select based on difficulty
    let threshold: Double
    switch difficulty {
    case .easy:
        threshold = 50  // Wide range - picks from many moves
    case .medium, .hard:  // Hard has already returned
        threshold = 10  // Balanced play
    }

    let top = scored.filter { $0.score >= best - threshold }
    return top.randomElement(using: &rng)?.move
}

// MARK: - Position Evaluation

/// Evaluate position strength for a player (-100 to +100)
private func evaluatePosition(_ state: GameState, _ player: Player) -> Double {
    let opp = player.other
    var score: Double = 0

    // Count local board wins
    var myBoards = 0
    var oppBoards = 0
    for result in state.local {
        if case .player(player) = result { myBoards += 1 }
        else if case .player(opp) = result { oppBoards += 1 }
    }
    score += Double(myBoards - oppBoards) * 20

    // Count big-board threats (2-in-a-row)
    let bigCells: [Cell] = state.local.map { result in
        if case .player(let p) = result { return p }
        return nil
    }
    for line in lines {
        let myCount = countInLine(bigCells, line, player)
        let oppCount = countInLine(bigCells, line, opp)
        if myCount == 2 && oppCount == 0 { score += 15 }
        if oppCount == 2 && myCount == 0 { score -= 15 }
    }

    // Clamp to -100 to +100
    return max(-100, min(100, score))
}

// MARK: - Doubling Cube AI

/// Should AI offer a double?
public func shouldDouble(_ state: GameState) -> Bool {
    var rng = SystemRandomNumberGenerator()
    return shouldDouble(state, using: &rng)
}

/// `shouldDouble` with the caller's random source, so a seeded game can be replayed
public func shouldDouble<R: RandomNumberGenerator>(_ state: GameState, using rng: inout R) -> Bool {
    guard canDouble(state) else { return false }

    let positionScore = evaluatePosition(state, state.turn)

    // Double when ahead - threshold scales with cube value (more cautious at higher stakes)
    let threshold = 15.0 + Double(state.cubeValue) * 3.0
    return positionScore > threshold && Double.random(in: 0..<1, using: &rng) > 0.2
}

/// Should AI accept a double?
public func shouldAcceptDouble(_ state: GameState) -> Bool {
    guard let doubler = state.pendingDouble else { return true }

    let responder = doubler.other
    let positionScore = evaluatePosition(state, responder)

    // Accept unless clearly losing (score < -40)
    // At higher cube values, be slightly more conservative
    let threshold = -40.0 + Double(state.cubeValue)
    return positionScore > threshold
}

// MARK: - AI Commentary

private let goodMoveComments = [
    "Nice move!",
    "Well played.",
    "I see what you did there.",
    "Clever!",
    "Good choice.",
    "Solid move.",
    "I would've done the same.",
    "Strong play!",
]

private let greatMoveComments = [
    "Excellent move!",
    "Impressive!",
    "I didn't see that coming!",
    "Wow, nice one!",
    "That's a strong play.",
    "You're making this tough.",
]

let badMoveComments = [
    "Interesting choice...",
    "Hmm, are you sure?",
    "Bold strategy.",
    "That's... unexpected.",
    "I wouldn't have done that.",
    "Okay then!",
    "If you say so...",
]

let blunderComments = [
    "Oh no...",
    "That might be a mistake.",
    "Are you feeling okay?",
    "I'll take it!",
    "Thanks for that!",
    "You sure about that?",
]

private let localWinComments = [
    "Nice, you got that board!",
    "Well done on that one.",
    "One for you.",
    "You claimed that board.",
]

private let blockComments = [
    "Good block!",
    "You saw that coming.",
    "Nice defensive play.",
    "Denied!",
]

private let aiWinningComments = [
    "I'm feeling good about this.",
    "Things are going my way.",
    "I like my position here.",
]

private let aiLosingComments = [
    "You're playing well!",
    "I'm in trouble here.",
    "Okay, you've got the edge.",
]

/// For moves that are neither good nor bad, so these must not judge the move
let banterComments = [
    "So many toes, so little time.",
    "I'm keeping my toes crossed.",
    "This little piggy played tic-tac-toe.",
    "Nine boards. Who thought of this?",
    "I'd stretch, but I have no legs.",
    "Beep boop. Just kidding.",
    "Don't mind me, just counting toes.",
    "I could do this all day. Literally.",
    "No peeking at my circuits.",
    "Is it warm in here, or is it my CPU?",
]

/// How often the AI remarks on a move that didn't win a local board.
private let commentChance = 0.7

enum MoveRating: String, Codable {
    case great    // Near-best, when at least half of the legal moves were clearly worse
    case good
    case fine     // Neither good nor bad, or the only legal move
    case bad
    case blunder
    case throwsGame  // Allows a forced loss that another move avoids
    case winning  // Forces a win
    case losing   // Every move loses
}

/// How far below the best move, in lookahead points, a move may fall. Keep in step with ai.ts.
private let goodLoss = 10
private let badLoss = 50
private let blunderLoss = 100  // About what a board is worth

/// Judge a move by looking as far ahead as hard does, so remarks agree with how it plays
func rateMove(_ state: GameState, _ move: Move) -> MoveRating {
    let scored = lookaheadScores(state, depth: hardDepth)
    guard let score = scored.first(where: { $0.move == move })?.score,
          let best = scored.map(\.score).max() else { return .fine }  // Not a legal move

    if best < -forcedScore { return .losing }
    if score > forcedScore { return .winning }
    if score < -forcedScore { return .throwsGame }
    if best > forcedScore { return .bad }  // Misses a forced win

    let loss = best - score
    if loss >= blunderLoss { return .blunder }
    if loss >= badLoss { return .bad }
    if loss > goodLoss || scored.count == 1 { return .fine }
    let clearlyWorse = scored.filter { best - $0.score >= badLoss }.count
    return loss <= hardMargin && clearlyWorse * 2 >= scored.count ? .great : .good
}

/// Generate AI commentary on the player's move
public func generateCommentary(
    stateBefore: GameState,
    stateAfter: GameState,
    move: Move
) -> String? {
    let player = stateBefore.turn
    let wonLocalBoard = stateBefore.local[move.bi] == .undecided &&
        stateAfter.local[move.bi] == .player(player)

    // Stay quiet now and then, to avoid being annoying, but never about a won board
    if !wonLocalBoard && Double.random(in: 0..<1) > commentChance { return nil }

    let rating = rateMove(stateBefore, move)

    // Nothing kind to say about throwing the game away, not even for a won board
    if rating == .throwsGame { return blunderComments.randomElement() }
    if wonLocalBoard { return localWinComments.randomElement() }

    if rating == .blunder { return blunderComments.randomElement() }
    if rating == .bad { return badMoveComments.randomElement() }

    // Did the player stop the AI from winning this board?
    let aiPlayer = player.other
    var boardCopy = stateBefore.boards[move.bi]
    boardCopy[move.ci] = aiPlayer
    if evalWinner9(boardCopy) == aiPlayer && Double.random(in: 0..<1) > 0.5 {
        return blockComments.randomElement()
    }

    switch rating {
    case .winning: return aiLosingComments.randomElement()
    case .losing: return aiWinningComments.randomElement()
    case .great: return greatMoveComments.randomElement()
    case .good: return goodMoveComments.randomElement()
    case .fine: return banterComments.randomElement()
    case .bad, .blunder, .throwsGame: return nil  // Already returned above
    }
}
