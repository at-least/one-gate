#if os(Linux)
  import Foundation
  import ProcessRunner
  import Testing

  /// The steps of the whole run, as their script or their words, by what the image and the checkout hold.
  private func described(mark: String, boots: Bool, keeps: Bool) throws -> String {
    var steps = [
      try step(
        "home",
        """
        [ ! -e ~/.cache/\(mark) ] || { echo "the machine's home folder is here"; exit 1; }
        echo x > ~/written
        [ "$(id -u)" != 0 ] || { echo a step runs as root; exit 1; }
        mkdir -p ~/go/mod && touch ~/go/mod/a && chmod 555 ~/go/mod # as Go leaves its modules
        """),
      try step("tool", ["tree", "--version"]),
      // a subcommand of the gate's own, as one-gate gradle, which no package of the image holds
      try step("own-program", ["one-gate", "version"]),
      // what ships, built in the container and kept on the machine: in a run that reads no file git ignores
      try step(
        "build", "mkdir -p out && echo app >out/app",
        keeps ? "" : ", \"ships\": {\"files\": [\"out/app\"], \"tested-by\": [\"uses\"]}"),
      try step("uses", ["grep", "-q", "app", "out/app"], ", \"needs\": [\"build\"]"),
      // held in a run that a signal ends, in whose folder it leaves one of no rights
      try step(
        "held",
        "grep -q 1 src/a || { mkdir -p ~/locked/inside && chmod 0 ~/locked && exec sleep 900; }"),
      try step(
        "crashes",
        """
        before=$(ls -A)
        sh -c 'ulimit -S -c unlimited 2>/dev/null; kill -ABRT $$' || status=$?
        [ "$status" = 134 ] || { echo "the child ended with $status, and not by SIGABRT"; exit 1; }
        [ "$(ulimit -H -c)" = 0 ] || { echo "the hard limit of a core is $(ulimit -H -c)"; exit 1; }
        [ "$(ls -A)" = "$before" ] || { echo "the crash left a file: $(ls -A)"; exit 1; }
        """),
      // the label gives it, for an emulator
      try step("device", "exec 3<>/dev/kvm"),
    ]
    if boots {
      steps += [
        try step("broken", "echo why it failed; exit 1"),
        try step(
          "unit",
          """
          [ "$SET_BY" = dockerfile ] || { echo "the Dockerfile's ENV is not a step's"; exit 1; }
          in_a_unit() { systemd-run --user --quiet --wait --pipe --collect "$@"; }
          score=$(in_a_unit cat /proc/self/oom_score_adj)
          [ "$score" -lt 1000 ] || { echo "a unit has the score $score, so a step can mark none to be killed first"; exit 1; }
          \(heldToItsLimits)
          """),
      ]
    }
    if keeps {
      steps.append(
        try step(
          "kept",
          """
          [ "$(cat kept/file)" = "of no commit" ] || { echo kept/file is another; exit 1; }
          [ ! -w kept/file ] || { echo kept/file can be written; exit 1; }
          """))
    }
    return describedGate(steps)
  }

  /// A unit of the user's manager is held to the limits it is given, as a wall round a program is.
  private let heldToItsLimits = """
    held=$(systemd-run --user --quiet --wait --pipe --collect -p MemoryMax=1073741824 -p TasksMax=30 sh -c \
    'c=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup); echo $(cat $c/memory.max $c/pids.max)')
    [ "$held" = "1073741824 30" ] || { echo "a unit given 1 GiB and 30 tasks has $held"; exit 1; }
    """

  /// For a shell in a checkout whose file `said` has the lines of a whole run: the name of the run's container, and how many
  /// folders, containers and mounts there are of that name. What wants none left counts one by the same words before. It
  /// empties the file first: the run that is then started in the background empties it only as it begins, and until then a
  /// look would find the lines of the run before.
  private let countsOfTheRun = """
    : >said
    # of its own line, as the name of a dead run's container may be said before it
    name() { grep -osE 'of its own, \(shapeOfARunsContainer)' said | grep -oE 'gate-.*'; }
    folders() { ls -d "$HOME/.cache/one-gate/containers/$(name)" 2>/dev/null | wc -l; }
    containers() { docker ps --all --quiet --filter "name=$(name)" | wc -l; }
    # of any container with the label, whatever its own name; docker cuts the paths where it is not told not to
    mounts() {
      docker ps --all --no-trunc --filter label=one-gate.gate --format '{{.Mounts}}' | grep -cF "/containers/$(name)/"
    }
    """

  private func image(_ packages: String, _ more: String = "") throws -> String {
    let swift = try answer(["swift", "--version"]).split(separator: " ")
      .first { $0.first?.isNumber == true }
    return """
      FROM swift:\(try #require(swift))-trixie
      RUN apt-get update -q && apt-get install -qy --no-install-recommends \(packages)
      \(more)
      """
  }

  /// The whole way of a full run, from no Dockerfile to its pass recorded in the clone.
  @Test func aFullRunSeesWhatItsDockerfileNamesAndNothingElseOfTheMachine() throws {
    let name = "a-test-\(UUID().uuidString)"
    let mark = "\(NSHomeDirectory())/.cache/\(name)"
    try "of this machine".write(toFile: mark, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(atPath: mark) }
    try inRepository([".gitignore": "/kept/\n/out/\n/said\n", "src/a": "1"]) { folder in
      func describe(boots: Bool = false, keeps: Bool = false, in folder: String) throws {
        try write(
          ["one-gate.json": try described(mark: name, boots: boots, keeps: keeps)], in: folder)
        let laidOut = try oneGate("format", in: folder)
        #expect(laidOut.end == .exited(0), "\(laidOut.log)")
      }
      func all() throws -> (end: End, log: String) { try oneGate("test", "--all", in: folder) }
      try describe(boots: true, keeps: true, in: folder)
      let none = try all()
      #expect(none.end == .exited(1))
      #expect(none.log.contains("one-gate.Dockerfile is not there"), "\(none.log)")
      #expect(none.log.contains("\nFROM swift:"), "\(none.log)")

      let device = "LABEL one-gate.devices=\"/dev/kvm\"\n"
      let boots = "LABEL one-gate.boots=systemd\nENV SET_BY=dockerfile\n"
      let reads = "LABEL one-gate.reads=\"kept/file\"\n"
      try write(
        [
          "kept/file": "of no commit",
          "one-gate.Dockerfile": try image(
            "curl systemd systemd-sysv dbus-user-session", boots + reads + device),
        ], in: folder)
      let booted = try all()
      #expect(booted.end == .exited(1))
      #expect(booted.log.contains("; it is given this machine's /dev/kvm"), "\(booted.log)")
      for step in ["home", "crashes", "own-program", "unit", "kept", "device"] {
        #expect(booted.log.contains("src: \(step) passed"), "\(booted.log)")
      }
      #expect(
        booted.log.contains("add the Debian package that holds tree to its apt-get install"),
        "\(booted.log)")
      let printed = try #require(booted.log.firstMatch(of: /all it printed: (\S+)/)).output.1
      #expect(
        try String(contentsOfFile: String(printed), encoding: .utf8).contains("why it failed"))

      try FileManager.default.removeItem(atPath: "\(folder)/kept")
      try describe(in: folder)
      try write(["one-gate.Dockerfile": try image("curl tree", device)], in: folder)
      // what ships is a commit's, and a note is kept on its origin
      try commit("the Dockerfile", in: folder)
      let origin = "\(folder)/../origin"
      try git(["init", "--quiet", "--bare", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: folder)
      }
      // the first push would publish both commits: they are refused before a container is begun, in which origin, a
      // folder of this machine, is not there to be asked
      let unpublished = try all()
      #expect(unpublished.end == .exited(1), "\(unpublished.log)")
      #expect(
        unpublished.log.contains("the Dockerfile: git reads no Gate: and Untested: trailer"),
        "\(unpublished.log)")
      #expect(!unpublished.log.contains("every step runs in a container"), "\(unpublished.log)")
      try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
      try git(["fetch", "--quiet", "origin"], in: folder)
      let passed = try attemptInOneLog(
        [
          "bash", "-c",
          """
          \(countsOfTheRun)
          "$0" test --all --note >said 2>&1 & pid=$!
          until [ -n "$(name)" ] || ! kill -0 $pid; do sleep 0.05; done
          echo "folders $(folders)"
          wait $pid
          echo "ended with $?, folders $(folders)"
          """, try programUnderTest(),
        ], in: folder)
      let itsLines = try String(contentsOfFile: "\(folder)/said", encoding: .utf8)
      #expect(
        passed.log == "folders 1\nended with 0, folders 0", "\(passed.log) \(itsLines)")
      #expect(
        itsLines.contains("made from one-gate.Dockerfile and gone once it ends"), "\(itsLines)")
      #expect(
        itsLines.contains("gate: out/app, shipped by the run in the container, are kept in "),
        "\(itsLines)")
      let noted = try oneGate("passed", in: folder)
      #expect(noted.end == .exited(0), "\(noted.log)")
      // a message is of the commit and not of the tree, so a tree that passed has its commits' read all the same
      try git(["commit", "--quiet", "--allow-empty", "--message", "No trailer"], in: folder)
      let untrailed = try oneGate("test", "--all", in: folder)
      #expect(untrailed.end == .exited(1), "\(untrailed.log)")
      #expect(
        untrailed.log.contains("No trailer: git reads no Gate: and Untested: trailer"),
        "\(untrailed.log)")
      try git(["reset", "--quiet", "--hard", "HEAD~1"], in: folder)
      let target = "\(folder)/../target"
      try FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: true)
      let given = try oneGate("shipped", target, in: folder)
      #expect(given.end == .exited(0), "\(given.log)")
      #expect(try String(contentsOfFile: "\(target)/out/app", encoding: .utf8) == "app\n")
      let again = try all()
      try requirePassed(again)
      #expect(again.log.contains("src already passed on Linux"), "\(again.log)")

      // the run that found its pass ran no step, and has no times
      let times = try oneGate("times", in: folder)
      try requirePassed(times)
      #expect(times.log.contains("the last 2 runs of every step"), "\(times.log)")
      #expect(times.log.contains(" s, none before: src/tool"), "\(times.log)")
      #expect(times.log.contains(" s before: src/home"), "\(times.log)")
      #expect(times.log.contains(": gate/image"), "\(times.log)")

      // given up as a run that gives way is: as its container starts, in a step, and in one of a container that systemd
      // boots, where no signal reaches the gate inside
      try write(["src/a": "2"], in: folder)
      for (line, step, isBooted) in [
        ("every step runs in a container", "", false), ("", "src/held", false),
        ("", "src/held", true),
      ] {
        if isBooted {
          try write(
            [
              "one-gate.Dockerfile": try image(
                "curl tree systemd systemd-sysv dbus-user-session", boots)
            ], in: folder)
        }
        // by a shell, as a program Foundation starts from a test's thread has every signal blocked
        let given = try attemptInOneLog(
          [
            "bash", "-c",
            """
            \(countsOfTheRun)
            "$0" test --all >said 2>&1 & pid=$!
            under_way() {
              if [ -n "$1" ]; then grep -qs "$1" said; return; fi
              # a step's output is shown once it has ended, so its program is looked for in the container
              docker top "$(name)" 2>/dev/null | grep -q 'sleep 900$'
            }
            until under_way "$1" || ! kill -0 $pid; do sleep 0.05; done
            if [ -n "$1" ]; then
              # docker is not asked, as the signal is to come while the container starts
              echo "folders $(folders)"
            else
              echo "folders $(folders) containers $(containers) mounts $(mounts)"
              docker images --all --quiet --no-trunc >../images
            fi
            kill -TERM $pid
            SECONDS=0; status=0; wait $pid || status=$?
            echo "ended with $status"
            # only the clock tells a gate that waited for the step's own end, 900 s after its start
            ((SECONDS < 600)) || echo "after $SECONDS s"
            echo "folders $(folders) containers $(containers) mounts $(mounts)"
            """, try programUnderTest(), line,
          ], in: folder)
        let said = try String(contentsOfFile: "\(folder)/said", encoding: .utf8)
        let there = step.isEmpty ? "folders 1" : "folders 1 containers 1 mounts 1"
        #expect(
          given.log
            == "\(there)\nended with \(128 + SIGTERM)\nfolders 0 containers 0 mounts 0",
          "\(given.log) \(said)")
        let name = try #require(
          try firstName(of: shapeOfARunsContainer, behind: "of its own, ", in: said), "\(said)")
        let last = try #require(said.split(separator: "\n").last)
        #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(said)")
        #expect(last.contains(" s into the run in the container \(name)"), "\(said)")
        for deleted in ["the container \(name)", "the image sha256:", "/containers/\(name)"] {
          #expect(last.contains(deleted), "\(said)")
        }
        #expect(last.contains(" Left: nothing it knows of."), "\(said)")
        let image = try #require(last.firstMatch(of: /the image (sha256:[0-9a-f]+)/)).output.1
        if !step.isEmpty {
          let before = try String(contentsOfFile: "\(folder)/../images", encoding: .utf8)
          #expect(before.contains(image), "\(before) \(said)")
        }
        #expect(
          try !answer(["docker", "images", "--all", "--quiet", "--no-trunc"]).contains(image),
          "\(said)")
        // the gate in the container says its own, and the one outside where that was
        if !step.isEmpty {
          let isSaidInside = said.contains(" s into the step \(step). Ended: sh -c grep ")
          #expect(isSaidInside == !isBooted, "\(said)")
          #expect(last.contains("container \(name) (which was in the step \(step))."), "\(said)")
        }
      }

      // a worktree git added holds no file git ignores: there kept/file is the main checkout's. Its src/a is the commit's, so no step is held
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      try write(["kept/file": "of no commit"], in: folder)
      try describe(keeps: true, in: worktree)
      try write(["one-gate.Dockerfile": try image("curl tree", reads + device)], in: worktree)
      let added = try oneGate("test", "--all", in: worktree)
      #expect(added.end == .exited(0), "\(added.log)")
      #expect(added.log.contains("src: kept passed"), "\(added.log)")
      #expect(
        added.log.contains(
          "kept/file of the clone's main checkout \(folder), as this worktree has none"),
        "\(added.log)")
    }
  }

  /// A run that is killed deletes nothing: its container runs on and its image stays, until the next run deletes both and
  /// says so. The image is looked for by the id docker gave the run that built it. Any gate of the machine deletes what a
  /// killed one left, so another test's could come before the next run of this one: a docker beside the real one has both
  /// runs write and look for a label of this test's own, which no other gate looks for.
  @Test func theNextRunDeletesTheContainerAndTheImageOfAKilledOne() throws {
    let docker = try programOnPath("docker")
    let label = "one-gate.gate-\(UUID().uuidString.lowercased())"
    try inRepository([
      ".gitignore": "/said\n", "src/a": "1",
      "one-gate.json": describedGate([try step("held", "sleep 900")]),
      "one-gate.Dockerfile": try image("curl"),
    ]) { folder in
      let laidOut = try oneGate("format", in: folder)
      #expect(laidOut.end == .exited(0), "\(laidOut.log)")
      let bin = "\(folder)/../bin"
      try write(
        [
          "docker": """
          #!/bin/bash
          exec \(docker) "${@//one-gate.gate/\(label)}"

          """
        ], in: bin)
      try run(["chmod", "755", "\(bin)/docker"], output: .ofThisProcess, errors: .ofThisProcess)
      let path = "\(bin):\(ProcessInfo.processInfo.environment["PATH"] ?? "")"
      let environment = ProgramEnvironment.ofThisProcess(adding: ["PATH": path])
      /// The ids of what docker holds with the label.
      func held(_ listing: [String]) throws -> [String] {
        try answer(
          [docker] + listing + ["--all", "--quiet", "--no-trunc", "--filter", "label=\(label)"]
        ).split(separator: "\n").map(String.init)
      }
      // where the test fails, no run of a gate would delete them
      defer {
        for (listing, deletion) in [("ps", ["rm", "--force", "--volumes"]), ("images", ["rmi"])] {
          for id in (try? held([listing])) ?? [] {
            _ = try? attemptInOneLog([docker] + deletion + [id])
          }
        }
      }
      let killed = try attemptInOneLog(
        [
          "bash", "-c",
          """
          \(countsOfTheRun)
          "$0" test --all >said 2>&1 & pid=$!
          until docker top "$(name)" 2>/dev/null | grep -q 'sleep 900$' || ! kill -0 $pid; do sleep 0.05; done
          name; echo "$(cat "$HOME/.cache/one-gate/containers/$(name)/image")"
          # the shell says of a job that it was killed, once it sees that, which may be before it comes to the wait
          { kill -KILL $pid; wait $pid; } 2>/dev/null
          """, try programUnderTest(),
        ], in: folder, environment: environment)
      let said = try String(contentsOfFile: "\(folder)/said", encoding: .utf8)
      let named = killed.log.split(separator: "\n").map(String.init)
      try #require(named.count == 2, "\(killed.log) \(said)")
      let (name, image) = (named[0], named[1])
      #expect(try held(["ps"]).count == 1, "\(said)")
      #expect(try held(["images"]) == [image], "\(said)")
      // what is left goes before the next run builds its own image, which fails here, as that takes minutes
      try write(["one-gate.Dockerfile": "FROM busybox:1.37\nRUN exit 3\n"], in: folder)
      let next = try oneGate("test", "--all", in: folder, environment: environment)
      #expect(next.end == .exited(1), "\(next.log)")
      for deleted in ["the container \(name)", "the image \(image)"] {
        #expect(
          next.log.contains("gate: deleted \(deleted), whose run is gone"), "\(next.log)")
      }
      #expect(try held(["ps"]) == [], "\(next.log)")
      #expect(try held(["images"]) == [], "\(next.log)")
    }
  }

  private func dockersCgroupDriver() throws -> String {
    try answer(["docker", "info", "--format", "{{.CgroupDriver}}"])
  }

  /// The container's cgroup, read on the machine while a step of it runs, as a program in the container sees its own as
  /// the root: beside the sessions of the user who runs the gate, of less than one's weight, with what the units of a
  /// container systemd boots are bounded by. The step ends once it was read.
  @Test(
    .enabled("docker's cgroup driver is not systemd's, which alone takes a slice") {
      try dockersCgroupDriver() == "systemd"
    }, arguments: [false, true])
  func theContainerIsWeighedAgainstTheWorkOfTheUserWhoRunsTheGate(isBooted: Bool) throws {
    try inRepository([
      ".gitignore": "/said\n", "src/a": "1",
      "one-gate.json": describedGate([
        try step(
          "held", "until [ -e /tmp/was-read ]; do sleep 0.7; done", ", \"stops-after\": 600")
      ]),
      "one-gate.Dockerfile": try isBooted
        ? image("curl systemd systemd-sysv dbus-user-session", "LABEL one-gate.boots=systemd\n")
        : image("curl"),
    ]) { folder in
      let laidOut = try oneGate("format", in: folder)
      #expect(laidOut.end == .exited(0), "\(laidOut.log)")
      let (_, read) = try attemptInOneLog(
        [
          "bash", "-c",
          """
          \(countsOfTheRun)
          "$0" test --all >said 2>&1 & pid=$!
          until docker top "$(name)" 2>/dev/null | grep -q 'sleep 0.7$'; do
            kill -0 $pid 2>/dev/null || { echo "no step of it was seen to run"; exit 1; }
            sleep 0.05
          done
          first=$(docker inspect --format '{{.State.Pid}}' "$(name)")
          cgroup=$(sed -n 's/^0:://p' /proc/$first/cgroup)
          cgroup=${cgroup%/init.scope} # into which systemd moves itself
          docker inspect --format '{{.Id}}' "$(name)"
          docker inspect --format '{{.HostConfig.CpuShares}}' "$(name)"
          echo "$cgroup"
          cat "/sys/fs/cgroup$cgroup/cpu.weight" "/sys/fs/cgroup$cgroup/cgroup.controllers"
          docker exec "$(name)" touch /tmp/was-read
          wait $pid
          echo "ended with $?"
          """, try programUnderTest(),
        ], in: folder)
      let said = try String(contentsOfFile: "\(folder)/said", encoding: .utf8)
      let lines = read.split(separator: "\n").map(String.init)
      try #require(lines.count == 6, "\(read)\n\(said)")
      let slice = "user-\(getuid()).slice"
      #expect(lines[1] == "256")
      #expect(lines[2] == "/user.slice/\(slice)/docker-\(lines[0]).scope")
      // what runc makes of those shares, since its version 1.3.2 and before it
      #expect(["35", "10"].contains(lines[3]), "cpu.weight is \(lines[3])")
      let controllers = Set(lines[4].split(separator: " "))
      #expect(controllers.isSuperset(of: ["cpu", "memory", "pids"]), "\(controllers)")
      #expect(lines[5] == "ended with 0", "\(said)")
      #expect(said.contains("src: held passed"), "\(said)")
      #expect(said.contains("gate: the container stands in \(slice)"), "\(said)")
    }
  }

  /// A process in the container's root cgroup while its systemd boots keeps systemd from giving the root its controllers,
  /// and the user's manager, made then, has none: no unit of it is held to a limit. So nothing is started in the container
  /// before they are given. Its systemd here starts 3 s late, as on a busy machine, and a docker beside the real one notes
  /// what the root had been given at each docker exec.
  @Test func nothingIsStartedInAContainerSystemdBootsBeforeItsRootHasItsControllers() throws {
    let docker = try programOnPath("docker")
    try inRepository([
      ".gitignore": "/fakebin/\n", "src/a": "1",
      "one-gate.json": describedGate([try step("unit", heldToItsLimits)]),
      "one-gate.Dockerfile": try image(
        "curl systemd systemd-sysv dbus-user-session",
        """
        RUN rm /sbin/init && printf '#!/bin/sh\\nsleep 3\\nexec /lib/systemd/systemd "$@"\\n' >/sbin/init && chmod +x /sbin/init
        LABEL one-gate.boots=systemd

        """),
    ]) { folder in
      #expect(try oneGate("format", in: folder).end == .exited(0))
      try write(
        [
          "fakebin/docker": """
          #!/bin/sh
          if [ "$1" = exec ]; then
            for word in "$@"; do
              ! echo "$word" | grep -qxE '\(shapeOfARunsContainer)' || name=$word
            done
            pid=$(\(docker) inspect --format '{{.State.Pid}}' "$name")
            cgroup=$(sed -n 's/^0:://p' /proc/$pid/cgroup)
            echo "[$(cat /sys/fs/cgroup${cgroup%/init.scope}/cgroup.subtree_control)]" >>"\(folder)/fakebin/execs"
          fi
          exec \(docker) "$@"

          """
        ], in: folder)
      try run(
        ["chmod", "+x", "\(folder)/fakebin/docker"], output: .ofThisProcess, errors: .ofThisProcess)
      let path = try #require(ProcessInfo.processInfo.environment["PATH"])
      let ran = try oneGate(
        "test", "--all", in: folder,
        environment: .ofThisProcess(adding: ["PATH": "\(folder)/fakebin:\(path)"]))
      #expect(ran.end == .exited(0), "\(ran.log)")
      #expect(ran.log.contains("src: unit passed"), "\(ran.log)")
      let execs = try String(contentsOfFile: "\(folder)/fakebin/execs", encoding: .utf8)
        .split(separator: "\n")
      #expect(!execs.isEmpty)
      #expect(execs.allSatisfy { $0.contains("memory") && $0.contains("pids") }, "\(execs)")
    }
  }

  /// A line of one-gate.Dockerfile that fails is told by what it printed, as a package gone and a mirror away for a moment
  /// end apt-get with the same status. The build is said before it begins, as it prints nothing for minutes. The words
  /// looked for are made by printf, so docker's quote of the line, which its refusal always holds, has them not.
  @Test func anImageWhoseLineFailsIsRefusedWithWhatThatLinePrinted() throws {
    try inRepository([
      "src/a": "1",
      "one-gate.json": describedGate([try step("unit", "true")]),
      "one-gate.Dockerfile":
        "FROM busybox:1.37\nRUN printf 'the planted line %s\\n' speaks >&2 && exit 3\n",
    ]) { folder in
      let (end, text) = try oneGate("test", "--all", in: folder)
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains("gate: building the container's image from one-gate.Dockerfile"), "\(text)")
      #expect(text.contains("the planted line speaks"), "\(text)")
      #expect(text.contains("exit code: 3"), "\(text)")
      #expect(text.contains("the image of the gate's container is not built"), "\(text)")
    }
  }

  /// What the gate that starts the container looks at, by a docker that answers all but the build of an image, which the
  /// network may have failed as well: that decides nothing of the commit, and a look the commit alone decides is its
  /// failure.
  @Test func anUnattendedRunRefusedOutsideItsContainerIsNotedByTheLookThatRefused() throws {
    let gate = describedGate([try step("unit", "true")])
    try inRepository([
      "src/a": "1", "one-gate.json": gate, "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n",
    ]) { folder in
      let origin = "\(folder)/../origin"
      try git(["init", "--quiet", "--bare", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: folder)
      }
      try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
      try git(["fetch", "--quiet", "origin"], in: folder)
      let bin = "\(folder)/../bin"
      try write(
        [
          "docker": """
          #!/bin/sh
          case "$1" in
            info) echo systemd ;;
            build) echo a-customers-name; exit 1 ;;
          esac

          """
        ],
        in: bin)
      try run(["chmod", "755", "\(bin)/docker"], output: .ofThisProcess, errors: .ofThisProcess)
      let path = "\(bin):\(ProcessInfo.processInfo.environment["PATH"] ?? "")"
      /// How the note `ref` gives this commit ends, after a run that ended with `status`.
      func noted(in ref: String, endingWith status: Int32) throws -> String {
        let ran = try oneGate(
          "test", "--all", "--note", "--unattended", in: folder,
          environment: .ofThisProcess(adding: ["PATH": path]))
        #expect(ran.end == .exited(status), "\(ran.log)")
        #expect(ran.log.contains("a-customers-name"), "\(ran.log)")
        let head = try answer(["git", "rev-parse", "HEAD"], in: folder)
        let note = try answer(["git", "show", "refs/notes/\(ref):\(head)"], in: origin)
        #expect(!note.contains("a-customers-name"), "\(note)")
        return note.split(separator: "\n").last.map(String.init) ?? ""
      }
      #expect(
        try noted(in: "gate-undecided/linux", endingWith: 78).hasSuffix(
          " stopped at the container's image, before its first part, with exit status 1"))
      try git(["commit", "--quiet", "--allow-empty", "--message", "a-customers-name"], in: folder)
      #expect(
        try noted(in: "gate-failed", endingWith: 1)
          == "gate: stopped at the look at the commits' trailers, before its first part, with exit status 1"
      )
    }
  }

  /// The packages one of which is read by ssh are fetched on the machine, before the container is begun: a machine with no
  /// key for them stops there. Its docker answers as one that built the image does, and the ssh that git is given is `false`,
  /// so no address is asked.
  @Test func aRefusalForThePackagesReadWithAKeyIsToldAsThatLook() throws {
    // the SHA-256 of the manifest below, without which the pins are refused before the fetch
    let hash = "c7c4a4d4046d7a2e12e71d8d2e177fb971902d62522eba32f41e960dbfa0d52b"
    let state = #"{"revision": "\#(String(repeating: "0", count: 40))", "version": "1.0.0"}"#
    let pin =
      #"{"identity": "kit", "kind": "remoteSourceControl", "location": "git@example.com:o/kit.git", "state": \#(state)}"#
    let pins = #"{"originHash": "\#(hash)", "pins": [\#(pin)], "version": 3}"#
    try inRepository([
      "src/a": "1", "one-gate.json": describedGate([try step("unit", "true")]),
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n", "Package.resolved": pins,
      "Package.swift": "a manifest that does not read\n",
    ]) { folder in
      let origin = "\(folder)/../origin"
      try git(["init", "--quiet", "--bare", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: folder)
      }
      try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
      try git(["fetch", "--quiet", "origin"], in: folder)
      let bin = "\(folder)/../bin"
      try write(
        [
          "docker": """
          #!/bin/sh
          case "$1 $*" in
            info*) echo systemd ;;
            build*) while [ $# -gt 1 ]; do [ "$1" = --iidfile ] && echo sha256:made >"$2"; shift; done ;;
            *" swift --version") echo 'Swift version 6.4.3 (swift-6.4.3-RELEASE)' ;;
          esac

          """
        ], in: bin)
      try run(["chmod", "755", "\(bin)/docker"], output: .ofThisProcess, errors: .ofThisProcess)
      let path = "\(bin):\(ProcessInfo.processInfo.environment["PATH"] ?? "")"
      let ran = try oneGate(
        "test", "--all", "--note", "--unattended", in: folder,
        environment: .ofThisProcess(adding: ["PATH": path, "GIT_SSH_COMMAND": "false"]))
      #expect(ran.end == .exited(78), "\(ran.log)")
      #expect(
        ran.log.contains("this user's key needs to read it"), "\(ran.log)")
      let note = try answer(
        ["git", "notes", "--ref=gate-undecided/linux", "show", "main"], in: origin)
      #expect(
        note.hasSuffix(
          " stopped at the fetch of the packages read with a key, before its first part, with exit status 1"
        ), "\(note)")
    }
  }

  /// The standard is held in the container, whose gate says to the one outside which look refused, and that to the run
  /// nobody watches, whose note names it and nothing of the refusal.
  @Test func anUnattendedRunRefusedInItsContainerIsNotedByTheLookThatRefused() throws {
    let gate = describedGate([try step("unit", "true")])
    try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      let laidOut = try oneGate("format", in: folder)
      #expect(laidOut.end == .exited(0), "\(laidOut.log)")
      try write(
        ["src/a-customers-name.swift": "let  a=1\n", "one-gate.Dockerfile": try image("curl")],
        in: folder)
      try commit("a file the standard refuses", in: folder)
      let origin = "\(folder)/../origin"
      try git(["init", "--quiet", "--bare", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: folder)
      }
      try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
      try git(["fetch", "--quiet", "origin"], in: folder)
      let ran = try oneGate("test", "--all", "--note", "--unattended", in: folder)
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(ran.log.contains("a-customers-name"), "\(ran.log)")
      let note = try answer(["git", "notes", "--ref=gate-failed", "show", "main"], in: origin)
      #expect(
        note.hasSuffix(
          "\ngate: stopped at the standard, before its first part, with exit status 1"), "\(note)")
      #expect(!note.contains("a-customers-name"), "\(note)")
    }
  }

  /// A step that fails in the container is named by its gate to the one outside, and by that to the run nobody watches,
  /// whose note names it, and no line of the step's that reads like the gate's.
  /// The second try runs in a container of its own: a step of a run of all alone too.
  @Test(arguments: ["", ", \"only-in-all\": true"])
  func anUnattendedRunWhoseStepFailsInItsContainerIsNotedByThatStep(more: String) throws {
    let gate = describedGate([
      try step("unit", "echo 'gate: failed at planted/word'; exit 1", more)
    ])
    try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      let laidOut = try oneGate("format", in: folder)
      #expect(laidOut.end == .exited(0), "\(laidOut.log)")
      try write(["one-gate.Dockerfile": try image("curl")], in: folder)
      try commit("a step that fails", in: folder)
      let origin = "\(folder)/../origin"
      try git(["init", "--quiet", "--bare", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: folder)
      }
      try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
      try git(["fetch", "--quiet", "origin"], in: folder)
      let ran = try oneGate("test", "--all", "--note", "--unattended", in: folder)
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(ran.log.contains("gate: failed at planted/word"), "\(ran.log)")
      let note = try answer(["git", "notes", "--ref=gate-failed", "show", "main"], in: origin)
      // after the system's line and the one that holds a time
      #expect(note.split(separator: "\n").dropFirst(2) == ["gate: failed at src/unit"], "\(note)")
    }
  }

  /// The machine has the program, as a stand-in for a package installed there by chance, and the Dockerfile does not
  /// install it: the step passes by `one-gate test` here, and fails at both tries of the whole gate, whose second makes a
  /// container as the first does. The note says that the commit failed, and the last lines what such a step needs.
  @Test func aPackageTheDockerfileLacksFailsBothTriesThoughTheMachineHasIt() throws {
    let gate = describedGate([try step("unit", ["jq", "--version"])])
    try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      let laidOut = try oneGate("format", in: folder)
      #expect(laidOut.end == .exited(0), "\(laidOut.log)")
      try write(["one-gate.Dockerfile": try image("curl")], in: folder)
      try commit("a step that needs jq", in: folder)
      let origin = "\(folder)/../origin"
      try git(["init", "--quiet", "--bare", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: folder)
      }
      try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
      try git(["fetch", "--quiet", "origin"], in: folder)
      let bin = "\(folder)/../bin"
      try write(["jq": "#!/bin/sh\necho jq-of-the-machine\n"], in: bin)
      try run(["chmod", "755", "\(bin)/jq"], output: .ofThisProcess, errors: .ofThisProcess)
      let path = "\(bin):\(ProcessInfo.processInfo.environment["PATH"] ?? "")"
      let environment = ProgramEnvironment.ofThisProcess(adding: ["PATH": path])
      let here = try oneGate("test", in: folder, environment: environment)
      try requirePassed(here)
      #expect(here.log.contains("src: unit passed"), "\(here.log)")
      let ran = try oneGate(
        "test", "--all", "--note", "--unattended", in: folder, environment: environment)
      #expect(ran.end == .exited(1), "\(ran.log)")
      #expect(
        ran.log.components(separatedBy: "src: unit failed").count == 3,
        "once in each try: \(ran.log)")
      #expect(
        ran.log.contains("they need what the machine has and that file does not install"),
        "\(ran.log)")
      let note = try answer(["git", "notes", "--ref=gate-failed", "show", "main"], in: origin)
      #expect(note.split(separator: "\n").dropFirst(2) == ["gate: failed at src/unit"], "\(note)")
    }
  }

  /// What a run's steps fetched into the tools' and the jars' folders is there in the next run of the same repository, in
  /// a folder of that repository's own and not the machine's.
  @Test func whatARunFetchedIsKeptForTheNextRunOfTheSameRepositoryAlone() throws {
    let script = """
      if [ "$(cat src/a)" = 1 ]; then
        mkdir -p ~/.cache/one-gate/tools ~/.cache/one-gate/jars
        touch ~/.cache/one-gate/tools/fetched ~/.cache/one-gate/jars/fetched
      else
        [ -e ~/.cache/one-gate/tools/fetched ] && [ -e ~/.cache/one-gate/jars/fetched ] ||
          { echo the run before fetched nothing that this one has; exit 1; }
      fi
      """
    try inRepository([
      "src/a": "1", "one-gate.json": describedGate([try step("unit", script)]),
      "one-gate.Dockerfile": try image("curl"),
    ]) { folder in
      #expect(try oneGate("format", in: folder).end == .exited(0))
      let first = try oneGate("test", "--all", in: folder)
      #expect(first.end == .exited(0), "\(first.log)")
      try write(["src/a": "2"], in: folder)
      let second = try oneGate("test", "--all", in: folder)
      #expect(second.end == .exited(0), "\(second.log)")
      #expect(second.log.contains("src: unit passed"), "\(second.log)")
      let records = try answer(
        ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], in: folder)
      for kept in ["tools", "jars"] {
        #expect(FileManager.default.fileExists(atPath: "\(records)/gate-records/\(kept)/fetched"))
        #expect(
          !FileManager.default.fileExists(
            atPath: "\(NSHomeDirectory())/.cache/one-gate/\(kept)/fetched"))
      }
    }
  }
#endif
