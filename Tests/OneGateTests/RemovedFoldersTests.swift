import Foundation
import OneGate
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGateSteps

private func isThere(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

private func rights(of path: String) throws -> Int? {
  try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
}

/// The copy of a package that SwiftPM resolves holds links to every folder beside its way, so to `/` too. A folder that a
/// link names keeps its rights as well: this one lacks one that the removed folder's own are given back.
@Test func whatALinkNamesIsThereAfterItsFolderIsRemoved() throws {
  try inFolder { folder in
    let (removed, other) = ("\(folder)/removed", "\(folder)/other")
    try write(["deep/in/a": "a", "locked/b": "b"], in: removed)
    try write(["kept": "kept"], in: other)
    for (name, named) in [
      "to-a-folder": other, "deep/to-a-file": "\(other)/kept", "locked/to-the-root": "/",
      "to-none": "nowhere",
    ] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(removed)/\(name)", withDestinationPath: named)
    }
    for (path, its) in [(other, 0o500), ("\(removed)/locked", 0o500), ("\(removed)/deep", 0)] {
      try FileManager.default.setAttributes([.posixPermissions: its], ofItemAtPath: path)
    }
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: other)
    }
    try removeFolder(removed, givingRightsBack: true)
    #expect(!isThere(removed))
    #expect(try String(contentsOfFile: "\(other)/kept", encoding: .utf8) == "kept")
    #expect(try rights(of: other) == 0o500)
    #expect(isThere("/"))
  }
}

/// The folder itself may be a link, as one that took its place: the link goes, and what it names stays.
@Test func aLinkInThePlaceOfTheFolderIsRemovedAlone() throws {
  try inFolder { folder in
    try write(["other/kept": "kept"], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/link", withDestinationPath: "\(folder)/other")
    try removeFolder("\(folder)/link", givingRightsBack: true)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["other"])
    #expect(isThere("\(folder)/other/kept"))
  }
}

/// The rights are given back where that is asked for alone, and the refusal names what is left and why.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may empty a folder whatever its rights, so none is refused: run this test as another user"
  )
)
func aFolderWithNoRightsIsNamedWhereTheyAreNotGivenBack() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try write(["locked/a": "a", "b": "b"], in: removed)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o500], ofItemAtPath: "\(removed)/locked")
    let refused = #expect(throws: Refused.self) { try removeFolder(removed) }
    #expect(
      refused?.description
        == "\(removed)/locked/a: Permission denied; once nothing is mounted in it, chmod -R u+rwX \(quotedForTheShell(removed)) && rm -rf "
        + "\(quotedForTheShell(removed)) removes it")
    #expect(!isThere("\(removed)/b"), "what may go is gone")
    try removeFolder(removed, givingRightsBack: true)
    #expect(!isThere(removed))
  }
}

/// Only what the system denied is told as another user's, with the command of root's that removes it.
@Test func anErrorOnAnotherUsersFolderIsToldByItsOwnReason() {
  let another = geteuid() + 1
  var left = LeftByARemoval()
  left.add("/a/b", because: Refused("another took its place as it was to be removed"), of: another)
  left.add("/a/c", because: DeniedByTheSystem(description: "Permission denied"), of: geteuid())
  #expect(
    left.said(of: "/a")
      == "/a/b: another took its place as it was to be removed; /a/c: Permission denied; once nothing is mounted in it, chmod -R u+rwX "
      + "\(quotedForTheShell("/a")) && rm -rf \(quotedForTheShell("/a")) removes it")
  left.add("/a/d", because: DeniedByTheSystem(description: "Permission denied"), of: another)
  #expect(
    left.said(of: "/a").hasSuffix(
      "; /a/d: Permission denied, as it is the user's of number \(another); once nothing is mounted in it, sudo rm -rf "
        + "\(quotedForTheShell("/a")) removes it"), "\(left.said(of: "/a"))")
}

