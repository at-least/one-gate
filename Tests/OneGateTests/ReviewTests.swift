import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A finding's file as the repository of findings holds it.
private func findingFile(
  kind: String = "range", raised: String, title: String, state: String = "open"
) -> String {
  """
  ---
  state: \(state)
  kind: \(kind)
  repository: kite
  reviewer: agy
  model: a-model
  reviewed: 1111111..2222222
  point: 1 of 1
  machine: linux-box
  system: linux
  raised: \(raised)
  ---
  # \(title)

  The point's words.

  ## Its proof

  A run that shows it.

  """
}

/// The folders of a run: the checkout of `kite`, the bare origin of the findings and the home folder.
private struct Folders {
  let checkout: String
  let origin: String
  let home: String
}

/// The words one-gate review said, what it refused, and the text of `readBack` in origin's main after it, run with
/// `words` in a checkout of `kite` whose findings' origin holds `findings` (paths under it, and their text): `prepare`
/// gets the folders before it runs, and `after` once it ran, before origin is read.
private func reviewed(
  _ words: [String], findings: [String: String], readBack: String? = nil,
  prepare: (Folders) throws -> Void = { _ in }, after: (Folders) throws -> Void = { _ in }
) throws -> (said: [String], refused: String?, readBack: String) {
  try inRepository(["README.md": "kite\n"]) { checkout in
    let folder = (checkout as NSString).deletingLastPathComponent
    let origin = "\(folder)/findings.git"
    let home = "\(folder)/home"
    let seed = "\(folder)/seed"
    try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
    try git(["init", "--quiet", "--initial-branch=main", seed], in: folder)
    try write(findings.merging(["README.md": "findings\n"]) { a, _ in a }, in: seed)
    try commit("findings", in: seed)
    try git(["push", "--quiet", origin, "main"], in: seed)
    try write([".config/one-gate/review.json": "{\"findings\": \"\(origin)\"}\n"], in: home)
    let kite = "\(folder)/kite.git"
    try git(["init", "--quiet", "--bare", "--initial-branch=main", kite], in: folder)
    try git(["remote", "add", "origin", kite], in: checkout)
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    try git(["remote", "set-head", "origin", "main"], in: checkout)
    let folders = Folders(checkout: checkout, origin: origin, home: home)
    try prepare(folders)
    // the lines of a run may come from threads of its own
    let lines = Mutex<[String]>([])
    let say: @Sendable (Line) -> Void = { line in
      switch line {
      case .passed(let text), .failed(let text): lines.withLock { $0.append(text) }
      }
    }
    var refused: String?
    do {
      try review(words, in: checkout, home: home, say: say)
    } catch let error as Refused {
      refused = error.description
    }
    try after(folders)
    // the file whole, as answer trims the end of what git prints
    let back = try readBack.map {
      try gitAnswer(["--git-dir", origin, "show", "main:\($0)"], in: folder) + "\n"
    }
    return (lines.withLock { $0 }, refused, back ?? "")
  }
}

/// A session is shown the open findings of its own repository, each by its id, kind, system and time, the points newest
/// first and a review that failed after them, as its fault is the review's, and how each is closed; another repository's and a closed one are not shown.
@Test func aSessionIsShownTheOpenFindingsOfItsRepositoryAlone() throws {
  let (said, refused, _) = try reviewed(
    ["findings"],
    findings: [
      "kite/range-a-agy-1.md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older"),
      "kite/range-b-agy-1.md": findingFile(raised: "2026-12-21T10:00:00+0800", title: "Newer"),
      "kite/range-c-agy.md": findingFile(
        kind: "failed", raised: "2026-12-01T10:00:00+0800", title: "A review failed"),
      "kite/range-d-agy-1.md": findingFile(
        raised: "2026-12-21T11:00:00+0800", title: "Closed", state: "closed"),
      "reed/range-e-agy-1.md": findingFile(raised: "2026-12-21T12:00:00+0800", title: "Of reed"),
    ])
  #expect(refused == nil)
  let lines = said.joined(separator: "\n").split(separator: "\n").map(String.init)
  #expect(lines.first?.contains("3 open findings of kite, all shown here, in ") == true)
  #expect(lines.first?.contains("one-gate review close <id> mended <commit>") == true)
  #expect(
    Array(lines.dropFirst()) == [
      "- kite/range-b-agy-1 (range, linux, raised 2026-12-21T10:00:00+0800): Newer",
      "- kite/range-a-agy-1 (range, linux, raised 2026-12-20T10:00:00+0800): Older",
      "- kite/range-c-agy (failed, linux, raised 2026-12-01T10:00:00+0800): A review failed",
    ])
}

