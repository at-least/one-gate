import Foundation
import OneGateFixtures
import ProcessRunner
import Testing

@testable import OneGateSteps

/// What a program left running in its group is ended before its caller is told of its end, so that it writes no more while what
/// the program wrote is read; the program's own end is told as it was.
@Test(arguments: [0, 3])
func whatAProgramLeftIsEndedBeforeItsEndIsTold(status: Int32) throws {
  try inFolder { folder in
    let late = "\(folder)/late"
    // longer than any wait of this test: it is gone by then only where it was ended
    let script = """
      (sleep 30; echo late > "$1/late") &
      echo $! > "$1/left"
      echo its answer
      exit \(status)
      """
    func left() throws -> Int32 {
      let text = try String(contentsOfFile: "\(folder)/left", encoding: .utf8)
      return try #require(Int32(text.trimmingCharacters(in: .newlines)))
    }
    var told: End?
    let (end, output, errors) = try attemptTellingItsEnd(
      ["sh", "-c", script, "sh", folder], stoppingAfter: .seconds(60), readingAtMost: 1 << 10,
      endingWhatItLeft: true
    ) { end in
      told = end
      let child = try left()
      #expect(kill(child, 0) != 0, "what it left runs as its end is told")
    }
    let child = try left()
    #expect(kill(child, 0) != 0, "what it left runs on")
    #expect(!FileManager.default.fileExists(atPath: late))
    #expect(told == .exited(status))
    #expect(end == .exited(status))
    #expect("\(output)\(errors)".trimmingCharacters(in: .newlines) == "its answer")
  }
}

/// One that runs past its bound is ended with what it started, and its end names the bound.
@Test func aProgramPastItsBoundIsEndedWithWhatItLeft() throws {
  let bound: Duration = .milliseconds(300)
  let (end, _, _) = try attemptTellingItsEnd(
    ["sh", "-c", "sleep 30 & sleep 30"], stoppingAfter: bound, readingAtMost: 1 << 10,
    endingWhatItLeft: true, ended: { _ in })
  #expect(end == .stoppedByThisProcess(Stop(after: bound, isKilled: false)))
}