/// The command that removes the rest at once would remove what is mounted there too.
@Test func theMountsThatAreLeftAreNamedBeforeAllElse() throws {
  var left = LeftByARemoval()
  for at in 1...12 {
    left.add("/a/\(at)", because: Refused("busy"), of: geteuid())
    if at > 10 { left.add(mount: "/a/mount\(at)") }
  }
  let said = left.said(of: "/a").components(separatedBy: "; ")
  try #require(said.count == LeftByARemoval.named + 2, "\(said)")
  #expect(said[0].hasPrefix("/a/mount11: a mount, "), "\(said)")
  #expect(said[1].hasPrefix("/a/mount12: a mount, "), "\(said)")
  #expect(said[2] == "/a/1: busy", "\(said)")
  #expect(said[LeftByARemoval.named] == "and 4 more", "\(said)")
  #expect(
    said.last == "once nothing is mounted in it, rm -rf \(quotedForTheShell("/a")) removes it",
    "\(said)")
}

/// Taken for a file, a mount would stand behind others, and the command of root's would be given with no word of it.
@Test func aBusyPlaceThatMayBeAMountIsNamedAmongTheMounts() {
  var left = LeftByARemoval()
  left.add(
    "/a/b", because: DeniedByTheSystem(description: "Permission denied"), of: geteuid() + 1)
  left.add(
    perhapsAMount: "/a/c", because: Refused("Device or resource busy"),
    whetherIsNotKnown: Refused("/proc/self/fdinfo/7 cannot be opened"))
  let place = quotedForTheShell("/a/c")
  #expect(
    left.said(of: "/a").hasPrefix(
      "/a/c: Device or resource busy, and whether it is a mount is not known, as /proc/self/fdinfo/7 cannot be opened: "
        + "where findmnt \(place) (on macOS mount) names it, umount \(place); /a/b: Permission denied, "
    ),
    "\(left.said(of: "/a"))")
  // the removal alone says how the rest goes, and nobody looked at what stands there
  #expect(left.said(of: "/a").contains("; not all that stands in "), "\(left.said(of: "/a"))")
  #expect(!left.said(of: "/a").contains("rm -rf"), "\(left.said(of: "/a"))")
}

/// More names than are read at once, and one that is no UTF-8, which would be no file's name once it is made text.
@Test func aFolderOfManyEntriesAndOfANameThatIsNoTextIsRemoved() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try FileManager.default.createDirectory(atPath: removed, withIntermediateDirectories: true)
    try run(
      [
        "sh", "-c",
        #"cd "$1" && i=0; while [ $i -lt 2500 ]; do : >kite.$i; i=$((i + 1)); done; [ "$(uname)" = Darwin ] || : >"$(printf 'a\377b')""#,
        "sh", removed,
      ], output: .ofThisProcess, errors: .ofThisProcess)
    try removeFolder(removed)
    #expect(!isThere(removed))
  }
}

/// More that stays than one reading takes, each of it by its mark and so of no refusal, stands among what may go and what
/// may not: all of the one goes, and all of the other is told of.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func whatStaysInAFolderKeepsNothingBesideItFromBeingLookedAt() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try FileManager.default.createDirectory(atPath: removed, withIntermediateDirectories: true)
    let script = """
      cd "$1" || exit 1
      seq 5500 | sed 's/.*/kite.&/' | xargs mkdir
      seq 5500 | sed 's/.*/kite.&\(markOfWhatStays)/' | xargs mkdir
      seq 3000 | sed 's/.*/goes.&/' | xargs touch
      for at in 1 2 3 4 5; do mkdir "$at.locked" && touch "$at.locked/a" && chmod 500 "$at.locked"; done
      """
    try run(
      ["sh", "-c", script, "sh", removed], output: .ofThisProcess, errors: .ofThisProcess)
    let refused = #expect(throws: Refused.self) {
      try removeFolder(removed, leavingWhatIsKept: true)
    }
    let said = refused?.description.components(separatedBy: "; ")
    #expect(
      said?.last?.contains(" and 5490 more, which an earlier line told ") == true, "\(said ?? [])")
    #expect(
      said?.dropLast().sorted() == (1...5).map { "\(removed)/\($0).locked/a: Permission denied" })
    let left = try FileManager.default.contentsOfDirectory(atPath: removed)
    #expect(left.count { $0.hasPrefix("kite.") } == 11_000)
    #expect(left.count == 11_005, "what may go is gone")
    // with the rights to it, and nothing kept, it goes whole
    try removeFolder(removed, givingRightsBack: true)
    #expect(!isThere(removed))
  }
}