/// Each machine writes the time in its own zone, so the later of two may be the lesser as text.
@Test func theNewestFindingIsTheOneRaisedLastWhateverTheZoneOfItsMachine() throws {
  func finding(_ id: String, raised: String) throws -> Finding {
    try #require(Finding(id: "kite/\(id)", file: findingFile(raised: raised, title: id)))
  }
  let given = [
    try finding("a-day-before", raised: "2026-12-20T10:00:00+0800"),
    // 01:30 and 02:00 of the 21st in UTC
    try finding("first", raised: "2026-12-21T09:30:00+0800"),
    try finding("second", raised: "2026-12-21T02:00:00+0000"),
    try finding("with-no-time", raised: "some day"),
  ]
  #expect(
    inTheOrderToHandle(given).map(\.title) == ["second", "first", "a-day-before", "with-no-time"])
}

/// `count` open findings of `kite`, one raised each minute, the last of them a review that failed.
private func findingsRaisedEachMinute(_ count: Int) -> [String: String] {
  Dictionary(
    uniqueKeysWithValues: (1...count).map { minute in
      let two = minute < 10 ? "0\(minute)" : "\(minute)"
      return (
        "kite/range-\(two)-agy-1.md",
        findingFile(
          kind: minute == count ? "failed" : "range", raised: "2026-12-20T10:\(two):00+0800",
          title: "Of minute \(minute)")
      )
    })
}

/// The findings are counted by whoever reads the list, so it is whole unless a number is asked for; then the first line
/// says both numbers, and the last, which begins as no finding does, how many are not shown and what shows them. The
/// newest are taken of the points and the failed reviews alike, and those shown stand in the order to handle them: here
/// the newest is a failed review, which stands last.
@Test(
  arguments: [
    (
      ["findings"], 25, "25 open findings of kite, all shown here, in ",
      Array((1...24).reversed()) + [25], nil
    ),
    (
      ["findings", "--newest", "3"], 25, "25 open findings of kite, the newest 3 shown here, in ",
      [24, 23, 25], "Not shown: 22 more open findings. one-gate review findings lists all 25."
    ),
    (
      ["findings", "--newest", "2"], 3, "3 open findings of kite, the newest 2 shown here, in ",
      [2, 3], "Not shown: 1 more open finding. one-gate review findings lists all 3."
    ),
    (
      ["findings", "--newest", "3"], 3, "3 open findings of kite, all shown here, in ", [2, 1, 3],
      nil
    ),
    (["findings", "--newest", "10"], 1, "1 open finding of kite, all shown here, in ", [1], nil),
  ] as [([String], Int, String, [Int], String?)])
func theListIsWholeUnlessTheNewestAreAskedForAndSaysWhatItLeavesOut(
  words: [String], open: Int, first: String, minutes: [Int], last: String?
) throws {
  let (said, refused, _) = try reviewed(words, findings: findingsRaisedEachMinute(open))
  #expect(refused == nil)
  let lines = said.joined(separator: "\n").split(separator: "\n").map(String.init)
  #expect(lines.first?.hasPrefix("one-gate review: \(first)") == true, "\(lines.first ?? "")")
  let listed = lines.filter { $0.hasPrefix("- ") }
  #expect(listed.map { $0.split(separator: " ").last.flatMap { Int($0) } } == minutes)
  #expect(Array(lines.dropFirst(1 + listed.count)) == (last.map { [$0] } ?? []))
}

