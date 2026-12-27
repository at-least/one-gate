import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Of a holder that has no file beside the lock.
private func notSaid(_ path: String) -> String {
  "what holds it has not said who it is, as a OneGate from before these words never does: lsof \(path) names it"
}

/// Of a folder, beside which no file may stand.
private func nowhereSaid(_ path: String) -> String {
  "what holds it says nowhere who it is: lsof \(path) names it"
}

private let ofTheBound =
  "A bound that this run's caller set for it goes on meanwhile, this wait counted in it"

/// Where links lead, as a line says a lock's path.
private func real(_ path: String, whichIs made: () throws -> Void) throws -> String {
  try made()
  guard let real = unsafe realpath(path, nil) else { throw Refused("no \(path)") }
  defer { unsafe free(real) }
  return unsafe String(cString: real)
}

/// By which the tests that hold a lock of the machine's run on one that ran no gate yet, whose home has no folder of locks. What
/// is not held is an error at once: a test that went on would wait for a run that waits for nothing.
@Test func aLockThatATestTakesIsHeldInAHomeWithNoFolderOfLocksOrIsAnErrorAtOnce() throws {
  try inFolder { home in
    let path = "\(home)/\(locksFolderInHome)/kite.lock"
    let held = try takeTheLock(path)
    defer { close(held) }
    let again = #expect(throws: Refused.self) { _ = try takeTheLock(path) }
    let busy = systemsWords(of: EWOULDBLOCK)
    #expect(again?.description == "the test does not get the lock \(path): \(busy)")
    // a folder is no file to be written
    let unopened = #expect(throws: Refused.self) { _ = try takeTheLock(home) }
    let isAFolder = systemsWords(of: EISDIR)
    #expect(unopened?.description == "the test cannot open the lock \(home): \(isAFolder)")
  }
}

/// The other lets go once it has been said a second time that this one still waits.
@Test func whatWaitsForAFileSaysSoEachWhileAndThatItHasIt() throws {
  try inFolder { folder in
    // its name has the form of a wait too, as a folder's random name may, and is said as it is
    let path = try real("\(folder)/9s", whichIs: { try write(["9s": ""], in: folder) })
    let other = try takeTheLock(path)
    defer { close(other) }
    var said: [String] = []
    var openForTheWork = 0
    let answer = try whileHolding(path, what: "the kite", sayingEach: .milliseconds(1)) { line in
      if case .passed(let text) = line { said.append(text) }
      if said.count == 3 { flock(other, LOCK_UN) }
    } _: {
      said.append("worked")
      openForTheWork = try descriptorsOfThisProcess(onTheFileOf: other)
      return flock(other, LOCK_EX | LOCK_NB)
    }
    #expect(answer != 0, "the file was not held for the work")
    #expect(
      said.map { $0.replacing(/\ [0-9]+s\ /, with: " 0s ") } == [
        "one-gate: waiting for the kite (\(path)): \(notSaid(path)). \(ofTheBound)",
        "one-gate: still waiting, for 0s now, for the kite: \(notSaid(path))",
        "one-gate: still waiting, for 0s now, for the kite: \(notSaid(path))",
        "one-gate: waited 0s for the kite, and holds it now", "worked",
      ])
    // whether another could take it now is not asked, as a program that another test starts has the file held too until
    // it runs
    #expect(openForTheWork == 2, "this one's and the test's own")
    #expect(try descriptorsOfThisProcess(onTheFileOf: other) == 1, "the test's own alone")
  }
}

/// Whatever the wait is for, it says how long it waited, for what, and who holds that, and the work is not begun.
@Test func aWaitThatHasAnEndIsRefusedOnceThatIsPast() throws {
  try inFolder { folder in
    let path = try real("\(folder)/a.lock", whichIs: { try write(["a.lock": ""], in: folder) })
    let other = try takeTheLock(path)
    defer { close(other) }
    let refused = #expect(throws: Refused.self) {
      try whileHolding(
        path, what: "the kite", until: .now + .milliseconds(200), say: { _ in }
      ) { Issue.record("the work began") }
    }
    let said = refused?.description.replacing(#/ [0-9]+s /#, with: " 0s ")
    #expect(
      said
        == "waited 0s for the kite (\(path)), which is all the time that this wait has: \(notSaid(path))"
    )
    // one that is free is taken, however late it is
    flock(other, LOCK_UN)
    #expect(try whileHolding(path, what: "the kite", until: .now, say: { _ in }) { true })
  }
}