/// Makes `count` empty files in `folder`, which it makes too.
private func fill(_ folder: String, with count: Int) throws {
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try run(
    [
      "sh", "-c", #"cd "$1" && seq "$2" | sed 's/.*/kite.&/' | xargs touch"#, "sh", folder,
      "\(count)",
    ],
    output: .ofThisProcess, errors: .ofThisProcess)
}

/// Each name is read once where all goes and where all stays, and twice at the most where some of each are: read anew for
/// each so many, a folder of a million names would be read a hundred times. A file system that passes over names while
/// others are removed has them read again, so all that goes may be read twice too.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func theNamesOfAFolderAreReadOnceOrTwiceHoweverManyThereAre() throws {
  try inFolder { folder in
    let count = 40_000
    func namesRead(removing removed: String) throws -> Int {
      var read = 0
      _ = try? removeFolder(removed, leavingWhatIsKept: true, whichRead: { read = $0 })
      return read
    }
    let (goes, stays, both) = ("\(folder)/goes", "\(folder)/stays", "\(folder)/both")
    for each in [goes, stays, both] { try fill(each, with: count) }
    let readOfWhatGoes = try namesRead(removing: goes)
    #expect(!isThere(goes))
    #expect((count...2 * count).contains(readOfWhatGoes), "\(readOfWhatGoes)")

    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: stays)
    #expect(try namesRead(removing: stays) == count)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stays)

    try write(["told/output": "said"], in: both)
    #expect(keep("\(both)/told") == "")
    let readOfBoth = try namesRead(removing: both)
    #expect((count + 4...2 * count + 4).contains(readOfBoth), "\(readOfBoth)")
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: both).sorted()
        == ["told", "told\(markOfWhatStays)"])
  }
}

/// As a file system passes over a name that was there, so a name may come that no reading has met: it is looked at, though
/// something else stays, and what stays is told once.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func aNameThatComesAsAFolderIsRemovedIsLookedAtBesideWhatStays() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try write(["locked/a": "a", "goes": ""], in: removed)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o500], ofItemAtPath: "\(removed)/locked")
    var notMade: [String] = []
    let refused = #expect(throws: Refused.self) {
      try removeFolder(
        removed,
        beforeTheFirst: {
          for at in 0..<50 {
            let late = unsafe open("\(removed)/late.\(at)", O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
            if late < 0 { notMade.append("late.\(at): \(systemsWords())") } else { close(late) }
          }
        })
    }
    #expect(notMade == [])
    #expect(try FileManager.default.contentsOfDirectory(atPath: removed) == ["locked"])
    let said = "\(String(describing: refused))"
    #expect(said.components(separatedBy: "/locked/a: ").count == 2, "\(said)")
    try removeFolder(removed, givingRightsBack: true)
  }
}

/// Makes so many folders in `folder`, each named d and in the one before: by one at a time, as no path may be so long.
private func deepen(_ folder: String, by levels: Int) throws {
  var at = unsafe open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard at >= 0 else { throw Refused("\(folder) cannot be opened: \(systemsWords())") }
  defer { close(at) }
  for level in 1...levels {
    guard unsafe mkdirat(at, "d", 0o700) == 0 else {
      throw Refused("the folder \(level) deep cannot be made: \(systemsWords())")
    }
    let next = unsafe openat(at, "d", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard next >= 0 else {
      throw Refused("the folder \(level) deep cannot be opened: \(systemsWords())")
    }
    close(at)
    at = next
  }
}

/// What `removeFolder` refuses on a thread of the stack that macOS gives each but the main one, nil where the folder is
/// gone. Linux gives a thread that says nothing of it 8 MiB.
private func refusalOnASmallStack(removing folder: String) -> String? {
  let refusal = Mutex<String?>(nil)
  let ended = DispatchSemaphore(value: 0)
  let thread = Thread {
    do {
      let isGone = try removeFolder(folder)
      if !isGone { refusal.withLock { $0 = "it stays, and nothing was refused" } }
    } catch { refusal.withLock { $0 = "\(error)" } }
    ended.signal()
  }
  thread.stackSize = 512 << 10
  thread.start()
  ended.wait()
  return refusal.withLock { $0 }
}

/// Each folder that it is in is held open: what stands deeper than it goes is told of as not looked into, and what stands
/// beside it goes. None takes of the stack, on which one that goes on for ever would end the program.
@Test func aFolderDeeperThanTheRemovalGoesIsLeftAndSaid() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try write(["beside": ""], in: removed)
    // no more, as overlayfs, on which /tmp of a container is, makes none deeper than some 4000 (ENAMETOOLONG)
    try deepen(removed, by: 2 * Removal.deepest)
    let said = try #require(refusalOnASmallStack(removing: removed))
    #expect(
      said.contains(
        "/d: it stands \(Removal.deepest) folders deep, and none deeper is looked into; "),
      "\(said.suffix(600))")
    #expect(
      said.contains("could be looked at, so something may be mounted in it"), "\(said.suffix(600))")
    #expect(try FileManager.default.contentsOfDirectory(atPath: removed) == ["d"])
    try run(["rm", "-rf", removed], output: .ofThisProcess, errors: .ofThisProcess)
    try write(["beside": ""], in: removed)
    try deepen(removed, by: Removal.deepest - 1)
    #expect(refusalOnASmallStack(removing: removed) == nil)
    #expect(!isThere(removed))
  }
}

