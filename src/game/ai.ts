import {
  canDouble,
  LINES,
  computeBigResult,
  evalWinner9,
  legalMoves,
  other,
  type Cell,
  type Difficulty,
  type GameState,
  type Move,
  type Player,
  type Variant,
} from "./engine";
import { FORCED_SCORE, lookaheadScores } from "./lookahead";

// ─────────────────────────────────────────────────────────────
// Scoring Helpers
// ─────────────────────────────────────────────────────────────

/** Count how many lines a player can still win on a board */
function countOpenLines(cells: Cell[], player: Player): number {
  const opp = other(player);
  let count = 0;
  for (const [a, b, c] of LINES) {
    if (cells[a] !== opp && cells[b] !== opp && cells[c] !== opp) {
      count++;
    }
  }
  return count;
}

/** Count pieces in a line for a player */
function countInLine(cells: Cell[], line: number[], player: Player): number {
  return line.filter((i) => cells[i] === player).length;
}

/** Score a potential move using heuristics (exported for golden tests) */
export function scoreMove(state: GameState, move: Move, variant: Variant = "classic"): number {
  const { bi, ci } = move;
  const { boards, local, turn } = state;
  const opp = other(turn);
  let score = 0;

  // Simulate placing the piece
  const newBoard = boards[bi].slice();
  newBoard[ci] = turn;

  // 1. WIN THE GAME (+1000)
  const localAfter = local.slice();
  if (evalWinner9(newBoard) === turn) {
    localAfter[bi] = turn;
    if (computeBigResult(localAfter, variant) === turn) {
      return 1000; // Immediate win - take it!
    }
  }

  // 2. WIN A LOCAL BOARD
  if (evalWinner9(newBoard) === turn) {
    // In Tic-Tac-Ku, winning boards is more valuable since you need 5
    score += variant === "tictacku" ? 120 : 100;

    // In classic mode, bonus if this board is on a big-board winning line
    if (variant === "classic") {
      const bigCells: Cell[] = localAfter.map((r) =>
        r === "X" || r === "O" ? r : null
      );
      for (const line of LINES) {
        const myCount = countInLine(bigCells, line, turn);
        if (myCount === 2 && line.includes(bi)) {
          score += 50; // Getting 2-in-a-row on big board
        }
      }
    }
  }

  // 3. BLOCK OPPONENT FROM WINNING LOCAL BOARD
  const oppBoard = boards[bi].slice();
  oppBoard[ci] = opp;
  if (evalWinner9(oppBoard) === opp) {
    // In Tic-Tac-Ku, blocking is more important
    score += variant === "tictacku" ? 110 : 90;
  }

  // 4. BLOCK OPPONENT FROM WINNING THE GAME (+500)
  const oppLocalAfter = local.slice();
  if (evalWinner9(oppBoard) === opp) {
    oppLocalAfter[bi] = opp;
    if (computeBigResult(oppLocalAfter, variant) === opp) {
      score += 500;
    }
  }

  // 5. CREATE TWO-IN-A-ROW on local board (+15)
  for (const line of LINES) {
    if (!line.includes(ci)) continue;
    const before = countInLine(boards[bi], line, turn);
    const after = countInLine(newBoard, line, turn);
    const oppInLine = countInLine(boards[bi], line, opp);
    if (before === 1 && after === 2 && oppInLine === 0) {
      score += 15;
    }
  }

  // 6. BLOCK OPPONENT TWO-IN-A-ROW (+12)
  for (const line of LINES) {
    if (!line.includes(ci)) continue;
    const oppCount = countInLine(boards[bi], line, opp);
    const myCount = countInLine(boards[bi], line, turn);
    if (oppCount === 2 && myCount === 0) {
      score += 12;
    }
  }

  // 7. POSITIONAL: center (+6), corners (+3)
  if (ci === 4) score += 6;
  else if ([0, 2, 6, 8].includes(ci)) score += 3;

  // 8. WHERE DOES THIS SEND THE OPPONENT?
  const targetBoard = ci;
  if (local[targetBoard] !== null) {
    // Sending to decided board = opponent gets free choice (bad)
    score -= 20;
  } else {
    const targetCells = boards[targetBoard];
    // Penalty for sending them where they can win a board
    for (const line of LINES) {
      const oppCount = countInLine(targetCells, line, opp);
      const myCount = countInLine(targetCells, line, turn);
      if (oppCount === 2 && myCount === 0) {
        score -= 25;
      }
    }
    // Bonus for sending to a board where we threaten
    for (const line of LINES) {
      const myCount = countInLine(targetCells, line, turn);
      const oppCount = countInLine(targetCells, line, opp);
      if (myCount === 2 && oppCount === 0) {
        score += 8; // They must block us
      }
    }
  }

  // 9. Prefer boards with more open lines for us
  score += countOpenLines(newBoard, turn) * 0.5;

  return score;
}

