import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What a run made is gone after a signal: each start of its cleanup says that it is one, as the library makes no other
/// once a signal came, and ends each other that runs as it comes. A simulator's are in SimulatorScopeTests, and the ref
/// of a pass's note in UnattendedTests.

/// How a program ended that a stand-in of a test sent the signal.
private struct Ended {
  let end: End
  let text: String
  var last: String { String(text.split(separator: "\n").last ?? "") }

  /// What is amiss with an end by the signal that leaves nothing: its status, its one line, and no word of the library's
  /// about a start it refused, as that line tells of the end alone.
  var wrong: [String] {
    [
      end == .exited(128 + SIGTERM) ? nil : "it ended with \(end)",
      last.hasPrefix("gate: ended by SIGTERM, exit status 143, ")
        ? nil : "its last line tells of no signal",
      last.contains(" Left: nothing it knows of.") ? nil : "it says that something is left",
      text.contains("was not started") ? "it tells of a start refused" : nil,
    ].compactMap(\.self)
  }
}

/// Gives the work a repository and the folder beside it that is the home: `programs` stand first on the PATH, out of its
/// bin, and may write beside that folder. `under` are words before the program's own.
private func besideStandIns(
  _ programs: [String: String], files: [String: String] = ["a": "a"], under: [String] = [],
  _ work: (_ folder: String, _ home: String, _ run: (_ place: String) throws -> Ended) throws ->
    Void
) throws {
  try inRepository(files) { folder in
    let home = "\((folder as NSString).deletingLastPathComponent)/home"
    for (name, script) in programs {
      try write(["bin/\(name)": "#!/bin/sh\nhome=${0%/bin/*}\n\(script)\n"], in: home)
      try makeExecutable("\(home)/bin/\(name)")
    }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    try work(folder, home) { place in
      let (end, text) = try attemptInOneLog(
        under + [try besideTheTests("interrupted-gate"), place], in: folder,
        environment: .ofThisProcess(adding: [
          "PATH": "\(home)/bin:\(path)", "HOME": home,
          // by which Foundation finds the home, and by no HOME
          "CFFIXED_USER_HOME": home,
        ]),
        stoppingAfter: .seconds(secondsUntilATestGivesUp))
      return Ended(end: end, text: text)
    }
  }
}

/// The bound that its caller gave, of a quarter of an hour, would hold the gate past the time in which it is told to have
/// ended.
@Test func aCleanupThatRunsAsASignalComesIsEndedInTheTimeOfTheGate() throws {
  let (end, text) = try attemptInOneLog(
    [try besideTheTests("interrupted-gate"), "cleans-up-past-its-time"],
    stoppingAfter: .seconds(secondsUntilATestGivesUp))
  #expect(end == .exited(0), "\(text)")
  let after = try #require(
    text.firstMatch(of: /the first was ended after (\d+) s/)?.output.1, "\(text)")
  #expect((2...10).contains(try #require(Int(after))), "\(text)")
  #expect(text.contains("the next was not started"), "\(text)")
}

private let unitOfAnEndedReview = "one-gate-review-2147483000-aaaaaaaa.service"

private func names(in folder: String) throws -> [String] {
  try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
}