#if os(Linux)
  private let openFiles = __rlimit_resource_t(RLIMIT_NOFILE.rawValue)
#else
  private let openFiles = RLIMIT_NOFILE
#endif

/// The descriptors below `limit` that this process has open on a folder, as a removal has each of its own, asked of each
/// number, as a list of them takes one itself. Others come and go meanwhile, which what runs the tests opens on its threads.
private func foldersOpen(below limit: Int32) -> [Int32] {
  (0..<limit).filter {
    var its = stat()
    return unsafe fstat($0, &its) == 0 && its.st_mode & S_IFMT == S_IFDIR
  }
}

/// Lowers the limit of descriptors, to the 256 that macOS gives a program that a shell starts as a rule, and answers what it
/// was.
private func lowerTheLimitOfDescriptors(to number: rlim_t = 256) throws -> rlimit {
  var limit = rlimit()
  guard unsafe getrlimit(openFiles, &limit) == 0 else { throw Refused(systemsWords()) }
  let before = limit
  limit.rlim_cur = number
  guard unsafe setrlimit(openFiles, &limit) == 0 else { throw Refused(systemsWords()) }
  return before
}

/// It goes as deep as two descriptors for each folder allow, but for the few that it opens one more folder by. In a process of
/// its own, as the limit is the whole process's, and so are the descriptors that are open before and after.
@Test func aFolderDeeperThanTheDescriptorsReachIsLeftAndSaidAndAllBesideItGoes() async {
  await #expect(processExitsWith: .success) {
    try inFolder { folder in
      let removed = "\(folder)/removed"
      try write(["beside": "", "d/beside": ""], in: removed)
      try deepen("\(removed)/d", by: 300)
      var limit = try lowerTheLimitOfDescriptors()
      let before = foldersOpen(below: 256)
      let free = (0..<Int32(256)).count { fcntl($0, F_GETFD) < 0 }
      let refused = #expect(throws: Refused.self) { try removeFolder(removed) }
      try #require(foldersOpen(below: 256) == before)
      let said = "\(String(describing: refused))"
      let left = try #require(said.components(separatedBy: ": ").first)
      let deep = left.dropFirst(removed.count).split(separator: "/").count
      try #require(deep >= (free - 4) / 2, "\(deep) folders deep with \(free) descriptors: \(said)")
      try #require(said.contains("Too many open files; not all that stands in "), "\(said)")
      try #require(try FileManager.default.contentsOfDirectory(atPath: removed) == ["d"])
      try #require(try FileManager.default.contentsOfDirectory(atPath: "\(removed)/d") == ["d"])
      limit.rlim_cur = min(limit.rlim_max, 4096)
      try #require(unsafe setrlimit(openFiles, &limit) == 0)
      try removeFolder(removed)
      try #require(!isThere(removed))
    }
  }
}

