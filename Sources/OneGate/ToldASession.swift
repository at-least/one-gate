import Foundation

/// The status with which a program that tells a session says that it sent nothing.
let nothingWasSent: Int32 = 3

/// What is known of a message once the program that tells a session ended: with 0 it says that the session has it, with
/// `nothingWasSent` that it sent nothing, and with any other status that it does not know, its words saying where to look.
/// A message that is told twice has the same work done twice, so it is told again where nothing was sent, and there alone.
enum ToldASession {
  /// The session has it.
  case taken
  /// Nothing was sent, or the program did not start.
  case notSent(why: String)
  /// The session may have it and may not.
  case notKnown(why: String)

  /// Runs the program `words`. One that began and gave no status, as a signal or its bound ended it, may have sent the
  /// message before, and so may one whose start was refused once it ran.
  init(by words: [String], stoppingAfter bound: Duration) {
    var hasBegun = false
    var end: End?
    var why: String
    do {
      why = try inFolder { scratch in
        let output = "\(scratch)/output"
        let program: Running
        do {
          program = try Running(words, output: .file(output), errors: .file(output))
        } catch let refused as Refused {
          hasBegun = refused.isOfAStartWhoseProgramRan
          throw refused
        }
        hasBegun = true
        let itsEnd = try program.wait(stoppingAfter: bound)
        end = itsEnd
        let said = try printed(by: words, to: output, whichEndedWith: itsEnd)
        return "\(words[0]) ended with \(itsEnd.whatHappened): \(OneGate.why(said))"
      }
    } catch { why = "\(error)" }
    self =
      switch end {
      case .exited(0): .taken
      case .exited(nothingWasSent): .notSent(why: why)
      default: hasBegun ? .notKnown(why: why) : .notSent(why: why)
      }
  }
}