// ─────────────────────────────────────────────────────────────
// Public API
// ─────────────────────────────────────────────────────────────

/** How many moves ahead hard looks, counting its own. Keep in step with AI.swift. */
const HARD_DEPTH = 4;

/** Hard picks at random among moves this close to its best, so games vary */
const HARD_MARGIN = 3;

/**
 * Pick a move for the current player: easy and medium score one move at a time,
 * hard looks ahead
 */
export function pickMove(state: GameState, difficulty: Difficulty = "medium", variant: Variant = "classic"): Move | null {
  const moves = legalMoves(state);
  if (moves.length === 0) return null;

  // Easy: 15% chance of random move (blunder)
  if (difficulty === "easy" && Math.random() < 0.15) {
    return moves[Math.floor(Math.random() * moves.length)];
  }

  // Hard: look ahead, then pick among the moves that come out near-equal
  if (difficulty === "hard") {
    const scored = lookaheadScores(state, HARD_DEPTH, variant, HARD_MARGIN);
    const best = Math.max(...scored.map((m) => m.score));
    const top = scored.filter((m) => m.score >= best - HARD_MARGIN);
    return top[Math.floor(Math.random() * top.length)];
  }

  // Score all moves
  const scored = moves.map((m) => ({
    ...m,
    score: scoreMove(state, m, variant),
  }));

  // Sort descending by score
  scored.sort((a, b) => b.score - a.score);

  const best = scored[0].score;

  // Select based on difficulty
  let threshold: number;
  switch (difficulty) {
    case "easy":
      threshold = 50; // Wide range - picks from many moves
      break;
    case "medium":
    default:
      threshold = 10; // Current balanced play
  }

  const top = scored.filter((m) => m.score >= best - threshold);
  return top[Math.floor(Math.random() * top.length)];
}

// ─────────────────────────────────────────────────────────────
// Doubling Cube AI
// ─────────────────────────────────────────────────────────────

/** Evaluate position strength for a player (-100 to +100) */
function evaluatePosition(state: GameState, player: Player, variant: Variant = "classic"): number {
  const opp = other(player);
  let score = 0;

  // Count local board wins
  let myBoards = 0;
  let oppBoards = 0;
  for (const result of state.local) {
    if (result === player) myBoards++;
    else if (result === opp) oppBoards++;
  }
  // In Tic-Tac-Ku, each board win is worth more
  const boardValue = variant === "tictacku" ? 15 : 20;
  score += (myBoards - oppBoards) * boardValue;

  // In classic mode, count big-board threats (2-in-a-row)
  if (variant === "classic") {
    const bigCells: Cell[] = state.local.map((r) =>
      r === "X" || r === "O" ? r : null
    );
    for (const line of LINES) {
      const myCount = countInLine(bigCells, line, player);
      const oppCount = countInLine(bigCells, line, opp);
      if (myCount === 2 && oppCount === 0) score += 15;
      if (oppCount === 2 && myCount === 0) score -= 15;
    }
  } else {
    // Tic-Tac-Ku: bonus for being closer to 5
    if (myBoards >= 4) score += 25;
    if (oppBoards >= 4) score -= 25;
  }

  // Clamp to -100 to +100
  return Math.max(-100, Math.min(100, score));
}

/** Should AI offer a double? */
export function shouldDouble(state: GameState, variant: Variant = "classic"): boolean {
  if (!canDouble(state)) return false;

  const positionScore = evaluatePosition(state, state.turn, variant);

  // Double when ahead - threshold scales with cube value (more cautious at higher stakes)
  const threshold = 15 + state.cubeValue * 3;
  return positionScore > threshold && Math.random() > 0.2;
}

/** Should AI accept a double? */
export function shouldAcceptDouble(state: GameState, variant: Variant = "classic"): boolean {
  if (!state.pendingDouble) return true;

  const responder = other(state.pendingDouble);
  const positionScore = evaluatePosition(state, responder, variant);

  // Accept unless clearly losing (score < -40)
  // At higher cube values, be slightly more conservative
  const threshold = -40 + state.cubeValue;
  return positionScore > threshold;
}

// ─────────────────────────────────────────────────────────────
// AI Commentary
// ─────────────────────────────────────────────────────────────

const GOOD_MOVE_COMMENTS = [
  "Nice move!",
  "Well played.",
  "I see what you did there.",
  "Clever!",
  "Good choice.",
  "Solid move.",
  "I would've done the same.",
  "Strong play!",
];

const GREAT_MOVE_COMMENTS = [
  "Excellent move!",
  "Impressive!",
  "I didn't see that coming!",
  "Wow, nice one!",
  "That's a strong play.",
  "You're making this tough.",
];

