import Foundation
import OneGate
import OneGateFixtures
import Testing

// Reviews that the machine's file gives to a command, which is a stand-in here: the home's program `give`.

#if os(Linux)
  extension ReviewedRepository {
    /// The machine's file with the reviews of `name` given to `give`, whose `script` finds the words after its own as they
    /// are, the repository's name in `$of`, the reviewer's in `$who` and the home in `$home`. What it was given is in the file
    /// `given`, a line each time.
    func give(_ name: String = "fake", atOnce: Int = 1, to script: String) throws {
      try change { machine in
        var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
        reviewers.removeAll { $0["name"] as? String == name }
        reviewers.append([
          "name": name, "model": "a-model", "at-once": atOnce,
          "given-to": ["\(home)/give", "{repository}"],
        ])
        machine["reviewers"] = reviewers
        // which nothing but a review made here needs
        if reviewers.allSatisfy({ $0["program"] == nil }) {
          machine["shown"] = nil
          machine["memory"] = nil
        }
      }
      try write(
        [
          "give": """
          #!/bin/sh
          home=${0%/*}; of=$1; shift; who=$5
          echo "$of $*" >>"$home/given"
          \(script)

          """
        ], in: home)
      try makeExecutable("\(home)/give")
    }

    /// The reviews of `fake` given to this program itself, on a machine whose file is this one's as it stands.
    func giveToThisProgram() throws {
      try write(
        [
          "there/\(machineFile)": try String(
            contentsOfFile: "\(home)/\(machineFile)", encoding: .utf8)
        ], in: home)
      try give(
        to: """
          shift
          HOME="$home/there" CFFIXED_USER_HOME="$home/there" exec "\(try besideTheTests("one-gate"))" "$@"
          """)
    }

    func change(theMachinesFile change: (inout [String: Any]) throws -> Void) throws {
      let file = URL(fileURLWithPath: "\(home)/\(machineFile)")
      var machine = try #require(
        try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
      try change(&machine)
      try JSONSerialization.data(withJSONObject: machine).write(to: file)
    }

    /// Has each program by which a sandbox is started or bounded here write its name in the file `asked`.
    fileprivate func noteWhatIsAskedOfTheMachine() throws {
      for name in ["systemd-run", "systemctl"] {
        try write(
          ["bin/\(name)": "#!/bin/sh\necho \(name) >>\"${0%/bin/*}/asked\"\nexit 1\n"], in: home)
        try makeExecutable("\(home)/bin/\(name)")
      }
    }

    /// A run of `one-gate review waiting` whose output so far a command finds in the home's file `said`.
    fileprivate func waitingWhileItIsRead() throws -> (end: End, text: String) {
      try started(
        [
          "bash", "-c",
          "\"$@\" >\"$HOME/said\" 2>&1; status=$?; cat \"$HOME/said\"; exit $status", "bash",
          try besideTheTests("one-gate"), "review", "waiting", "--each", folder,
        ], by: "exit 9")
    }

    /// The file that a run of `one-gate review waiting` leaves the next one of kite.
    var pauses: String { "\(home)/.cache/one-gate/reviews/kite/pauses.json" }

    /// Has each pause of it be over by now.
    fileprivate func endThePauses() throws {
      let text = try String(contentsOfFile: pauses, encoding: .utf8)
      let ended = text.replacing(/"until" : "[^"]*"/, with: "\"until\" : \"2026-01-01T00:00:00Z\"")
      try #require(ended != text)
      try Data(ended.utf8).write(to: URL(fileURLWithPath: pauses))
    }

    /// The times of a run made small: of a review and the command that is given it, of the wait for an end, and of the pause
    /// after a command that gave none, and of a reviewer's rest after its quota was spent.
    fileprivate func waiting(
      bound: Int = 900, around: Int = 0, pause: Int, rest: Int = 3600, by script: String = "exit 9"
    ) throws -> (end: End, text: String) {
      try started(
        [
          try besideTheTests("interrupted-gate"), "reviews-waiting", folder, "\(bound)", "1",
          "3600", "\(pause)", "\(around)", "\(rest)",
        ], by: script)
    }
  }

  /// How a command ends, and what comes of it in a run of `one-gate review waiting`.
  struct EndOfACommand: CustomTestStringConvertible {
    /// The shell's words it ends by.
    let ends: String
    /// How another machine has the review's line on origin by then, by the end of that line, nil where it has none.
    var noted: EndOfTheLine?
    var isAFailureOfTheRun = false
    /// What the run says of it.
    let says: [String]

    enum EndOfTheLine {
      case finished
      case failed
    }

    var testDescription: String { ends }
  }

  private let soonAgain = ", so it is tried again in 60 minutes, or by the next run"
  private let noStart =
    "no reviewer was started, or one that is not signed in and read nothing, as something is missing here, which another machine "
    + "may have, or as the review is another system's than this machine's, or as one-gate.json of origin's default branch, or "
    + "its list of hosts, is written wrong or closes a host that the reviewer needs, which is mended there"
  private let endsOfACommand = [
    EndOfACommand(ends: "exit 0", noted: .finished, says: ["ended with exit status 0: reviewed"]),
    EndOfACommand(
      ends: "exit 79", noted: .finished, says: ["ended with exit status 79: no longer to be made"]),
    EndOfACommand(ends: "exit 80", says: ["its quota is spent, so the next run tries again"]),
    EndOfACommand(
      ends: "exit 81", noted: .failed, isAFailureOfTheRun: true,
      says: ["ended with exit status 81: the review failed"]),
    EndOfACommand(
      ends: "exit 82", noted: .finished, isAFailureOfTheRun: true,
      says: ["ended with exit status 82: ", "; its end is on origin, so it is not made again"]),
    EndOfACommand(
      ends: "exit 75", isAFailureOfTheRun: true,
      says: ["sends what was kept, and else it is tried again in 1440 minutes"]),
    EndOfACommand(ends: "exit 77", isAFailureOfTheRun: true, says: [noStart, soonAgain]),
    EndOfACommand(
      ends: "echo 'the words are refused'; exit 1", isAFailureOfTheRun: true,
      says: ["kite by fake: the words are refused\n", soonAgain]),
    EndOfACommand(
      ends: "exit 3",
      says: [
        "ended with exit status 3: the command had no review started",
        "; the command is given nothing of kite by fake for 10 minutes",
      ]),
    EndOfACommand(
      ends: "exit 5",
      says: [
        "ended with exit status 5: the review was started", "it may go on where it is made",
        "; the command is given nothing of kite by fake for 10 minutes",
      ]),
    EndOfACommand(
      ends: "exit 143", isAFailureOfTheRun: true,
      says: ["the signal 15 ended the review where it was made", soonAgain]),
    EndOfACommand(
      ends: "echo 'no way there' >&2; exit 255", isAFailureOfTheRun: true,
      says: [
        "ended with exit status 255: the command failed",
        "whether a reviewer was started is not known (", "its last line was: no way there",
        soonAgain,
      ]
    ),
    EndOfACommand(
      ends: "kill -9 $$", isAFailureOfTheRun: true, says: ["the command failed", soonAgain]),
  ]

  /// The command is given each review by the words that name it, once, and its status is the end of the turn. Nothing is asked
  /// of this machine that a review needs, and nothing noted here, but the spent quota of a plan that each has answered.
  @Test(arguments: KindOfReview.allCases, endsOfACommand)
  func theStatusOfTheCommandIsTheEndOfTheTurn(kind: KindOfReview, _ end: EndOfACommand) throws {
    try withOne(kind, daysAgo: 3) { one in
      let failed =
        kind == .plan ? "failed: it broke" : "failed at \(timestampOfATest): it broke"
      var noted: String?
      switch end.noted {
      case .finished: noted = "0"
      case .failed: noted = failed
      case nil: break
      }
      try one.reviewed.give(to: (noted.map { one.anothers($0) + "\n" } ?? "") + end.ends)
      try one.reviewed.noteWhatIsAskedOfTheMachine()
      let ran = try one.reviewed.waiting()
      #expect(ran.end == .exited(end.isAFailureOfTheRun ? 1 : 0), "\(ran.text)")
      let words = "kite one-gate review one --reviewer fake \(one.words.joined(separator: " "))"
      #expect(try one.reviewed.lines(of: "given") == [words], "\(ran.text)")
      for says in end.says { #expect(ran.text.contains(says), "\(says)\n\(ran.text)") }
      if kind == .plan, end.ends == "exit 80" { noted = "failed: fake's quota is spent" }
      #expect(try one.noted() == (noted.map { ["\(one.line)\($0)"] } ?? []), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "asked") == [], "\(ran.text)")
    }
  }

  /// Now, as the lines of a failed range and a failed part have it: one of a day ago is due again.
  private let timestampOfATest = Date().formatted(
    Date.ISO8601FormatStyle(timeZoneSeparator: .omitted, timeZone: .current))

  /// A status by which the end is on origin, where origin has none, is no end: the review would be given out again at each look,
  /// without a pause, in this run and in the next. By hand it is refused.
  @Test(arguments: KindOfReview.allCases, ["exit 0", "exit 79", "exit 81", "exit 82"])
  func anEndThatOriginDoesNotHaveIsNone(kind: KindOfReview, ends: String) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.give(to: ends)
      let ran = try one.reviewed.waiting()
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "given").count == 1, "\(ran.text)")
      #expect(
        ran.text.contains(
          "by fake for 1440 minutes, by the next run neither, and fake comes after"),
        "\(ran.text)")
      let next = try one.reviewed.waiting()
      #expect(next.end == .exited(0), "\(next.text)")
      #expect(try one.reviewed.lines(of: "given").count == 1, "\(next.text)")
      #expect(next.text.contains(" said that "), "\(next.text)")
      #expect(next.text.contains(" had ended, and origin has no end of it"), "\(next.text)")
      #expect(ran.text.contains(", and origin has none: "), "\(ran.text)")
      let byHand =
        try kind == .plan ? one.reviewed.review("plan", one.commit) : one.reviewed.review("range")
      #expect(byHand.end == .exited(1), "\(byHand.text)")
      #expect(byHand.text.contains(", and origin has none: "), "\(byHand.text)")
      #expect(try one.noted() == [], "\(byHand.text)")
    }
  }

  /// By hand a part is given out due or not: a false end of one that is not yet due is told as one of a part that is.
  @Test(arguments: ["exit 0", "exit 79", "exit 81", "exit 82"])
  func anEndThatOriginDoesNotHaveIsNoneForAPartThatIsNotDue(ends: String) throws {
    try withOne(.part) { one in
      try one.reviewed.give(to: ends)
      let byHand = try one.reviewed.review("range")
      #expect(byHand.end == .exited(1), "\(byHand.text)")
      #expect(byHand.text.contains(", and origin has none: "), "\(byHand.text)")
      #expect(try one.noted() == [], "\(byHand.text)")
    }
  }

  /// Two entries, of which the command of the first gives no end of a review, or a false one: the second has that review, in a run
  /// of its own too, after a false end at once and after none once the pause is over; and the first is asked once alone.
  @Test(arguments: KindOfReview.allCases, ["exit 5", "exit 0"])
  func theNextReviewerHasInTheNextRunWhatTheCommandOfTheFirstGaveNoEndOf(
    kind: KindOfReview, ends: String
  ) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.give(to: ends)
      let first = try one.reviewed.waiting(pause: 3600)
      #expect(try one.reviewed.lines(of: "given").count == 1, "\(first.text)")
      try one.reviewed.give(
        "other", to: "\(one.anothers("0").replacing("fake", with: "other"))\nexit 0")
      let paused = try one.reviewed.waiting(pause: 3600)
      let isPaused = ends == "exit 5"
      let given = try one.reviewed.lines(of: "given")
      #expect(given.count == (isPaused ? 1 : 2), "\(given)\n\(paused.text)")
      #expect(paused.text.contains("it is not given "), "\(paused.text)")
      #expect(paused.end == .exited(0), "\(paused.text)")
      if isPaused {
        #expect(paused.text.contains("; nobody is given "), "\(paused.text)")
        try one.reviewed.endThePauses()
        let over = try one.reviewed.waiting(pause: 3600)
        #expect(over.end == .exited(0), "\(over.text)")
      }
      #expect(
        try one.reviewed.lines(of: "given").map { $0.contains(" --reviewer other ") }
          == [false, true])
    }
  }

  /// By hand too a review goes on to the next reviewer after a false end, as that command has ended, and not after none.
  @Test(arguments: [KindOfReview.range, .plan], ["exit 5", "exit 0"])
  func byHandAFalseEndGoesOnToTheNextReviewer(kind: KindOfReview, ends: String) throws {
    try withOne(kind) { one in
      let ofTheOther = one.anothers("0").replacing("fake", with: "other")
      for name in ["fake", "other"] {
        try one.reviewed.give(name, to: "[ \"$who\" != fake ] || \(ends)\n\(ofTheOther)\nexit 0")
      }
      let ran =
        try kind == .plan ? one.reviewed.review("plan", one.commit) : one.reviewed.review("range")
      #expect(ran.end == .exited(ends == "exit 0" ? 0 : 1), "\(ran.text)")
      #expect(
        try one.reviewed.lines(of: "given").count == (ends == "exit 0" ? 2 : 1), "\(ran.text)")
    }
  }

  /// What a run keeps of an entry for the next ones is gone once a review by it came to an end that is known.
  @Test func whatIsKeptOfAnEntryIsGoneOnceAReviewByItCameToAnEnd() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(to: "exit 5")
      _ = try one.reviewed.waiting(pause: 3600)
      #expect(FileManager.default.fileExists(atPath: one.reviewed.pauses))
      try one.reviewed.endThePauses()
      try one.reviewed.give(to: "\(one.anothers("0"))\nexit 0")
      let ran = try one.reviewed.waiting(pause: 3600)
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)0"], "\(ran.text)")
      #expect(!FileManager.default.fileExists(atPath: one.reviewed.pauses), "\(ran.text)")
    }
  }

  /// What the runs before kept and cannot be read is never taken for nothing: the run says which file and what to do, begins
  /// nothing of that repository and ends refused.
  @Test(arguments: ["", "{}", "{\"last\":[],\"pauses\":[{\"what\":\"a kite\"}]}"])
  func whatTheRunsBeforeKeptAndCannotBeReadIsRefused(holds: String) throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(to: "exit 5")
      _ = try one.reviewed.pushed(["plans/a.md": "# A plan\n"], "A plan")
      try write(
        [String(one.reviewed.pauses.dropFirst(one.reviewed.home.count + 1)): holds],
        in: one.reviewed.home)
      let ran = try one.reviewed.waiting()
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "given") == [], "\(ran.text)")
      #expect(ran.text.contains("\(one.reviewed.pauses), which says"), "\(ran.text)")
      #expect(ran.text.contains("delete the file: rm \(one.reviewed.pauses)"), "\(ran.text)")
    }
  }

  /// A signal that ends the run ends the command and not the review that it had made elsewhere: the next run leaves that alone
  /// for as long as after a command that gave no end.
  @Test func aReviewThatASignalLeftGoingOnIsLeftAloneByTheNextRun() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(to: "kill -TERM $PPID; sleep 60")
      let ran = try one.reviewed.waiting()
      #expect(ran.end == .exited(143), "\(ran.text)")
      let next = try one.reviewed.waiting()
      #expect(next.end == .exited(0), "\(next.text)")
      #expect(try one.reviewed.lines(of: "given").count == 1, "\(next.text)")
      #expect(next.text.contains("as its command gave no end of a review"), "\(next.text)")
    }
  }

  /// A command that is not there is a failure of each review, said in the system's words, and begins nothing.
  @Test func aCommandThatDoesNotStartIsAFailureOfTheReviewThatIsTriedAgain() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(to: "exit 0")
      try FileManager.default.removeItem(atPath: "\(one.reviewed.home)/give")
      let ran = try one.reviewed.waiting()
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(ran.text.contains("\(one.reviewed.home)/give"), "\(ran.text)")
      #expect(ran.text.contains("; no reviewer was started\(soonAgain)"), "\(ran.text)")
    }
  }

  /// The command has the review made by the program itself, on a machine whose file has the reviewer review there: the one
  /// that was due is made and noted, its lines are said here, and nothing is due any more.
  @Test(arguments: KindOfReview.allCases, [true, false])
  func aReviewIsMadeByTheMachineThatTheCommandGivesItTo(kind: KindOfReview, byHand: Bool) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.giveToThisProgram()
      let words = kind == .plan ? ["plan", one.commit] : ["range"]
      let ran =
        try byHand
        ? one.reviewed.started(
          [try besideTheTests("one-gate"), "review"] + words, by: nothingFound)
        : one.reviewed.waiting(by: nothingFound)
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)0"], "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read").count == 1, "\(ran.text)")
      let named = byHand ? "" : "kite by fake: "
      #expect(ran.text.contains("one-gate review: \(named)noted on origin's "), "\(ran.text)")
      #expect(ran.text.contains("(exit status 0)\n"), "\(ran.text)")
    }
  }

  /// A plan that is given out goes to the second reviewer where the first has no quota, whose spent quota is noted here once the
  /// second has answered, and not before; where the second gave no end, or its end is on origin nowhere, it is noted by nobody.
  @Test(arguments: [
    (other: "exit 0", notes: true, isNoted: true), ("exit 81", true, true),
    ("exit 80", false, true),
    ("exit 3", false, false), ("exit 5", false, false), ("exit 75", false, false),
    ("exit 77", false, false),
  ])
  func aSpentQuotaOfAPlanIsNotedOnceEachReviewerHasAnswered(
    other: String, notes: Bool, isNoted: Bool
  ) throws {
    try withOne(.plan, daysAgo: 3) { one in
      let origin = "\(one.reviewed.folder)/kite.git"
      let line = one.line.replacing("fake a-model", with: "other a-model")
      let its =
        "git --git-dir \"\(origin)\" -c user.name=other -c user.email=other@example.com notes --ref "
        + "refs/notes/commit-review/other append --message \"\(line)\(other == "exit 0" ? "0" : "failed: it broke")\" "
        + one.commit
      for name in ["fake", "other"] {
        try one.reviewed.give(
          name,
          to: """
            [ "$who" != fake ] || exit 80
            \(until("grep -q 'kite by fake: .*ended with exit status 80' \"$home/said\""))
            git --git-dir "\(origin)" notes --ref refs/notes/commit-review/fake show \(one.commit) >"$home/before" 2>&1
            \(notes ? its : "")
            \(other)
            """)
      }
      let ran = try one.reviewed.waitingWhileItIsRead()
      let before = try one.reviewed.lines(of: "before")
      #expect(before.count == 1, "\(before)\n\(ran.text)")
      #expect(before.first?.hasPrefix("fake a-model start ") == true, "\(before)\n\(ran.text)")
      #expect(
        try one.noted() == (isNoted ? ["\(one.line)failed: fake's quota is spent"] : []),
        "\(ran.text)")
      let ofTheOther = try one.reviewed.noted(on: one.commit, by: "other")
      #expect(ofTheOther.count { $0.hasPrefix(line) } == (isNoted ? 1 : 0), "\(ran.text)")
      if other == "exit 3" || other == "exit 5" {
        #expect(ran.end == .exited(0), "\(ran.text)")
        #expect(
          ran.text.contains(" is noted nowhere, as other has not read it yet: "), "\(ran.text)")
      }
    }
  }

  /// A plan whose review by the first reviewer failed, by a line that its command had noted or by one that stands already, goes
  /// to the second in the same run, and by hand alike: what failed is the answer of the first alone.
  @Test(arguments: ["exit 81", "exit 79"], [true, false])
  func aPlanGoesOnToTheNextReviewerWhereACommandSaysThatItFailed(ends: String, byHand: Bool) throws
  {
    try withOne(.plan, daysAgo: 3) { one in
      try one.reviewed.add(reviewer: "other", atOnce: 1)
      try one.reviewed.give(to: "\(one.anothers("failed: it broke"))\n\(ends)")
      try one.reviewed.change { machine in
        machine["reviewers"] = Array(
          try #require(machine["reviewers"] as? [[String: Any]]).reversed())
      }
      let ran =
        try byHand
        ? one.reviewed.started(
          [try besideTheTests("one-gate"), "review", "plan", one.commit], by: nothingFound)
        : one.reviewed.waiting(by: nothingFound)
      #expect(try one.reviewed.lines(of: "given").count == 1, "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)failed: it broke"], "\(ran.text)")
      #expect(
        try one.reviewed.noted(on: one.commit, by: "other").map { $0.hasSuffix(" 0") } == [true],
        "\(ran.text)")
      if byHand {
        #expect(ran.text.contains("the gate lets the work on plans/a.md through"), "\(ran.text)")
      }
    }
  }

  /// Both quotas are spent, that of the second on a range while the first has the plan. The first one's is not noted, as that
  /// would let the work through while the second has not been asked about the plan: the run goes on until it is tried again, by
  /// the plan, and what it answers decides.
  @Test(arguments: [true, false])
  func aSpentQuotaOfAPlanWaitsForTheRestOfTheNextReviewer(isBackByThen: Bool) throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      _ = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let plan = try reviewed.pushed(["plans/a.md": "# A plan\n"], "A plan", daysAgo: 2)
      let line = "other a-model plan \(plan)^..\(plan) "
      let finishes =
        "git --git-dir \"\(reviewed.folder)/kite.git\" -c user.name=other -c user.email=other@example.com notes --ref "
        + "refs/notes/commit-review/other append --message \"\(line)0\" \(plan); exit 0"
      for name in ["fake", "other"] {
        try reviewed.give(
          name,
          to: """
            if [ "$6" = range ]; then touch "$home/range"; exit 80; fi
            if [ "$who" = fake ]; then \(until("[ -f \"$home/range\" ]")); sleep 1; exit 80; fi
            git --git-dir "\(reviewed.folder)/kite.git" notes --ref refs/notes/commit-review/fake show \(plan) >"$home/before" 2>&1
            \(isBackByThen ? finishes : "exit 80")
            """)
      }
      let ran = try reviewed.waiting(pause: 3600, rest: 5)
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(
        try !reviewed.lines(of: "before").contains { $0.contains("quota is spent") }, "\(ran.text)")
      #expect(ran.text.contains("one-gate review: the run goes on until "), "\(ran.text)")
      let ofTheOther = try reviewed.noted(on: plan, by: "other")
      let ended = isBackByThen ? "0" : "failed: other's quota is spent"
      #expect(ofTheOther == ["\(line)\(ended)"], "\(ran.text)")
      #expect(
        try reviewed.noted(on: plan) == [
          "fake a-model plan \(plan)^..\(plan) failed: fake's quota is spent"
        ], "\(ran.text)")
    }
  }

  /// While the run waits for that hour alone, nothing is noted, and a signal ends it at once.
  @Test func aSignalEndsTheWaitForAReviewerThatRests() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      _ = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let plan = try reviewed.pushed(["plans/a.md": "# A plan\n"], "A plan", daysAgo: 2)
      let waits = until("grep -q 'the run goes on until' \"$home/said\"")
      for name in ["fake", "other"] {
        try reviewed.give(
          name,
          to: """
            if [ "$6" = range ]; then touch "$home/range"; exit 80; fi
            \(until("[ -f \"$home/range\" ]")); sleep 1
            { \(waits); kill -TERM "$PPID"; } >"$home/waited" 2>&1 &
            exit 80
            """)
      }
      let ran = try reviewed.waitingWhileItIsRead()
      #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
      #expect(
        ran.text.contains(" with nothing under way, as the review of the plan "), "\(ran.text)")
      #expect(try reviewed.noted(on: plan) == [], "\(ran.text)")
      #expect(try reviewed.noted(on: plan, by: "other") == [], "\(ran.text)")
    }
  }

  /// By hand the reviews of a plan are given out alike, one after another: a spent quota is noted where each has answered.
  /// One of which no end came is refused, as no look comes back to it.
  @Test(arguments: [(other: "exit 80", isNoted: true), ("exit 5", false), ("exit 3", false)])
  func aPlanThatIsAskedForByHandIsGivenOutToo(other: String, isNoted: Bool) throws {
    try withOne(.plan) { one in
      for name in ["fake", "other"] {
        try one.reviewed.give(name, to: "[ \"$who\" != fake ] || exit 80\n\(other)")
      }
      let ran = try one.reviewed.review("plan", one.commit)
      #expect(ran.end == .exited(isNoted ? 0 : 1), "\(ran.text)")
      let words = "one-gate review one --reviewer"
      #expect(
        try one.reviewed.lines(of: "given")
          == ["fake", "other"].map { "kite \(words) \($0) plan \(one.commit)" }, "\(ran.text)")
      #expect(
        try one.noted() == (isNoted ? ["\(one.line)failed: fake's quota is spent"] : []),
        "\(ran.text)")
    }
  }

  /// `one-gate review range` gives out the range that comes next, due or not, and where the tip is reviewed the next part.
  @Test(
    arguments: [KindOfReview.range, .part],
    [(ends: "exit 80", status: Int32(0)), ("exit 81", 1), ("exit 3", 1), ("exit 77", 1)])
  func aRangeThatIsAskedForByHandIsGivenOutToo(
    kind: KindOfReview, _ end: (ends: String, status: Int32)
  ) throws {
    try withOne(kind) { one in
      try one.reviewed.give(to: end.ends)
      try one.reviewed.noteWhatIsAskedOfTheMachine()
      let ran = try one.reviewed.review("range")
      #expect(ran.end == .exited(end.status), "\(ran.text)")
      #expect(
        try one.reviewed.lines(of: "given")
          == ["kite one-gate review one --reviewer fake \(one.words.joined(separator: " "))"],
        "\(ran.text)")
      #expect(try one.noted() == [], "\(ran.text)")
      #expect(try one.reviewed.lines(of: "asked") == [], "\(ran.text)")
    }
  }

  /// A plan that has a line already is made anew by hand where it is made, and not by a command that is given it: the last
  /// lines say so to whoever mends a failed one, and the command ends as one by which nobody finished it.
  @Test func aFailedPlanIsMadeAnewOnTheMachineThatMakesIt() throws {
    try withOne(.plan) { one in
      try one.reviewed.give(to: "\(one.anothers("failed: it broke"))\nexit 79")
      let ran = try one.reviewed.review("plan", one.commit)
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(ran.text.contains("the gate holds the work on plans/a.md back"), "\(ran.text)")
      #expect(ran.text.contains("so run it on the machine that makes them"), "\(ran.text)")
      // whether it is made anew is for that machine to say, which is asked though the line stands here
      try one.reviewed.give(to: "exit 79")
      let again = try one.reviewed.review("plan", one.commit)
      #expect(again.end == .exited(1), "\(again.text)")
      #expect(try one.reviewed.lines(of: "given").count == 2, "\(again.text)")
    }
  }

  /// A range that asks nobody anything is noted here, by a run and by hand, and is given to no command.
  @Test(arguments: [true, false])
  func aRangeThatAsksNobodyIsNotedHereAndGivenToNoCommand(byHand: Bool) throws {
    try withRangesBegun(notReviewing: [(path: "port/", why: "the port stands still")]) {
      reviewed, start in
      let tip = try reviewed.pushed(["port/a.txt": "a port\n"], "The port", daysAgo: 3)
      try reviewed.give(to: "exit 9")
      try reviewed.noteWhatIsAskedOfTheMachine()
      let ran = try byHand ? reviewed.review("range") : reviewed.waiting()
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(
        try reviewed.noted(on: tip).contains("fake a-model range \(start)..\(tip) 0"), "\(ran.text)"
      )
      #expect(try reviewed.lines(of: "given") == [], "\(ran.text)")
      #expect(try reviewed.lines(of: "asked") == [], "\(ran.text)")
    }
  }

  /// `work` is given two repositories, a range due in each, that of kite first, and the line that ends the one of reed.
  private func withTwoDue(
    _ work: (_ kite: ReviewedRepository, _ reed: ReviewedRepository, _ reedsLine: String) throws ->
      Void
  ) throws {
    try withAReviewedRepository { kite in
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let start = try gitAnswer(["rev-parse", "HEAD"], in: reed.checkout)
      _ = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let tip = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      try work(
        kite, reed,
        "git --git-dir \"\(kite.folder)/reed.git\" -c user.name=other -c user.email=other@example.com notes --ref "
          + "refs/notes/commit-review/fake append --message \"fake a-model range \(start)..\(tip) 0\" \(tip)"
      )
    }
  }

  /// The repository of which a command gave no end is given to it again once its pause is over, and not before, though a look is
  /// had each second meanwhile; the reviews of another go on.
  @Test(arguments: ["exit 3", "exit 5"], [true, false])
  func theCommandIsNotAskedAgainBeforeThePauseIsOver(ends: String, isOver: Bool) throws {
    try withTwoDue { kite, reed, reedsLine in
      try kite.give(
        atOnce: 2,
        to: """
          [ "$of" != kite ] || { [ "$(grep -c ^kite "$home/given")" -lt 3 ] || touch "$home/thrice"; \(ends); }
          \(isOver ? until("[ -f \"$home/thrice\" ]") : "sleep 4")
          \(reedsLine)
          exit 0
          """)
      let ran = try kite.waiting(pause: isOver ? 1 : 3600)
      #expect(ran.end == .exited(0), "\(ran.text)")
      let given = try kite.lines(of: "given").map { $0.prefix(4) }
      #expect(given.count { $0 == "reed" } == 1, "\(ran.text)")
      let times = given.count { $0 == "kite" }
      #expect(isOver ? times >= 3 : times == 1, "\(times)\n\(ran.text)")
      let looks = try #require(ran.text.firstMatch(of: /clones looked at ([0-9]+) times/)?.output.1)
      #expect((Int(looks) ?? 0) >= 3, "\(ran.text)")
    }
  }

  /// A file may have one reviewer review here and give out the reviews of another: a range goes from the one, whose quota is
  /// spent, to the command of the other.
  @Test func aFileMayHoldReviewersOfBothKinds() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.add(reviewer: "here", atOnce: 1)
      try one.reviewed.give(to: "exit 80")
      // which the start of the ranges had set, of a reviewer of this machine
      try FileManager.default.removeItem(atPath: "\(one.reviewed.home)/slice")
      let ran = try one.reviewed.waiting(
        by: "echo \"$who\" >>\"$home/read\"; echo 'QUOTA SPENT'; exit 1")
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read") == ["here"], "\(ran.text)")
      let given = try one.reviewed.lines(of: "given")
      #expect(given.count == 1, "\(given)\n\(ran.text)")
      #expect(given.first?.contains(" --reviewer fake range ") == true, "\(given)\n\(ran.text)")
      #expect(
        try String(contentsOfFile: "\(one.reviewed.home)/slice", encoding: .utf8)
          .contains("MemoryMax="))
    }
  }

  /// A run that began with no reviewer of this machine set no bound for one: where the file has one review here by then, the run
  /// begins nothing more and ends well, so that the next one sets it.
  @Test func aReviewerThatIsToReviewHereFromThenOnWaitsForTheNextRun() throws {
    try withOne(.range, daysAgo: 3) { one in
      let home = one.reviewed.home
      try write(
        ["here.json": try String(contentsOfFile: "\(home)/\(machineFile)", encoding: .utf8)],
        in: home)
      try one.reviewed.give(to: "cp \"$home/here.json\" \"$home/\(machineFile)\"; exit 3")
      let ran = try one.reviewed.waiting(by: nothingFound)
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(
        ran.text.contains("is 24G now, and this run began with none, as no reviewer reviewed here"),
        "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read") == [], "\(ran.text)")
    }
  }

  /// A review that is sent to a machine whose file gives it on is refused there, as it would go on for ever.
  @Test(arguments: KindOfReview.allCases)
  func oneReviewIsRefusedWhereTheFileGivesItToACommand(kind: KindOfReview) throws {
    try withOne(kind) { one in
      try one.reviewed.give(to: "exit 0")
      try one.reviewed.noteWhatIsAskedOfTheMachine()
      let ran = try one.reviewed.started(
        [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"] + one.words,
        by: "exit 9")
      #expect(ran.end == .exited(77), "\(ran.text)")
      #expect(
        ran.text.contains(
          "gives the reviews of fake to a command, by its \"given-to\", and would give"),
        "\(ran.text)")
      #expect(try one.reviewed.lines(of: "given") == [], "\(ran.text)")
      #expect(try one.reviewed.lines(of: "asked") == [], "\(ran.text)")
    }
  }

  /// Each line of both streams is said as the review's: one that is longer than what is held of a line comes in pieces, of which
  /// each is a line and none cuts a character, and one with no line's end is said too.
  @Test func eachLineOfTheCommandIsNamedByItsReview() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(
        to: """
          echo one; echo 'one-gate review: two' >&2; echo; echo three
          awk 'BEGIN { printf "x"; for (i = 0; i < 100000; i++) printf "\\303\\251"; print "" }'
          printf four; exit 3
          """)
      let ran = try one.reviewed.waiting()
      let named = "one-gate review: kite by fake: "
      let lines = ran.text.split(separator: "\n").map(String.init)
      let first = try #require(lines.firstIndex(of: "\(named)one"), "\(ran.text.prefix(4000))")
      #expect(
        Array(lines[first...].prefix(4)) == ["one", "two", "", "three"].map { named + $0 },
        "\(ran.text.prefix(4000))")
      let pieces = lines[(first + 4)...].prefix { $0.hasSuffix("é") }
      #expect(pieces.count == 4)
      #expect(pieces.allSatisfy { $0.hasPrefix(named) })
      #expect(
        pieces.map { $0.dropFirst(named.count) }.joined() == "x"
          + String(repeating: "é", count: 100_000))
      #expect(lines.contains("\(named)four"), "\(ran.text.suffix(4000))")
    }
  }

  /// Its lines are said as they come, and not once it has ended: it waits to be read.
  @Test func theLinesOfTheCommandAreSaidWhileItRuns() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(
        to:
          "echo 'it goes on'\n\(until("grep -q 'kite by fake: it goes on' \"$home/said\""))\nexit 3"
      )
      let ran = try one.reviewed.waitingWhileItIsRead()
      #expect(ran.end == .exited(0), "\(ran.text)")
    }
  }

  /// What the command started and left running, which holds its output open, is not waited for.
  @Test func whatTheCommandLeftRunningIsNotWaitedFor() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(
        to: "( \(until("[ -f \"$home/over\" ]")); touch \"$home/waited\" ) &\nexit 3")
      let ran = try one.reviewed.waiting()
      #expect(!ran.text.contains("waited a minute"), "\(ran.text)")
      let waited = "\(one.reviewed.home)/waited"
      #expect(!FileManager.default.fileExists(atPath: waited), "\(ran.text)")
      #expect(ran.end == .exited(0), "\(ran.text)")
      try write(["over": ""], in: one.reviewed.home)
    }
  }

  /// Nor is it where it prints on without end, once what the command itself had printed is read.
  @Test func whatTheCommandLeftPrintingHoldsNothingUp() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(to: "yes left & echo last; exit 3")
      let ran = try one.reviewed.waiting()
      #expect(ran.end == .exited(0), "\(ran.text.suffix(4000))")
      #expect(ran.text.contains("kite by fake: last\n"), "\(ran.text.suffix(4000))")
    }
  }

  /// A command that runs past its time is asked to end, what it prints by then is said, and its end is one that did not come.
  @Test(arguments: KindOfReview.allCases)
  func aCommandPastItsTimeIsEndedAndItsReviewMayGoOn(kind: KindOfReview) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.give(
        to: "trap 'echo \"it is told\"; exit 81' TERM; echo begun; sleep 900 & wait")
      let ran = try one.reviewed.waiting(bound: 1, pause: 3600)
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(ran.text.contains("kite by fake: it is told\n"), "\(ran.text)")
      #expect(ran.text.contains("it may go on where it is made"), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "given").count == 1, "\(ran.text)")
      #expect(try one.noted() == [], "\(ran.text)")
    }
  }

  /// The command has some time beside the bound of the review itself, as it does more than that.
  @Test(arguments: [KindOfReview.range, .plan])
  func aCommandHasMoreTimeThanTheReview(kind: KindOfReview) throws {
    try withOne(kind, daysAgo: 3) { one in
      try one.reviewed.give(to: "sleep 3; echo 'its own end'; exit 3")
      let ran = try one.reviewed.waiting(bound: 1, around: 600, pause: 3600)
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(ran.text.contains("ended with exit status 3: "), "\(ran.text)")
    }
  }

  /// What the command left in a group of its own holds its output open and nothing up: once a signal has ended the command, that
  /// is ended too.
  @Test func aSignalDoesNotWaitForWhatTheCommandLeft() throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(
        to: """
          setsid sh -c 'touch "$1/apart"; sleep 20; touch "$1/waited"' sh "$home" &
          trap 'exit 143' TERM
          \(until("[ -f \"$home/apart\" ]"))
          kill -TERM $PPID; wait
          """)
      let ran = try one.reviewed.waiting()
      #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
      #expect(
        !FileManager.default.fileExists(atPath: "\(one.reviewed.home)/waited"), "\(ran.text)")
    }
  }

  /// A signal to the run has the command told to end and waited for, whatever it prints by then said, and the last line tells
  /// of the review that may go on where it is made. So it is by hand.
  @Test(arguments: [true, false])
  func aSignalEndsTheCommandAndSaysThatTheReviewMayGoOn(byHand: Bool) throws {
    try withOne(.range, daysAgo: 3) { one in
      try one.reviewed.give(
        to: """
          trap 'sleep 1; echo "it is told"; touch "$home/ended"; exit 143' TERM
          kill -TERM $PPID; sleep 900 & wait
          """)
      let ran = try byHand ? one.reviewed.review("range") : one.reviewed.waiting()
      #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
      #expect(
        FileManager.default.fileExists(atPath: "\(one.reviewed.home)/ended"), "\(ran.text)")
      #expect(
        ran.text.contains(byHand ? "review: it is told\n" : "by fake: it is told\n"), "\(ran.text)")
      let last = String(ran.text.split(separator: "\n").last ?? "")
      #expect(
        last.contains(
          " Left: the \(one.words.joined(separator: " ")) by fake, given to \(one.reviewed.home)/give kite, which may go on "
            + "where that has it made. "), "\(ran.text)")
      #expect(try one.noted() == [], "\(ran.text)")
    }
  }