/// Another run that looks for what a killed one left holds the folder alone for that time, which a clone with many folders
/// makes long.
@Test func whatWaitsForTheFolderThatFormatWritesInSaysSo() throws {
  try inFolder { temporary in
    // its name has the form of a wait, as a folder's random name may, and is said as it is
    let folder = "\(temporary)/9s"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
    let other = unsafe open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    defer { close(other) }
    #expect(flock(other, LOCK_EX | LOCK_NB) == 0)
    var said: [String] = []
    try whileWriting(in: folder, sayingEach: .milliseconds(1)) { line in
      if case .passed(let text) = line { said.append(text) }
      if said.count == 3 { flock(other, LOCK_UN) }
    } first: { alone in
      said.append("\(alone)")
    } work: {
      said.append("worked")
    }
    let what = "the folder one-gate format writes in"
    #expect(
      said.map { $0.replacing(/\ [0-9]+s\ /, with: " 0s ") } == [
        "one-gate: waiting for \(what) (\(folder)): \(nowhereSaid(folder)). \(ofTheBound)",
        "one-gate: still waiting, for 0s now, for \(what): \(nowhereSaid(folder))",
        "one-gate: still waiting, for 0s now, for \(what): \(nowhereSaid(folder))",
        "one-gate: waited 0s for \(what), and holds it now",
        "\(FolderHeld.withOthers)", "worked",
      ])
  }
}

/// Of a lock that a sandbox's home reaches by a link: both are told of by the one place that the machine has it at.
@Test func aLockThatIsReachedByALinkIsWaitedForAndNamedWhereItIs() throws {
  try inFolder { folder in
    try write(["machine/a.lock": "", "home/.keep": ""], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/home/locks", withDestinationPath: "\(folder)/machine")
    var said: [String] = []
    try whileHolding("\(folder)/machine/a.lock", what: "the kite", say: { _ in }) {
      let files = try FilesOfALock(of: "\(folder)/home/locks/a.lock")
      #expect(try files.theHolder()?.process == getpid())
      said.append(files.lock)
    }
    #expect(try said == [real("\(folder)/machine/a.lock", whichIs: {})])
    // and nobody is told of a holder that has let go
    #expect(try FilesOfALock(of: "\(folder)/home/locks/a.lock").theHolder() == nil)
  }
}

/// As on a disk of another machine's that has no locks: each other failure than a file that another holds ends the run,
/// where to look again would be to look for ever.
@Test(arguments: [ENOTSUP, ENOLCK])
func aSystemThatGivesNoLockEndsTheRunInItsWords(why: Int32) throws {
  try inFolder { folder in
    var said: [Line] = []
    let refused = #expect(throws: Refused.self) {
      try whileHolding(
        "\(folder)/a.lock", what: "the kite",
        flock: { _, _ in
          errno = why
          return -1
        }, say: { said.append($0) }
      ) { said.append(.passed("worked")) }
    }
    let words = systemsWords(of: why)
    #expect(
      refused?.description.contains(/cannot hold [^ ]*\/a\.line\/[0-9]+-/) == true, "\(refused)")
    #expect(refused?.description.contains(": \(words): ") == true, "\(refused)")
    #expect(said == [])
    let left = try FileManager.default.contentsOfDirectory(atPath: "\(folder)/a.line")
    #expect(left == [])
  }
}

/// One that looked at the new file in the moment before it was held is no such failure.
@Test func aPlaceThatAnotherLookedAtAsItWasMadeIsMadeAgain() throws {
  try inFolder { folder in
    try write(["a.lock": ""], in: folder)
    var looks = 2
    let place = try PlaceInTheLine(
      for: FilesOfALock(of: "\(folder)/a.lock"),
      flock: { descriptor, how in
        looks -= 1
        if looks >= 0 {
          errno = EWOULDBLOCK
          return -1
        }
        return flock(descriptor, how)
      })
    defer { place.leave() }
    let names = try FileManager.default.contentsOfDirectory(atPath: "\(folder)/a.line")
    #expect(names.count == 1)
    #expect(names.first?.hasSuffix("-2") == true, "\(names)")
  }
}