#if os(Linux)
  /// A docker whose one image is the file `image` of the home and whose containers are files `container-<name>`. The run
  /// of the gate makes its container, but where there is a file `makes-none`, and a folder of no rights in the run's own,
  /// and signals the gate. Its cgroup driver is what the file `cgroup-driver` says.
  private let docker = """
    echo "$*" >>"$home/calls"
    case "$1 $2" in
      "info "*) cat "$home/cgroup-driver" ;;
      "build "*)
        while [ "$1" != --iidfile ]; do shift; done
        : >"$home/image"
        echo sha256:made >"$2" ;;
      "run --rm")
        case "$*" in
          *" cat "*) echo "root:x:0:0" ;;
          *) echo "Swift version 6.4.3 (swift-6.4.3-RELEASE)" ;;
        esac ;;
      "run --name")
        for word; do
          case $word in *:"$home") mkdir -p "${word%:*}/locked/inside" && chmod 0 "${word%:*}/locked" ;; esac
        done
        [ -e "$home/makes-none" ] || : >"$home/container-$3"
        kill -TERM $PPID
        sleep 900 ;;
      "rm --force")
        rm "$home/container-$4" 2>/dev/null || { echo "Error: No such container: $4" >&2; exit 1; }
        echo "$4" ;;
      "container inspect")
        [ -e "$home/container-$3" ] || { echo "Error: No such container: $3" >&2; exit 1; } ;;
      "rmi "*) rm "$home/image" ;;
    esac
    """

  /// The container the signal ended docker's start of may never have been made: docker is asked for some seconds, and says
  /// then that there is none, so none is said to be left.
  @Test(arguments: [true, false])
  func aSignalLeavesNoContainerNoImageAndNoFolderOfTheWholeRun(isContainerMade: Bool) throws {
    try besideStandIns(["docker": docker], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      folder, home, run in
      try write(["cgroup-driver": "systemd"], in: home)
      if !isContainerMade { try write(["makes-none": ""], in: home) }
      let ran = try run("whole-run-in-a-container")
      #expect(ran.wrong == [], "\(ran.text)")
      let calls = try String(contentsOfFile: "\(home)/calls", encoding: .utf8)
      let name = try #require(
        try firstName(of: shapeOfARunsContainer, behind: "run --name ", in: calls), "\(calls)")
      #expect(calls.contains("\nrm --force --volumes \(name)\n"), "\(calls)")
      #expect(calls.contains("\ncontainer inspect \(name)\n") == !isContainerMade, "\(calls)")
      #expect(calls.contains("\nrmi sha256:made\n"), "\(calls)")
      let left = try names(in: home).filter { $0 == "image" || $0.hasPrefix("container-") }
      #expect(left == [], "\(ran.text)")
      #expect(try names(in: "\(home)/.cache/one-gate/containers") == [], "\(ran.text)")
      let deleted =
        (isContainerMade ? "the container \(name); " : "")
        + "the image sha256:made; the folder \(home)/.cache/one-gate/containers/\(name)"
      #expect(ran.last.contains(" Deleted: \(deleted). Left: "), "\(ran.text)")
    }
  }

  /// The signal comes as docker deletes the container, or the image, of a run that had ended: the docker that runs is not
  /// ended by it, so that each is deleted by the one docker that was asked to.
  @Test(arguments: ["rm --force", "rmi "])
  func aDockerThatDeletesAsTheSignalComesGoesOnToItsEnd(deletion: String) throws {
    let signals = docker.replacing("kill -TERM $PPID", with: "exit 0")
      .replacing(
        "case \"$1 $2\" in",
        with: """
          case "$*" in "\(deletion)"*) kill -TERM $PPID; sleep 1; echo "went on" >>"$home/calls" ;; esac
          case "$1 $2" in
          """)
    try besideStandIns(["docker": signals], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      try write(["cgroup-driver": "systemd"], in: home)
      let ran = try run("whole-run-in-a-container")
      #expect(ran.text.contains("gate: SIGTERM, sent by process "), "\(ran.text)")
      let calls = try String(contentsOfFile: "\(home)/calls", encoding: .utf8)
        .split(separator: "\n")
      #expect(calls.count { $0.hasPrefix(deletion) } == 1, "\(calls)")
      #expect(calls.count { $0 == "went on" } == 1, "\(calls)")
      let left = try names(in: home).filter { $0 == "image" || $0.hasPrefix("container-") }
      #expect(left == [], "\(ran.text)")
      #expect(try names(in: "\(home)/.cache/one-gate/containers") == [], "\(ran.text)")
      #expect(!ran.text.contains("gate: left "), "\(ran.text)")
    }
  }

  /// Each names the run that made it by its process's number and that process's start: here the number is this process's,
  /// which another had before it. What a running one made stays, by a number alone too, as an earlier OneGate wrote it.
  /// The docker names its images with no tag, as a run's are, where it is asked for all alone, as version 29 does. One that
  /// something uses is no failure, and one that went with an image made from it is not told of.
  @Test func whatAKilledRunLeftGoesThoughAnotherProcessHasItsNumberNow() throws {
    let (gone, running) = ("\(getpid())_1b00000000", "\(getpid())")
    let there = docker.replacing("kill -TERM $PPID", with: "exit 0")
      .replacing(
        "case \"$1 $2\" in",
        with: """
          case "$1 $2 $5" in
            "ps --all "*) printf '%s\\n' "gate-gone \(gone)" "gate-running \(running)" "gate-unnamed kite" ;;
            "images "*)
              case " $* " in
                *" --all "*) printf '%s\\n' sha256:gone sha256:used sha256:pruned sha256:running sha256:unread sha256:deleted sha256:unnamed ;;
              esac ;;
            "image inspect sha256:gone" | "image inspect sha256:used" | "image inspect sha256:pruned")
              echo "WARNING: Error loading config file" >&2
              echo \(gone) ;;
            "image inspect sha256:unnamed") echo kite ;;
            "rmi sha256:gone ") exit 0 ;;
            "rmi sha256:used ")
              echo "Error response from daemon: conflict: unable to delete 0123 (cannot be forced) - image has dependent child images" >&2
              exit 1 ;;
            "rmi sha256:pruned ") echo "Error response from daemon: No such image: $2" >&2; exit 1 ;;
            "image inspect sha256:running") echo \(running) ;;
            "image inspect sha256:unread") echo "the daemon's words" >&2; exit 1 ;;
            "image inspect sha256:deleted") echo "Error: No such image: $5" >&2; exit 1 ;;
          esac
          case "$1 $2" in
          """)
    try besideStandIns(["docker": there], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      let folders = "\(home)/.cache/one-gate/containers"
      try write(
        [
          "cgroup-driver": "systemd", "\(folders)/gate-\(gone)-aaaaaaaa/file": "",
          "\(folders)/gate-\(running)-aaaaaaaa/file": "",
        ].reduce(into: [:]) { $0[$1.key.replacing("\(home)/", with: "")] = $1.value }, in: home)
      let ran = try run("whole-run-in-a-container")
      let calls = try String(contentsOfFile: "\(home)/calls", encoding: .utf8)
        .split(separator: "\n")
      #expect(calls.contains("rm --force --volumes gate-gone"), "\(ran.text)")
      #expect(!calls.contains("rm --force --volumes gate-running"), "\(ran.text)")
      #expect(
        calls.filter { $0.hasPrefix("rmi ") }.sorted()
          == ["rmi sha256:gone", "rmi sha256:made", "rmi sha256:pruned", "rmi sha256:used"],
        "\(calls)")
      #expect(
        ran.text.contains("gate: deleted the image sha256:gone, whose run is gone"), "\(ran.text)")
      #expect(
        ran.text.contains(
          "gate: the image sha256:used, whose run is gone, stays while a container or another image uses it, and there is "
            + "nothing to mend: "), "\(ran.text)")
      #expect(!ran.text.contains("sha256:pruned"), "\(ran.text)")
      #expect(
        ran.text.contains(
          "gate: the image sha256:unread stays, as docker did not say which run made it: the daemon's words"
        ), "\(ran.text)")
      #expect(!ran.text.contains("sha256:deleted"), "\(ran.text)")
      for said in [
        "gate: the container gate-unnamed stays, as its label one-gate.gate names no process that made it, but \"kite\": "
          + "docker rm --force --volumes gate-unnamed deletes it once no gate runs",
        "gate: the image sha256:unnamed stays, as its label one-gate.gate names no process that made it, but \"kite\": "
          + "docker rmi sha256:unnamed deletes it once no gate runs",
      ] {
        #expect(ran.text.contains(said), "\(said): \(ran.text)")
      }
      #expect(try names(in: folders) == ["gate-\(running)-aaaaaaaa"], "\(ran.text)")
      // what this run made names it so itself
      for made in ["run --name ", "build "] {
        let call = try #require(calls.first { $0.hasPrefix(made) }, "\(calls)")
        #expect(
          try firstName(of: shapeOfAMaker(), behind: #"--label one-gate\.gate="#, in: call) != nil,
          "\(call)")
      }
    }
  }

  @Test func whatAKilledReviewLeftGoesThoughAnotherProcessHasItsNumberNow() throws {
    let gone = "\(getpid())_1b00000000-aaaaaaaa"
    let systemctl = """
      echo "$*" >>"$home/calls"
      [ $2 != list-units ] || printf 'one-gate-review-%s.service loaded active running a review\\n' \
        \(gone) \(getpid())-aaaaaaaa
      """
    try besideStandIns(["systemctl": systemctl]) { _, home, run in
      let running = "\(home)/.cache/one-gate/reviews/.running"
      try write(["\(gone)/file": "", "\(getpid())-aaaaaaaa/file": ""], in: running)
      let ran = try run("stops-what-ended-reviews-left")
      #expect(ran.end == .exited(0), "\(ran.text)")
      let stopped = try String(contentsOfFile: "\(home)/calls", encoding: .utf8)
        .split(separator: "\n").filter { $0.contains(" stop ") }
      #expect(stopped == ["--user stop one-gate-review-\(gone).service"], "\(ran.text)")
      #expect(try names(in: running) == ["\(getpid())-aaaaaaaa"], "\(ran.text)")
    }
  }

  /// `run --name` of docker's is what the gate stands in, and is ended here by a signal, once the gate in it has said its
  /// place: the refusal says which step it stood in, and what bounds that alone.
  @Test func aContainerThatIsEndedIsToldWithTheStepItStoodIn() throws {
    let ended = docker.replacing(
      "kill -TERM $PPID",
      with: """
        for word; do
          case $word in
            *:"$home") mkdir -p "${word%:*}/.cache/one-gate"
              printf 'in the step app/unit' >"${word%:*}/.cache/one-gate/place" ;;
          esac
        done
        kill -KILL $$
        """)
    try besideStandIns(["docker": ended], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      try write(["cgroup-driver": "systemd"], in: home)
      let ran = try run("whole-run-in-a-container")
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(
        ran.text.contains(" ended with signal 9 (SIGKILL), as its gate was in the step app/unit: "),
        "\(ran.text)")
      #expect(ran.text.contains("\"stops-after\""), "\(ran.text)")
    }
  }

  /// The file of its place is a folder here, which no reader takes for a text: the refusal is thrown all the same, with its
  /// advice, and says that.
  @Test func aContainerThatIsEndedIsToldThoughItsPlaceCannotBeRead() throws {
    let ended = docker.replacing(
      "kill -TERM $PPID",
      with: """
        for word; do
          case $word in *:"$home") mkdir -p "${word%:*}/.cache/one-gate/place" ;; esac
        done
        kill -KILL $$
        """)
    try besideStandIns(["docker": ended], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      try write(["cgroup-driver": "systemd"], in: home)
      let ran = try run("whole-run-in-a-container")
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(
        ran.text.contains(
          #/ ended with signal 9 \(SIGKILL\), and what its gate was doing is not known, as \S+/place cannot be read: Is a directory: /#
        ),
        "\(ran.text)")
      #expect(ran.text.contains("\"stops-after\""), "\(ran.text)")
    }
  }

  /// A mount in what a killed run's container left is not to be emptied by a word of the caller's after the removal's own.
  @Test(.makesAMount)
  func theFolderOfAKilledRunsContainerWithAMountIsLeftAndSaidByTheRemovalAlone() throws {
    let killed = ".cache/one-gate/containers/gate-2147483000_1b00000000-aaaaaaaa"
    let mounts = docker.replacing("kill -TERM $PPID", with: "exit 0")
      .replacing(
        "case \"$1 $2\" in",
        with: """
          [ "$1" != ps ] || mount --bind "$home/machines" "$home/\(killed)/mounted"
          case "$1 $2" in
          """)
    try besideStandIns(
      ["docker": mounts], files: ["one-gate.Dockerfile": "FROM a\n"],
      under: ["unshare", "--user", "--map-root-user", "--mount"]
    ) { _, home, run in
      try write(
        ["cgroup-driver": "systemd", "machines/file": "kept", "\(killed)/mounted/under": ""],
        in: home)
      let ran = try run("whole-run-in-a-container")
      let its = "\(home)/\(killed)"
      #expect(
        ran.text.contains(
          "gate: \(its) of a container's run cannot be deleted: \(its)/mounted: a mount, of which nothing is removed: "
            + "umount '\(its)/mounted'; once nothing is mounted in it, rm -rf '\(its)' removes it\n"
        ),
        "\(ran.text)")
      #expect(try String(contentsOfFile: "\(home)/machines/file", encoding: .utf8) == "kept")
    }
  }

  /// An image that is to be booted by systemd and holds none, by docker's own words of the start, or one whose /sbin/init
  /// ends at once: each is refused with what the image needs.
  @Test(arguments: [
    (
      starts:
        #"echo 'exec: "/sbin/init": stat /sbin/init: no such file or directory' >&2; exit 127"#,
      says: "docker did not start it: "
    ), (starts: "echo an-id; exit 0", says: "its /sbin/init has ended: init's own words"),
  ])
  func aContainerThatSystemdDoesNotBootIsRefusedWithThePackagesItNeeds(starts: String, says: String)
    throws
  {
    let boots = docker.replacing("kill -TERM $PPID", with: starts)
      .replacing(
        "case \"$1 $2\" in",
        with: """
          case "$*" in
            "image inspect "*one-gate.boots*) echo systemd ;;
            "inspect "*Pid*) echo 0 ;;
            "logs "*) echo "init's own words" ;;
          esac
          case "$1 $2" in
          """)
    try besideStandIns(["docker": boots], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      try write(["cgroup-driver": "systemd"], in: home)
      let ran = try run("whole-run-in-a-container")
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(ran.text.contains("the container was not booted by systemd: \(says)"), "\(ran.text)")
      #expect(
        ran.text.contains("write apt-get install systemd systemd-sysv dbus-user-session in it"),
        "\(ran.text)")
    }
  }

  /// What the run recorded is read of its copy of the checkout by git: where that gives no answer, here as the copy is no
  /// repository any more, a run that failed ends with its own status, and one that passed is told to have passed.
  @Test(arguments: [
    (3, nil),
    (0, "every part passed in the container, and the record of that cannot be read there"),
  ])
  func aCopyGitCannotReadHidesNotHowTheRunInTheContainerEnded(status: Int32, says: String?) throws {
    let ends = docker.replacing(
      "kill -TERM $PPID",
      with: """
        for word; do case $word in *:"$PWD") rm -rf "${word%:*}/.git" ;; esac; done
        exit \(status)
        """)
    try besideStandIns(["docker": ends], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      try write(["cgroup-driver": "systemd"], in: home)
      let ran = try run("whole-run-in-a-container")
      #expect(ran.end == .exited(says == nil ? status : 1), "\(ran.text)")
      #expect(
        ran.text.contains("gate: how long the steps in the container took is not known: "),
        "\(ran.text)")
      if let says { #expect(ran.text.contains(says), "\(ran.text)") }
    }
  }

  /// The container is started where the cgroup driver docker answers lets it stand, and the run says where that is.
  @Test(arguments: [
    (
      driver: "systemd", words: " --cgroup-parent user-\(getuid()).slice --cpu-shares 256 ",
      said: "gate: the container stands in user-\(getuid()).slice, "
    ),
    (
      driver: "cgroupfs", words: " --cpu-shares 256 ",
      said: "gate: the container is not weighed against this user's other work, "
    ),
  ])
  func theContainerStandsWhereDockersDriverLetsItAndTheRunSaysSo(
    driver: String, words: String, said: String
  ) throws {
    try besideStandIns(["docker": docker], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      try write(["cgroup-driver": driver], in: home)
      let ran = try run("whole-run-in-a-container")
      let calls = try String(contentsOfFile: "\(home)/calls", encoding: .utf8)
        .split(separator: "\n")
      let start = try #require(calls.first { $0.hasPrefix("run --name ") }, "\(ran.text)")
      #expect(start.contains(words))
      #expect(start.contains("--cgroup-parent") == (driver == "systemd"))
      #expect(ran.text.contains(said), "\(ran.text)")
    }
  }

  /// The unit runs on when its systemd-run ended, and its reviewer may take the rights of a folder away.
  @Test func aSignalLeavesNoUnitAndNoFolderOfAReview() throws {
    let systemdRun = """
      while [ "$1" != --unit ]; do shift; done
      : >"$home/unit-$2.service"
      for word; do
        case $word in
          BindPaths=*:/tmp)
            place=${word#BindPaths=}
            mkdir -p "${place%:/tmp}/locked/inside" && chmod 0 "${place%:/tmp}/locked" ;;
        esac
      done
      ls "$home" "$home/.cache/one-gate/reviews/.running" >"$home/began"
      kill -TERM $PPID
      sleep 900
      """
    let systemctl = #"[ "$2" != stop ] || rm "$home/unit-$3""#
    try besideStandIns(["systemd-run": systemdRun, "systemctl": systemctl]) { _, home, run in
      let ran = try run("review")
      #expect(ran.wrong == [], "\(ran.text)")
      let began = try String(contentsOfFile: "\(home)/began", encoding: .utf8)
      for shape in ["unit-\(shapeOfAReviewsUnit())", shapeOfAReviewsFolder()] {
        #expect(
          try firstName(of: shape, behind: "(?:^|\n)", in: began) != nil, "\(shape): \(began)")
      }
      #expect(try names(in: home).filter { $0.hasPrefix("unit-") } == [], "\(ran.text)")
      #expect(try names(in: "\(home)/.cache/one-gate/reviews/.running") == [], "\(ran.text)")
      #expect(!ran.text.contains("cannot be deleted"), "\(ran.text)")
    }
  }

  /// A signal in the stop of the unit, which the systemctl that runs goes on with to its end. One that has ended by then,
  /// which systemctl says by a status of its own, is none left. Where that ends with no answer, or as the user's manager
  /// gives it none, the last line names the unit with the command that stops it.
  @Test(arguments: [
    ("rm \"$home/unit-$3\"", false), ("rm \"$home/unit-$3\"; exit 5", false),
    ("kill -KILL $$", true),
    ("exit 1", true),
  ])
  func aSignalInTheStopOfAReviewsUnitLeavesNoneUnsaid(ends: String, isLeft: Bool) throws {
    let systemdRun = """
      while [ "$1" != --unit ]; do shift; done
      : >"$home/unit-$2.service"
      """
    let systemctl = """
      [ "$2" = stop ] || exit 0
      echo stop >>"$home/signalled"
      kill -TERM $PPID
      sleep 1
      \(ends)
      """
    try besideStandIns(["systemd-run": systemdRun, "systemctl": systemctl]) { _, home, run in
      let ran = try run("review")
      let there = try names(in: home)
      try #require(there.contains("signalled"), "\(ran.text)")
      #expect(try String(contentsOfFile: "\(home)/signalled", encoding: .utf8) == "stop\n")
      // the work ends there, though the stop goes on
      #expect(!ran.text.contains("the reviewer answered"), "\(ran.text)")
      let left = there.filter { $0.hasPrefix("unit-") }
      if isLeft {
        #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
        let unit = try #require(left.first, "\(ran.text)").dropFirst("unit-".count)
        #expect(
          ran.last.contains(
            " Left: the unit \(unit), where the reviewer may still run: systemctl --user stop \(unit) stops it. "
          ),
          "\(ran.text)")
      } else {
        #expect(ran.wrong == [], "\(ran.text)")
        #expect(left == [], "\(ran.text)")
      }
    }
  }

  /// A git that was stopped as it read origin's address is no answer that there is no origin, without which the run in the
  /// container would take the clone it is of for one.
  @Test func aGitThatIsStoppedIsNoAnswerThatTheCheckoutHasNoOrigin() throws {
    let git = """
      case " $* " in *" remote get-url origin "*) kill -KILL $$ ;; esac
      exec /usr/bin/git "$@"
      """
    try besideStandIns(["docker": docker, "git": git], files: ["one-gate.Dockerfile": "FROM a\n"]) {
      _, home, run in
      try write(["cgroup-driver": "systemd"], in: home)
      let ran = try run("whole-run-in-a-container")
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(
        ran.last.hasSuffix(
          "git --no-replace-objects remote get-url origin ended with signal 9 (SIGKILL)"),
        "\(ran.text)")
      #expect(!(try names(in: home).contains { $0.hasPrefix("container-") }), "\(ran.text)")
    }
  }

  /// The reviewer mounted a folder of the machine's in the review's, which is no part of it: the folder is left with that
  /// alone, the last line names it, and what is mounted there is as it was, its rights too. A signal keeps no deletion from
  /// its start. That a folder of no rights is deleted too, `aSignalLeavesNoUnitAndNoFolderOfAReview` holds: this one runs as
  /// root of a namespace, whom no rights stop.
  @Test(.makesAMount)
  func aReviewsFolderWithAMountIsLeftWithTheMountAloneAndSaid() throws {
    let systemdRun = """
      for word; do
        case $word in
          BindPaths=*:/tmp)
            place=${word#BindPaths=}
            place=${place%:/tmp}
            mkdir -p "$place/mounted" "$place/beside/inside"
            mount --bind "$home/machines" "$place/mounted" || echo "no mount" ;;
        esac
      done
      kill -TERM $PPID
      sleep 900
      """
    try besideStandIns(
      ["systemd-run": systemdRun, "systemctl": ":"],
      under: ["unshare", "--user", "--map-root-user", "--mount"]
    ) { _, home, run in
      try write(["machines/file": "kept"], in: home)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o500], ofItemAtPath: "\(home)/machines")
      defer {
        try? FileManager.default.setAttributes(
          [.posixPermissions: 0o700], ofItemAtPath: "\(home)/machines")
      }
      let ran = try run("review")
      #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
      let running = "\(home)/.cache/one-gate/reviews/.running"
      let folder = "\(running)/\(try #require(try names(in: running).first, "\(ran.text)"))"
      let why =
        "\(folder)/tmp/mounted: a mount, of which nothing is removed: umount '\(folder)/tmp/mounted'; "
        + "once nothing is mounted in it, rm -rf '\(folder)' removes it"
      let left = "the folder \(folder), which cannot be deleted: \(why)"
      #expect(ran.last.contains(" Left: \(asASignalsLineNames(left)). "), "\(ran.text)")
      #expect(
        ran.text.contains("one-gate review: \(folder) cannot be deleted: \(why)\n"), "\(ran.text)")
      #expect(try names(in: folder) == ["tmp"], "\(ran.text)")
      #expect(try names(in: "\(folder)/tmp") == ["mounted"], "\(ran.text)")
      #expect(try String(contentsOfFile: "\(home)/machines/file", encoding: .utf8) == "kept")
      let rights = try FileManager.default.attributesOfItem(atPath: "\(home)/machines")
      #expect(rights[.posixPermissions] as? Int == 0o500)
    }
  }

  /// A unit of an ended review may end between the list of them and its stop, which systemctl then says by a status of its
  /// own: nothing is left of it. Any other but 0 leaves it said as not stopped.
  @Test(arguments: [
    (0, "stopped \(unitOfAnEndedReview), whose program is gone"),
    (5, "found \(unitOfAnEndedReview) ended before its stop, whose program is gone"),
    (1, "\(unitOfAnEndedReview), whose program is gone, is not stopped: systemctl's words"),
  ])
  func aReviewsUnitThatEndedBeforeItsStopIsNotSaidAsLeft(status: Int, said: String) throws {
    let systemctl = """
      case $2 in
      list-units) echo "\(unitOfAnEndedReview) loaded active running a review" ;;
      stop) echo "systemctl's words"; exit \(status) ;;
      esac
      """
    try besideStandIns(["systemctl": systemctl]) { _, _, run in
      let ran = try run("stops-what-ended-reviews-left")
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(ran.text == "one-gate review: \(said)")
    }
  }

  /// What killed runs and reviews left is deleted before the work. A signal that comes as one folder is told of, before it
  /// goes or after, has no other begun: the next run deletes the rest.
  @Test(arguments: [
    ("deletes-what-ended-runs-left", "containers", "gate-2147483000"),
    ("deletes-what-ended-reviews-left", "reviews/.running", "2147483000"),
  ])
  func noDeletionOfWhatEndedRunsLeftIsBegunAfterASignal(place: String, kept: String, by: String)
    throws
  {
    try besideStandIns(["docker": ":"]) { _, home, run in
      let folder = "\(home)/.cache/one-gate/\(kept)"
      try write(["\(by)-a/file": "", "\(by)-b/file": ""], in: folder)
      for name in ["a", "b"] {
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o555], ofItemAtPath: "\(folder)/\(by)-\(name)")
      }
      let ran = try run(place)
      #expect(ran.wrong == [], "\(ran.text)")
      #expect(!ran.text.contains("began the work"), "\(ran.text)")
      let left = try names(in: folder)
      #expect(left.count == 1, "\(left): \(ran.text)")
      for name in left {
        #expect(!ran.text.contains("\(folder)/\(name)"), "\(ran.text)")
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o755], ofItemAtPath: "\(folder)/\(name)")
      }
    }
  }
