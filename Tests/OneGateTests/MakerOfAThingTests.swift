import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// The system gives the number of a process that has ended to another, so what the one before made is a killed run's though
/// a process has its number.
@Test func aThingOfAProcessWhoseNumberAnotherHasNowIsLeft() throws {
  let own = try MakerOfAThing.thisProcess()
  #expect(try own.text.wholeMatch(of: Regex(shapeOfAMaker("\(getpid())"))) != nil, "\(own.text)")
  #expect(try MakerOfAThing(own.text[...])?.isGone() == false)
  #expect(MakerOfAThing(own.text[...]) == own)
  let before = "\(getpid())_1b00000000"
  #expect(isLeft("a folder", by: before[...]) { _ in })
}

/// The number of a maker that has ended may be another user's process now, as 1 is of root's: when that one started is known
/// all the same.
@Test func aThingWhoseMakersNumberAProcessOfAnotherUserHasNowIsLeft() throws {
  var said: [String] = []
  #expect(isLeft("a folder", by: "1_1b00000000") { said.append("\($0)") })
  #expect(said == [])
  let start = try #require(try MakerOfAThing.start(of: 1))
  #expect(!isLeft("a folder", by: "1_\(start)") { said.append("\($0)") })
  #expect(said == [])
}

#if canImport(Darwin)
  /// An earlier OneGate asked `proc_pidinfo`, and what it made is judged by the same words.
  @Test func theStartOfAProcessIsTheOneThatAnEarlierOneGateWrote() throws {
    for process in [getpid(), getppid()] {
      var told = proc_bsdinfo()
      let size = Int32(MemoryLayout<proc_bsdinfo>.size)
      try #require(unsafe proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &told, size) == size)
      let written = "\(told.pbi_start_tvsec)u\(told.pbi_start_tvusec)"
      #expect(try MakerOfAThing.start(of: process) == written)
    }
  }

  /// macOS lists a process that has ended for as long as the one that started it has not asked how. The test ends it, once it
  /// was seen to run.
  @Test func aThingOfAProcessThatHasEndedAndIsListedYetIsLeft() throws {
    var process = pid_t()
    var words: [UnsafeMutablePointer<CChar>?] = unsafe [strdup("sleep"), strdup("900"), nil]
    defer { for unsafe word in unsafe words { unsafe free(word) } }
    try #require(unsafe posix_spawn(&process, "/bin/sleep", nil, nil, &words, nil) == 0)
    defer {
      kill(process, SIGKILL)
      _ = waitpid(process, nil, 0)
    }
    let start = try #require(try MakerOfAThing.start(of: process))
    #expect(!isLeft("a folder", by: "\(process)_\(start)") { _ in })
    // not by SIGTERM, which a test's thread may have blocked, and so what it starts
    try #require(kill(process, SIGKILL) == 0)
    var ended = unsafe siginfo_t()
    try #require(unsafe waitid(P_PID, id_t(process), &ended, WEXITED | WNOWAIT) == 0)
    #expect(isLeft("a folder", by: "\(process)_\(start)") { _ in })
  }
#endif

/// What a OneGate made that wrote the number alone goes once no process has that, and what names no process never.
@Test func aThingThatNamesANumberAloneIsLeftOnceNoProcessHasIt() throws {
  #expect(!isLeft("a folder", by: "\(getpid())") { _ in })
  #expect(isLeft("a folder", by: "2147483000") { _ in })
  #expect(isLeft("a folder", by: "2147483000_1b00000000") { _ in })
  for of in [nil, "", "polish", "_1b00000000"] as [Substring?] {
    #expect(!isLeft("a folder", by: of) { _ in }, "\(of ?? "none")")
  }
}

/// MachineTests, which no run of the gate by itself holds, find by these shapes what a review of the program made.
@Test func whatAReviewMakesHasTheShapeThatTheTestsLookForItBy() throws {
  let number = "\(getpid())"
  let unit = "\(try unitOfAReview()).service"
  #expect(try unit.wholeMatch(of: Regex(shapeOfAReviewsUnit(by: number))) != nil, "\(unit)")
  let folder = try inFolder { home in
    try withAReviewsFolder(home: home, say: { _ in }) { ($0 as NSString).lastPathComponent }
  }
  #expect(
    try folder.wholeMatch(of: Regex(shapeOfAReviewsFolder(by: number))) != nil, "\(folder)")
}
