import { afterEach, describe, expect, it, vi } from "vitest";
import { pickMove } from "./ai";
import { initialState, legalMoves, type Difficulty, type Variant } from "./engine";
import { lookaheadScores } from "./lookahead";
import { applyMove } from "./state";

/** Small seeded generator (mulberry32), so the games below never change */
function seeded(seed: number): () => number {
  return () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Plays X against O and returns the result */
function play(x: Difficulty, o: Difficulty, variant: Variant) {
  let state = initialState();
  while (!state.result) {
    state = applyMove(state, pickMove(state, state.turn === "X" ? x : o, variant)!, variant);
  }
  return state.result;
}

describe("hard mode lookahead", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it.each<Variant>(["classic", "tictacku"])("beats medium at %s", (variant) => {
    vi.spyOn(Math, "random").mockImplementation(seeded(1));
    let hard = 0;
    let medium = 0;
    for (let game = 0; game < 20; game++) {
      const hardSide = game % 2 === 0 ? "X" : "O";
      const result = hardSide === "X" ? play("hard", "medium", variant) : play("medium", "hard", variant);
      if (result === hardSide) hard++;
      else if (result !== "D") medium++;
    }
    // More than 3 standard errors ahead
    expect((hard - medium) / Math.sqrt(hard + medium)).toBeGreaterThan(3);
  }, 30_000); // Coverage on a CI machine is many times slower than a plain run

  it.each<Variant>(["classic", "tictacku"])("finds the same best moves with and without a margin at %s", (variant) => {
    vi.spyOn(Math, "random").mockImplementation(seeded(2));
    let state = initialState();
    while (!state.result) {
      const exact = lookaheadScores(state, 3, variant);
      const best = Math.max(...exact.map((m) => m.score));
      const near = (scores: typeof exact) => scores.filter((m) => m.score >= best - 3);
      expect(near(lookaheadScores(state, 3, variant, 3))).toEqual(near(exact));
      const moves = legalMoves(state);
      state = applyMove(state, moves[Math.floor(Math.random() * moves.length)], variant);
    }
  });

  it("scores a win in five boards at Tic-Tac-Ku, where three in a row is not enough", () => {
    const state = {
      ...initialState(),
      local: ["X", "X", null, "O", "X", "O", "O", "X", null] as ReturnType<typeof initialState>["local"],
      nextBoard: 2,
    };
    state.boards[2] = ["X", "X", null, "O", "O", null, null, null, null];
    const winning = lookaheadScores(state, 1, "tictacku").find((m) => m.ci === 2)!;
    expect(winning.score).toBeGreaterThan(900_000);

    state.local = ["X", "X", null, "O", null, "O", "O", null, null];
    const notYet = lookaheadScores(state, 1, "tictacku").find((m) => m.ci === 2)!;
    expect(notYet.score).toBeLessThan(900_000);
  });
});