/// The lock is free, and one that began to wait before has not taken it yet: it is that one's, and nobody is said to hold it.
/// That one looked last in an hour from now, so it is passed over on no machine, however long this one takes.
@Test func aFreeLockIsLeftToTheOneThatBeganToWaitBefore() throws {
  try inFolder { folder in
    try write(["a.lock": ""], in: folder)
    let elder = try PlaceInTheLine(for: FilesOfALock(of: "\(folder)/a.lock"))
    var later = timespec()
    #expect(unsafe clock_gettime(CLOCK_MONOTONIC, &later) == 0)
    later.tv_sec += 3600
    #expect(unsafe futimens(elder.descriptor, [later, later]) == 0)
    var said: [String] = []
    try whileHolding(
      "\(folder)/a.lock", what: "the kite", sayingEach: .milliseconds(1),
      say: {
        if case .passed(let text) = $0 { said.append(text) }
        if said.count == 2 { elder.leave() }
      }
    ) { said.append("worked") }
    #expect(said.count >= 4, "\(said)")
    for line in said.prefix(2) {
      #expect(
        line.contains(
          #/: nobody holds it at this moment, and it goes first to one that began to wait before this run: lsof [^ ]*/a\.line/[0-9]+-[0-9]+-0 names it; 1 other waits before this run/#
        ), "\(line)")
    }
    #expect(said.last == "worked")
  }
}

/// The one before is alive and has not looked since the machine started, so it is as one that somebody stopped.
@Test func aWaitThatLooksNoMoreIsPassedOverAndKeepsItsPlace() throws {
  try inFolder { folder in
    try write(["a.lock": ""], in: folder)
    let elder = try PlaceInTheLine(for: FilesOfALock(of: "\(folder)/a.lock"))
    defer { elder.leave() }
    let start = timespec()
    #expect(unsafe futimens(elder.descriptor, [start, start]) == 0)
    var said: [String] = []
    try whileHolding(
      "\(folder)/a.lock", what: "the kite",
      say: { if case .passed(let text) = $0 { said.append(text) } }
    ) { said.append("worked") }
    try #require(said.count == 2, "\(said)")
    #expect(
      said[0].contains(
        #/^one-gate: the kite \([^ ]*/a\.lock\): one that began to wait before this run is passed over, as it has not looked for the lock for 10s or longer, as one that is stopped: lsof [^ ]*/a\.line/[0-9]+-[0-9]+-0 names it$/#
      ), "\(said)")
    #expect(said[1] == "worked")
    #expect(try elder.waitingBefore().count == 0)
    #expect(try FileManager.default.contentsOfDirectory(atPath: "\(folder)/a.line").count == 1)
  }
}

/// Of several that were stopped the first is named, at each look, whatever the order of the folder's list: once it is gone,
/// the next.
@Test func ofSeveralStoppedWaitsTheOneThatBeganFirstIsNamed() throws {
  try inFolder { folder in
    try write(["a.lock": ""], in: folder)
    let files = try FilesOfALock(of: "\(folder)/a.lock")
    let stopped = try (0..<8).map { _ in try PlaceInTheLine(for: files) }
    let start = timespec()
    for one in stopped { #expect(unsafe futimens(one.descriptor, [start, start]) == 0) }
    let last = try PlaceInTheLine(for: files)
    defer { last.leave() }
    for one in stopped {
      let named = try #require(try last.waitingBefore().passedOver)
      #expect(isStillNamed(named, one.descriptor), "\(named)")
      one.leave()
    }
    #expect(try last.waitingBefore().passedOver == nil)
  }
}

#if os(Linux)
  /// By a descriptor of the file's place alone (O_PATH), whose time the system does not set.
  @Test func aPlaceThatCannotSayThatItLooksIsLeftAtOnce() throws {
    try inFolder { folder in
      try write(["a.lock": ""], in: folder)
      let line = "\(folder)/a.line"
      var its: Int32 = -1
      let refused = #expect(throws: Refused.self) {
        _ = try PlaceInTheLine(for: FilesOfALock(of: "\(folder)/a.lock")) { descriptor, how in
          let held = flock(descriptor, how)
          let name = (try? FileManager.default.contentsOfDirectory(atPath: line))?.first ?? ""
          let place = unsafe open("\(line)/\(name)", 0o10000000 | O_CLOEXEC)
          its = dup(place)
          dup2(place, descriptor)
          close(place)
          return held
        }
      }
      defer { close(its) }
      #expect(
        refused?.description.hasPrefix("cannot touch ") == true, "\(String(describing: refused))")
      #expect(try descriptorsOfThisProcess(onTheFileOf: its) == 1, "the test's own alone")
      #expect(try FileManager.default.contentsOfDirectory(atPath: line) == [])
    }
  }
