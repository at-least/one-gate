import Foundation
import Synchronization

/// A question for a permission that macOS has put on the Mac's screen and that nobody has answered. One held Apple's
/// CoreSimulatorService for six hours, in calls to the simulators' folder on another volume: it answered again within
/// seconds of the answer on the screen, nothing started anew. macOS went on answering other programs meanwhile, so a
/// question that waits need not hold anything, and what is said of one says "may".
struct PermissionQuestion: Equatable {
  /// as the log writes the time
  let since: String
  /// the program's identifier, as `com.example.app`
  package let program: String
  /// macOS's name of the permission, as `kTCCServiceSystemPolicyRemovableVolumes`
  let permission: String
  /// the number of the tccd that asks, as one that ended took its question with it and wrote no result
  let asker: String
}

/// Those that `log show --style compact` has a prompt of and no result after it, by the same tccd: one runs for the system
/// and one for each user, each with numbers of its own for what it asks.
func permissionQuestionsWaiting(inLog log: String) -> [PermissionQuestion] {
  var waiting: [(id: Substring, question: PermissionQuestion)] = []
  for line in log.split(separator: "\n") {
    if let asked = line.firstMatch(
      of:
        /^(\S+ \S+)\s.*tccd\[(\d+):.*AUTHREQ_PROMPTING: msgID=([^,]+), service=([^,]+), subject=Sub:\{([^}]*)\}/
    ) {
      let question = PermissionQuestion(
        since: String(asked.1), program: String(asked.5), permission: String(asked.4),
        asker: String(asked.2))
      waiting.append((asked.3, question))
    } else if let answered = line.firstMatch(
      of: /tccd\[(\d+):.*AUTHREQ_RESULT: msgID=([^,]+),/)
    {
      waiting.removeAll { $0.question.asker == answered.1 && $0.id == answered.2 }
    }
  }
  return waiting.map(\.question)
}

/// The same since this Mac was started, as its log tells: some 20 seconds on one up for 17 days, as the log keeps less.
private func permissionQuestionsWaiting(atASignal: AtASignal) throws -> [PermissionQuestion] {
  let asked =
    "subsystem == \"com.apple.TCC\" AND (eventMessage BEGINSWITH \"AUTHREQ_PROMPTING\" "
    + "OR eventMessage BEGINSWITH \"AUTHREQ_RESULT\")"
  return permissionQuestionsWaiting(
    inLog: try askingTheMachine {
      try answer(
        ["log", "show", "--last", "boot", "--style", "compact", "--predicate", asked],
        stoppingAfter: .seconds(logBound), atASignal: atASignal)
    }
  ).filter { !isGone(process: $0.asker[...]) }
}

/// Less than another question is given (`secondsForAQuestion`): it is asked once a simctl hung, by a run that is refused
/// for that or cleans up after a signal, while the gates of other repositories wait for their turn on the simulators, and
/// without its answer the refusal says one cause less.
private let logBound = 60

/// What this process last found of the cause, and when: simctl hangs at each try of one deletion, for one cause.
// one-owner: outside-the-process: macOS's log, whose reading takes some 20 seconds: one thread reads it, and another that asks meanwhile waits for what that one found
private let causeFound = Mutex<(why: String, at: ContinuousClock.Instant)?>(nil)

/// Why simctl does not answer, as far as this Mac tells, and what to do: said of one that was stopped at its bound. The
/// log is read once in ten minutes, and that is said, as it is one more wait. The reading is the cleanup's where the simctl
/// that hung was, and the work's else: where a signal cut the work's off, the next simctl that hangs, the cleanup's, has
/// the log read again.
func whySimctlHangs(atASignal: AtASignal, say: (Line) -> Void) -> String {
  causeFound.withLock { found in
    if let found, found.at.duration(to: .now) < .seconds(600) { return found.why }
    say(
      .passed(
        "simulator: reads macOS's log for a question that waits on this Mac's screen, for at most \(logBound)s"
      ))
    let (why, isCutOff) = causeOfTheHang(atASignal: atASignal)
    if !isCutOff { found = (why, .now) }
    return why
  }
}

/// `isCutOff` says that a signal ended the work's reading of the log or kept it from its start, so that the log said
/// nothing.
private func causeOfTheHang(atASignal: AtASignal) -> (why: String, isCutOff: Bool) {
  let anew =
    "Apple's CoreSimulatorService may answer nobody any more: it starts anew once launchctl kickstart -k "
    + "user/$(id -u)/com.apple.CoreSimulator.CoreSimulatorService ended it, which ends every running simulator too"
  let waiting: [PermissionQuestion]
  do { waiting = try permissionQuestionsWaiting(atASignal: atASignal) } catch {
    let why =
      "\(anew); whether macOS waits for an answer on this Mac's screen, behind which that service may stand still, is not "
      + "known, as its log was not read: \(error)"
    // one that ended by itself or at its bound would end so again, also where that is not why its log was not read
    return (
      why,
      isCutOff: interruptingSignal != nil
        && howTheProgramEnded(whichGaveNoAnswerFor: error) == nil
    )
  }
  if waiting.isEmpty {
    return ("\(anew); macOS's log tells of no question that waits on this Mac's screen", false)
  }
  let questions = waiting.map {
    "since \($0.since) whether \($0.program) may have \($0.permission)"
  }
  let why =
    "macOS asks on this Mac's screen, \(questions.joined(separator: ", and ")), and its log tells of no answer: until "
    + "someone answers there, Apple's CoreSimulatorService may stand still behind it, where the simulators' folder is on "
    + "another volume. Where nothing is asked on the screen, or simctl hangs once it is answered, the cause is another: "
    + anew
  return (why, false)
}

/// Whether no process has the number `pid`, which is all that macOS's log tells of the one that asked. What a program made
/// names it by more (`MakerOfAThing`).
private func isGone(process pid: Substring?) -> Bool {
  guard let number = pid.flatMap({ pid_t($0) }) else { return false }
  return kill(number, 0) == -1 && errno == ESRCH
}
