# 9Toes

**Ultimate tic-tac-toe with a doubling cube.** Nine boards, recursive strategy, and
stakes borrowed from backgammon. Playable in the browser, with a Swift port of the engine
that the iOS app builds against.

Live site: [9toes.helmutgames.com](https://9toes.helmutgames.com/)

The **iOS app lives in `9toes-ios`**, not here. It consumes this repo's Swift engine as a
local package (`XCLocalSwiftPackageReference "../9toes/swift"`), so it expects `9toes` and
`9toes-ios` checked out as siblings. This repo holds the web app and both engine ports.

## The game

The board is a 3×3 grid of 3×3 boards. Win a small board to claim its square on the
big board.

The twist: **your move dictates your opponent's next board.** Play the centre cell of
any board and your opponent must play in the centre board. If that board is already
decided, they may play anywhere.

The web app offers two win conditions; the Swift engine, and so the iOS app, plays Classic
only:

| Variant | Win condition |
| --- | --- |
| **Classic** | Three claimed boards in a row on the big grid |
| **Tic-Tac-Ku** | First to claim any five of the nine boards |

### The doubling cube

Optional, off by default. Either player may offer to double the stakes before moving;
the opponent accepts (cube value doubles, opponent takes ownership and may redouble
later) or declines (conceding the current stake). The AI has its own
`shouldDouble` / `shouldAcceptDouble` heuristics. It matters most in match play —
first to 5, 7 or 11 points — where a well-timed double wins a match that straight game counting
would lose.

## Layout

```
src/
  game/          Engine — pure, UI-free, fully tested
    engine.ts      Types, rules, legal moves, win detection
    state.ts       Immutable move/cube transitions
    ai.ts          Move scoring, difficulty, cube decisions, commentary
    lookahead.ts   Search used by the hard level
    fixtures/      Shared golden fixtures (see Testing)
  components/    MiniBoard (decorative), DoublingCube
  pages/         Landing
  App.tsx        The playable game
swift/
  Sources/NineToesEngine/   Swift port of the same engine; consumed by 9toes-ios
  Sources/selfplay/         Command-line AI-vs-AI games (see AI self-play)
  Tests/                    Mirrors the TS golden tests; self-play tests
scripts/
  check-fixtures.mjs        Guards fixture parity across the two ports
.github/workflows/
  ci.yml                    Lint, types, tests, build, Swift engine
docs/
  MVP_BACKEND_SPEC.md        Multiplayer design (not yet built)
```

Routes: `/` landing · `/play` the game. `/privacy` and `/support` redirect to
[helmutgames.com](https://helmutgames.com/) (see `vercel.json`), which hosts the
privacy policy and support page for all Helmut Games titles.

Game state lives in `App.tsx`; theme, board skin, and lifetime stats persist to
`localStorage`. There is no backend — every game so far is local, against the AI or
pass-and-play.

## Develop

```sh
npm install
npm run dev          # Vite dev server
npm run build        # tsc -b && vite build
npm run lint
npm run typecheck
npm test             # vitest (watch); gated on check:fixtures
npm run test:coverage
npm run check:fixtures   # golden fixtures identical across both ports?
npm run sync:fixtures    # repair drift: src/game/fixtures -> swift/
```

Swift engine:

```sh
cd swift
swift test
swift build
```

## Testing

The engine carries the behavior worth protecting, so it gets the tests.

The interesting part is `src/game/fixtures/` — JSON fixtures describing a board state,
a move, and the expected outcome. Both test suites load the *same* fixtures, which is
what keeps the TypeScript and Swift engines behaviorally identical rather than merely
similar. They cover rule invariants (forced board, fall-through to free choice, win
detection), AI sanity (never miss an immediate win or block), and exact scoring
snapshots, including the hard level's lookahead scores for every legal move and how the
AI judges each one when it comments.

SwiftPM resources must live inside the test target, so the fixtures are physically
duplicated into `swift/Tests/NineToesEngineTests/Fixtures/`. `src/game/fixtures/` is
canonical — author fixtures there, next to `golden.test.ts`.

A drifted copy is the one failure this design is vulnerable to: the two engines could
diverge while both suites stay green, because each is asserting against different
expectations. So the copies are checked, not trusted. `npm test` and
`npm run test:coverage` refuse to run until they match:

```sh
npm run check:fixtures   # compare; non-zero exit on drift (runs automatically via pretest)
npm run sync:fixtures    # copy src/game/fixtures -> swift/, then re-run `swift test`
```

The check covers contents, files missing from the Swift copy, and orphans left behind in
it. `swift test` has no equivalent hook, so editing fixtures while working only in Swift
skips the local gate — CI runs the same check on every pull request, so drift is caught
before merge either way.

## AI levels

| Level | How it picks a move |
| --- | --- |
| Easy | Scores one move at a time, picks from a wide range of decent moves, and plays 15% of moves at random |
| Medium | Scores one move at a time and picks from the best few |
| Hard | Looks four moves ahead (its own, the reply, and so on) and picks among the near-equal best |

Hard's depth is `HARD_DEPTH` in `src/game/ai.ts` and `hardDepth` in
`swift/Sources/NineToesEngine/AI.swift`; change both together. A lower number makes it
easier to beat.

At every level, the AI's comments on your moves use the same lookahead (`rateMove`), so a
good move is never called a mistake. The depth affects those too.

## AI self-play

`selfplay` plays the AI levels against each other with no app or simulator, to check that
each level really is stronger than the one below it:

```sh
cd swift
swift run -c release selfplay                         # every pairing, 1,000 games each
swift run -c release selfplay hard medium --games 5000
swift run -c release selfplay --cube --seed 7         # doubling cube on, another seed
```

The same seed and options give the same games. The levels alternate moving first.
`margin` is the win difference in standard errors: under about 3, treat the two levels as
equal. It plays the Swift engine's classic rules only; `src/game/ai.ts` has its own copy
of the AI, so change both together.

## CI

`.github/workflows/ci.yml` runs on every pull request and every push to `main`:

| Job | Runs |
| --- | --- |
| **Web** | `check:fixtures`, `lint`, `typecheck`, `test:coverage` (thresholds enforced), `build` |
| **Swift engine** | `swift test` in a `swift:6.1` container |

Both jobs run on `ubuntu-latest`. The Swift package builds only the engine, which imports
nothing but Foundation, so its tests need no Apple frameworks — verified on
`aarch64-unknown-linux-gnu`. Keeping them on Linux avoids the
10× macOS runner billing multiplier, and this repo is public, so the self-hosted Mac mini
is off-limits: fork pull requests would execute arbitrary code on it.

A side benefit worth preserving: because CI compiles the engine on Linux, an accidental
`import UIKit` or other Apple-only dependency fails the build. That keeps the engine
portable for the server-side move validation in `docs/MVP_BACKEND_SPEC.md`.

What CI here does **not** cover is the iOS app itself. `9toes-ios` has its own CI, which
builds and tests the app against this repo's `main`, but only when something is pushed
there. So an engine change made here that breaks the app surfaces on the next `9toes-ios`
run, not on the pull request that caused it.

## Status

Single-player and pass-and-play are complete: AI with three difficulties, undo, replay,
match play, lifetime stats, light/dark themes, four board skins (basic, wood, metallic,
paper), and the doubling cube.

Multiplayer is **specified but unbuilt** — see `docs/MVP_BACKEND_SPEC.md` for the
server-authoritative async design (Postgres schema, Elo ratings, invites and
matchmaking, Sign in with Apple).
