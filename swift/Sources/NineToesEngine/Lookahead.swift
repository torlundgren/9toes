// Lookahead search for the hard level. Mirrors src/game/lookahead.ts: both use
// whole numbers and a fixed depth, so they give every move the same score, and
// the shared `hard-lookahead` fixture checks that they do.

/// Cell masks of the 8 winning lines (bit n = cell n)
private let lineMasks: [Int] = lines.map { $0.reduce(0) { $0 | 1 << $1 } }

/// For every 9-bit cell mask, whether it contains a winning line
private let hasLine: [Bool] = (0..<512).map { mask in lineMasks.contains { mask & $0 == $0 } }

private let fullMask = 511

/// A won game scores this, less `plyCost` per move it takes to get there, so the
/// search prefers quick wins and slow losses. Far above any `evaluate` result.
private let winScore = 1_000_000
private let plyCost = 1_000

/// A score beyond this, either way, means a forced win or loss
let forcedScore = 900_000

/// The position as bit masks. "mine" is the side to move, "theirs" the opponent.
private struct SearchPosition {
    var mine: [Int]
    var theirs: [Int]
    var myBoards = 0
    var theirBoards = 0
    var drawnBoards = 0
    /// Board the side to move must play in, or -1 for a free choice
    var nextBoard: Int

    init(_ state: GameState) {
        func mask(_ cells: [Cell], _ player: Player) -> Int {
            cells.indices.reduce(0) { cells[$1] == player ? $0 | 1 << $1 : $0 }
        }
        mine = state.boards.map { mask($0, state.turn) }
        theirs = state.boards.map { mask($0, state.turn.other) }
        nextBoard = state.nextBoard ?? -1
        for (bi, result) in state.local.enumerated() {
            switch result {
            case .player(state.turn): myBoards |= 1 << bi
            case .player: theirBoards |= 1 << bi
            case .draw: drawnBoards |= 1 << bi
            case .undecided: break
            }
        }
    }

    var decidedBoards: Int { myBoards | theirBoards | drawnBoards }

    /// Score after playing a move, for the side that plays it. The position is restored.
    mutating func score(bi: Int, ci: Int, depth: Int, ply: Int, alpha: Int, beta: Int) -> Int {
        let bit = 1 << ci
        let cells = mine[bi] | bit
        var won = myBoards
        var drawn = drawnBoards
        if hasLine[cells] {
            won |= 1 << bi
            if hasLine[won] { return winScore - ply * plyCost }
        } else if cells | theirs[bi] == fullMask {
            drawn |= 1 << bi
        }
        let decided = won | theirBoards | drawn
        if decided == fullMask { return 0 }

        let saved = (myBoards, theirBoards, drawnBoards, nextBoard)
        mine[bi] = cells
        swap(&mine, &theirs)
        (myBoards, theirBoards, drawnBoards) = (theirBoards, won, drawn)
        nextBoard = decided & bit != 0 ? -1 : ci
        let result = -search(depth: depth - 1, ply: ply + 1, alpha: -beta, beta: -alpha)
        swap(&mine, &theirs)
        mine[bi] = cells & ~bit
        (myBoards, theirBoards, drawnBoards, nextBoard) = saved
        return result
    }

    /// Best score the side to move can reach (negamax with alpha-beta pruning)
    private mutating func search(depth: Int, ply: Int, alpha: Int, beta: Int) -> Int {
        if depth == 0 { return evaluate() }
        var alpha = alpha
        var best = Int.min
        let decided = decidedBoards
        // Try moves that win a board first: good moves early prune more.
        for winsBoard in [true, false] {
            for bi in 0..<9 {
                if decided & (1 << bi) != 0 || (nextBoard >= 0 && nextBoard != bi) { continue }
                let taken = mine[bi] | theirs[bi]
                for ci in 0..<9 where taken & (1 << ci) == 0 {
                    if hasLine[mine[bi] | 1 << ci] != winsBoard { continue }
                    best = max(best, score(bi: bi, ci: ci, depth: depth, ply: ply, alpha: alpha, beta: beta))
                    alpha = max(alpha, best)
                    if alpha >= beta { return best }
                }
            }
        }
        return best
    }

    /// Judge a position where the search stops, for the side to move
    private func evaluate() -> Int {
        var total = 100 * (myBoards.nonzeroBitCount - theirBoards.nonzeroBitCount)
        total += lineValue(myBoards, theirBoards | drawnBoards, one: 20, two: 100)
        total -= lineValue(theirBoards, myBoards | drawnBoards, one: 20, two: 100)
        let decided = decidedBoards
        for bi in 0..<9 where decided & (1 << bi) == 0 {
            total += lineValue(mine[bi], theirs[bi], one: 2, two: 12)
            total -= lineValue(theirs[bi], mine[bi], one: 2, two: 12)
        }
        return total
    }
}

/// Value of the lines a side can still complete, by how many squares it has in each
private func lineValue(_ own: Int, _ blocked: Int, one: Int, two: Int) -> Int {
    var total = 0
    for line in lineMasks where line & blocked == 0 {
        switch (line & own).nonzeroBitCount {
        case 1: total += one
        case 2: total += two
        default: break
        }
    }
    return total
}

/// Score the legal moves by looking `depth` moves ahead, counting the move itself.
/// With `margin`, moves more than that far below the best may get a rougher score,
/// though never one within `margin` of it. Without, every score is exact.
func lookaheadScores(_ state: GameState, depth: Int, margin: Int? = nil) -> [(move: Move, score: Int)] {
    var position = SearchPosition(state)
    var best = -2 * winScore
    return legalMoves(state).map { move in
        let alpha = margin.map { max(-2 * winScore, best - $0 - 1) } ?? -2 * winScore
        let score = position.score(
            bi: move.bi, ci: move.ci, depth: depth, ply: 1, alpha: alpha, beta: 2 * winScore)
        best = max(best, score)
        return (move, score)
    }
}