#endif

/// The note of a review is built in a ref of the checkout's own, which nothing else would delete. A signal may come while the ref is pushed, whose git it then ends, and in its deletion, whose git goes on to its end.
@Test(arguments: ["push", "deletion"])
func aSignalLeavesNoRefOfAReviewsNote(at: String) throws {
  let git = """
    now=
    case " $* " in
      *" push "*) : >"$home/pushed"; now=push ;;
      *" update-ref -d "*) [ ! -e "$home/pushed" ] || { now=deletion; echo deletion >>"$home/deletions"; } ;;
    esac
    if [ "$now" = \(at) ] && [ ! -e "$home/refs" ]; then
      /usr/bin/git for-each-ref "--format=%(refname)" >"$home/refs"
      kill -TERM $PPID
      sleep \(at == "push" ? 900 : 1)
    fi
    exec /usr/bin/git "$@"
    """
  try besideStandIns(["git": git]) { folder, home, run in
    let origin = "\(home)/origin.git"
    try OneGateFixtures.git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try OneGateFixtures.git(["remote", "add", "origin", origin], in: folder)
    let ran = try run("review-noted")
    #expect(ran.wrong == [], "\(ran.text)")
    let writing = "refs/notes/one-gate-review-writing/fake"
    let atTheSignal = try String(contentsOfFile: "\(home)/refs", encoding: .utf8)
    #expect(atTheSignal.contains("\(writing)\n"), "\(atTheSignal)")
    let after = try gitAnswer(["for-each-ref", "--format=%(refname)"], in: folder)
    #expect(!after.contains(writing), "\(after)")
    #expect(try String(contentsOfFile: "\(home)/deletions", encoding: .utf8) == "deletion\n")
  }
}