#endif

/// Its number is told with whose numbers it is one of.
@Test func aHolderSaysWhatItIsWhereItIsAndWhatItDoesNow() {
  let at = Date(timeIntervalSince1970: 1_000_000)
  func holder(numbers: String, inside: String? = nil) -> HolderOfALock {
    HolderOfALock(
      command: "one-gate test", process: 7, numbers: numbers, folder: "/a/folder", since: at,
      work: .init(text: "in the step app/unit", since: at + 78, inside: inside))
  }
  let own = HolderOfALock.thisProcess(since: at, work: nil)
  let begins = "since 1970-01-12T13:46:40Z, 90s ago, by one-gate test in /a/folder, process 7"
  let now = "; for 12s it has been in the step app/unit"
  #expect(
    holder(numbers: "another's").said(at: at + 90)
      == "\(begins) (a number of the container or sandbox it runs in, and none of here)\(now)")
  let here = holder(numbers: own.numbers).said(at: at + 90)
  #expect(here.hasPrefix(begins), "\(here)")
  #expect(here.hasSuffix(now), "\(here)")
  #expect(!here.contains("none of here"), "\(here)")
  #expect(own.process == getpid())
  #expect(!own.said(at: at).contains("; for"))
}

/// By value, and nothing of it from a holder whose words say none, as an older one's.
@Test func aHolderSaysHowLongWhatItRunsHasPrintedNothing() throws {
  let at = Date(timeIntervalSince1970: 1_000_000)
  var holder = HolderOfALock(
    command: "one-gate simulator", process: 7, numbers: "another's", folder: "/a/folder", since: at,
    work: nil)
  let without = holder.said(at: at + 100)
  #expect(!without.contains("printed nothing"), "\(without)")
  holder.printedAt = at + 10
  #expect(holder.said(at: at + 100) == "\(without); what it runs has printed nothing for 90s")
  // sorted, so that another key always stands before the one taken out, with the comma that goes with it
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  let words = String(decoding: try encoder.encode(holder), as: UTF8.self)
  let older = words.replacing(/,?"printedAt":[0-9.e+-]+/, with: "")
  #expect(older != words, "\(words)")
  #expect(try JSONDecoder().decode(HolderOfALock.self, from: Data(older.utf8)).printedAt == nil)
}

/// Another program may have written the file, and a folder be named by whoever made it.
@Test func aHolderTellsNoKeyOfAGateInsideItNorOfItsFolder() throws {
  try inFolder { folder in
    try write(
      ["place": "in the step app/\(madeUpToken)", "further": "in \(madeUpToken)"], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: placeFurtherIn(than: "\(folder)/place"), withDestinationPath: "\(folder)/further")
    let work = HolderOfALock.Work(text: "in a try", since: Date(), inside: "\(folder)/place")
    #expect(
      work.saidInside == " (there, in the step app/<a GitHub token> (there, in <a GitHub token>))")
  }
}

/// Its lines would tell an earlier place of the holder as the one it is in, with nobody told that they do.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may write a folder whatever its rights, so nothing is refused: run this test as another user"
  )
)
func aHolderThatCannotSayWhatItDoesNowIsToldWhy() throws {
  try inFolder { folder in
    let path = "\(folder)/a.lock"
    let work = HolderOfALock.Work(text: "in the step kite", since: Date(), inside: nil)
    // of the locks that other tests of this process hold nothing is asked
    func untold() -> [String] { tellThoseThatWait(work).filter { $0.contains(folder) } }
    try whileHolding(path, what: "the kite", say: { _ in }) {
      let files = try FilesOfALock(of: path)
      func give(_ rights: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: files.line)
      }
      #expect(untold() == [])
      try give(0o500)
      let why = untold()
      try give(0o700)
      #expect(why.count == 1, "\(why)")
      #expect(why.first?.contains(": Permission denied: ") == true, "\(why)")
      #expect(try files.theHolder()?.process == getpid(), "what was told before stays")
    }
  }
}