/// The numbers of descriptors are given again as soon as they are free. So another folder is opened, by many, as the first
/// name is about to be removed: one closed before its folder's last name is gone would have the removal take that name out
/// of the other folder, and one closed twice would close the other folder's.
@Test func aRemovalNeitherRemovesNorClosesWhatIsOpenedAsItGoes() async {
  await #expect(processExitsWith: .success) {
    for holds in ["d/a", "d/.keep"] {
      try inFolder { folder in
        let (removed, other) = ("\(folder)/removed", "\(folder)/other")
        try write([holds: ""], in: removed)
        // of a folder with nothing in it, the first that goes is the folder itself, out of the one around it
        if holds == "d/.keep" { try FileManager.default.removeItem(atPath: "\(removed)/\(holds)") }
        try write(["a": ""], in: other)
        try FileManager.default.createDirectory(
          atPath: "\(other)/d", withIntermediateDirectories: false)
        var opened: [Int32] = []
        try removeFolder(
          removed,
          beforeTheFirst: {
            opened = (0..<20).map { _ in
              unsafe open(other, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            }
          })
        try #require(!isThere(removed))
        try #require(
          try FileManager.default.contentsOfDirectory(atPath: other).sorted() == ["a", "d"])
        var its = stat()
        try #require(unsafe stat(other, &its) == 0)
        try #require(opened.count == 20)
        for descriptor in opened {
          var now = stat()
          try #require(unsafe fstat(descriptor, &now) == 0, "\(descriptor): \(systemsWords())")
          try #require(IdentityOfAFolder(now) == IdentityOfAFolder(its))
          close(descriptor)
        }
      }
    }
  }
}

/// With no descriptor left as the first name goes, the one of the reading is all there is for the look at what stayed and for
/// the next reading, each of which comes once the reading before it has ended: beside a folder that stays, and where nothing
/// does.
@Test func aFolderIsReadAnewByTheDescriptorOfTheReadingBefore() async {
  await #expect(processExitsWith: .success) {
    _ = try lowerTheLimitOfDescriptors()
    for stays in [["stays", "stays\(markOfWhatStays)"], []] {
      try inFolder { folder in
        let removed = "\(folder)/removed"
        try write(["goes": ""], in: removed)
        for name in stays {
          try FileManager.default.createDirectory(
            atPath: "\(removed)/\(name)", withIntermediateDirectories: false)
        }
        var taken: [Int32] = []
        let answered = Result {
          try removeFolder(
            removed, leavingWhatIsKept: true,
            beforeTheFirst: {
              close(unsafe open("\(removed)/late", O_WRONLY | O_CREAT | O_CLOEXEC, 0o600))
              while true {
                let one = unsafe open("/dev/null", O_RDONLY | O_CLOEXEC)
                if one < 0 { break }
                taken.append(one)
              }
            })
        }
        for one in taken { close(one) }
        try #require(taken.count > 0)
        try #require(try answered.get() == stays.isEmpty)
        try #require(try (namesIfThere(inFolder: removed) ?? []).sorted() == stays)
      }
    }
  }
}

/// A folder that this user may read and not search opens, and the listing of it is refused.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may list a folder whatever its rights, so none is refused: run this test as another user")
)
func aFolderThatOpensAndIsNotListedKeepsNoDescriptor() async {
  await #expect(processExitsWith: .success) {
    try inFolder { folder in
      let removed = "\(folder)/removed"
      try write(["beside": "", "read/a": "a"], in: removed)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o400], ofItemAtPath: "\(removed)/read")
      let before = foldersOpen(below: 256)
      let refused = #expect(throws: Refused.self) { try removeFolder(removed) }
      try #require(foldersOpen(below: 256) == before)
      let said = "\(String(describing: refused))"
      try #require(
        said.contains("\(removed)/read: it cannot be opened: Permission denied"), "\(said)")
      try #require(try FileManager.default.contentsOfDirectory(atPath: removed) == ["read"])
      try removeFolder(removed, givingRightsBack: true)
      try #require(!isThere(removed))
    }
  }
}

/// The command for the whole folder would take with root's rights what a line told its reader to look into, and what is
/// mounted there. Here a folder that lacks rights stands for one of root's, beside which one is kept.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root writes in a folder whatever its rights, so nothing there is refused: run this test as another user"
  ))
