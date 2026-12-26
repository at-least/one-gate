import Foundation

/// The seconds that a program is given which is asked something of the machine, reads or looks at what is there and ends by
/// itself (`log show`, `pgrep`, `ps`, `sample`, `xcode-select`, xcresulttool for one test, a tool for its version), so that
/// the bound ends one alone that hangs. On a Mac of 15 processors at a load of 280 `ps`, `pgrep` and `xcode-select` took less
/// than 0.3 s each. `log show` is the slowest: some 20 s of a Mac's whole log at rest (`permissionQuestionsWaiting`), and
/// more than 60 s of one run's time in a whole gate at a load of 150, where each of 10 that want a processor gets a tenth
/// of one, which makes some 200 s of those 20. This is three times that.
let secondsForAQuestion = 600

/// How many processes and threads ran or wanted to, as the system counts them, and the processors they had.
struct LoadOfTheMachine {
  /// The mean of the last 5 minutes, which is of the time that a question was waited for and of no moment after it. Nil where
  /// the system does not tell.
  let mean: Double?
  let processors: Int

  static var now: LoadOfTheMachine {
    var means = [0.0, 0.0, 0.0]
    let told = unsafe getloadavg(&means, 3)
    return LoadOfTheMachine(
      mean: told >= 2 ? means[1] : nil, processors: ProcessInfo.processInfo.activeProcessorCount)
  }

  /// What it tells of a question that was ended at its bound: the end of a sentence.
  var saidOfNoAnswer: String {
    guard let mean else {
      return
        "whether this machine was too busy to tell is not known, as the system does not say its load"
    }
    // to a tenth, by no language of the user's
    let load =
      "its load over the last 5 minutes is \((mean * 10).rounded() / 10) on \(processors) processors"
    return mean > Double(processors)
      ? "this machine was too busy to tell, as \(load)"
      : "this machine was not too busy to tell, as \(load), so the program asked hangs"
  }
}

/// What stands behind the words on how a question to the machine ended: where it was ended at its bound what the machine's
/// load tells of that, and else nothing.
func saidOfTheLoad(where end: End?, load: @autoclosure () -> LoadOfTheMachine = .now) -> String {
  guard case .stoppedByThisProcess = end else { return "" }
  return "; \(load().saidOfNoAnswer)"
}

/// What `ask` answers, which asks a program something of the machine: its refusal says the machine's load where the program
/// was ended at its bound.
func askingTheMachine<Answer>(_ ask: () throws -> Answer) throws -> Answer {
  do { return try ask() } catch let refused as Refused {
    let load = saidOfTheLoad(where: refused.end)
    throw load.isEmpty ? refused : Refused("\(refused)\(load)", end: refused.end)
  }
}
