import OneGateFixtures
import Testing

@testable import OneGate

/// A message told twice has the same work done twice, so it is sent again where the program that tells says that nothing
/// was sent, or did not start, and there alone. Where it gave no status, as a signal or its bound ended it, the session may
/// have the message.
@Test(
  arguments: [
    ("exit 0", "taken"),
    ("echo 'two are open'; exit 3", "not sent: ended with exit status 3: two are open"),
    (
      "echo 'no answer yet: see the inbox'; exit 75",
      "not known: ended with exit status 75: no answer yet: see the inbox"
    ),
    ("echo 'broken pipe'; exit 255", "not known: ended with exit status 255: broken pipe"),
    ("echo 'on its way'; kill -9 $$", "not known: ended with signal 9 (SIGKILL): on its way"),
  ])
func aMessageCountsAsNotSentOnlyWhereNothingWasSent(program: String, known: String) throws {
  #expect(said(ToldASession(by: ["sh", "-c", program], stoppingAfter: .seconds(600))) == known)
}

/// The bound is over at once, before or after the shell has run its first line.
@Test func aMessageWhoseProgramIsEndedByItsBoundMayHaveBeenSent() {
  let told = said(ToldASession(by: ["sh", "-c", "exec sleep 900"], stoppingAfter: .seconds(1)))
  #expect(
    told.hasPrefix("not known: ended with \(End.pastItsBound(of: 1).whatHappened)"), "\(told)")
}

@Test func aMessageWhoseProgramDidNotStartIsNotSent() {
  let told = said(ToldASession(by: ["/none/tell"], stoppingAfter: .seconds(600)))
  #expect(told.hasPrefix("not sent: "), "\(told)")
}

private func said(_ told: ToldASession) -> String {
  switch told {
  case .taken: "taken"
  case .notSent(let why): "not sent: \(why.replacing("sh ended", with: "ended"))"
  case .notKnown(let why): "not known: \(why.replacing("sh ended", with: "ended"))"
  }
}
