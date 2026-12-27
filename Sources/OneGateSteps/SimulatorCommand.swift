import Foundation

package let simulatorWords =
  "<device> <newest|version> -- <program> <words, one holding \(udidWord)>"

/// `one-gate simulator "iPhone 17 Pro" newest -- make -C ios test SIM={udid}`: a program (npm, make, a script, a
/// run by hand) is given a simulator as a part's work is. Answers the program's status, or 128 and the number
/// of the signal that ended it, as a shell does. `usage` is its own, for the refusal of words that are not so. It stands
/// here, as the program a step runs may be this one.
package func runOnASimulator(
  _ words: [String], usage: String, say: (Line) -> Void
) throws -> Int32 {
  let (device, iOS, program) = try simulatorAsked(by: words, usage: usage)
  return try runOnASimulator(device, iOS: iOS, program, in: .ofThisMachine, say: say)
}

package func runOnASimulator(
  _ device: String, iOS: SimulatorIOS, _ program: [String], in places: SimulatorPlaces,
  clock: ClockOfBounds = { .now }, say: (Line) -> Void
) throws -> Int32 {
  // kept beside what is returned, as the deletion that follows may fail
  var ended: End?
  let end: End
  do {
    end = try withSimulator(device, iOS: iOS, in: places, say: say) { simulator in
      let words = program.map { $0.replacingOccurrences(of: udidWord, with: simulator.udid) }
      let end = try during("the program \(named(words))") {
        try endOfWatched(
          words,
          // by which xcodebuild writes each line as it has it, where it would hold them back from a file
          environment: simulator.environment.merging(["NSUnbufferedIO": "YES"]) { $1 },
          on: simulator.udid, turn: places.turn, clock: clock)
      }
      ended = end
      return end
    }
  } catch {
    try refuseIfInterrupted()
    guard let ended else { throw error }
    throw Refused("\(named(program)) had ended with \(ended.whatHappened) before this: \(error)")
  }
  switch end {
  case .exited(let status): return status
  case .signaled(let signal): return 128 + signal
  case .stoppedByThisProcess(let stop):
    throw Refused(
      "\(program.joined(separator: " ")) ended with \(stop.whatHappened): one-gate simulator gives "
        + "a program no longer, so split it, or end what it waited for")
  }
}

/// What the words ask for, every mistake in them refused before a simulator is made.
func simulatorAsked(by words: [String], usage: String) throws -> (
  device: String, iOS: SimulatorIOS, program: [String]
) {
  guard words.count > 3, words[2] == "--" else {
    let found = words.firstIndex(of: "--").map { at in
      at == 2
        ? "no program after --"
        : "-- after \(at) words (\(words[..<at].joined(separator: ", "))), not after two: quote a device's name that "
          + "has spaces"
    }
    throw Refused("\(found ?? "no -- among its words"): want \(usage)")
  }
  let iOS: SimulatorIOS
  if words[1] == "newest" {
    iOS = .newest
  } else if words[1].contains(/^\d+(?:\.\d+)*$/) {
    iOS = .version(words[1])
  } else {
    throw Refused(
      "one-gate simulator takes newest or a version (18, 27.2) after the device, not \(words[1]): want "
        + usage)
  }
  let program = Array(words.dropFirst(3))
  guard program.contains(where: { $0.contains(udidWord) }) else {
    throw Refused(
      "no word of \(program.joined(separator: " ")) holds \(udidWord), so it would run on another simulator than the "
        + "one made for it: write \(udidWord) where it takes the simulator's id")
  }
  if let why = startRefusal(program, environment: [:]) { throw Refused(why) }
  _ = try programOnPath(program[0])
  return (words[0], iOS, program)
}
