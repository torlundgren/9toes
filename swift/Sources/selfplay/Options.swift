import NineToesEngine

let usage = """
    Play the AI levels against each other and report who wins.

    usage: selfplay [<level> <level>] [--games N] [--seed N] [--cube]

      <level>    easy, medium or hard (default: every pairing)
      --games N  games per pairing (default 1000)
      --seed N   the same seed and options give the same games (default 1)
      --cube     play with the doubling cube (default off, as in the game)
    """

struct UsageError: Error, Equatable {
    let message: String
}

struct Options {
    var pairings: [(Difficulty, Difficulty)] = [(.hard, .medium), (.medium, .easy), (.hard, .easy)]
    var games = 1000
    var seed: UInt64 = 1
    var cube = false
    var help = false

    init(_ arguments: [String]) throws {
        var levels: [Difficulty] = []
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            switch argument {
            case "--help", "-h":
                help = true
            case "--cube":
                cube = true
            case "--games":
                guard let value = rest.popFirst().flatMap({ Int($0) }), value > 0 else {
                    throw UsageError(message: "--games needs a whole number above 0")
                }
                games = value
            case "--seed":
                guard let value = rest.popFirst().flatMap({ UInt64($0) }) else {
                    throw UsageError(message: "--seed needs a whole number, 0 or above")
                }
                seed = value
            default:
                guard let level = Difficulty(rawValue: argument) else {
                    throw UsageError(message: "unknown argument: \(argument)")
                }
                levels.append(level)
            }
        }
        if levels.count == 2 {
            pairings = [(levels[0], levels[1])]
        } else if !levels.isEmpty {
            throw UsageError(message: "name two levels, or none for every pairing")
        }
    }
}
