import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  private let port = (path: "port/", why: "the port stands still")

  /// What a reviewer does that reads its whole part and raises nothing, once it has kept its prompt and the part's list in the
  /// home.
  private let readsItsPart = """
    printf %s "$last" >"$home/prompt"; cp "$part/files.txt" "$home/files"
    echo 'Not read: none'; echo 'Points raised: 0'
    """

  /// One that raises a point about `file` and says that it did not read `unread`.
  private func raisesOnePoint(about file: String, notReading unread: String) -> String {
    """
    cp "$part/files.txt" "$home/files"; rm -f "$home/raised"
    [ ! -f "$part/raised.txt" ] || cp "$part/raised.txt" "$home/raised"
    printf '# The wrong word\\n\\nWhere: \(file)\\n' >"$found/1.md"
    mkdir "$found/1"; echo 'exit 1' >"$found/1/proof.sh"
    echo 'Not read: \(unread)'; echo 'Points raised: 1'
    """
  }

  extension ReviewedRepository {
    /// A file of the home that the last reviewer wrote, by its lines; empty where it wrote none.
    fileprivate func kept(_ name: String) throws -> [String] {
      let file = "\(home)/\(name)"
      guard FileManager.default.fileExists(atPath: file) else { return [] }
      defer { try? FileManager.default.removeItem(atPath: file) }
      return try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n").map(
        String.init)
    }

    /// The lines noted on `commit` that are of a part.
    fileprivate func parts(on commit: String) throws -> [String] {
      try noted(on: commit).filter { $0.contains(" read-part-") }
    }

    /// The entries of the paths that are not reviewed taken away, `daysAgo`, and that range reviewed: its last commit, and
    /// what was said.
    fileprivate func opened(daysAgo: Int = 0) throws -> (commit: String, text: String) {
      let commit = try pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened", daysAgo: daysAgo)
      let (end, text) = try review("range", by: findsNothing)
      try #require(end == .exited(0), "\(text)")
      return (commit, text)
    }
  }

  /// Bytes of which one file is most of a part and no two fit in one.
  private let large = String(repeating: "a line of the port\n", count: 9000)

  /// What stood unread while nobody was asked about it is read once the entry goes, as no later range holds it: by turns of
  /// their own after the range's, each with the whole tree, the list of its files, and the commits that were passed over.
  @Test func aPathIsReadWholeInPartsOnceItsEntryGoes() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let changed = try reviewed.pushed(
        [
          "port/a.txt": large, "port/large.txt": large, "port/other.txt": large, "app/c.txt": "d\n",
        ],
        "The port moves")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let (opened, text) = try reviewed.opened()
      #expect(
        text.contains(
          "port/ went from \"not-reviewed\" in \(opened.prefix(12)) and is read whole as it stood there: 3 of 3 parts "
            + "open, the next due for fake at "), "\(text)")
      #expect(try reviewed.promptGiven()?.contains("/review/part") == false)
      #expect(try reviewed.parts(on: opened) == [])

      var given: [[String]] = []
      for part in 1...3 {
        let (end, text) = try reviewed.review(
          "range",
          by: "[ -f \"$copy/app/c.txt\" ] || exit 8; ls \"$part/commits\" >\"$home/patches\"\n"
            + "cat \"$part\"/commits/* >\"$home/patch\" 2>/dev/null\n" + readsItsPart)
        #expect(end == .exited(0), "\(text)")
        given.append(try reviewed.kept("files"))
        let prompt = try #require(try reviewed.promptGiven(), "\(text)")
        #expect(prompt.contains("in 3 parts. Yours is part \(part): "), "\(prompt)")
        #expect(
          prompt.contains(" You have 90 minutes, and are ended then: "),
          "\(prompt)")
        let (patches, patch) = (try reviewed.kept("patches"), try reviewed.kept("patch"))
        #expect(patches == ["0001-\(changed.prefix(12)).patch"], "\(text)")
        // of its own files alone
        #expect(!patch.contains { $0.contains("app/c.txt") })
        #expect(
          text.contains(
            part < 3
              ? "is read whole as it stood there: \(3 - part) of 3 parts open"
              : "port/ is read whole as it stood at "), "\(text)")
      }
      #expect(
        given == [
          ["port/a.txt", "port/deep/b.txt"], ["port/large.txt"], ["port/other.txt"],
        ])
      #expect(
        try reviewed.parts(on: opened)
          == (1...3).map { "fake a-model read-part-\($0)-of-3 port/ \(opened) 0" })
      let after = try reviewed.review("range")
      #expect(after.end == .exited(0), "\(after.text)")
      #expect(!after.text.contains("port/"), "\(after.text)")
    }
  }

  /// A turn that did not read a file is not taken for one that did, whatever it raised: its points are kept, the file is given
  /// alone the next time with what was raised, and the third turn that leaves it is told to the session and is the last until
  /// someone asks.
  @Test func aPartThatWasNotReadWholeIsReadAgainOfWhatIsLeft() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened(daysAgo: 9)
      for turn in 1...3 {
        let (end, text) = try reviewed.review(
          "range",
          by: "echo 'What I say of turn \(turn).'; "
            + raisesOnePoint(about: "port/a.txt", notReading: "port/deep/b.txt"))
        #expect(end == .exited(1), "\(text)")
        #expect(text.contains("it did not read 1 of the \(turn == 1 ? 2 : 1) files"), "\(text)")
        #expect(
          text.contains(
            turn < 3
              ? "files it left unread are due again a day later"
              : "files it left unread are read again only once someone asks"), "\(text)")
        #expect(
          try reviewed.kept("files")
            == (turn == 1 ? ["port/a.txt", "port/deep/b.txt"] : ["port/deep/b.txt"]))
        #expect(
          try reviewed.kept("raised")
            == Array(repeating: "The wrong word", count: turn - 1), "\(text)")
        #expect(try reviewed.kept("told").isEmpty == (turn < 3), "\(text)")
        if turn == 2 {
          // a day has to pass, though the commit's was long over
          let waited = try reviewed.review("waiting", "--each", reviewed.folder, by: readsItsPart)
          #expect(waited.end == .exited(0), "\(waited.text)")
          #expect(try reviewed.kept("files") == [], "\(waited.text)")
        }
      }
      let lines = try reviewed.parts(on: opened)
      try #require(lines.count == 3)
      #expect(lines[0].hasPrefix("fake a-model read-part-1-of-1 port/ \(opened) failed at "))
      #expect(lines[0].hasSuffix("; not read: [\"port/deep/b.txt\"]"), "\(lines)")
      #expect(lines[1].hasSuffix("; not read: all"), "\(lines)")
      let id = "kite/read-\(opened.prefix(12))-fake-"
      #expect(try reviewed.idsOfTheFindings() == (1...3).map { id + String($0) })
      let finding = try reviewed.ofTheFindings("show", "main:\(id)1.md")
      #expect(finding.contains("\nkind: path\n"), "\(finding)")
      #expect(finding.contains("\npart: 1 of 1\nnote: \(lines[0])\n"), "\(finding)")
      #expect(try reviewed.ofTheFindings("show", "main:\(id)1/proof.sh") == "exit 1")
      // each finding names the answer of its own turn, though the part had others since
      let answer = try #require(finding.firstMatch(of: /whole answer is on \S+ at `([^`]+)`/))
      let kept = try String(contentsOfFile: String(answer.output.1), encoding: .utf8)
      #expect(kept.hasPrefix("What I say of turn 1."), "\(kept)")
      #expect(kept.hasSuffix("left unread:\nport/deep/b.txt\n"), "\(kept)")

      let said = try reviewed.review("range", by: readsItsPart)
      #expect(said.text.contains("part 1 only once someone asks, as 3 turns left"), "\(said.text)")
      #expect(said.end == .exited(0), "\(said.text)")
      #expect(try reviewed.kept("files") == ["port/deep/b.txt"])
      #expect(said.text.contains("port/ is read whole as it stood at "), "\(said.text)")
    }
  }

  /// The session is told the file by its name, as it alone can say why nobody reads it.
  @Test func theFileThatNoTurnReadsIsToldByItsName() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      _ = try reviewed.opened()
      for _ in 1...3 {
        let turn = try reviewed.review(
          "range", by: "echo 'Not read: port/a.txt'; echo 'Points raised: 0'")
        try #require(turn.end == .exited(1), "\(turn.text)")
      }
      let told = try reviewed.kept("told")
      #expect(told.contains("- port/a.txt"), "\(told)")
      #expect(!told.contains("- port/deep/b.txt"), "\(told)")
      // nobody asks, and a year later it is still given none
      let waited = try reviewed.review("waiting", "--each", reviewed.folder, by: readsItsPart)
      #expect(waited.text.contains("part 1 only once someone asks"), "\(waited.text)")
      #expect(try reviewed.kept("files") == [], "\(waited.text)")
    }
  }

  /// Where nothing says what was read, nothing was: each file is given again, and what was raised is kept.
  @Test(arguments: [
    ("echo 'Points raised: 1'", "its answer has no line that says which files"),
    ("echo 'Not read: app/c.txt'; echo 'Points raised: 1'", "or one that names none of them"),
    ("echo 'Not read: none'; exit 9", "the reviewer ended with "),
    ("echo 'Not read: none'; echo 'Points raised: 2'", "is not what its last line says"),
  ])
  func aTurnThatDoesNotSayWhatItReadReadNothing(answer: String, why: String) throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      let (end, text) = try reviewed.review(
        "range", by: "printf '# A title\\n\\nWhere: port/a.txt\\n' >\"$found/1.md\"; \(answer)")
      #expect(end == .exited(1), "\(text)")
      let line = try #require(try reviewed.parts(on: opened).first, "\(text)")
      #expect(line.contains(why), "\(line)")
      #expect(line.hasSuffix("; not read: all"), "\(line)")
      #expect(try reviewed.idsOfTheFindings().count == 1, "\(text)")
      let again = try reviewed.review("range", by: readsItsPart)
      #expect(again.end == .exited(0), "\(again.text)")
      #expect(try reviewed.kept("files") == ["port/a.txt", "port/deep/b.txt"])
    }
  }

  /// The unit of the sandbox is not known to be stopped, so the reviewer may still write: nothing that it wrote is read, and the
  /// turn left each file.
  @Test func nothingIsReadOfATurnWhoseReviewerMayStillWrite() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      try reviewed.letNoStopSucceed()
      let (end, text) = try reviewed.review(
        "range", by: raisesOnePoint(about: "port/a.txt", notReading: "none"))
      #expect(end == .exited(1), "\(text)")
      let line = try #require(try reviewed.parts(on: opened).first, "\(text)")
      #expect(line.hasSuffix("; not read: all"), "\(line)")
      #expect(text.contains(" is not known to be stopped, as systemctl --user stop"), "\(text)")
      #expect(try reviewed.idsOfTheFindings() == [], "\(text)")
    }
  }

  /// A folder of proofs that cannot be read takes no point with it, and is no fault of what the turn says that it read.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root may read a file whatever its rights, so none is refused: run this test as another user")
  )
  func aFolderOfATurnsProofsThatCannotBeReadLosesNoPoint() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      let (end, text) = try reviewed.review(
        "range",
        by: raisesOnePoint(about: "port/a.txt", notReading: "none")
          + "\nchmod 0 \"$found/1\"")
      #expect(end == .exited(0), "\(text)")
      let line = try #require(try reviewed.parts(on: opened).first, "\(text)")
      #expect(line.hasSuffix(" 1"), "\(line)")
      let point = try #require(try reviewed.idsOfTheFindings().first, "\(text)")
      let finding = try reviewed.ofTheFindings("show", "main:\(point).md")
      #expect(
        finding.contains("Left out of the answer: found/1/, which cannot be read: "), "\(finding)")
    }
  }

  /// What is pushed as a proof is what was looked at, though a link stands in its place by then.
  @Test func aLinkThatComesInThePlaceOfATurnsProofIsNotPushed() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      _ = try reviewed.opened()
      try reviewed.letALinkComeInTheProofsPlace()
      let (end, text) = try reviewed.review(
        "range", by: raisesOnePoint(about: "port/a.txt", notReading: "none"))
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.kept("links") == ["put"], "\(text)")
      let point = try #require(try reviewed.idsOfTheFindings().first, "\(text)")
      #expect(try reviewed.ofTheFindings("show", "main:\(point)/proof.sh") == "exit 1", "\(text)")
    }
  }

  /// A spent quota says nothing of a file, so it is none of the three turns, delays nothing, and is noted nowhere where the
  /// turn had written nothing by then.
  @Test func aSpentQuotaIsNoTurnThatLeftAFile() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened(daysAgo: 2)
      for _ in 1...3 {
        let (end, text) = try reviewed.review(
          "waiting", "--each", reviewed.folder, by: "echo 'QUOTA SPENT'; exit 1")
        #expect(end == .exited(0), "\(text)")
        #expect(
          text.contains(
            "fake's quota is spent, so part 1 of 1 of port/ at \(opened.prefix(12)) of kite is not read to its end, and "
              + "it is due as it was: the next run tries it again; nothing is noted, and the answer is "
          ),
          "\(text)")
      }
      #expect(try reviewed.parts(on: opened) == [])
      #expect(try reviewed.idsOfTheFindings() == [])
      #expect(try reviewed.kept("told") == [])
    }
  }

  /// What a turn had found before its reviewer's quota was spent is kept, with the note that names it, and the part is due
  /// as it was, with all its files.
  @Test func thePointsOfATurnThatASpentQuotaEndedAreKept() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened(daysAgo: 2)
      let found = raisesOnePoint(about: "port/a.txt", notReading: "none")
      let spent = found.replacing("echo 'Points raised: 1'", with: "echo 'QUOTA SPENT'; exit 1")
      try #require(spent != found, "\(found)")
      let (end, text) = try reviewed.review("waiting", "--each", reviewed.folder, by: spent)
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains("the next run tries it again; the 1 points it had written by then are kept"),
        "\(text)")
      let id = "kite/read-\(opened.prefix(12))-fake-1"
      #expect(try reviewed.idsOfTheFindings() == [id], "\(text)")
      #expect(try reviewed.parts(on: opened).count == 1, "\(text)")
      let next = try reviewed.review("waiting", "--each", reviewed.folder, by: readsItsPart)
      #expect(next.end == .exited(0), "\(next.text)")
      let lines = try reviewed.parts(on: opened)
      #expect(lines.count == 2, "\(next.text)")
      #expect(lines.last?.hasSuffix(" 0") == true, "\(lines)")
    }
  }

  /// In the timer's run a range that is due has its turn first, then the parts have theirs, one after the other, a day after
  /// the commit they are read at.
  @Test func theTimersRunReadsThePartsOnceNoRangeIsDue() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      _ = try reviewed.pushed(["port/a.txt": large, "port/b.txt": large], "The port", daysAgo: 5)
      let (opened, _) = try reviewed.opened(daysAgo: 4)
      let tip = try reviewed.pushed(["app/c.txt": "d\n"], "The app", daysAgo: 3)
      // one that reads a range or a part, by whether it is given a part's list
      let (end, text) = try reviewed.waiting(
        by: """
          if [ -z "$part" ]; then echo range >>"$home/order"; \(findsNothing)
          else echo part >>"$home/order"; \(readsItsPart)
          fi
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.kept("order") == ["range", "part", "part"], "\(text)")
      #expect(try reviewed.noted(on: tip).count == 1, "\(text)")
      #expect(try reviewed.parts(on: opened).count == 2, "\(text)")
      #expect(text.contains(": 2 of 2 parts open"), "\(text)")
      #expect(text.contains("fake: parts of paths 2, ranges 1"), "\(text)")
    }
  }

  @Test func aPartIsNotDueBeforeADayIsOver() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      let (end, text) = try reviewed.review(
        "waiting", "--each", reviewed.folder, by: readsItsPart)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.parts(on: opened) == [], "\(text)")
      #expect(text.contains("1 of 1 part open, the next due for fake at "), "\(text)")
    }
  }

  /// What nobody is to review is read by nobody: an entry that comes back ends the parts of its files, and leaves the others.
  @Test func anEntryThatComesBackEndsThePartsLeft() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      _ = try reviewed.opened()
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [("port/deep/", "it is made")])], "A half")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let half = try reviewed.review("range", by: "\(readsItsPart); exit 1")
      #expect(try reviewed.kept("files") == ["port/a.txt"], "\(half.text)")
      let prompt = try #require(try reviewed.promptGiven())
      #expect(
        prompt.contains("each of which an earlier turn read or an entry names again"), "\(prompt)")
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [port])], "The port stands still again")
      let back = try reviewed.review("range", by: findsNothing)
      #expect(back.end == .exited(0), "\(back.text)")
      let (end, text) = try reviewed.review("range")
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains(
          "and 1 of its 1 part is read by nobody, as \"not-reviewed\" names its files again"),
        "\(text)")
    }
  }

  /// A path that goes again is read as it stands then, with what the read before left.
  @Test func aPathThatGoesASecondTimeIsReadAsItStandsThen() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let first = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      try #require(try reviewed.review("range").end == .exited(0))
      _ = try reviewed.opened()
      _ = try reviewed.pushed(["one-gate.json": describedGate(notReviewing: [port])], "Closed")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let second = try reviewed.pushed(["port/a.txt": "c\n"], "The port again")
      try #require(try reviewed.review("range").end == .exited(0))
      let (opened, _) = try reviewed.opened()
      let patches = "ls \"$part/commits\" >\"$home/patches\"; "
      let (end, text) = try reviewed.review("range", by: patches + readsItsPart)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.parts(on: opened).count == 1, "\(text)")
      #expect(
        try reviewed.kept("patches") == [
          "0001-\(first.prefix(12)).patch", "0002-\(second.prefix(12)).patch",
        ])
      #expect(!(try reviewed.review("range")).text.contains("port/"))
    }
  }

  /// A start noted by hand past commits that no range has reviewed hides none of them: the next range holds them, and what an
  /// entry freed of them is read once it goes.
  @Test func aStartNotedByHandHidesNoCommitBeforeIt() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, first in
      let skipped = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let start = try reviewed.pushed(["app/c.txt": "d\n"], "The app")
      try reviewed.note("fake a-model start \(start)", on: start)
      let (opened, _) = try reviewed.opened()
      #expect(
        try reviewed.noted(on: opened).contains("fake a-model range \(first)..\(opened) 0"))
      let (end, text) = try reviewed.review(
        "range", by: "ls \"$part/commits\" >\"$home/patches\"; \(readsItsPart)")
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.kept("patches") == [], "\(text)")
      #expect(try reviewed.parts(on: opened).count == 1, "\(text)")
      #expect(!skipped.isEmpty)
    }
  }

  /// The points are pushed first and the line after, so a run that ended between the two left points whose part would be read
  /// again, and raised twice.
  @Test func aTurnWhosePointsStandWithNoNoteIsNotedAndNotReadAgain() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      let notes = ["--git-dir", "\(reviewed.folder)/kite.git"]
      let ref = "refs/notes/commit-review/fake"
      let before = try gitAnswer(notes + ["rev-parse", ref], in: reviewed.folder)
      let turn = try reviewed.review(
        "range", by: raisesOnePoint(about: "port/a.txt", notReading: "none"))
      try #require(turn.end == .exited(0), "\(turn.text)")
      _ = try reviewed.kept("files")
      let noted = try reviewed.parts(on: opened)
      #expect(noted == ["fake a-model read-part-1-of-1 port/ \(opened) 1"])
      try git(notes + ["update-ref", ref, before], in: reviewed.folder)
      let (end, text) = try reviewed.review("range", by: readsItsPart)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.parts(on: opened) == noted, "\(text)")
      #expect(try reviewed.kept("files") == [], "\(text)")
      #expect(try reviewed.idsOfTheFindings().count == 1)
    }
  }

  /// Parts that an entry ended stay ended when it goes: its own path is read then, a wider one's too, and no file twice.
  @Test func thePartsThatAnEntryEndedStayEnded() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (first, _) = try reviewed.opened()
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [("./", "it stands still")])], "All of it")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let (second, _) = try reviewed.opened()
      let turn = try reviewed.review("range", by: readsItsPart)
      #expect(turn.end == .exited(0), "\(turn.text)")
      #expect(try reviewed.kept("files").contains("app/c.txt"), "\(turn.text)")
      #expect(try reviewed.parts(on: second).count == 1, "\(turn.text)")
      let after = try reviewed.review("range", by: readsItsPart)
      #expect(try reviewed.kept("files") == [], "\(after.text)")
      #expect(try reviewed.parts(on: first) == [], "\(after.text)")
      #expect(!after.text.contains("port/"), "\(after.text)")
    }
  }

  /// The commit in which the entry goes again may wait for its range: the tree of the time before is read by nobody meanwhile.
  @Test func anEndedPartIsNotReadWhileTheNextRangeWaits() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (first, _) = try reviewed.opened(daysAgo: 9)
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [port])], "Closed", daysAgo: 5)
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      _ = try reviewed.pushed(["one-gate.json": describedGate(notReviewing: [])], "Opened again")
      let (end, text) = try reviewed.review("waiting", "--each", reviewed.folder, by: readsItsPart)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.parts(on: first) == [], "\(text)")
    }
  }

  /// The start of a reviewer that is new past the commit that took the entry away hides neither: the range that begins where
  /// the first reviewer's ended holds that commit, and the path is read.
  @Test func anEntryThatWentBeforeTheStartOfANewReviewerIsReadToo() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let start = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [])], "The port is opened")
      try reviewed.note("other a-model start \(start)", on: start, by: "other")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let (end, text) = try reviewed.review("range", by: readsItsPart)
      #expect(end == .exited(0), "\(text)")
      #expect(
        try reviewed.parts(on: start) == ["fake a-model read-part-1-of-1 port/ \(start) 0"],
        "\(text)")
      // nor is it read again for a start that is noted later
      let later = try reviewed.pushed(["app/c.txt": "d\n"], "The app")
      try reviewed.note("other a-model start \(later)", on: later, by: "other")
      _ = try reviewed.kept("files")
      let after = try reviewed.review("range", by: findsNothing)
      #expect(after.end == .exited(0), "\(after.text)")
      #expect(!after.text.contains("port/"), "\(after.text)")
    }
  }

  /// The one message of a part that waits until someone asks is sent before the line that makes it wait: a note that was not
  /// pushed has the turn again, and so the message.
  @Test func aPartThatWaitsForSomeoneIsToldThoughItsNoteIsNot() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      let cut = "echo 'Not read: port/a.txt'; echo 'Points raised: 0'"
      for _ in 1...2 {
        let turn = try reviewed.review("range", by: cut)
        try #require(turn.end == .exited(1), "\(turn.text)")
      }
      let hook = "hooks/pre-receive"
      let origin = "\(reviewed.folder)/kite.git"
      try write([hook: "#!/bin/sh\nexit 1\n"], in: origin)
      try makeExecutable("\(origin)/\(hook)")
      let third = try reviewed.review("range", by: cut)
      #expect(third.end == .exited(1), "\(third.text)")
      #expect(try reviewed.kept("told").contains("- port/a.txt"), "\(third.text)")
      #expect(try reviewed.parts(on: opened).count == 2, "\(third.text)")
    }
  }

  /// Origin refuses the findings of a turn once and takes the note of its failure: the turn has that end alone, and nothing
  /// is kept. What the run prints of the refusal gives the command for a folder that stands, and names none.
  @Test func aTurnWhoseFailureGotToOriginKeepsNothingToBeSent() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      try reviewed.refuseTheFindingsOnce()
      let (end, text) = try reviewed.review(
        "range", by: raisesOnePoint(about: "port/a.txt", notReading: "none"))
      #expect(end == .exited(1), "\(text)")
      try #require(reviewed.hasRefusedTheFindings(), "\(text)")
      let lines = try reviewed.parts(on: opened)
      try #require(lines.count == 1, "\(lines)")
      #expect(lines[0].contains(" failed at "), "\(lines)")
      #expect(try reviewed.idsOfTheFindings() == [], "\(text)")
      #expect(text.contains("not now"), "\(text)")
      #expect(try reviewed.keptReviews() == [], "\(text)")
      #expect(
        text.contains("run one-gate review send <that folder> in a checkout of kite"), "\(text)")
      #expect(!text.contains(/-[0-9a-f]{8}\.unsent/), "\(text)")
    }
  }

  /// A program that does not take the message leaves it to whoever ran the command, who is told so once the turn is noted.
  @Test func aMessageThatNobodyTookIsSaidWithTheTurnNoted() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let (opened, _) = try reviewed.opened()
      try write(["tell": "#!/bin/sh\nexit 9\n"], in: reviewed.home)
      try makeExecutable("\(reviewed.home)/tell")
      for turn in 1...3 {
        let (end, text) = try reviewed.review(
          "range", by: "echo 'Not read: port/a.txt'; echo 'Points raised: 0'")
        #expect(end == .exited(1), "\(text)")
        #expect(text.contains("the turn is noted, and ") == (turn == 3), "\(text)")
      }
      #expect(try reviewed.parts(on: opened).count == 3)
    }
  }

  /// A path longer than a file's name may be is read as any other.
  @Test func aLongPathIsRead() throws {
    let long = Array(repeating: String(repeating: "x", count: 45), count: 6).joined(separator: "/")
    try withAReviewedRepository([
      "README.md": "kite\n", "\(long)/a.txt": "a\n",
      "one-gate.json": describedGate(notReviewing: [("\(long)/", "it stands still")]),
    ]) { reviewed in
      try #require(try reviewed.review("range").end == .exited(0))
      _ = try reviewed.opened()
      let (end, text) = try reviewed.review("range", by: readsItsPart)
      #expect(end == .exited(0), "\(text)")
    }
  }

  @Test func anEntryThatGoesWithItsFilesLeavesNothingToRead() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      try git(["rm", "--quiet", "-r", "port"], in: reviewed.checkout)
      let (_, text) = try reviewed.opened()
      #expect(
        text.contains("port/ went from \"not-reviewed\" and holds no file that is to be read"),
        "\(text)")
      let after = try reviewed.review("range")
      #expect(after.end == .exited(0), "\(after.text)")
      #expect(!after.text.contains("port/"), "\(after.text)")
    }
  }

  /// The notes stand for good, and a run looks again all the while: a look starts git as often after many ranges that had a path
  /// passed over as after one, whether a line says that its entry went or nothing but the commits do.
  @Test(arguments: [true, false])
  func aLookStartsGitAsOftenHoweverManyLinesTheNotesHold(aLineSaysThatItWent: Bool) throws {
    /// How often one look starts git where so many ranges passed the port over before its entry went.
    func starts(afterRanges count: Int) throws -> Int {
      var starts = 0
      try withRangesBegun(notReviewing: [port]) { reviewed, start in
        var last = start
        for number in 1...count {
          let next = try reviewed.pushed(["port/a.txt": "\(number)\n"], "Port \(number)")
          try reviewed.note("fake m range \(last)..\(next) 0", on: next)
          try reviewed.note("fake m not-reviewed \(last)..\(next) 1 port/", on: next)
          last = next
        }
        let opened = try reviewed.pushed(
          ["one-gate.json": describedGate(notReviewing: [])], "The port is opened")
        try reviewed.note("fake m range \(last)..\(opened) 0", on: opened)
        if aLineSaysThatItWent {
          try reviewed.note("fake m not-reviewed-went \(last)..\(opened) port/", on: opened)
        }
        let real = try answer(["sh", "-c", "command -v git"], in: reviewed.home)
          .trimmingCharacters(in: .newlines)
        try write(
          ["bin/git": "#!/bin/sh\necho \"$*\" >>\"${0%/bin/*}/asked\"\nexec \(real) \"$@\"\n"],
          in: reviewed.home)
        try makeExecutable("\(reviewed.home)/bin/git")
        let ran = try reviewed.waiting()
        #expect(ran.end == .exited(0), "\(ran.text)")
        #expect(
          ran.text.contains(
            "port/ went from \"not-reviewed\" in \(opened.prefix(12)) and is read whole"),
          "\(ran.text)")
        starts = try reviewed.lines(of: "asked").count
        try #require(starts > 0)
      }
      return starts
    }
    #expect(try starts(afterRanges: 1) == starts(afterRanges: 9))
  }

  /// The parts of a path are shared: the entry that one reviewer noted as gone is read by whoever has the part, each part by one
  /// alone, and a turn that left a file is followed by another's, which is told of the points that the first raised.
  @Test func thePartsOfAPathAreSharedAndEachIsFinishedByWhoeverFinishedIt() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      try reviewed.add(reviewer: "other", atOnce: 1)
      _ = try reviewed.pushed(["port/a.txt": large, "port/large.txt": large], "The port moves")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let (opened, _) = try reviewed.opened()
      func part(by reviewer: String, _ script: String) throws -> (end: End, text: String) {
        try reviewed.review("range", "--reviewer", reviewer, by: script)
      }
      let first = try part(by: "other", readsItsPart)
      #expect(first.end == .exited(0), "\(first.text)")
      #expect(try reviewed.kept("files") == ["port/a.txt", "port/deep/b.txt"], "\(first.text)")
      let second = try part(
        by: "fake", raisesOnePoint(about: "port/large.txt", notReading: "port/large.txt"))
      #expect(second.end == .exited(1), "\(second.text)")
      let third = try part(
        by: "other", "cp \"$part/raised.txt\" \"$home/raised\"; \(readsItsPart)")
      #expect(third.end == .exited(0), "\(third.text)")
      #expect(try reviewed.kept("files") == ["port/large.txt"], "\(third.text)")
      #expect(try reviewed.kept("raised") == ["The wrong word"], "\(third.text)")
      let byTheOther = try reviewed.noted(on: opened, by: "other")
      #expect(
        byTheOther == (1...2).map { "other a-model read-part-\($0)-of-2 port/ \(opened) 0" },
        "\(third.text)")
      let after = try reviewed.review("range")
      #expect(after.end == .exited(0), "\(after.text)")
      #expect(!after.text.contains("port/"), "\(after.text)")
    }
  }
#endif