/// A word the list does not take is refused with the ways it is called, and --all, which it once took, with
/// what does its work now.
@Test(arguments: [
  (
    ["findings", "--all"],
    "one-gate review findings takes no --all, as it lists every open finding by itself: "
  ),
  (["findings", "--newest"], "--newest takes one number, 1 or more, and was given nothing: "),
  (["findings", "--newest", "0"], "--newest takes one number, 1 or more, and was given 0: "),
  (["findings", "--newest", "ten"], "--newest takes one number, 1 or more, and was given ten: "),
  (
    ["findings", "--newest", "3", "4"], "--newest takes one number, 1 or more, and was given 3 4: "
  ),
  (["findings", "10"], "one-gate review findings takes no 10: "),
])
func aWordTheListDoesNotTakeIsRefusedWithTheWaysItIsCalled(words: [String], why: String) throws {
  let (said, refused, _) = try reviewed(words, findings: findingsRaisedEachMinute(2))
  #expect(said == [])
  #expect(
    refused
      == "\(why)run one-gate review findings for every open finding, with --not-reviewed after it for those that lie in "
      + "paths that are not reviewed or --not-taken-up for those closed as not taken up, and with --newest <n> last for the "
      + "newest n of them; --raised alone lists what this project raised of other repositories")
}

/// A file a killed run wrote in OneGate's clone, which origin changed since, is put back as origin has it, and so is a
/// file of nobody's.
@Test func whatAKilledRunLeftInTheCloneGivesWayToOrigin() throws {
  let id = "kite/range-a-agy-1"
  let (said, refused, _) = try reviewed(
    ["findings"],
    findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    prepare: { folders in
      try review(["findings"], in: folders.checkout, home: folders.home, say: { _ in })
      let clone = "\(folders.home)/\(findingsCloneInHome)"
      try write(
        ["\(id).md": "left by a run that was killed\n", "kite/stray.md": "a stray\n"], in: clone)
      let seed = "\(folders.home)/../seed"
      try write(
        ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Renamed")], in: seed)
      try commit("renamed", in: seed)
      try git(["push", "--quiet", folders.origin, "main"], in: seed)
    })
  #expect(refused == nil, "\(refused ?? "")")
  #expect(said.last?.contains("): Renamed") == true, "\(said)")
}

/// A file of the repository of findings that is no finding is refused by its path, not passed over.
@Test func aFileThatIsNoFindingIsRefusedByItsPath() throws {
  let (_, refused, _) = try reviewed(
    ["findings"], findings: ["kite/range-a-agy-1.md": "state: open\n# A title\n"])
  #expect(refused?.contains("/kite/range-a-agy-1.md, in ") == true, "\(refused ?? "no refusal")")
  #expect(refused?.contains("is no finding: a finding's file is a line ---") == true)
}

/// OneGate's clone of another repository than the machine's file names is refused, with what to delete.
@Test func aCloneOfAnotherOriginIsRefused() throws {
  var first = ""
  let (_, refused, _) = try reviewed(["findings"], findings: [:]) { folders in
    try review(["findings"], in: folders.checkout, home: folders.home, say: { _ in })
    first = folders.origin
    try write(
      [".config/one-gate/review.json": "{\"findings\": \"\(folders.origin)-other\"}\n"],
      in: folders.home)
  }
  #expect(
    refused?.contains(
      "is a clone of \(first), and the machine's file \(reviewFileInHome) names \(first)-other")
      == true,
    "\(refused ?? "no refusal")")
  #expect(refused?.hasSuffix("which one-gate makes again") == true)
}

/// A finding is closed by its id, or by the path of its file in OneGate's clone, as a session reads it there.
@Test(arguments: [
  "kite/range-a-agy-1.md", "/home/someone/\(findingsCloneInHome)/kite/range-a-agy-1.md",
])
func aFindingIsClosedByThePathOfItsFile(given: String) throws {
  let (said, refused, _) = try reviewed(
    ["close", given, "no-fault", "why"],
    findings: [
      "kite/range-a-agy-1.md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")
    ])
  #expect(refused == nil, "\(refused ?? "")")
  #expect(said.last?.contains("closed kite/range-a-agy-1 as no-fault") == true)
}

