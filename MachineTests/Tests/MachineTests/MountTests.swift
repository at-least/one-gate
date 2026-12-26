#if os(Linux)
  import Foundation
  import ProcessRunner
  import Testing

  /// Whether this user may make a mount of its own, as one on Ubuntu may not.
  private let mayMount =
    (try? attemptInOneLog(["unshare", "--user", "--map-root-user", "--mount", "true"]).end)
    == .exited(0)

  /// What a killed run left holds a folder and a file of the same disk and a folder in memory, each mounted there: the next
  /// run removes all but them, says so, and neither touches what they hold nor its rights. Another subcommand than `test`
  /// says nothing of it, as its errors may be another program's to read. It is here, as a whole gate's container lets nobody
  /// mount.
  @Test(
    .enabled(
      if: mayMount,
      "the system lets this user make no mount of its own, as Ubuntu does, and the test needs one: make test on a Debian machine runs it"
    ))
  func aMountInWhatAKilledRunLeftIsLeftWithAllItHolds() throws {
    try inRepository(["a": "a"]) { repository in
      let beside = "\(repository)/.."
      try write(
        [
          "machines/in/file": "kept", "temporary/og-killed/deep/a": "a",
          "temporary/one-gate-runs-0/og-killed": "",
        ], in: beside)
      // what is left of the killed run's folder is told in brackets, by its paths from there
      let script = """
        mkdir -p "$2/bound" "$2/deep/memory" && chmod 700 "$3/one-gate-runs-0" && chmod 500 "$1/in" || exit 9
        stat -c "%d %i" "$2" >"$3/one-gate-runs-0/og-killed"
        mount --bind "$1" "$2/bound" && mount -t tmpfs none "$2/deep/memory" || exit 9
        : >"$2/deep/file" && mount --bind "$1/in/file" "$2/deep/file" || exit 9
        echo kept >"$2/deep/memory/file"
        TMPDIR="$3" "$4" test
        echo "left [$(cd "$2" && find . | LC_ALL=C sort | tr '\\n' ' ')]"
        echo "rights [$(stat -c %a "$1/in")] file [$(cat "$1/in/file")]"
        echo "of another subcommand [$(TMPDIR="$3" "$4" systems 2>&1 | grep -c og-killed)]"
        umount "$2/bound" "$2/deep/memory" "$2/deep/file" && TMPDIR="$3" "$4" test
        echo "then [$(ls -A "$3" "$3/one-gate-runs-0" | tr '\\n' ' ')]"
        """
      let folder = try answer(["realpath", beside], in: repository)
      let its = "\(folder)/temporary/og-killed"
      let later = ": the next run of one-gate removes what then can be"
      let ran = try attemptInOneLog(
        [
          "unshare", "--user", "--map-root-user", "--mount", "sh", "-c", script, "sh",
          "\(folder)/machines", its, "\(folder)/temporary", try programUnderTest(),
        ], in: repository)
      #expect(ran.end == .exited(0), "\(ran.log)")
      for said in [
        "\(its)/bound: a mount, of which nothing is removed: umount '\(its)/bound'",
        "\(its)/deep/memory: a mount, of which nothing is removed: umount '\(its)/deep/memory'",
        "\(its)/deep/file: a mount, of which nothing is removed: umount '\(its)/deep/file'",
        "left [. ./bound ./bound/in ./bound/in/file ./deep ./deep/file ./deep/memory ./deep/memory/file ]",
        "rights [500] file [kept]", "of another subcommand [0]",
        "whose run has ended, cannot be removed whole: ",
        later, "removed 1 temporary folder of runs that have ended",
        "then [\(folder)/temporary: one-gate-runs-0  \(folder)/temporary/one-gate-runs-0: ]",
      ] {
        #expect(ran.log.contains(said), "\(said): \(ran.log)")
      }
      #expect(try String(contentsOfFile: "\(folder)/machines/in/file", encoding: .utf8) == "kept")
      // else the test's own folder could not be deleted
      try run(
        ["chmod", "700", "\(folder)/machines/in"], output: .ofThisProcess, errors: .ofThisProcess)
    }
  }

  /// More folders that stay by their marks than were once looked at stand beside a mount and a file, which are met all the
  /// same.
  @Test(
    .enabled(
      if: mayMount,
      "the system lets this user make no mount of its own, as Ubuntu does, and the test needs one: make test on a Debian machine runs it"
    ))
  func aMountBesideAThousandFoldersThatStayIsNamed() throws {
    try inRepository(["a": "a"]) { repository in
      let beside = "\(repository)/.."
      try write(
        ["temporary/og-killed/a": "a", "temporary/one-gate-runs-0/og-killed": ""], in: beside)
      let script = """
        cd "$1" && mkdir mounted && mount -t tmpfs none mounted && echo kept >mounted/file || exit 9
        seq 1100 | sed 's/.*/kite.&/' | xargs mkdir
        seq 1100 | sed 's/.*/kite.&.one-gate-keeps/' | xargs mkdir
        seq 1100 | sed 's/.*/goes.&/' | xargs touch
        chmod 700 "$2/one-gate-runs-0" && stat -c "%d %i" "$1" >"$2/one-gate-runs-0/og-killed"
        TMPDIR="$2" "$3" test
        echo "left [$(ls | grep -c kite)] beside [$(ls | grep -v kite)] file [$(cat mounted/file)]"
        """
      let folder = try answer(["realpath", beside], in: repository)
      let its = "\(folder)/temporary/og-killed"
      let ran = try attemptInOneLog(
        [
          "unshare", "--user", "--map-root-user", "--mount", "sh", "-c", script, "sh", its,
          "\(folder)/temporary", try programUnderTest(),
        ], in: repository)
      #expect(ran.end == .exited(0), "\(ran.log)")
      for said in [
        "\(its)/mounted: a mount, of which nothing is removed: umount '\(its)/mounted'",
        "left [2200] beside [mounted] file [kept]",
      ] {
        #expect(ran.log.contains(said), "\(said): \(ran.log)")
      }
    }
  }

  /// A step's container leaves files of root's in the run's folder, which this user cannot remove: each `one-gate test` names
  /// the one command that does, for any number of them, until somebody runs it.
  @Test func whatIsOfAnotherUserIsToldWithTheCommandThatRemovesIt() throws {
    try inRepository(["a": "a"]) { repository in
      let temporary = "\(try answer(["realpath", "\(repository)/.."], in: repository))/temporary"
      let its = "\(temporary)/og-killed"
      try write(["og-killed/a": "a", "one-gate-runs-\(getuid())/og-killed": ""], in: temporary)
      let version = try answer(["swift", "--version"]).split(separator: " ")
        .first { $0.first?.isNumber == true }
      func asRoot(_ script: String) throws {
        try run(
          [
            "docker", "run", "--rm", "--volume", "\(its):/its",
            "swift:\(try #require(version))-trixie", "sh", "-c", script,
          ], output: .ofThisProcess, errors: .ofThisProcess)
      }
      try asRoot("mkdir /its/roots && touch /its/roots/a /its/roots/b")
      // else the test's own folder could not be deleted
      defer { try? asRoot("rm -rf /its/roots") }
      try run(
        [
          "sh", "-c", #"chmod 700 "$2" && stat -c "%d %i" "$1" >"$2/og-killed""#, "sh", its,
          "\(temporary)/one-gate-runs-\(getuid())",
        ],
        output: .ofThisProcess, errors: .ofThisProcess)
      let ran = try attemptInOneLog(
        [try programUnderTest(), "test"], in: repository,
        environment: .ofThisProcess(adding: ["TMPDIR": temporary]))
      for file in ["a", "b"] {
        #expect(
          ran.log.contains(
            "\(its)/roots/\(file): Permission denied, as it is the user's of number 0; "),
          "\(ran.log)")
      }
      #expect(
        ran.log.contains("; once nothing is mounted in it, sudo rm -rf '\(its)' removes it"),
        "\(ran.log)")
      #expect(ran.log.components(separatedBy: "sudo rm -rf").count == 2, "\(ran.log)")
    }
  }
#endif