func whatIsKeptBesideWhatCannotGoIsNamedAndNoCommandTakesIt() throws {
  try inFolder { folder in
    let run = "\(folder)/run"
    try write(["inner/told/output": "said", "locked/a": "a"], in: run)
    #expect(keep("\(run)/inner/told") == "")
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o500], ofItemAtPath: "\(run)/locked")
    let refused = #expect(throws: Refused.self) { try removeFolder(run, leavingWhatIsKept: true) }
    let said = "\(String(describing: refused))"
    #expect(
      said.contains("\(run)/locked/a: Permission denied; remove each of these by itself"), "\(said)"
    )
    #expect(said.contains(" holds \(run)/inner/told, which an earlier line told"), "\(said)")
    #expect(!said.contains("rm -rf"), "\(said)")
    try removeFolder(run, givingRightsBack: true)
  }
}

@Test func howTheRestIsRemovedIsSaidByWhatIsKnownOfIt() {
  let denied = DeniedByTheSystem(description: "Permission denied")
  let (own, another) = (geteuid(), geteuid() + 1)
  func said(_ add: (inout LeftByARemoval) -> Void) -> String {
    var left = LeftByARemoval()
    add(&left)
    return left.said(of: "/a")
  }
  let its = quotedForTheShell("/a")
  let begin = "once nothing is mounted in it, "
  let end = " removes it"
  #expect(
    said { $0.add("/a/b", because: Refused("busy"), of: another) }
      == "/a/b: busy; \(begin)rm -rf \(its)\(end)")
  #expect(
    said { $0.add("/a/b", because: denied, of: own) }
      == "/a/b: Permission denied; \(begin)chmod -R u+rwX \(its) && rm -rf \(its)\(end)")
  // root's folder keeps a file of this user's in it
  #expect(
    said { $0.add("/a/b", because: denied, of: own, in: another) }
      == "/a/b: Permission denied, as the folder it is in is the user's of number \(another); \(begin)sudo rm -rf \(its)\(end)"
  )
  let withWhatIsKept = said {
    $0.add("/a/b", because: denied, of: another)
    for at in 1...12 { $0.add(kept: "/a/kept\(at)") }
  }
  #expect(!withWhatIsKept.contains("rm -rf"), "\(withWhatIsKept)")
  #expect(withWhatIsKept.contains("/a/kept10 and 2 more, which "), "\(withWhatIsKept)")
}

/// Root's command would remove what is mounted where nobody looked.
@Test func aFolderNotAllOfWhichWasSeenIsSaidToBeThatWithNoCommandThatRemovesIt() throws {
  var left = LeftByARemoval()
  let denied = DeniedByTheSystem(description: "Permission denied")
  left.add("/a/b", because: denied, of: geteuid() + 1)
  #expect(left.said(of: "/a").contains("sudo rm -rf"))
  for one in ["/a/c", "/a/d"] { left.add(notAllSeen: one, because: denied, of: geteuid() + 1) }
  let said = left.said(of: "/a")
  #expect(!said.contains("rm -rf"), "\(said)")
  #expect(
    said.contains(
      "; not all that stands in \(quotedForTheShell("/a")) could be looked at, so something may be mounted in it"
    ),
    "\(said)")
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a folder whatever its rights, so none is refused: run this test as another user")
)
func aFolderThatCannotBeReadIsSaidToBeNotAllSeen() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try write(["closed/a": "a"], in: removed)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: "\(removed)/closed")
    let refused = #expect(throws: Refused.self) { try removeFolder(removed) }
    #expect(
      refused?.description.hasPrefix(
        "\(removed)/closed: Permission denied; not all that stands in \(quotedForTheShell(removed)) could be looked at, "
      )
        == true, "\(String(describing: refused))")
    try removeFolder(removed, givingRightsBack: true)
  }
}

