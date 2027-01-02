import Foundation
import OneGate
import OneGateFixtures
import Testing

// What is read of a reviewer's two streams, by the stand-ins of `besideTheStandIns`.

/// A file of either stream's name in a folder the reviewer writes in is not what is read of it.
@Test(arguments: [
  // the last line of standard error is no part of the answer
  (
    "echo 'Points raised: 2'; echo 'Points raised: 7' >&2",
    "ended: points(2)\nkept: Points raised: 2"
  ),
  (
    "echo 'Points raised: 1' >&2",
    """
    ended: failed("the reviewer ended with exit status 0 and wrote nothing on standard output, where its answer is read: \
    what it wrote is on standard error alone")
    kept: (the reviewer wrote nothing on standard output, where its answer is read)

    What the reviewer wrote on standard error, which is no part of its answer:
    Points raised: 1
    """
  ),
  (
    "echo half; echo 'signed out' >&2; exit 4",
    """
    ended: failed("the reviewer ended with exit status 4")
    kept: half

    What the reviewer wrote on standard error, which is no part of its answer:
    signed out
    """
  ),
  (
    "echo 'QUOTA SPENT until Monday' >&2; exit 3",
    """
    ended: quotaSpent
    kept: (the reviewer wrote nothing on standard output, where its answer is read)

    What the reviewer wrote on standard error, which is no part of its answer:
    QUOTA SPENT until Monday
    """
  ),
  (
    "echo half; exit 4",
    """
    ended: failed("the reviewer ended with exit status 4")
    kept: half

    (the reviewer wrote nothing on standard error)
    """
  ),
])
func aReviewersAnswerIsItsStandardOutputAlone(script: String, read: String) throws {
  try besideTheStandIns { checkout, home, environment in
    let writesInItsFolders = """
      for word; do
        case $word in
          BindPaths=*:*)
            place=${word#BindPaths=}
            for name in output errors; do echo 'Points raised: 9' >"${place%:*}/$name"; done ;;
          */seatbelt/profile.sb)
            for place in home tmp; do
              for name in output errors; do echo 'Points raised: 9' >"${word%/seatbelt/*}/$place/$name"; done
            done ;;
        esac
      done 2>/dev/null

      """
    try write(["reviewer": writesInItsFolders + script + "\n"], in: home)
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "review"], in: checkout,
      environment: .ofThisProcess(adding: environment),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0), "\(text)")
    let printed = try #require(text.range(of: "ended: "), "\(text)")
    #expect(text[printed.lowerBound...].trimmingCharacters(in: .newlines) == read)
  }
}

/// What a reviewer prints is bounded by nothing but its time, and each stream is held whole: one past the bound fails the
/// review, with why, and nothing of it is read or kept.
@Test(arguments: [("", "output"), (" >&2", "error")])
func aStreamPastItsBoundFailsTheReviewAndIsNotRead(to stream: String, named: String) throws {
  try besideTheStandIns { checkout, home, environment in
    try write(["reviewer": "head -c 16777217 /dev/zero\(stream)\n"], in: home)
    let (end, text) = try attemptInOneLog(
      [try besideTheTests("interrupted-gate"), "review"], in: checkout,
      environment: .ofThisProcess(adding: environment),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    #expect(end == .exited(0))
    let why =
      "it ended with exit status 0 and wrote more on standard \(named) than the 16777216 bytes that are read, so nothing it "
      + "wrote is kept"
    #expect(
      text.contains("ended: failed(\"\(why)\")\nkept: \(why)"),
      "\(text.suffix(2000))")
  }
}