/// Closing a finding as mended by a commit of the checkout writes its state, its outcome with the commit whole, the
/// time and the words of its end, and pushes that to origin's main.
@Test func aFindingClosedAsMendedIsPushedWithTheCommitWhole() throws {
  let id = "kite/range-a-agy-1"
  let file = findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")
  var mending = ""
  let (said, refused, back) = try reviewed(
    ["close", id, "mended", "HEAD"], findings: ["\(id).md": file], readBack: "\(id).md"
  ) { folders in mending = try gitAnswer(["rev-parse", "HEAD"], in: folders.checkout) }
  #expect(refused == nil, "\(refused ?? "")")
  #expect(said.last?.contains("closed \(id) as mended \(mending), pushed to ") == true)
  let closedAt = try #require(
    back.firstMatch(of: /\nclosed: (\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d{4})\n/))
  #expect(
    back
      == file.replacingOccurrences(of: "state: open", with: "state: closed")
      .replacingOccurrences(
        of: "raised: 2026-12-20T10:00:00+0800\n",
        with:
          "raised: 2026-12-20T10:00:00+0800\noutcome: mended \(mending)\nclosed: \(closedAt.output.1)\n"
      )
      .replacingOccurrences(
        of: "A run that shows it.\n",
        with:
          "A run that shows it.\n\n## Closed at \(closedAt.output.1)\n\nHeld, and mended in commit \(mending).\n"
      ))
}

/// Git warns of a folder of objects the checkout borrows from that is gone, and names the commit all the same.
@Test func aFindingIsClosedByACommitOfACheckoutOfWhichGitWarns() throws {
  let id = "kite/range-a-agy-1"
  var mending = ""
  let (said, refused, back) = try reviewed(
    ["close", id, "mended", "HEAD"],
    findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    readBack: "\(id).md"
  ) { folders in
    mending = try gitAnswer(["rev-parse", "HEAD"], in: folders.checkout)
    try write(
      [".git/objects/info/alternates": "\(folders.home)/gone\n"], in: folders.checkout)
  }
  #expect(refused == nil, "\(refused ?? "")")
  #expect(said.last?.contains("closed \(id) as mended \(mending), pushed to ") == true, "\(said)")
  #expect(back.contains("\noutcome: mended \(mending)\n"), "\(back)")
}

/// The commit may stand in the folder of objects that is gone, so it is not said to be none.
@Test func aFindingIsNotClosedByACommitThatMayBeInABorrowedFolderThatIsGone() throws {
  let id = "kite/range-a-agy-1"
  let (_, refused, back) = try reviewed(
    ["close", id, "mended", "abcdef1"],
    findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    readBack: "\(id).md"
  ) { folders in
    try write(
      [".git/objects/info/alternates": "\(folders.home)/gone\n"], in: folders.checkout)
  }
  let said = refused ?? ""
  #expect(
    said.hasPrefix("nothing closed: whether abcdef1 is a commit is not known in "), "\(said)")
  #expect(said.contains("/gone"), "\(said)")
  #expect(!back.contains("outcome:"), "\(back)")
}

/// A finding closed as no fault says why at its end, the words given after no-fault joined.
@Test func aFindingClosedAsNoFaultSaysWhy() throws {
  let id = "kite/range-a-agy-1"
  let (_, refused, back) = try reviewed(
    ["close", id, "no-fault", "the", "test reads another file"],
    findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    readBack: "\(id).md")
  #expect(refused == nil, "\(refused ?? "")")
  #expect(back.contains("\noutcome: no-fault\n"))
  #expect(back.hasSuffix("\n\nDid not hold: the test reads another file\n"), "\(back)")
}

/// A push that origin refuses though no other came first closes nothing and is not tried again: the refusal has git's words
/// and says to run the command again, which then closes it, as what the first left in OneGate's clone is gone.
@Test func aRefusedPushClosesNothingAndTheSameCommandAgainCloses() throws {
  let id = "kite/range-a-agy-1"
  let words = ["close", id, "no-fault", "why"]
  var between = ""
  var inTheClone = ""
  let (_, refused, back) = try reviewed(
    words, findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    readBack: "\(id).md",
    prepare: { folders in
      try write(
        ["pre-receive": "#!/bin/sh\necho tried >>tried; echo no push is taken today >&2\nexit 1\n"],
        in: "\(folders.origin)/hooks")
      try makeExecutable("\(folders.origin)/hooks/pre-receive")
    },
    after: { folders in
      between = try gitAnswer(
        ["--git-dir", folders.origin, "show", "main:\(id).md"], in: folders.home)
      inTheClone = try String(
        contentsOfFile: "\(folders.home)/\(findingsCloneInHome)/\(id).md", encoding: .utf8)
      let tried = try String(contentsOfFile: "\(folders.origin)/tried", encoding: .utf8)
      #expect(tried == "tried\n")
      try FileManager.default.removeItem(atPath: "\(folders.origin)/hooks/pre-receive")
      try review(words, in: folders.checkout, home: folders.home, say: { _ in })
    })
  #expect(refused?.contains("no push is taken today") == true, "\(refused ?? "no refusal")")
  #expect(
    refused?.contains(
      "no other push came first: mend what git's words name, then run the same command again")
      == true,
    "\(refused ?? "no refusal")")
  #expect(between.contains("state: open"))
  #expect(inTheClone.contains("state: open"))
  #expect(back.contains("state: closed"))
  #expect(back.components(separatedBy: "## Closed at ").count == 2)
}