/// `thing` as the last line of a run that a signal ended names it: cut, where the paths in it are long.
private func asASignalsLineNames(_ thing: String) -> String {
  let (kept, isCut) = cutWithoutKeys(
    thing, to: .firstCharacters(charactersOfAThingASignalsLineNames))
  return isCut ? "\(kept) …" : kept
}

/// A ref that git deletes neither before the note is built nor after is named with the command that deletes it: in the last
/// line of a run a signal ended, and on a line of its own in one that none did.
@Test(arguments: [true, false])
func aRefOfAReviewsNoteThatIsLeftIsSaid(isSignalled: Bool) throws {
  let git = """
    case " $* " in
      *" update-ref -d "*) echo "error: cannot lock ref" >&2; exit 1 ;;
      *" push "*) \(isSignalled ? "kill -TERM $PPID; sleep 900" : ":") ;;
    esac
    exec /usr/bin/git "$@"
    """
  try besideStandIns(["git": git]) { folder, home, run in
    let origin = "\(home)/origin.git"
    try OneGateFixtures.git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try OneGateFixtures.git(["remote", "add", "origin", origin], in: folder)
    let ran = try run("review-noted")
    #expect(ran.end == .exited(isSignalled ? 128 + SIGTERM : 0), "\(ran.text)")
    let ref = "refs/notes/one-gate-review-writing/fake"
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    let left = "the ref \(ref) of \(root): git update-ref -d \(ref) deletes it"
    #expect(try gitAnswer(["for-each-ref", "--format=%(refname)"], in: folder).contains(ref))
    #expect(
      isSignalled
        ? ran.last.contains(" Left: \(asASignalsLineNames(left)). ")
        : ran.last == "gate: left \(left)",
      "\(ran.text)")
  }
}