/// At its opening, at its reading and, once all that was in it is gone, at its own removing: each is told as left, and none
/// keeps the others from being looked at.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read and empty a folder whatever its rights, so none is refused: run this test as another user"
  )
)
func aFolderRefusedAtItsOpeningAtItsReadingOrAtItsRemovingIsToldAsLeft() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try write(["closed/a": "a", "listed/a": "a", "locked/emptied/a": "a"], in: removed)
    for (name, rights) in ["closed": 0, "listed": 0o400, "locked": 0o500] {
      try FileManager.default.setAttributes(
        [.posixPermissions: rights], ofItemAtPath: "\(removed)/\(name)")
    }
    let refused = #expect(throws: Refused.self) { try removeFolder(removed) }
    let said = refused?.description ?? ""
    for left in [
      "closed: Permission denied", "listed: it cannot be opened: Permission denied",
      "locked/emptied: Permission denied",
    ] { #expect(said.contains("\(removed)/\(left); "), "\(said)") }
    #expect(!isThere("\(removed)/locked/emptied/a"), "what may go is gone")
    try removeFolder(removed, givingRightsBack: true)
    #expect(!isThere(removed))
  }
}

@Test func aFolderThatIsGoneIsRemoved() throws {
  try inFolder { folder in
    try removeFolder("\(folder)/none")
    try removeFolder("\(folder)/none/in/it")
  }
}

/// One that a line told its reader to look into, however deep it stands, as in the folder of a run inside a run; it goes
/// with the rest once its reader has deleted it.
@Test func aFolderKeptStaysAndAllBesideItGoes() throws {
  try inFolder { folder in
    let run = "\(folder)/run"
    try write(["a/b": "b", "inner/told/output": "said", "inner/c": "c"], in: run)
    #expect(keep("\(run)/inner/told") == "")
    try removeFolder(run, leavingWhatIsKept: true)
    #expect(isThere("\(run)/inner/told/output"))
    for gone in ["a", "inner/c"] { #expect(!isThere("\(run)/\(gone)")) }
    try FileManager.default.removeItem(atPath: "\(run)/inner/told")
    try removeFolder(run, leavingWhatIsKept: true)
    #expect(!isThere(run))
  }
}

/// A test that has a folder kept, in a folder of its own, would leave both in the folder of every run of its gate.
@Test func whatIsKeptInTheFolderOfACallGoesWithIt() throws {
  try inFolder { folder in
    try write(["told/output": "said"], in: "\(folder)/call")
    #expect(keep("\(folder)/call/told") == "")
    try removeFolder("\(folder)/call")
    #expect(!isThere("\(folder)/call"))
  }
}

@Test func aFolderThatCannotBeMarkedIsSaidToGoWithTheRun() throws {
  try inFolder { folder in
    #expect(
      keep("\(folder)/none/told")
        == "; it goes as the run ends, as it cannot be marked as one that stays: No such file or directory"
    )
  }
}

#if os(macOS)
  /// A disk image is mounted there by a user who is no administrator. On Linux a mount needs rights of its own, and the
  /// tests of MachineTests and of a review's folder hold it.
  @Test func aMountInTheFolderIsLeftWithAllItHoldsAndNamed() throws {
    try inFolder { folder in
      let (removed, image) = ("\(folder)/removed", "\(folder)/kite.dmg")
      let mounted = "\(removed)/deep/mounted"
      func hdiutil(_ words: String...) throws {
        try run(["hdiutil"] + words, output: .ofThisProcess, errors: .ofThisProcess)
      }
      try write(["deep/mounted/under": "", "beside/a": "a"], in: removed)
      try hdiutil("create", "-size", "4m", "-fs", "HFS+", "-volname", "kite", image)
      try hdiutil("attach", "-nobrowse", "-mountpoint", mounted, image)
      do {
        // else the test's own folder could not be deleted
        defer { try? hdiutil("detach", "-force", mounted) }
        try write(["kept/a": "kept"], in: mounted)
        let refused = #expect(throws: Refused.self) {
          try removeFolder(removed, givingRightsBack: true)
        }
        #expect(
          refused?.description
            == "\(mounted): a mount, of which nothing is removed: umount \(quotedForTheShell(mounted)); once nothing is mounted "
            + "in it, rm -rf \(quotedForTheShell(removed)) removes it"
        )
        #expect(try String(contentsOfFile: "\(mounted)/kept/a", encoding: .utf8) == "kept")
        #expect(!isThere("\(removed)/beside"), "what may go is gone")
      }
      try removeFolder(removed, givingRightsBack: true)
      #expect(!isThere(removed))
    }
  }
#endif