/// Each mistake in a close is refused and nothing is pushed: a commit the checkout lacks, another repository's
/// finding, one that is not there, one closed as that outcome already, a commit origin does not hold, and no outcome.
@Test(
  arguments: [
    (["close", "kite/range-a-agy-1", "mended", "abcdef1"], "there is no commit abcdef1 in "),
    (
      ["close", "kite/range-a-agy-1", "mended", "HEAD"],
      "is on no branch of origin: push it, then close"
    ),
    (
      ["close", "reed/range-e-agy-1", "no-fault", "why"],
      "is a finding of reed, and this checkout is of kite"
    ),
    (["close", "kite/range-z-agy-1", "no-fault", "why"], "there is no "),
    (
      ["close", "kite/range-d-agy-1", "no-fault", "why"],
      "was closed as no-fault already, at 2026-12-21T11:00:00+0800"
    ),
    (["close", "kite/range-a-agy-1", "fixed"], "`fixed` says no outcome"),
    (["close", "kite/range-a-agy-1", "no-fault", " "], "no-fault takes why it is none"),
    (["close", "../x", "no-fault", "why"], "is no finding's id"),
    (["close", "kite/.range-a-agy-1", "no-fault", "why"], "is no finding's id"),
  ])
func aMistakenCloseIsRefusedAndNothingIsPushed(words: [String], refusal: String) throws {
  var closed = findingFile(raised: "2026-12-21T11:00:00+0800", title: "Closed", state: "closed")
  closed = closed.replacingOccurrences(
    of: "system: linux\n",
    with: "system: linux\noutcome: no-fault\nclosed: 2026-12-21T11:00:00+0800\n")
  closed = closed.replacingOccurrences(
    of: "raised: 2026-12-21T11:00:00+0800\n", with: "raised: 2026-12-21T09:00:00+0800\n")
  let (_, refused, back) = try reviewed(
    words,
    findings: [
      "kite/range-a-agy-1.md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older"),
      "kite/range-d-agy-1.md": closed,
      "reed/range-e-agy-1.md": findingFile(raised: "2026-12-21T12:00:00+0800", title: "Of reed"),
    ], readBack: "kite/range-a-agy-1.md"
  ) { folders in
    // a commit of the checkout that origin does not hold
    try write(["mend.txt": "mended\n"], in: folders.checkout)
    try commit("mends it", in: folders.checkout)
  }
  #expect(refused?.contains(refusal) == true, "\(refused ?? "no refusal")")
  #expect(refused?.hasPrefix("nothing closed: ") == true)
  #expect(back.contains("state: open"))
}

/// With no machine's file, or one with a key it does not read, nothing runs, and the refusal gives the text to write.
@Test(arguments: [nil, "{\"findings\": \"x\", \"finding\": \"y\"}", "[]"] as [String?])
func aMachineFileThatIsNotThereOrWrongIsRefusedWithWhatToWrite(file: String?) throws {
  let (_, refused, _) = try reviewed(["findings"], findings: [:]) { folders in
    try FileManager.default.removeItem(atPath: "\(folders.home)/.config/one-gate/review.json")
    if let file { try write([".config/one-gate/review.json": file], in: folders.home) }
  }
  #expect(
    refused?.contains(
      "review.json as a JSON object of \"findings\": \"<the git address of the private repository of findings>\""
    )
      == true,
    "\(refused ?? "no refusal")")
}
