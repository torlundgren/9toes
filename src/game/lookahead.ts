// Lookahead search for the hard level. Mirrors swift/Sources/NineToesEngine/Lookahead.swift:
// both use whole numbers and a fixed depth, so they give every move the same score, and
// the shared `hard-lookahead` fixture checks that they do. Tic-Tac-Ku is web only.

import { LINES, legalMoves, other, type Cell, type GameState, type Move, type Player, type Variant } from "./engine";

/** Cell masks of the 8 winning lines (bit n = cell n) */
const LINE_MASKS = LINES.map((line) => line.reduce((mask, cell) => mask | (1 << cell), 0));

/** For every 9-bit cell mask, whether it contains a winning line */
const HAS_LINE = Array.from({ length: 512 }, (_, mask) => LINE_MASKS.some((line) => (mask & line) === line));

/** For every 9-bit cell mask, how many cells are set */
const COUNT = Array.from({ length: 512 }, (_, mask) => {
  let count = 0;
  for (let rest = mask; rest; rest &= rest - 1) count++;
  return count;
});

const FULL_MASK = 511;

/**
 * A won game scores this, less PLY_COST per move it takes to get there, so the
 * search prefers quick wins and slow losses. Far above any evaluate() result.
 */
const WIN_SCORE = 1_000_000;
const PLY_COST = 1_000;

/** A score beyond this, either way, means a forced win or loss */
export const FORCED_SCORE = 900_000;

/** The position as bit masks. "mine" is the side to move, "theirs" the opponent. */
interface SearchPosition {
  mine: number[];
  theirs: number[];
  myBoards: number;
  theirBoards: number;
  drawnBoards: number;
  /** Board the side to move must play in, or -1 for a free choice */
  nextBoard: number;
  variant: Variant;
}

function toPosition(state: GameState, variant: Variant): SearchPosition {
  const mask = (cells: readonly unknown[], value: Player | "D") =>
    cells.reduce<number>((bits, cell, i) => (cell === value ? bits | (1 << i) : bits), 0);
  const me = state.turn;
  const opp = other(me);
  return {
    mine: state.boards.map((cells: Cell[]) => mask(cells, me)),
    theirs: state.boards.map((cells: Cell[]) => mask(cells, opp)),
    myBoards: mask(state.local, me),
    theirBoards: mask(state.local, opp),
    drawnBoards: mask(state.local, "D"),
    nextBoard: state.nextBoard ?? -1,
    variant,
  };
}

/** Score after playing a move, for the side that plays it. The position is restored. */
function scoreAfter(
  p: SearchPosition, bi: number, ci: number, depth: number, ply: number, alpha: number, beta: number,
): number {
  const { mine, theirs, myBoards, theirBoards, drawnBoards, nextBoard } = p;
  const bit = 1 << ci;
  const cells = mine[bi] | bit;
  let won = myBoards;
  let drawn = drawnBoards;
  if (HAS_LINE[cells]) {
    won |= 1 << bi;
    if (p.variant === "tictacku" ? COUNT[won] >= 5 : HAS_LINE[won]) return WIN_SCORE - ply * PLY_COST;
  } else if ((cells | theirs[bi]) === FULL_MASK) {
    drawn |= 1 << bi;
  }
  const decided = won | theirBoards | drawn;
  if (decided === FULL_MASK) return 0;
  if (p.variant === "tictacku") {
    const open = 9 - COUNT[decided];
    if (COUNT[won] + open < 5 && COUNT[theirBoards] + open < 5) return 0; // Neither side can reach 5
  }

  mine[bi] = cells;
  p.mine = theirs;
  p.theirs = mine;
  p.myBoards = theirBoards;
  p.theirBoards = won;
  p.drawnBoards = drawn;
  p.nextBoard = decided & bit ? -1 : ci;
  const result = -search(p, depth - 1, ply + 1, -beta, -alpha);
  mine[bi] = cells & ~bit;
  p.mine = mine;
  p.theirs = theirs;
  p.myBoards = myBoards;
  p.theirBoards = theirBoards;
  p.drawnBoards = drawnBoards;
  p.nextBoard = nextBoard;
  return result;
}

/** Best score the side to move can reach (negamax with alpha-beta pruning) */
function search(p: SearchPosition, depth: number, ply: number, alpha: number, beta: number): number {
  if (depth === 0) return evaluate(p);
  let best = -Infinity;
  const decided = p.myBoards | p.theirBoards | p.drawnBoards;
  // Try moves that win a board first: good moves early prune more.
  for (const winsBoard of [true, false]) {
    for (let bi = 0; bi < 9; bi++) {
      if (decided & (1 << bi) || (p.nextBoard >= 0 && p.nextBoard !== bi)) continue;
      const taken = p.mine[bi] | p.theirs[bi];
      for (let ci = 0; ci < 9; ci++) {
        if (taken & (1 << ci) || HAS_LINE[p.mine[bi] | (1 << ci)] !== winsBoard) continue;
        best = Math.max(best, scoreAfter(p, bi, ci, depth, ply, alpha, beta));
        alpha = Math.max(alpha, best);
        if (alpha >= beta) return best;
      }
    }
  }
  return best;
}

/** Judge a position where the search stops, for the side to move */
function evaluate(p: SearchPosition): number {
  const { mine, theirs, myBoards, theirBoards, drawnBoards } = p;
  let total = 100 * (COUNT[myBoards] - COUNT[theirBoards]);
  if (p.variant === "classic") {
    total += lineValue(myBoards, theirBoards | drawnBoards, 20, 100);
    total -= lineValue(theirBoards, myBoards | drawnBoards, 20, 100);
  }
  const decided = myBoards | theirBoards | drawnBoards;
  for (let bi = 0; bi < 9; bi++) {
    if (decided & (1 << bi)) continue;
    total += lineValue(mine[bi], theirs[bi], 2, 12);
    total -= lineValue(theirs[bi], mine[bi], 2, 12);
  }
  return total;
}

/** Value of the lines a side can still complete, by how many squares it has in each */
function lineValue(own: number, blocked: number, one: number, two: number): number {
  let total = 0;
  for (const line of LINE_MASKS) {
    if (line & blocked) continue;
    const count = COUNT[line & own];
    if (count === 1) total += one;
    else if (count === 2) total += two;
  }
  return total;
}

/**
 * Score the legal moves by looking `depth` moves ahead, counting the move itself.
 * With `margin`, moves more than that far below the best may get a rougher score,
 * though never one within `margin` of it. Without, every score is exact.
 */
export function lookaheadScores(
  state: GameState, depth: number, variant: Variant = "classic", margin = Infinity,
): (Move & { score: number })[] {
  const position = toPosition(state, variant);
  let best = -2 * WIN_SCORE;
  return legalMoves(state).map((move) => {
    const alpha = Math.max(-2 * WIN_SCORE, best - margin - 1);
    const score = scoreAfter(position, move.bi, move.ci, depth, 1, alpha, 2 * WIN_SCORE);
    best = Math.max(best, score);
    return { ...move, score: score + 0 }; // + 0 turns a drawn -0 into 0
  });
}