#if os(macOS)
  /// macOS has no unit that holds what a reviewer started, so what is left of its group is ended with it, whether it ended by
  /// itself or a signal came: it would write on in a folder that is read and then deleted.
  @Test(arguments: [
    ("echo 'Points raised: 3'", "ended: points(3)\n"),
    ("kill -TERM $PPID; sleep 900", "gate: ended by SIGTERM"),
  ])
  func whatAReviewerLeavesIsEndedWithIt(reviewer: String, said: String) throws {
    try besideTheStandIns { checkout, home, environment in
      try write(["reviewer": "sleep 900 &\necho $! >'\(home)/left'\n\(reviewer)\n"], in: home)
      let (_, text) = try attemptInOneLog(
        [try besideTheTests("interrupted-gate"), "review"], in: checkout,
        environment: .ofThisProcess(adding: environment),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      #expect(text.contains(said), "\(text.suffix(2000))")
      let written = try String(contentsOfFile: "\(home)/left", encoding: .utf8)
      let left = try #require(Int32(written.trimmingCharacters(in: .newlines)))
      let isGone = kill(left, 0) == -1
      #expect(isGone, "the process \(left) still runs")
      // not left to the machine by a failed test
      if !isGone { kill(left, SIGKILL) }
    }
  }
#endif

#if os(Linux)
  /// Nor is it read any further than the piece that passes the bound: of two streams past it, the one of 512 MB more costs less
  /// than a twentieth of that.
  @Test(arguments: ["1", "2"])
  func theMemoryOfAReviewDoesNotFollowWhatItsReviewerPrinted(on stream: String) throws {
    func held(byAStreamOf bytes: Int) throws -> Int {
      var most: Int?
      try besideTheStandIns { checkout, home, environment in
        // a sparse file, which takes no room on the disk
        try write(["reviewer": "truncate -s \(bytes) \"/proc/$$/fd/\(stream)\"\n"], in: home)
        let (end, text) = try attemptInOneLog(
          [try besideTheTests("interrupted-gate"), "review"], in: checkout,
          environment: .ofThisProcess(adding: environment),
          stoppingAfter: .seconds(secondsUntilATestGivesUp))
        try #require(end == .exited(0), "\(text)")
        try #require(
          text.contains(" than the 16777216 bytes that are read, "), "\(text)")
        let line = text.split(separator: "\n").first { $0.hasPrefix("held at most ") }
        most = line.flatMap { Int($0.dropFirst("held at most ".count)) }
      }
      return try #require(most)
    }
    let (short, long) = (
      try held(byAStreamOf: 17 << 20), try held(byAStreamOf: (17 + 512) << 20)
    )
    #expect(long - short < 24_000_000, "\(short) bytes, then \(long)")
  }

  /// The sandbox's unit may run on once its systemd-run has ended, and writes until it is stopped, here in the moment of its
  /// stop. That is before either stream is looked at, so what it wrote is read with the rest, and is held to the bound; and
  /// it is stopped once, however the call ends.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root may read a file whatever its rights, so none is refused: run this test as another user"),
    arguments: [
      ("echo 'Points raised: 3'", "echo 'Points raised: 1'", "ended: points(3)\n"),
      (
        "head -c 16777217 /dev/zero", "echo 'Points raised: 1'",
        "ended: failed(\"it ended with exit status 0 and wrote more on standard output than the 16777216 bytes that are read, "
      ),
      // a stream that cannot be read back, and a signal
      (
        "chmod 0 \"$stream\"", "echo 'Points raised: 1'", "but what it printed cannot be read from "
      ),
      ("true", "kill -TERM $PPID; sleep 900", "gate: ended by SIGTERM"),
    ])
  func aReviewersUnitIsStoppedOnceBeforeItsStreamsAreLookedAt(
    asItStops: String, reviewer: String, said: String
  ) throws {
    try besideTheStandIns { checkout, home, environment in
      try write(
        [
          "reviewer":
            "stream=$(readlink /proc/$$/fd/1); echo \"$stream\" >\"$home/stream\"\n\(reviewer)\n",
          "bin/systemctl": """
          #!/bin/sh
          home=${0%/bin/*}
          case "$*" in
            *" stop "*)
              echo stopped >>"$home/stopped"; stream=$(cat "$home/stream")
              if [ -e "$stream" ]; then \(asItStops) >>"$stream"; fi ;;
          esac

          """,
        ], in: home)
      try makeExecutable("\(home)/bin/systemctl")
      let (_, text) = try attemptInOneLog(
        [try besideTheTests("interrupted-gate"), "review"], in: checkout,
        environment: .ofThisProcess(adding: environment),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      #expect(text.contains(said), "\(text.suffix(2000))")
      #expect(try String(contentsOfFile: "\(home)/stopped", encoding: .utf8) == "stopped\n")
      // the folder that is left where a stream cannot be read, under its own name and with its mark
      let stream = try String(contentsOfFile: "\(home)/stream", encoding: .utf8)
      let folder = folderHolding(stream.trimmingCharacters(in: .newlines))
      for path in [folder, "\(folder).one-gate-keeps"]
      where FileManager.default.fileExists(atPath: path) {
        try FileManager.default.removeItem(atPath: path)
      }
    }
  }

  /// A plan or a range, and what stands on origin of it, in the note of the reviewer.
  private struct Reviewed {
    let checkout: String
    let home: String
    let environment: [String: String]
    let kind: String

    var folder: String { (checkout as NSString).deletingLastPathComponent }

    /// With `key` the reviewer is given it as the variable A_KEY.
    func run(_ reviewer: String, givenAKey key: String? = nil) throws -> (
      end: End, log: String
    ) {
      try write(["reviewer": reviewer + "\n"], in: home)
      var environment = environment
      if let key {
        let file = "\(home)/.config/one-gate/review.json"
        let machine = try String(contentsOfFile: file, encoding: .utf8)
        try write(
          [
            ".config/one-gate/review.json": machine.replacing(
              #""environment": {}"#, with: #""environment": {"A_KEY": "KEY_OF_THE_TEST"}"#)
          ], in: home)
        environment["KEY_OF_THE_TEST"] = key
      }
      return kind == "plan"
        ? try oneGate("review", "plan", "HEAD", in: checkout, environment: environment)
        : try oneGate("review", "range", in: checkout, environment: environment)
    }

    /// The last line noted on the tip.
    func noted() throws -> String {
      let lines = try gitAnswer(
        [
          "--git-dir", "\(folder)/kite.git", "notes", "--ref", "refs/notes/commit-review/fake",
          "show", try gitAnswer(["rev-parse", "HEAD"], in: checkout),
        ], in: checkout)
      return String(lines.split(separator: "\n").last ?? "")
    }

    func kept() throws -> String {
      let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
      let folder = "\(home)/.cache/one-gate/reviews/kite"
      let files = try FileManager.default.contentsOfDirectory(atPath: folder)
        .filter { $0.hasPrefix("\(tip)-\(kind)-") }
      guard files.count == 1 else { throw Refused("one answer was wanted, and there are \(files)") }
      return try String(contentsOfFile: "\(folder)/\(files[0])", encoding: .utf8)
    }
  }

  /// `work` is given a commit that waits for its review, of a plan or of a range, on an origin beside the checkout.
  private func withWhatWaits(for kind: String, _ work: (Reviewed) throws -> Void) throws {
    try withAReviewedRepository { repository in
      let (checkout, home) = (repository.checkout, repository.home)
      let reviewed = Reviewed(
        checkout: checkout, home: home, environment: repository.environment, kind: kind)
      if kind == "range" {
        // the first look notes where the reviewer's ranges begin, and reviews nothing
        let start = try reviewed.run("exit 9")
        try #require(start.end == .exited(0), "\(start.log)")
      }
      try write([kind == "plan" ? "plans/a.md" : "kite.txt": "# A kite\n"], in: checkout)
      try commit("A kite", in: checkout)
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      try work(reviewed)
    }
  }

  /// An answer may quote a key of the plan: it is told by its kind to the session.
  @Test func aKeyInAnAnswerIsToldByItsKind() throws {
    try withWhatWaits(for: "plan") { reviewed in
      let ran = try reviewed.run(
        "echo '### 1. Of \(madeUpToken)'; echo 'Points raised: 1'")
      #expect(ran.end == .exited(0))
      let told = try String(contentsOfFile: "\(reviewed.home)/told", encoding: .utf8)
      #expect(told.hasSuffix("Its answer:\n\n### 1. Of <a GitHub token>\nPoints raised: 1\n"))
      #expect(!showsAnyOfTheToken(ran.log + told))
    }
  }

  /// A warning written last on standard error neither fails the review nor stands in what is kept and told.
  @Test(arguments: ["plan", "range"])
  func aWarningOfAReviewersIsNoPartOfWhatIsKeptAndTold(kind: String) throws {
    try withWhatWaits(for: kind) { reviewed in
      let points = kind == "plan" ? 1 : 0
      let ran = try reviewed.run(
        "echo '### 1. The answer'; echo 'Points raised: \(points)'; echo 'a warning of its own' >&2"
      )
      #expect(ran.end == .exited(0), "\(ran.log)")
      #expect(try reviewed.noted().hasSuffix(" \(points)"), "\(ran.log)")
      #expect(
        try reviewed.kept() == "### 1. The answer\nPoints raised: \(points)", "\(ran.log)"
      )
      guard kind == "plan" else { return }
      let told = try String(contentsOfFile: "\(reviewed.home)/told", encoding: .utf8)
      #expect(told.hasSuffix("Its answer:\n\n### 1. The answer\nPoints raised: 1\n"), "\(told)")
    }
  }

  /// Linux starts no program with a word of 128 KiB, so of a long answer the beginning is told, with the file that holds it
  /// whole.
  @Test func aLongAnswerIsToldByItsBeginningAndItsFile() throws {
    try withWhatWaits(for: "plan") { reviewed in
      let ran = try reviewed.run(
        """
        echo '### 1. A kite'
        i=0; while [ $i -lt 3000 ]; do echo "line $i of the point, which says the same over and over é"; i=$((i+1)); done
        echo 'Points raised: 1'
        """)
      #expect(ran.end == .exited(0), "\(ran.log)")
      let tip = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      let told = try String(contentsOfFile: "\(reviewed.home)/told", encoding: .utf8)
      #expect(told.contains("\n### 1. A kite\nline 0 of the point"), "\(told.prefix(1000))")
      #expect(told.utf8.count < 128 * 1024)
      let file = "\(reviewed.home)/.cache/one-gate/reviews/kite/\(tip)-plan-fake.txt"
      #expect(
        told.contains(
          "read the file \(file) on \(shortHostName()), which begins:\n\n### 1. A kite\n"
        ),
        "\(told.prefix(1000))")
      #expect(
        ran.log.contains(
          "of the answer with its 1 points the beginning alone was told by \(reviewed.home)/tell, as it is too long, with "
            + "the file that holds it whole, \(file)"), "\(ran.log)")
      #expect(try reviewed.kept().hasSuffix("Points raised: 1"))
    }
  }

  /// A script whose interpreter no sandbox holds would fail at each plan and range, which would be noted as failed reviews:
  /// it is refused as what is wrong with the machine, before any review. The systemd-run here runs what it is given.
  @Test(arguments: ["plan", "range"])
  func aReviewerWhoseInterpreterIsNotInTheSandboxIsRefused(kind: String) throws {
    try withWhatWaits(for: kind) { reviewed in
      let file = "\(reviewed.home)/.config/one-gate/review.json"
      let machine = try String(contentsOfFile: file, encoding: .utf8)
      let program = "\(reviewed.home)/script"
      try write(
        [
          ".config/one-gate/review.json": machine.replacing(
            #""program": "/bin/sh""#, with: "\"program\": \"\(program)\""),
          "bin/systemd-run": """
          #!/bin/sh
          while [ "$1" != catatonit ]; do shift; done
          shift 2
          case $1 in
            fake) echo began >>"${0%/bin/*}/began"; echo 'Points raised: 0' ;;
            *) exec "$@" ;;
          esac
          """,
        ], in: reviewed.home)
      try makeExecutable("\(reviewed.home)/bin/systemd-run")
      for (line, missing) in [
        ("#!/no/such/node --x", "/no/such/node"), ("#!/usr/bin/env no-such-node", "no-such-node"),
      ] {
        try write(["script": "\(line)\n"], in: reviewed.home)
        try makeExecutable(program)
        let ran = try reviewed.run("")
        #expect(ran.end == .exited(1), "\(ran.log)")
        #expect(
          ran.log.contains(
            "gives the reviewer fake the program \(program), whose first line names \(missing) to run it, which is not in "
              + "a review's sandbox: install it"), "\(ran.log)")
      }
      #expect(!FileManager.default.fileExists(atPath: "\(reviewed.home)/began"))
      try write(["script": "#!/usr/bin/env sh\n"], in: reviewed.home)
      try makeExecutable(program)
      let ran = try reviewed.run("")
      #expect(ran.end == .exited(0), "\(ran.log)")
      #expect(FileManager.default.fileExists(atPath: "\(reviewed.home)/began"))
    }
  }

  /// The bound of all reviews together, and their weight against the user's other services, is set before the first sandbox starts, the look at whether one does among them, for a
  /// call by hand as for the timer's run, and one that the slice does not take, as a file of the user's says otherwise,
  /// refuses the run before any review.
  @Test(arguments: ["plan", "range", "waiting"])
  func theMemoryAndTheWeightOfAllReviewsAreSetBeforeTheFirst(kind: String) throws {
    try withWhatWaits(for: kind == "waiting" ? "range" : kind) { reviewed in
      let systemctl = try String(contentsOfFile: "\(reviewed.home)/bin/systemctl", encoding: .utf8)
      let systemdRun = try String(
        contentsOfFile: "\(reviewed.home)/bin/systemd-run", encoding: .utf8)
      try write(
        [
          "slice": "",
          "bin/systemd-run": systemdRun.replacing(
            "home=${0%/bin/*}\n", with: "home=${0%/bin/*}\ncat \"$home/slice\" >>\"$home/bounds\"\n"
          ),
        ], in: reviewed.home)
      try makeExecutable("\(reviewed.home)/bin/systemd-run")
      func run() throws -> (end: End, log: String) {
        kind == "waiting"
          ? try oneGate(
            "review", "waiting", "--each", reviewed.folder, in: reviewed.folder,
            environment: reviewed.environment)
          : try reviewed.run("echo 'Points raised: 0'")
      }
      let bound = try run()
      #expect(bound.end == .exited(0), "\(bound.log)")
      let bounds = try String(contentsOfFile: "\(reviewed.home)/bounds", encoding: .utf8)
      #expect(
        bounds.hasPrefix("MemoryMax=25769803776\nMemorySwapMax=0\nCPUWeight=20\n"), "\(bounds)")
      for another in [
        "MemoryMax=infinity MemorySwapMax=0 CPUWeight=20",
        "MemoryMax=25769803776 MemorySwapMax=0 CPUWeight=100",
      ] {
        try write(
          [
            "bin/systemctl": systemctl.replacing(
              "cat \"$home/slice\"", with: "echo \(another.replacing(" ", with: "; echo "))"),
            "bounds": "",
          ], in: reviewed.home)
        try makeExecutable("\(reviewed.home)/bin/systemctl")
        let refused = try run()
        #expect(refused.end == .exited(1), "\(refused.log)")
        #expect(
          refused.log.contains(
            "has the bound \(another) after it was set to MemoryMax=25769803776 MemorySwapMax=0 CPUWeight=20, the "
              + "\"memory\": \"24G\" of the machine's file"), "\(refused.log)")
        #expect(try String(contentsOfFile: "\(reviewed.home)/bounds", encoding: .utf8) == "")
      }
    }
  }

  /// A program that cannot be started tells nobody, which is said as of one that failed, with the answer's file to send.
  @Test func aTellThatDoesNotStartIsSaidWithTheAnswersFile() throws {
    try withWhatWaits(for: "plan") { reviewed in
      try FileManager.default.removeItem(atPath: "\(reviewed.home)/tell")
      let ran = try reviewed.run("echo '### 1. A kite'; echo 'Points raised: 1'")
      #expect(ran.end == .exited(1), "\(ran.log)")
      let tip = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      #expect(
        ran.log.contains("the review is noted, and its points were not told: "),
        "\(ran.log)")
      #expect(
        ran.log.contains(
          "; send \(reviewed.home)/.cache/one-gate/reviews/kite/\(tip)-plan-fake.txt to the session of kite"
        ),
        "\(ran.log)")
    }
  }

  /// Points told twice have the same work done twice, so they are to be sent by hand where the program that tells says that
  /// nothing was sent, and elsewhere only after a look at whether the session has them; a signal says so too, before its
  /// own last line.
  @Test(arguments: [
    ("echo 'two are open'; exit 3", 1, "exit status 3: two are open", false),
    ("echo 'see the inbox'; exit 75", 1, "exit status 75: see the inbox", true),
    ("echo 'broken pipe'; exit 255", 1, "exit status 255: broken pipe", true),
    ("echo 'on its way'; kill -9 $$", 1, "signal 9 (SIGKILL): on its way", true),
    ("kill -TERM $PPID; sleep 900", 128 + SIGTERM, "", true),
  ])
  func pointsThatMayHaveBeenToldAreNotAskedToBeSent(
    tell: String, status: Int32, said: String, mayHaveThem: Bool
  ) throws {
    try withWhatWaits(for: "plan") { reviewed in
      try write(["tell": "#!/bin/sh\n\(tell)\n"], in: reviewed.home)
      try makeExecutable("\(reviewed.home)/tell")
      let ran = try reviewed.run("echo '### 1. A kite'; echo 'Points raised: 1'")
      #expect(ran.end == .exited(status), "\(ran.log)")
      let tip = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      let answer = "\(reviewed.home)/.cache/one-gate/reviews/kite/\(tip)-plan-fake.txt"
      let program = said.isEmpty ? "" : "\(reviewed.home)/tell ended with \(said)"
      let log = ran.log
      #expect(
        log.contains(
          "the review is noted, and its points were not told: \(program); send \(answer) to the session of kite"
        )
          == !mayHaveThem, "\(log)")
      #expect(
        log.contains(
          "the review is noted, and whether its points were told is not known: \(program)")
          == mayHaveThem,
        "\(log)")
      #expect(
        log.contains(
          "; look first whether the session of kite has them, and send it \(answer) only where it has not"
        ) == mayHaveThem,
        "\(log)")
    }
  }

  /// A review that is noted is not made again, so a signal that comes once its note is on origin, and before the program
  /// that tells has begun, leaves nobody but the user to send its points.
  @Test(arguments: [
    (
      push: "\"$git\" \"$@\"; kill -TERM $PPID; sleep 900", delete: "",
      says:
        "whether the review is noted is not known, as a signal ended that, and its points were not told"
    ),
    (
      // the first of the two is before the push; the signal has come to one-gate once it is pending no more
      push: "touch \"$0.pushed\"",
      delete: """
      if [ -e "$0.pushed" ]; then
        kill -TERM $PPID
        while grep -q '^ShdPnd:.*[4567cdef]...$' /proc/$PPID/status; do :; done
      fi
      """, says: "the review is noted, and its points were not told"
    ),
  ])
  func pointsThatASignalKeptFromBeingToldAreAskedToBeSent(
    push: String, delete: String, says: String
  ) throws {
    try withWhatWaits(for: "plan") { reviewed in
      let git = try answer(["sh", "-c", "command -v git"], in: reviewed.home)
      try write(
        [
          "tell": "#!/bin/sh\nexit 3\n",
          "bin/git": """
          #!/bin/sh
          git=\(git.trimmingCharacters(in: .newlines))
          case "$*" in
            *" push "*|"push "*) \(push) ;;
            *"update-ref -d "*) :; \(delete) ;;
          esac
          exec "$git" "$@"

          """,
        ], in: reviewed.home)
      try makeExecutable("\(reviewed.home)/tell")
      try makeExecutable("\(reviewed.home)/bin/git")
      let ran = try reviewed.run("echo '### 1. A kite'; echo 'Points raised: 1'")
      let log = ran.log
      #expect(ran.end == .exited(128 + SIGTERM), "\(log)")
      #expect(try reviewed.noted().hasSuffix(" 1"), "\(log)")
      let tip = try gitAnswer(["rev-parse", "HEAD"], in: reviewed.checkout)
      let answer = "\(reviewed.home)/.cache/one-gate/reviews/kite/\(tip)-plan-fake.txt"
      #expect(log.contains("one-gate review: fake: \(says)"), "\(log)")
      #expect(log.contains(" send \(answer) to the session of kite"), "\(log)")
    }
  }

  /// A plan about quotas may be quoted in its review: one that a signal ended then is no spent quota, by which the work on
  /// the plan would pass, nor is a range's.
  @Test(arguments: ["plan", "range"])
  func aReviewCutShortAfterItQuotedTheWordsOfASpentQuotaFailed(kind: String) throws {
    try withWhatWaits(for: kind) { reviewed in
      let ran = try reviewed.run("echo 'The plan says QUOTA SPENT'; kill -9 $$")
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(
        try reviewed.noted().hasSuffix(": the reviewer ended with signal 9 (SIGKILL)"), "\(ran.log)"
      )
    }
  }

  /// A spent quota says nothing of the commits: neither origin's notes nor the findings get a word of it, so the range is
  /// due at the next look as it was, and the run says so in one line and keeps the answer.
  @Test func aRangeWhoseReviewersQuotaIsSpentIsNotNotedAndIsTriedAtTheNextRun() throws {
    try withWhatWaits(for: "range") { reviewed in
      let checkout = reviewed.checkout
      let start = try gitAnswer(["rev-parse", "HEAD^"], in: checkout)
      // a range is due once its commit is a day old
      let twoDaysAgo = Int(Date().timeIntervalSince1970) - 2 * 24 * 60 * 60
      try git(
        ["commit", "--quiet", "--amend", "--no-edit"], in: checkout,
        given: ["GIT_COMMITTER_DATE": "@\(twoDaysAgo) +0000"])
      try git(["push", "--quiet", "--force", "origin", "main"], in: checkout)
      let tip = try gitAnswer(["rev-parse", "HEAD"], in: checkout)
      func onOrigins() throws -> [String] {
        try ["kite", "findings"].map {
          try gitAnswer(
            ["--git-dir", "\(reviewed.folder)/\($0).git", "for-each-ref"], in: reviewed.folder)
        }
      }
      func waiting(_ reviewer: String) throws -> (end: End, log: String) {
        try write(["reviewer": reviewer + "\n"], in: reviewed.home)
        let ran = try oneGate(
          "review", "waiting", "--each", reviewed.folder, in: reviewed.folder,
          environment: reviewed.environment)
        return (ran.end, ran.log)
      }
      let before = try onOrigins()
      let spent = "echo 'QUOTA SPENT until Monday'; exit 1"
      let said =
        "fake's quota is spent, so the range \(start)..\(tip) of kite is not reviewed, and nothing "
        + "is noted: the next run tries it again; "

      let byHand = try reviewed.run(spent)
      #expect(byHand.end == .exited(0), "\(byHand.log)")
      #expect(byHand.log.contains(said), "\(byHand.log)")
      #expect(try onOrigins() == before)
      #expect(try reviewed.kept().hasPrefix("QUOTA SPENT until Monday"))

      for _ in 1...2 {
        let ran = try waiting(spent)
        #expect(ran.end == .exited(0), "\(ran.log)")
        #expect(ran.log.contains(said), "\(ran.log)")
        #expect(
          ran.log.contains("fake: ranges 1, and its quota is spent, so the next run tries again"),
          "\(ran.log)")
        let last = ran.log.split(separator: "\n").last ?? ""
        #expect(last.contains("is behind by 1 commits of 1 repositories, "), "\(ran.log)")
        #expect(last.contains(", its quota is spent, and it is tried again at "), "\(ran.log)")
        #expect(try onOrigins() == before)
      }

      let reviewedNow = try waiting("echo 'Points raised: 0'")
      #expect(reviewedNow.end == .exited(0), "\(reviewedNow.log)")
      #expect(try reviewed.noted() == "fake a-model range \(start)..\(tip) 0")
    }
  }

  /// A reviewer that is told of a point by its heading alone, and of none by its count, is no finished review.
  @Test func aPlansReviewWhoseCountItsHeadingsContradictFailed() throws {
    try withWhatWaits(for: "plan") { reviewed in
      let ran = try reviewed.run("echo '### 1. A kite'; echo 'Points raised: 0'")
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(
        try reviewed.noted().hasSuffix(
          " failed: its last line says 0 points, and it holds 1 headings ### <n>. <title>"),
        "\(ran.log)")
    }
  }

  /// What is noted, on an origin that may be public, holds no word of the reviewer's; what is kept holds both streams.
  @Test(arguments: ["plan", "range"])
  func aReviewerThatAnswersOnStandardErrorFailsAndIsNotedSo(kind: String) throws {
    try withWhatWaits(for: kind) { reviewed in
      let ran = try reviewed.run("echo 'a private word' >&2; echo 'Points raised: 0' >&2")
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(
        try reviewed.noted().hasSuffix(
          ": the reviewer ended with exit status 0 and wrote nothing on standard output, where its answer is read: what "
            + "it wrote is on standard error alone"), "\(ran.log)")
      #expect(
        try reviewed.kept().hasSuffix(
          "which is no part of its answer:\na private word\nPoints raised: 0\n"),
        "\(ran.log)")
    }
  }

  /// No byte of a proof that holds a key reaches the repository of findings; the points and the other proofs do.
  @Test func aProofWithAKeyIsPushedNowhereAndThePointsAre() throws {
    try withWhatWaits(for: "range") { reviewed in
      let ran = try reviewed.run(
        """
        for word; do
          case $word in BindPaths=*:/review/found) found=${word#BindPaths=} ;; esac
        done
        cd "${found%:*}" || exit 9
        mkdir 1 2; echo '# A kite' >1.md; echo '# A string' >2.md
        echo 'KEY=\(madeUpToken)' >1/run.sh; echo 'true' >2/run.sh; echo 'Points raised: 2'
        """)
      #expect(ran.end == .exited(0), "\(ran.log)")
      let findings = ["--git-dir", "\(reviewed.folder)/findings.git"]
      let patches = try gitAnswer(
        findings + ["log", "--format=%B", "--patch", "main"], in: reviewed.folder)
      #expect(!showsAnyOfTheToken(patches + ran.log))
      #expect(patches.contains("\n+# A kite\n"), "\(patches)")
      #expect(patches.contains("\n+# A string\n"), "\(patches)")
      #expect(patches.contains("found/1/run.sh, which holds a GitHub token, "), "\(patches)")
      let files = try gitAnswer(
        findings + ["ls-tree", "-r", "--name-only", "main"], in: reviewed.folder)
      #expect(files.split(separator: "\n").filter { $0.hasSuffix(".sh") }.count == 1, "\(files)")
      #expect(files.contains("-fake-2/run.sh"), "\(files)")
    }
  }

  /// A range whose answer gives a count its point files do not hold has failed too.
  @Test func aRangeThatFailsByItsPointFilesKeepsStandardErrorToo() throws {
    try withWhatWaits(for: "range") { reviewed in
      let ran = try reviewed.run("echo 'Points raised: 1'; echo 'found/ is full' >&2")
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(
        try reviewed.kept() == """
          Points raised: 1

          What the reviewer wrote on standard error, which is no part of its answer:
          found/ is full

          """, "\(ran.log)")
    }
  }

  /// A value the reviewer was given is looked for in what it wrote on standard error too.
  @Test func aGivenValueOnStandardErrorIsKeptNowhere() throws {
    try withWhatWaits(for: "plan") { reviewed in
      let ran = try reviewed.run(
        "echo 'Points raised: 0'; echo \"it is $A_KEY\" >&2", givenAKey: "a-value-of-its-own")
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(
        ran.log.contains("its standard error held the value of A_KEY"),
        "\(ran.log)")
      #expect(!ran.log.contains("a-value-of-its-own"), "\(ran.log)")
      #expect(!(try reviewed.kept().contains("a-value-of-its-own")))
    }
  }

  /// A folder of proofs that cannot be read is named by the system in its error, which goes into the failed finding: it is
  /// pushed without the value where the reviewer gave the folder that name.
  @Test(
    .enabled(
      if: geteuid() != 0,
      "root may read a file whatever its rights, so none is refused: run this test as another user")
  )
  func aGivenValueInTheSystemsErrorIsPushedNowhere() throws {
    try withWhatWaits(for: "range") { reviewed in
      let ran = try reviewed.run(
        """
        for word; do
          case $word in BindPaths=*:/review/found) found=${word#BindPaths=} ;; esac
        done
        cd "${found%:*}" || exit 9
        echo '# A kite' >1.md; mkdir -p "1/$A_KEY"; chmod 0 "1/$A_KEY"; echo 'Points raised: 1'
        """, givenAKey: "a-value-of-its-own")
      #expect(ran.end == .exited(1), "\(ran.log)")
      let patches = try gitAnswer(
        ["--git-dir", "\(reviewed.folder)/findings.git", "log", "--format=%B", "--patch", "main"],
        in: reviewed.folder)
      #expect(
        patches.contains("held the value of A_KEY, which the reviewer was given"), "\(patches)")
      for said in [patches, ran.log, try reviewed.noted()] {
        #expect(!said.contains("a-value-of-its-own"), "\(said)")
      }
    }
  }
#endif
