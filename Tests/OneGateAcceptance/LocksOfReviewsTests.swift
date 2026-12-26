import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  /// A review by hand with the lock at `path` held by this test: what it said once it waits for the lock, nil where it ended
  /// without, then how it ended once the lock was let go, with all it said.
  private func ranged(
    _ reviewed: ReviewedRepository, whileHeld path: String, by reviewer: String
  ) throws -> (waiting: String?, end: End, text: String) {
    try write(["reviewer": reviewer + "\n"], in: reviewed.home)
    let (end, text) = try attemptInOneLog(
      [
        "bash", "-c",
        """
        mkdir -p "${1%/*}"; exec 9>"$1"; flock 9; : >"$3"
        "$2" review range >"$3" 2>&1 9>&- & pid=$!
        until grep -q "waiting for the re" "$3" || ! kill -0 $pid 2>/dev/null; do sleep 0.05; done
        if grep -q "waiting for the re" "$3"; then cat "$3"; fi; echo "=== let go"
        exec 9>&-
        wait $pid; status=$?; cat "$3"; exit $status
        """, "bash", path, try besideTheTests("one-gate"), "\(reviewed.home)/said",
      ], in: reviewed.checkout, environment: .ofThisProcess(adding: reviewed.environment),
      stoppingAfter: .seconds(secondsUntilATestGivesUp))
    let parts = text.components(separatedBy: "=== let go\n")
    return (parts[0].isEmpty ? nil : parts[0], end, parts.dropFirst().joined())
  }

  /// `work` is given a commit that waits for the review of its range.
  private func withARange(_ work: (_ reviewed: ReviewedRepository, _ tip: String) throws -> Void)
    throws
  {
    try withAReviewedRepository { reviewed in
      let start = try reviewed.review("range")
      try #require(start.end == .exited(0), "\(start.text)")
      try work(reviewed, try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite"))
    }
  }

  /// A repository has one review of its ranges and parts at a time on the machine, whoever makes it, so that no two review one
  /// range, and a review of another repository waits for none.
  @Test func aReviewWaitsForTheOneOfItsRepositoryAlone() throws {
    try withARange { reviewed, tip in
      let locks = "\(reviewed.home)/.cache/onegate/locks"
      let beside = try ranged(
        reviewed, whileHeld: "\(locks)/reviews@other.lock", by: "exit 9")
      #expect(beside.waiting == nil, "\(beside.text)")
      #expect(beside.end == .exited(1), "\(beside.text)")
      let same = try ranged(
        reviewed, whileHeld: "\(locks)/reviews@kite.lock", by: "echo 'Points raised: 0'")
      let said = try #require(same.waiting, "\(same.text)")
      #expect(said.contains("waiting for the reviews of kite"), "\(said)")
      #expect(!said.contains("one-gate review: the range"), "\(said)")
      #expect(same.end == .exited(0), "\(same.text)")
      #expect(try reviewed.noted(on: tip).last?.hasSuffix(" 0") == true)
    }
  }

  /// The lock of a clone goes around its fetches and the pushes of its notes, and no reviewer works under it, which another
  /// review of the clone would wait an hour for.
  @Test func theLockOfACloneGoesAroundItsFetchesAndNotesAndAroundNoReview() throws {
    try withARange { reviewed, _ in
      let lock = "\(reviewed.checkout)/.git/one-gate-review-refs.lock"
      let fetching = try ranged(
        reviewed, whileHeld: lock,
        by:
          "flock --nonblock \"\(lock)\" true && echo free >\"$home/lock\"; echo 'Points raised: 0'")
      let said = try #require(fetching.waiting, "\(fetching.text)")
      #expect(
        said.contains("waiting for the refs of the reviews in \(reviewed.checkout)"), "\(said)")
      #expect(fetching.end == .exited(0), "\(fetching.text)")
      #expect(try String(contentsOfFile: "\(reviewed.home)/lock", encoding: .utf8) == "free\n")
    }
    // the note of a review that ended is written under it: held from within the review, by a program that lives on and
    // lets it go once the command has said that it waits
    try withARange { reviewed, tip in
      let lock = "\(reviewed.checkout)/.git/one-gate-review-refs.lock"
      let noting = try ranged(
        reviewed, whileHeld: "\(reviewed.home)/of-nothing.lock",
        by: """
          setsid flock "\(lock)" bash -c 'touch "$0/held"
            until grep -q "waiting for the re" "$0/said" || [ ! -d "$0" ]; do sleep 0.05; done' "$home" \
            >/dev/null 2>&1 </dev/null &
          until [ -f "$home/held" ]; do sleep 0.05; done
          echo 'Points raised: 0'
          """)
      #expect(noting.end == .exited(0), "\(noting.text)")
      #expect(noting.text.contains("waiting for the refs of the reviews in "), "\(noting.text)")
      #expect(try reviewed.noted(on: tip).last?.hasSuffix(" 0") == true)
    }
  }

  /// A fetch may begin git's own tidying, which goes on once the fetch and OneGate's lock are over and holds the file of the
  /// packed refs meanwhile: a fetch that is to drop a branch waits for it, as the review would end with git's refusal else.
  @Test func aFetchWaitsForTheGitThatPacksTheRefs() throws {
    try withARange { reviewed, tip in
      try git(["push", "--quiet", "origin", "HEAD:side"], in: reviewed.checkout)
      try git(["fetch", "--quiet", "origin"], in: reviewed.checkout)
      try git(["push", "--quiet", "origin", ":side"], in: reviewed.checkout)
      // the push from here dropped the branch here too, which another machine's does not
      try git(["update-ref", "refs/remotes/origin/side", tip], in: reviewed.checkout)
      let git = try answer(["sh", "-c", "command -v git"], in: reviewed.home)
        .trimmingCharacters(in: .newlines)
      let lock = "\(reviewed.checkout)/.git/packed-refs.lock"
      // git gives up after a second where nothing else is set
      try write(
        [
          "bin/git": """
          #!/bin/sh
          home=${0%/bin/*}
          case " $* " in *" fetch "*" --prune origin "*)
            [ -f "$home/packed" ] || {
              : >"$home/packed"; : >"\(lock)"
              (sleep 2; rm "\(lock)") >/dev/null 2>&1 </dev/null &
            } ;;
          esac
          exec "\(git)" "$@"

          """
        ], in: reviewed.home)
      try makeExecutable("\(reviewed.home)/bin/git")
      let (end, text) = try reviewed.review("range", by: "echo 'Points raised: 0'")
      #expect(FileManager.default.fileExists(atPath: "\(reviewed.home)/packed"), "\(text)")
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.noted(on: tip).last?.hasSuffix(" 0") == true, "\(text)")
    }
  }
#endif