#endif

/// A program that does not end when it is asked is killed once its seconds are over, and each line that it wrote by then is given.
@Test func aProgramThatDoesNotEndIsKilledAndLosesNoLine() throws {
  try inFolder { folder in
    let said = try answer([
      try besideTheTests("interrupted-gate"), "passed-on", "1", "3", "sh", "-c",
      """
      trap '' TERM; while :; do echo a >>"$0"; cat "$0" | head -c 2; sleep 0.05; done
      """, "\(folder)/written",
    ])
    let written = try String(contentsOfFile: "\(folder)/written", encoding: .utf8).count {
      $0 == "\n"
    }
    let given = try #require(said.firstMatch(of: /: ([0-9]+) lines of/)?.output.1)
    // it may be killed between the two
    #expect((written - 1...written).contains(try #require(Int(given))), "\(written): \(said)")
    #expect(said.hasPrefix("its stop past its bound of 1 s"), "\(said)")
  }
}

/// The memory held by what passes on the lines of a program that prints `script`, whose lines and bytes are counted.
#if os(Linux)
  /// The system may refuse a start once the program runs, as this process cannot be given its score back. The program may have
  /// done its work by then: the message may be sent, and is not to be told again, and the review that was given may be made.
  @Test func aProgramWhoseStartIsRefusedOnceItRunsIsTakenForOneThatHasBegun() throws {
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "starts-refused-once-the-program-runs"],
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0), "\(text)")
    let why =
      "sleep 900 was started and is ended again, and may have done some of its work by then: "
    #expect(text.contains("told: notKnown(why: \"\(why)"), "\(text)")
    #expect(text.contains("passed on: had begun: \(why)"), "\(text)")
  }
