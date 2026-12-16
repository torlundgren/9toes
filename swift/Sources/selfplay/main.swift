import Foundation
import NineToesEngine

let options: Options
do {
    options = try Options(Array(CommandLine.arguments.dropFirst()))
} catch {
    let message = (error as? UsageError)?.message ?? "\(error)"
    FileHandle.standardError.write(Data("selfplay: \(message)\n\n\(usage)\n".utf8))
    exit(2)
}

if options.help {
    print(usage)
    exit(0)
}

print("\(options.games) games per pairing, seed \(options.seed), cube \(options.cube ? "on" : "off")")
for (first, second) in options.pairings {
    let tally = playPairing(first, second, games: options.games, cube: options.cube, seed: options.seed)
    var line = "\(first.rawValue) vs \(second.rawValue): \(tally.firstWins)-\(tally.secondWins)"
    line += ", draws \(tally.draws)"
    line += String(format: ", margin %+.1f", tally.margin)
    line += ", first mover won \(tally.openerWins)"
    if options.cube {
        line += ", points \(tally.firstPoints)-\(tally.secondPoints)"
        line += ", declined doubles \(tally.declinedDoubles)"
    }
    line += ", moves per game \(tally.moves / options.games)"
    print(line)
}
