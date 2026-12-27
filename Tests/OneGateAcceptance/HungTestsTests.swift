#if os(Linux)
  import Foundation
  import OneGate
  import OneGateFixtures
  import Testing

  /// Gives the work what `ends-hung-tests` of the test program printed of a program named as SwiftPM's of a package's tests,
  /// with no file left to open from when that was asked for its stacks, or, "unnamed", from before its processes were
  /// named. It lets itself be ended.
  private func endedWithNoFileLeft(
    _ more: String..., before: String = ":", asked: String = ":",
    work: (_ end: End, _ text: String) throws -> Void,
    output: (_ printed: String) -> Void = { _ in }
  )
    throws
  {
    try inRepository(["a": "a"]) { folder in
      // Linux tells of a process by the file it runs, which of a script is its shell
      let tests = "\(folder)/kite-test-runner"
      // the other waits as Swift's own does while it prints the stacks of one of them
      for (program, name) in [("/bin/bash", tests), ("/bin/sleep", "\(folder)/swift-backtrace")] {
        try FileManager.default.copyItem(
          atPath: URL(fileURLWithPath: program).resolvingSymlinksInPath().path, toPath: name)
        try makeExecutable(name)
      }
      // found in the folder it is started in, as Linux reads no more of this line than some paths are long
      let hangs = """
        #!./kite-test-runner
        asked() { \(asked); : >"$1.asked"; }
        trap 'asked "$1"' QUIT
        \(before)
        echo "the last line before it hung"
        : >"$1.ready"
        while :; do sleep 0.05 & wait $!; done
        """
      try write(["hangs": hangs], in: folder)
      try makeExecutable("\(folder)/hangs")
      let (end, text) = try attemptInOneLog(
        [
          try besideTheTests("interrupted-gate"), "ends-hung-tests", "\(folder)/hangs",
          "\(folder)/output",
        ]
          + more, in: folder, stoppingAfter: .seconds(secondsUntilATestGivesUp))
      try work(end, text)
      output(try String(contentsOfFile: "\(folder)/output", encoding: .utf8))
    }
  }

  /// With its mend.
  private func timesTheCauseIsSaid(in text: String) -> Int {
    let causes = text.components(separatedBy: "(no file was left to open)").count - 1
    let mends = text.components(separatedBy: "ulimit -n").count - 1
    return max(causes, mends)
  }

  /// The processes cannot be read then, so what the run started may still run: that is said beside its output, which is
  /// what tells why it hung.
  @Test func theOutputOfAHungRunIsAnsweredWhereWhatItStartedCannotBeLookedFor() throws {
    try endedWithNoFileLeft { end, text in
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("printed: the last line before it hung\n"), "\(text)")
      #expect(text.contains("seen: no stack was printed as it hung: "), "\(text)")
      #expect(text.contains(" had started may still run, which is not known, as "), "\(text)")
      #expect(text.contains("look for it with ps "), "\(text)")
      #expect(
        text.contains("\nwhether they were still being printed is not known, as "), "\(text)")
      #expect(timesTheCauseIsSaid(in: text) == 1, "\(text)")
    }
  }

  /// A test may print what Swift does as it is asked for its stacks, and the tests go on after theirs.
  @Test func theOutputOfAHungRunIsWholeButForTheStacksItWasAskedFor() throws {
    let header = "*** Signal 3: Backtracing from 0x7f954409b247... done ***"
    try endedWithNoFileLeft(
      before: "echo '\(header)'; echo planted",
      asked:
        "echo '\(header)'; echo 'Thread 0 crashed:'; echo 'Backtrace took 0.00s'; echo it went on"
    ) { end, text in
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains("printed: \(header)\nplanted\nthe last line before it hung\nit went on\n"),
        "\(text)")
      #expect(text.contains("seen: as it hung, no thread stood in a file"), "\(text)")
      #expect(!text.contains("the end of those stacks was not printed"), "\(text)")
    }
  }

  /// Swift reads much before it prints, so the second may begin a while after it is asked, and is waited for as the first was.
  /// One that prints at once is asked only when the first is done, as the two print into one file.
  @Test(arguments: [0, 1])
  func theStacksOfEachProcessOfItsTestsAreWaitedForAndNotMixed(secondBeginsAfter: Int) throws {
    let header = "*** Signal 3: Backtracing from 0x7f954409b247... done ***"
    func stacks(of name: String) -> String {
      "echo '\(header)'; echo 'Thread 0 \"\(name)\" crashed:'; ./swift-backtrace 0.2; echo; echo 'Backtrace took 0.20s'"
    }
    try endedWithNoFileLeft(
      "reads-files",
      before: """
        # in a group of its own, as `swift test` starts each, which is ended alone
        set -m
        ( set +m; trap 'sleep \(secondBeginsAfter); \(stacks(of: "second").replacing("'", with: #"'\''"#)); echo it went on' QUIT
          : >"$1.second"; while :; do sleep 0.05 & wait $!; done ) &
        set +m
        until [ -e "$1.second" ]; do sleep 0.02; done
        """,
      asked: stacks(of: "first")
    ) { end, text in
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("printed: the last line before it hung\n"), "\(text)")
      #expect(!text.contains("the end of those stacks was not printed"), "\(text)")
      #expect(!text.contains("not asked for"), "\(text)")
      let kept = try #require(
        text.firstMatch(of: /the stacks of every thread as it hung: .*?(\/.+)/)?.output.1, "\(text)"
      )
      let stacks = try String(contentsOfFile: String(kept), encoding: .utf8)
      for name in ["first", "second"] {
        #expect(
          stacks.contains("\(header)\nThread 0 \"\(name)\" crashed:\n\nBacktrace took 0.20s"),
          "\(stacks)")
      }
    }
  }

  /// A gate that this one runs inside gives it less than the seconds of the stacks, and kills it then with its cleanup undone.
  @Test func theStacksAreWaitedForNoLongerOnceASignalCame() throws {
    try endedWithNoFileLeft(
      "reads-files", "signalled",
      // which the signal does not end, and which says that it was let come to its own end
      asked: "trap '' TERM; : >\"$1.asked\"; ./swift-backtrace 40 && echo it came to its end"
    ) { end, text in
      #expect(end == .exited(128 + SIGTERM), "\(text)")
      #expect(!text.contains("printed: "), "\(text)")
    } output: {
      #expect(!$0.contains("it came to its end"), "\($0)")
    }
  }

  /// Nobody knows then whether a process of its tests ran, so that is not said, and what the run started may still run.
  @Test func aHungRunWhoseProcessesCannotBeNamedIsSaidToHaveHadNoStackReadAndItsOutputIsAnswered()
    throws
  {
    try endedWithNoFileLeft("unnamed") { end, text in
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("printed: the last line before it hung\n"), "\(text)")
      #expect(
        text.contains(
          "seen: no stack was read as it hung, as the system's processes could not be read, for the cause told below"
        ),
        "\(text)")
      #expect(timesTheCauseIsSaid(in: text) == 1, "\(text)")
      #expect(text.contains(" had started may still run, which is not known, as "), "\(text)")
      #expect(!text.contains("no process of its tests was running"), "\(text)")
    }
  }

  /// Its last line is read at each look that finds nothing new, and none of those looks opens the output anew.
  @Test func theOutputOfASilentRunIsToldWhereNoFileIsLeftToOpenBeforeItFellSilent() throws {
    try inRepository(["a": "a"]) { folder in
      // prints until the program that started it has its output open, and then until that can open no more
      let silent = """
        #!/bin/bash
        printed=$(readlink /proc/$$/fd/1)
        until ls -l "/proc/$PPID/fd" | grep -qF -- "-> $printed"; do echo waits; sleep 0.02; done
        : >"$1.opened"
        until [ -s "$1.none" ]; do echo waits; sleep 0.02; done
        echo "the last line before it hung"
        : >"$1.hangs"
        exec sleep 900
        """
      try write(["silent": silent], in: folder)
      try makeExecutable("\(folder)/silent")
      // whose own temporary folder is left, as it can open none to delete it
      let (end, text) = try attemptInOneLog(
        [
          try besideTheTests("interrupted-gate"), "ends-a-silent-run", "\(folder)/silent",
          "\(folder)/file",
        ], in: folder, environment: .ofThisProcess(adding: ["TMPDIR": folder]),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("the last line before it hung\n"), "\(text)")
      #expect(
        text.contains(" printed nothing for 5 s after these lines"), "\(text)")
      #expect(text.contains("\nno stack was read as it hung, as "), "\(text)")
    }
  }

  /// What a signal ended has no reader of its output.
  @Test func aSignalAsAHungRunIsEndedIsNoRefusalToSayBesideItsOutput() throws {
    try endedWithNoFileLeft("signalled") { end, text in
      #expect(end == .exited(128 + SIGTERM), "\(text)")
      #expect(!text.contains("printed: "), "\(text)")
      #expect(!text.contains("seen: "), "\(text)")
    }
  }
#endif