#endif

private func memoryHeld(passingOn script: String, lines: Int, bytes: Int) throws -> Int {
  let text = try answer([
    try besideTheTests("interrupted-gate"), "passed-on", "600", "10", "sh", "-c", script,
  ])
  try #require(text.contains("exit status 0: \(lines) lines of \(bytes) bytes, "), "\(text)")
  let held = try #require(text.components(separatedBy: "held at most ").last)
  return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text)")
}

/// Nothing bounds how long a command runs, how much it prints or how long a line of it is: 200 MB of either cost less than a
/// tenth of that.
@Test func theMemoryOfPassingOnLinesFollowsNeitherTheirLengthNorTheirNumber() throws {
  let few = try memoryHeld(passingOn: "echo a", lines: 1, bytes: 1)
  let long = try memoryHeld(
    passingOn: "head -c 209715200 /dev/zero | tr '\\0' a", lines: 3200, bytes: 209_715_200)
  let many = try memoryHeld(
    passingOn: "yes \(String(repeating: "a", count: 1023)) | head -c 209715200", lines: 204_800,
    bytes: 204_800 * 1023)
  #expect(long - few < 20_000_000, "\(few) bytes, then \(long)")
  #expect(many - few < 20_000_000, "\(few) bytes, then \(many)")
}