#if os(Linux)
  /// A holder outside every container would be told as one of none of this run's processes, whose number names nothing here.
  @Test func aHolderBesideWhichThisRunsOwnNumbersAreNotReadIsNotSaidToBeOfAnotherSet() throws {
    try inFolder { proc in
      let at = Date(timeIntervalSince1970: 1_000_000)
      let holder = HolderOfALock(
        command: "one-gate test", process: 7, numbers: "pid:[4026531836]", folder: "/a", since: at,
        work: nil)
      let begins = "since 1970-01-12T13:46:40Z, 0s ago, by one-gate test in /a, process 7"
      #expect(
        holder.said(at: at, toldIn: proc)
          == "\(begins) (whether it is a number of here or of another container or sandbox is not known, as the system "
          + "answered No such file or directory of \(proc)/self/ns/pid)")
      try FileManager.default.createDirectory(
        atPath: "\(proc)/self/ns", withIntermediateDirectories: true)
      try FileManager.default.createSymbolicLink(
        atPath: "\(proc)/self/ns/pid", withDestinationPath: "pid:[4026531836]")
      #expect(holder.said(at: at, toldIn: proc) == begins)
    }
  }
#endif

@Test func aGateInsideAHolderWhoseWordsAreNotReadIsSaidToBeThere() throws {
  try inFolder { folder in
    let place = "\(folder)/place"
    let work = HolderOfALock.Work(text: "in a try", since: Date(), inside: place)
    #expect(work.saidInside.isEmpty)
    // a folder is no file to be read
    try write(["place/a": ""], in: folder)
    #expect(
      work.saidInside
        == " (there, doing what \(place) says, which was not read, as the system answered Is a directory)"
    )
  }
}

#if os(Linux)
  /// A look that is not read would tell a run that its holder has ended, and one that waits for the run which started it that
  /// another holds the lock. One that has ended is where the way up ends.
  @Test func aProcessAboveWhoseStarterIsNotReadIsNotTakenForTheFirst() throws {
    try inFolder { proc in
      let first = getppid()
      #expect(try processesAbove(startedBy: { try starter(of: $0, toldIn: proc) }) == [first])
      // a name may hold a bracket and a space
      try write(["\(first)/stat": "\(first) (a) b) S 4711 1 1 0\n"], in: proc)
      #expect(
        try processesAbove(startedBy: { try starter(of: $0, toldIn: proc) }) == [first, 4711])
      // a folder is no file to be read
      try write(["4711/stat/a": ""], in: proc)
      let refused = #expect(throws: NotRead.self) {
        try processesAbove(startedBy: { try starter(of: $0, toldIn: proc) })
      }
      #expect(refused?.path == "\(proc)/4711/stat")
      try write(["\(first)/stat": ""], in: proc)
      let unsaid = #expect(throws: Refused.self) {
        try processesAbove(startedBy: { try starter(of: $0, toldIn: proc) })
      }
      #expect(
        unsaid?.description.hasPrefix(
          "\(proc)/\(first)/stat does not say which process started \(first), ") == true)
    }
  }

  /// Its words are counted from the bracket that closes the name, as a name may hold spaces and numbers.
  @Test func aStatWithNoBracketAfterTheNameIsRefused() throws {
    try inFolder { proc in
      try write(["7/stat": "7 S 4711 1\n"], in: proc)
      let refused = #expect(throws: Refused.self) { try starter(of: 7, toldIn: proc) }
      #expect(
        refused?.description.hasPrefix("\(proc)/7/stat does not say which process started 7, ")
          == true)
    }
  }

  /// The one who waits is told why the number says nothing here, or why that is not known.
  @Test func whyAHoldersNumbersAreNotKnownIsSaidToWhoeverWaits() throws {
    let at = Date(timeIntervalSince1970: 1_000_000)
    try inFolder { proc in
      let holder = HolderOfALock.thisProcess(since: at, work: nil, numbersToldIn: proc)
      let said = holder.said(at: at)
      #expect(
        said.contains(
          " (it may be a number of a container or sandbox of its own, as the system answered No such file or "
            + "directory of \(proc)/self/ns/pid)"), "\(said)")
      let refused = #expect(throws: NotRead.self) { try holder.isNumberedAsHere(toldIn: proc) }
      #expect(refused?.path == "\(proc)/self/ns/pid")
    }
  }

  /// As /proc mounted with hidepid answers for another user's.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root may read a file whatever its rights, so none is hidden: run this test as another user"))
  func aProcessThatTheSystemHidesEndsTheWayUp() throws {
    try inFolder { proc in
      let first = getppid()
      try write(["\(first)/stat": "\(first) (a) S 4711\n"], in: proc)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0], ofItemAtPath: "\(proc)/\(first)/stat")
      #expect(try processesAbove(startedBy: { try starter(of: $0, toldIn: proc) }) == [first])
    }
  }