export const BAD_MOVE_COMMENTS = [
  "Interesting choice...",
  "Hmm, are you sure?",
  "Bold strategy.",
  "That's... unexpected.",
  "I wouldn't have done that.",
  "Okay then!",
  "If you say so...",
];

export const BLUNDER_COMMENTS = [
  "Oh no...",
  "That might be a mistake.",
  "Are you feeling okay?",
  "I'll take it!",
  "Thanks for that!",
  "You sure about that?",
];

const LOCAL_WIN_COMMENTS = [
  "Nice, you got that board!",
  "Well done on that one.",
  "One for you.",
  "You claimed that board.",
];

const BLOCK_COMMENTS = [
  "Good block!",
  "You saw that coming.",
  "Nice defensive play.",
  "Denied!",
];

const AI_WINNING_COMMENTS = [
  "I'm feeling good about this.",
  "Things are going my way.",
  "I like my position here.",
];

const AI_LOSING_COMMENTS = [
  "You're playing well!",
  "I'm in trouble here.",
  "Okay, you've got the edge.",
];

/** For moves that are neither good nor bad, so these must not judge the move */
export const BANTER_COMMENTS = [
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
];

function pick<T>(arr: T[]): T {
  return arr[Math.floor(Math.random() * arr.length)];
}

/** How often the AI remarks on a move that didn't win a local board. */
const COMMENT_CHANCE = 0.7;

export type MoveRating =
  | "great"    // Near-best, when at least half of the legal moves were clearly worse
  | "good"
  | "fine"     // Neither good nor bad, or the only legal move
  | "bad"
  | "blunder"
  | "throwsGame" // Allows a forced loss that another move avoids
  | "winning"  // Forces a win
  | "losing";  // Every move loses

/** How far below the best move, in lookahead points, a move may fall. Keep in step with AI.swift. */
const GOOD_LOSS = 10;
const BAD_LOSS = 50;
const BLUNDER_LOSS = 100; // About what a board is worth

/** Judge a move by looking as far ahead as hard does, so remarks agree with how it plays */
export function rateMove(state: GameState, move: Move, variant: Variant = "classic"): MoveRating {
  const scored = lookaheadScores(state, HARD_DEPTH, variant);
  const score = scored.find((m) => m.bi === move.bi && m.ci === move.ci)?.score;
  if (score === undefined) return "fine"; // Not a legal move

  const best = Math.max(...scored.map((m) => m.score));
  if (best < -FORCED_SCORE) return "losing";
  if (score > FORCED_SCORE) return "winning";
  if (score < -FORCED_SCORE) return "throwsGame";
  if (best > FORCED_SCORE) return "bad"; // Misses a forced win

  const loss = best - score;
  if (loss >= BLUNDER_LOSS) return "blunder";
  if (loss >= BAD_LOSS) return "bad";
  if (loss > GOOD_LOSS || scored.length === 1) return "fine";
  const clearlyWorse = scored.filter((m) => best - m.score >= BAD_LOSS).length;
  return loss <= HARD_MARGIN && clearlyWorse * 2 >= scored.length ? "great" : "good";
}

/** Generate AI commentary on the player's move */
export function generateCommentary(
  stateBefore: GameState,
  stateAfter: GameState,
  move: Move,
  variant: Variant = "classic"
): string | null {
  const player = stateBefore.turn;
  const wonLocalBoard = stateBefore.local[move.bi] === null && stateAfter.local[move.bi] === player;

  // Stay quiet now and then, to avoid being annoying, but never about a won board
  if (!wonLocalBoard && Math.random() > COMMENT_CHANCE) return null;

  const rating = rateMove(stateBefore, move, variant);

  // Nothing kind to say about throwing the game away, not even for a won board
  if (rating === "throwsGame") return pick(BLUNDER_COMMENTS);
  if (wonLocalBoard) return pick(LOCAL_WIN_COMMENTS);

  if (rating === "blunder") return pick(BLUNDER_COMMENTS);
  if (rating === "bad") return pick(BAD_MOVE_COMMENTS);

  // Did the player stop the AI from winning this board?
  const aiPlayer = other(player);
  const boardCopy = stateBefore.boards[move.bi].slice();
  boardCopy[move.ci] = aiPlayer;
  if (evalWinner9(boardCopy) === aiPlayer && Math.random() > 0.5) return pick(BLOCK_COMMENTS);

  switch (rating) {
    case "winning": return pick(AI_LOSING_COMMENTS);
    case "losing": return pick(AI_WINNING_COMMENTS);
    case "great": return pick(GREAT_MOVE_COMMENTS);
    case "good": return pick(GOOD_MOVE_COMMENTS);
    case "fine": return pick(BANTER_COMMENTS);
  }
}
