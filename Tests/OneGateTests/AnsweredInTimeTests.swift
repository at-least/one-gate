import OneGate
import OneGateFixtures
import Testing

/// A condition of a test holds back the whole run of the tests until it is answered, and macOS holds a program behind a
/// question on the screen, which nobody may see.
@Test func aConditionOfATestWhoseProgramGivesNoAnswerFailsAndNamesWhatMayHoldIt() {
  let failed = #expect(throws: Refused.self) {
    try answeredInTime(
      ["sh", "-c", "echo kite; exec sleep 900"], stoppingAfter: .seconds(5))
  }
  let said = failed.map { "\($0)" } ?? ""
  #expect(
    said.contains("sleep 900, which a test waits for, gave no answer: "), "\(said)")
  #expect(said.hasSuffix("; it printed:\nkite"), "\(said)")
  #if os(macOS)
    #expect(said.contains("macOS may ask on this Mac's screen"), "\(said)")
  #endif
}

/// One that ends by itself is answered, with a status of its own too.
@Test func aConditionOfATestIsToldHowItsProgramEnded() throws {
  let asked = try answeredInTime(["sh", "-c", "echo kite; exit 3"])
  #expect(asked.end == .exited(3))
  #expect(asked.log == "kite")
}