#endif

@Test func theProcessesAboveThisOneAreTheOnesThatStartedIt() throws {
  let above = try processesAbove()
  #expect(above.first == getppid())
  // the next, as another program of the system tells it
  #if os(Linux)
    let status = try String(contentsOfFile: "/proc/\(getppid())/status", encoding: .utf8)
    let next = status.firstMatch(of: /PPid:\s*([0-9]+)/).flatMap { Int32($0.output.1) }
  #else
    let next = Int32(
      try answer(["ps", "-o", "ppid=", "-p", "\(getppid())"]).trimmingCharacters(in: .whitespaces))
  #endif
  // the first of all is started by none, or by none that is seen from a container, which is 0
  #expect(above.dropFirst().first ?? 0 == (try #require(next)))
  #expect(!above.contains(getpid()))
}

/// Process 1 of a container may be the gate whose step asks. One that was started from outside of it has no starter there.
@Test(
  arguments: [
    (7, [7: 4, 4: 1, 1: 0], [7, 4, 1]), (1, [1: 0], [1]), (0, [:], []), (7, [7: 4], [7, 4]),
    (7, [7: 4, 4: 7], [7, 4]),
  ] as [(Int32, [Int32: Int32], [Int32])])
func theProcessesAboveOneGoUpToTheFirstOfItsContainer(
  starter: Int32, starters: [Int32: Int32], above: [Int32]
) throws {
  #expect(try processesAbove(from: starter, startedBy: { starters[$0] }) == above)
}

/// A number of another container or sandbox names another process here, one above this run too.
@Test(
  arguments: [
    ("pid:[1]", [7, 1], "pid:[1]", .holds), ("pid:[1]", [1], "pid:[1]", .hasEnded),
    ("pid:[1]", [7, 1], "pid:[2]", .isNotOfHere), ("pid:[1]", [1], "pid:[2]", .isNotOfHere),
    (numbersNotKnown, [7, 1], numbersNotKnown, .holds),
    (numbersNotKnown, [1], numbersNotKnown, .isNotOfHere),
  ] as [(String, [Int32], String, HolderForATry.Standing)])
func aHolderThatIsNoLongerAboveItsTryHasEndedWhereItsNumberIsOneOfHere(
  its: String, above: [Int32], here: String, standing: HolderForATry.Standing
) throws {
  let holder = try #require(HolderForATry(HolderForATry(process: 7, numbers: its).value))
  #expect(holder.standing(above: above, numbers: here) == standing)
}

@Test func whatNamesNoProcessWithItsNumbersIsNoHolder() {
  for value in ["", "7", "kite pid:[1]"] { #expect(HolderForATry(value) == nil) }
}

private func descriptorsOfThisProcess(onTheFileOf descriptor: Int32) throws -> Int {
  /// Nil where the descriptor is closed, as another test may close one of its own meanwhile.
  func file(of descriptor: Int32) throws -> stat? {
    var read = stat()
    if unsafe fstat(descriptor, &read) == 0 { return read }
    let error = errno
    if error == EBADF { return nil }
    throw Refused(
      "cannot read the file of the descriptor \(descriptor): \(systemsWords(of: error))"
    )
  }
  guard let wanted = try file(of: descriptor) else {
    throw Refused("the descriptor \(descriptor), whose file's descriptors are counted, is closed")
  }
  return try FileManager.default.contentsOfDirectory(atPath: "/dev/fd")
    .compactMap { Int32($0) }.compactMap(file).count {
      $0.st_dev == wanted.st_dev && $0.st_ino == wanted.st_ino
    }
}
