import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

private let files = [
  "README.md", "one-gate.json", "scripts/fuzz.sh", "scripts/with-db.sh", "server/Package.swift",
  "server/Sources/a.swift", "swift/Package.swift",
]

private func read(_ text: String) throws(Refused) -> Description {
  try description(reading: Data(text.utf8), files: files)
}

private func refusal(_ text: String) -> String? {
  do {
    _ = try read(text)
    return nil
  } catch {
    return "\(error)"
  }
}

/// A file of one part, `server`, with `checks` and `steps` as written.
private func file(
  checks: String? = nil, steps: String? = nil, systems: String = #"["linux", "macOS"]"#
)
  -> String
{
  let lists = [checks.map { "\"checks\": [\($0)]" }, steps.map { "\"steps\": [\($0)]" }]
    .compactMap(\.self).joined(separator: ",\n")
  return "{\"systems\": \(systems), \"parts\": [{\"part\": \"server\",\n\(lists)}]}"
}

@Test func eachKeyIsRead() throws {
  let made = try read(
    """
    {
      "systems": ["linux", "macOS"], "lock": "example",
      "frozen": { "README.md": "00" }, "simulator-keepers": ["scripts/fuzz.sh"], "not-reviewed": [{ "path": "scripts/", "why": "they stand still" }], "hosts-closed-to-reviews": ["api.example.com", "pay_2.xn--kite-9na.example"],
      "parts": [
        {
          "part": "server", "why": "it ships",
          "checks": [
            { "check": "build", "run": ["swift", "build", ""], "in": "server", "fix": "mend the errors" }
          ],
          "steps": [
            {
              "step": "unit", "run": ["scripts/fuzz.sh", "{folder}"], "under": ["scripts/with-db.sh"],
              "environment": { "TZ": "UTC" }, "stops-after": 120, "stops-when-silent": 60,
              "only-on": "linux", "only-in-all": true, "reads": ["scripts", "README.md"],
              "ships": { "files": ["out/a"], "tested-by": ["smoke"] },
              "must-fail": true, "prints": ["no such"], "leaves-unchanged": ["README.md"],
              "says": "news: ", "why": "it finds what no test does", "fix": "mend the seed"
            },
            {
              "step": "smoke", "run": ["swift", "run", "smoke"], "always-runs": true, "only-on": "linux",
              "needs": ["unit"], "tested-by": ["build"], "fix": "mend it"
            },
            {
              "step": "screens", "run": ["scripts/fuzz.sh", "{udid}"], "simulator": "iPhone 17",
              "reads": ["scripts"], "only-on": "macOS", "fix": "mend it"
            }
          ]
        }
      ]
    }
    """)
  #expect(made.systems == [.linux, .macOS])
  #expect(made.lock == "example")
  #expect(made.frozen == ["README.md": "00"])
  #expect(made.simulatorKeepers == ["scripts/fuzz.sh"])
  #expect(made.notReviewed == [PathNotReviewed(path: "scripts/", why: "they stand still")])
  #expect(made.hostsClosedToReviews == ["api.example.com", "pay_2.xn--kite-9na.example"])
  let part = try #require(made.parts.first)
  #expect(part.why == "it ships")
  #expect(
    part.checks == [
      DescribedEntry(
        name: "build", line: 8, kind: .run(["swift", "build", ""]), folder: "server",
        fix: "mend the errors",
        does: #"{"check":"build","in":"server","run":["swift","build",""]}"#)
    ])
  #expect(
    part.steps == [
      DescribedEntry(
        name: "unit", line: 11, kind: .run(["scripts/fuzz.sh", "{folder}"]),
        under: ["scripts/with-db.sh"],
        environment: ["TZ": "UTC"], stopsAfter: 120, stopsWhenSilent: 60, onlyOn: .linux,
        mustFail: true,
        prints: ["no such"], leavesUnchanged: ["README.md"], says: "news: ",
        why: "it finds what no test does", fix: "mend the seed", reads: ["scripts", "README.md"],
        onlyInAll: true, ships: DescribedShipping(files: ["out/a"], testedBy: ["smoke"]),
        does: part.steps[0].does),
      DescribedEntry(
        name: "smoke", line: 19, kind: .run(["swift", "run", "smoke"]), onlyOn: .linux,
        testedBy: ["build"],
        fix: "mend it", needs: ["unit"], does: part.steps[1].does),
      DescribedEntry(
        name: "screens", line: 23, kind: .run(["scripts/fuzz.sh", "{udid}"]), onlyOn: .macOS,
        simulator: "iPhone 17",
        fix: "mend it", reads: ["scripts"], does: part.steps[2].does),
    ])
}

/// What a reader is told is no part of what a step does: a pass holds though it is written another way, and not once a
/// word that is run changes.
@Test func whatAnEntryDoesIsTheSameForAnotherOrderAndAnotherReason() throws {
  func does(_ step: String) throws -> String {
    try #require(try read(file(steps: step)).parts.first?.steps.first).does
  }
  let first = try does(
    #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": "b", "why": "c"}"#)
  #expect(
    first
      == (try does(
        "{\"fix\": \"d\",\n \"always-runs\": true, \"run\": [\"a\"], \"step\": \"unit\"}")))
  #expect(first != (try does(#"{"step": "unit", "run": ["b"], "always-runs": true, "fix": "b"}"#)))
  // a variable of the program's may have such a name
  func given(_ value: String) -> String {
    "{\"step\": \"unit\", \"run\": [\"a\"], \"environment\": {\"fix\": \"\(value)\"}, \"always-runs\": true, \"fix\": \"b\"}"
  }
  let (one, two) = (try does(given("one")), try does(given("two")))
  #expect(one != two)
}

@Test func aCheckIsHeldToItsReadsAsAStepIs() {
  func refused(_ check: String) -> String? { refusal(file(checks: check)) }
  #expect(
    refused(
      #"{"check": "c", "refuse-lines": {"pattern": "a", "among": ["."]}, "reads": ["server"], "fix": "b"}"#
    )
      == "one-gate.json:2: the check server/c reads every file of the repository, so its \"reads\" leave some out: delete "
      + "them, and write it in a part of its own where the rest of this one is to be skipped")
  #expect(
    refused(
      #"{"check": "c", "refuse-lines": {"pattern": "a", "among": ["scripts"]}, "reads": ["server"], "fix": "b"}"#
    )
      == "one-gate.json:2: the check server/c reads \"scripts\", which its \"reads\" do not hold, so a change there would not "
      + "run the check: add \"scripts\" to them")
}

private let buildOfServer =
  #""run": ["swift", "build", "-c", "release"], "in": "server", "fix": "b""#
private let testBuildOfServer =
  #""run": ["swift", "build", "--build-tests", "--package-path", "server"], "fix": "b""#

/// The part `a` builds the package in a check, and the part `b` runs `step`, after `checks` of its own.
private func onABuildOfAnotherPart(
  _ build: String, reads: String = #", "reads": ["server"]"#, checks: String = "", step: String
) -> String? {
  refusal(
    """
    {"systems": ["linux", "macOS"], "parts": [
    {"part": "a", "checks": [{"check": "build", \(build)\(reads)}]},
    {"part": "b", \(checks.isEmpty ? "" : "\"checks\": [\(checks)], ")"steps": [
    {"step": "smoke", \(step), "always-runs": true, "fix": "b"}]}]}
    """)
}

/// Its part is skipped on a branch where it passed, and what lies in the build folder is then of the branch built last.
@Test func anEntryThatRunsOnTheBuildOfAnotherPartsCheckWithReadsIsRefused() {
  let releases = [
    #""run": ["swift", "run", "--skip-build", "-c", "release", "judge"], "in": "server", "tested-by": ["t"]"#,
    #""run": ["env", "A=1", "swift", "run", "-c", "release", "--skip-build", "--package-path", "server", "judge", "x"]"#,
    #""run": ["scripts/fuzz.sh", "server/.build/release/judge"]"#,
    #""run": ["scripts/fuzz.sh"], "environment": {"JUDGE": "server/.build/release/judge"}"#,
    #""run": ["sh", "-c", "exec server/.build/x86_64-unknown-linux-gnu/release/judge --all"]"#,
    // the program it runs under
    #""under": ["swift", "run", "--skip-build", "-c", "release", "judge", "--"], "in": "server", "tested-by": ["t"], "run": ["a"]"#,
    #""under": ["sh", "-c", "exec server/.build/release/judge \"$@\"", "x"], "run": ["swift", "run", "--package-path", "scripts", "a"]"#,
    // what a program that is built is given, and its variables
    #""run": ["env", "B=1", "swift", "run", "--package-path", "scripts", "fuzz", "server/.build/release/judge"]"#,
    #""run": ["env", "J=server/.build/release/judge", "swift", "test", "--package-path", "scripts"]"#,
    #""run": ["env", "J=server/.build/release/judge", "sh", "-c", "exec \"$@\"", "x", "scripts/fuzz.sh"]"#,
    #""run": ["sh", "-c", "swift run fuzz ../server/.build/release/judge"], "in": "scripts""#,
    #""run": ["env", "swift", "test", "--package-path", "scripts"], "environment": {"JUDGE": "server/.build/release/judge"}"#,
    // the folder that swift prints
    #""run": ["sh", "-c", "$(swift build -c release --show-bin-path)/judge --all"], "in": "server""#,
    #""run": ["sh", "-c", "$(cd server && swift build -c release --show-bin-path)/judge --all"]"#,
    #""run": ["sh", "-c", "$( (cd server; swift build -c release --show-bin-path | tail -1) )/judge"]"#,
    #""run": ["sh", "-c", "cd server; \"`swift build --show-bin-path -c release`/judge\" --all"]"#,
    #""run": ["sh", "-c", "bin=$(swift build -c release --package-path server --show-bin-path) && $bin/judge"]"#,
  ]
  let tests = [
    #""run": ["swift", "test", "--skip-build"], "in": "server""#,
    #""run": ["sh", "-c", "cd server && true; swift test --skip-build | tail -1"]"#,
  ]
  for (build, words, steps) in [
    (
      buildOfServer,
      #"[\"swift\", \"build\", \"-c\", \"release\"], \"in\": \"server\""#
        .replacing(#"\""#, with: "\""), releases
    ),
    (
      testBuildOfServer,
      #"["swift", "build", "--build-tests", "--package-path", "server"]"#, tests
    ),
  ] {
    for step in steps {
      let refused = onABuildOfAnotherPart(build, step: step)
      #expect(
        refused?.contains(
          "one-gate.json:4: the step b/smoke runs on a build that the check a/build makes, and that part may be skipped, as "
            + "each check and step of it has \"reads\", and the build that lies there then be another branch's: add to the part "
            + "b, before it, a check with \"run\": \(words), in place of a script there that builds it, which is not seen, or "
            + "write this step in the part a") == true,
        "\(step): \(refused ?? "nothing was refused")")
      // where the part runs each time, its build is of these files
      let without = onABuildOfAnotherPart(build, reads: "", step: step)
      #expect(without?.contains("runs on a build") != true, "\(step): \(without ?? "")")
      // the mend
      let mended = onABuildOfAnotherPart(
        build, checks: "{\"check\": \"own\", \(build)}", step: step)
      #expect(mended?.contains("runs on a build") != true, "\(step): \(mended ?? "")")
    }
  }
}

/// A part that runs whole each time builds of these files, but where it does so too late.
@Test(arguments: [
  // a check with no reads beside the one that builds, and a step that always runs
  (#", {"check": "lint", "run": ["a"], "fix": "b"}"#, "", false, false),
  ("", #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": "b"}"#, false, false),
  ("", #"{"step": "unit", "run": ["a"], "reads": ["server"], "fix": "b"}"#, false, true),
  (
    "", #"{"step": "all", "run": ["a"], "reads": ["server"], "only-in-all": true, "fix": "b"}"#,
    false, true
  ),
  // which runs on the other system alone, so on this one the part is skipped
  (#", {"check": "lint", "run": ["a"], "only-on": "macOS", "fix": "b"}"#, "", false, true),
  (#", {"check": "lint", "run": ["a"], "fix": "b"}"#, "", true, true),
])
func anotherPartsBuildCountsWhereThatPartMayBeSkippedOrRunsLater(
  checks: String, steps: String, isAfter: Bool, isRefused: Bool
) {
  let maker =
    "{\"part\": \"a\", \"checks\": [{\"check\": \"build\", \(buildOfServer), \"reads\": [\"server\"]}\(checks)], "
    + "\"steps\": [\(steps)]}"
  let taker =
    #"{"part": "b", "checks": [{"check": "smoke", "run": ["scripts/fuzz.sh", "server/.build/release/judge"], "fix": "b"}]}"#
  let parts = (isAfter ? [taker, maker] : [maker, taker]).joined(separator: ",\n")
    .replacing(#", "steps": []"#, with: "")
  let refused = refusal("{\"systems\": [\"linux\", \"macOS\"], \"parts\": [\n\(parts)]}")
  #expect((refused != nil) == isRefused, "\(refused ?? "")")
  #expect(
    refused?.contains(isAfter ? "stands after this one" : "each check and step of it has \"reads\"")
      ?? true, "\(refused ?? "")")
}

private let releaseBuild =
  #"{"step": "release-build", \#(buildOfServer), "reads": ["server", "scripts"]}"#

private func smoke(_ keys: String) -> String {
  #"{"step": "smoke", "run": ["scripts/fuzz.sh", "server/.build/release/judge"], \#(keys), "fix": "b"}"#
}

/// A step is skipped by itself where it passed for what it reads, and leaves the build of whatever branch was built last.
@Test func aStepThatRunsOnTheBuildOfOneItDoesNotNeedIsRefused() {
  let reads = #""reads": ["server", "scripts"]"#
  let told =
    "one-gate.json:3: the step server/smoke runs on a build that the step server/release-build makes, and that step may be "
    + "skipped by itself, as it has \"reads\", and the build that lies there then be another branch's: add "
  let ofAScript =
    "where a script of this part builds it too, which is not seen, write that as a check with \"run\": [\"swift\", "
    + "\"build\", \"-c\", \"release\"], \"in\": \"server\""
  #expect(
    refusal(file(steps: "\(releaseBuild),\n\(smoke(reads))"))
      == told + "\"needs\": [\"release-build\"], by which it runs first; \(ofAScript)")
  let unit = "{\"step\": \"unit\", \"run\": [\"a\"], \(reads), \"fix\": \"b\"}, "
  #expect(
    refusal(file(steps: "\(unit)\(releaseBuild),\n\(smoke("\"needs\": [\"unit\"], \(reads)"))"))
      == told + "\"release-build\" to its \"needs\", by which it runs first; \(ofAScript)")
  // one-gate test, which skips the build for its pass, runs such a step where it failed for the last commit's files
  #expect(
    refusal(file(steps: "\(releaseBuild),\n\(smoke("\"only-in-all\": true, \(reads)"))"))
      == told + "\"needs\": [\"release-build\"], by which it runs first; \(ofAScript)")
  let needsIt = #""needs": ["release-build"], "#
  let between = "{\"step\": \"middle\", \"run\": [\"a\"], \(needsIt)\(reads), \"fix\": \"b\"}"
  for steps in [
    // the mend, by a step between too, and a build that is never skipped
    "\(releaseBuild), \(smoke(needsIt + reads))",
    "\(releaseBuild), \(between), \(smoke("\"needs\": [\"middle\"], \(reads)"))",
    "\(releaseBuild.replacing(#""reads": ["server", "scripts"]"#, with: #""always-runs": true"#)), \(smoke(reads))",
    "\(releaseBuild), \(smoke("\"only-in-all\": true, \(needsIt)\(reads)"))",
  ] {
    let refused = refusal(file(steps: steps))
    #expect(refused == nil, "\(steps): \(refused ?? "")")
  }
}

/// What it runs on was built by an earlier run then, of whatever files stood there.
@Test func anEntryThatRunsOnABuildThatItsOwnPartMakesAfterItIsRefused() {
  let judge = #""run": ["scripts/fuzz.sh", "server/.build/release/judge"], "fix": "b""#
  let build = "{\"check\": \"build\", \(buildOfServer)}"
  let always = #""always-runs": true"#
  func told(_ taker: String, _ maker: String, _ its: String) -> String {
    "one-gate.json:2: the \(taker) server/smoke runs on a build that the \(maker) makes, and that \(its) stands after this "
      + "one, so the build that lies there may be another branch's: add to the part server, before it, a check with "
      + "\"run\": [\"swift\", \"build\", \"-c\", \"release\"], \"in\": \"server\", in place of a script there that builds it, "
      + "which is not seen"
  }
  let check = "{\"check\": \"smoke\", \(judge)}"
  #expect(
    refusal(file(checks: "\(check), \(build)"))
      == told("check", "check server/build", "check") + ", or write the check build before it")
  #expect(
    refusal(file(checks: check, steps: releaseBuild))
      == told("check", "step server/release-build", "step"))
  let reads = #""reads": ["server", "scripts"]"#
  #expect(
    refusal(file(steps: "\(smoke(reads)), \(releaseBuild)"))
      == told("step", "step server/release-build", "step")
      + ", or write the step release-build before it, with \"needs\": [\"release-build\"] in this one, as that step may be "
      + "skipped by itself")
  let alwaysBuilt = releaseBuild.replacing(reads, with: always)
  #expect(
    refusal(file(steps: "\(smoke(always)), \(alwaysBuilt)"))
      == told("step", "step server/release-build", "step")
      + ", or write the step release-build before it")
  // the mends, and one that is built once more after it
  for right in [
    file(checks: "\(build), \(check)"), file(steps: "\(alwaysBuilt), \(smoke(always))"),
    file(steps: "\(releaseBuild), \(smoke("\"needs\": [\"release-build\"], \(reads)"))"),
    file(checks: "\(build), \(check)", steps: releaseBuild),
  ] {
    let refused = refusal(right)
    #expect(refused == nil, "\(right): \(refused ?? "")")
  }
}

/// Such a description is refused for that, and is read to its end first.
@Test func stepsThatNeedThemselvesOrEachOtherAreRefused() {
  let reads = #""reads": ["server", "scripts"]"#
  func smokeAfter(_ middleNeeds: String, _ needs: String) -> String? {
    let middle =
      "{\"step\": \"middle\", \"run\": [\"a\"], \"needs\": [\"\(middleNeeds)\"], \(reads), \"fix\": \"b\"}"
    return refusal(
      file(
        steps: "\(releaseBuild), \(middle), \(smoke("\"needs\": [\"\(needs)\"], \(reads)"))"))
  }
  for (middleNeeds, needs) in [("smoke", "middle"), ("release-build", "smoke")] {
    let refused = smokeAfter(middleNeeds, needs)
    #expect(refused?.contains("which names no earlier step") == true, "\(refused ?? "")")
  }
}

/// One of another part as well, whether that part is skipped or not; one that always runs builds of these files.
@Test func aStepThatRunsOnTheBuildOfAStepOfAnotherPartIsRefused() {
  let always = #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": "b"}"#
  func refused(_ build: String, _ keys: String = #""always-runs": true"#) -> String? {
    refusal(
      """
      {"systems": ["linux", "macOS"], "parts": [
      {"part": "a", "steps": [\(build), \(always)]},
      {"part": "b", "steps": [\(smoke(keys))]}]}
      """)
  }
  #expect(
    refused(releaseBuild)
      == "one-gate.json:3: the step b/smoke runs on a build that the step a/release-build makes, and that step may be "
      + "skipped, as it has \"reads\", and the build that lies there then be another branch's: add to the part b, before "
      + "it, a check with \"run\": [\"swift\", \"build\", \"-c\", \"release\"], \"in\": \"server\", in place of a script there that "
      + "builds it, which is not seen, or write it as a step of the "
      + "part a, with \"needs\": [\"release-build\"]")
  let ofARunOfAll = #""only-in-all": true, "reads": ["server", "scripts"]"#
  #expect(refused(releaseBuild, ofARunOfAll) == refused(releaseBuild))
  #expect(
    refused(
      releaseBuild.replacing(#""reads": ["server", "scripts"]"#, with: #""always-runs": true"#))
      == nil)
}

/// Each builds the package `server` in release from the folder that its line goes to, and the check that the refusal asks for
/// does as well.
@Test(arguments: [
  "cd server && swift build -c release", "(cd ./server; swift build -c release); true",
  "if ! cd scripts/../server 2>/dev/null; then exit 1; fi; swift build -c release | tail -1",
  "cd scripts && (cd ../server && true) && swift build -c release --package-path ../server",
  "x=`cd scripts; pwd`; cd server\nswift build -c release",
  "cd scripts; pushd ../server > /dev/null; swift build -c release; popd",
  "cd server; pushd ../scripts; true; popd >/dev/null; swift build -c release",
  "cd server && pushd $1; popd; swift build -c release",
  "env -C server A=1 swift build -c release", "A=1 env -u B --chdir=server swift build -c release",
  "cd scripts && env --chdir ../server swift build -c release",
  "cd server && swift build \\\n  -c release",
])
func aBuildInTheFolderAShellsLineGoesToIsThatFoldersPackages(line: String) throws {
  let build =
    "\"run\": [\"sh\", \"-c\", \"\(line.replacing("\\\n", with: "\\\\\\n").replacing("\n", with: "\\n"))\"], \"fix\": \"b\""
  let step = #""run": ["scripts/fuzz.sh", "server/.build/release/judge"]"#
  let refused = try #require(onABuildOfAnotherPart(build, step: step))
  let asked = "\"run\": [\"swift\", \"build\", \"-c\", \"release\", \"--package-path\", \"server\"]"
  #expect(refused.contains("a check with \(asked), in place of"), "\(refused)")
  for own in [build, "\(asked), \"fix\": \"b\""] {
    let mended = onABuildOfAnotherPart(
      buildOfServer, checks: "{\"check\": \"own\", \(own)}", step: step)
    #expect(mended == nil, "\(mended ?? "")")
  }
}

/// What the line starts by `"$@"` is started where the line then is.
@Test(arguments: [
  (
    #""run": ["sh", "-c", "cd server && exec \"$@\"", "x", "swift", "build", "-c", "release"]"#,
    true
  ),
  (#""run": ["sh", "-c", "cd server && swift \"$@\"", "x", "build", "-c", "release"]"#, true),
  (
    #""run": ["sh", "-c", "cd server && exec \"$0\" \"$@\"", "swift", "build", "-c", "release"]"#,
    true
  ),
  (#""run": ["bash", "-c", "env -C server $*", "x", "sh", "-c", "swift build -c release"]"#, true),
  (
    #""run": ["sh", "-c", "(cd scripts); exec \"$@\"", "x", "swift", "build", "-c", "release"], "in": "server""#,
    true
  ),
  (
    #""under": ["sh", "-c", "cd server && exec \"$@\"", "x"], "run": ["swift", "build", "-c", "release"]"#,
    true
  ),
  (
    #""under": ["sh", "-c", "cd server; \"$0\" \"$@\""], "run": ["swift", "build", "-c", "release"]"#,
    true
  ),
  (
    #""under": ["sh", "-c", "exec \"$@\"", "x", "env", "-C", "server"], "run": ["swift", "build", "-c", "release"]"#,
    true
  ),
  (
    #""under": ["caffeinate", "-i"], "run": ["swift", "build", "-c", "release"], "in": "server""#,
    true
  ),
  (
    #""run": ["sh", "-c", "cd ../scripts && exec \"$@\"", "x", "swift", "build", "-c", "release"], "in": "server""#,
    false
  ),
  (
    #""run": ["sh", "-c", "cd \"$HOME\" && exec \"$@\"", "x", "swift", "build", "-c", "release"], "in": "server""#,
    false
  ),
  (
    #""under": ["sh", "-c", "cd ../scripts; \"$@\"", "x"], "run": ["swift", "build", "-c", "release"], "in": "server""#,
    false
  ),
])
func whatALineHandsOnIsStartedInTheFolderThatTheLineWentTo(build: String, isOfServer: Bool) {
  let refused = onABuildOfAnotherPart(
    "\(build), \"fix\": \"b\"", step: #""run": ["scripts/fuzz.sh", "server/.build/release/judge"]"#)
  #expect(
    refused?.contains("runs on a build that the check a/build makes") == (isOfServer ? true : nil),
    "\(refused ?? "")")
  // and what it takes there
  let step = build.replacing(
    #""swift", "build", "-c", "release""#, with: #"".build/release/judge""#)
  if step != build {
    let taken = onABuildOfAnotherPart(buildOfServer, step: step)
    let isRefused = taken?.contains("runs on a build that the check a/build makes") == true
    #expect(isRefused == isOfServer, "\(taken ?? "")")
  }
}

/// Where no shell reads the words, `env` goes there all the same, and what it runs or runs under is there.
@Test func aBuildInTheFolderThatEnvGoesToIsThatFoldersPackages() {
  let step = #""run": ["scripts/fuzz.sh", "server/.build/release/judge"]"#
  for (build, isOfServer) in [
    (#""run": ["env", "-C", "server", "swift", "build", "-c", "release"]"#, true),
    (#""run": ["env", "-Cserver", "sh", "-c", "swift build -c release"]"#, true),
    (#""under": ["env", "--chdir", "server"], "run": ["swift", "build", "-c", "release"]"#, true),
    (
      #""run": ["env", "-C", "../scripts", "swift", "build", "-c", "release"], "in": "server""#,
      false
    ),
    (
      #""under": ["env", "-C", "/"], "run": ["swift", "build", "-c", "release"], "in": "server""#,
      false
    ),
  ] {
    let refused = onABuildOfAnotherPart("\(build), \"fix\": \"b\"", step: step)
    #expect(
      refused?.contains("runs on a build that the check a/build makes")
        == (isOfServer ? true : nil),
      "\(build): \(refused ?? "")")
  }
  let taken = onABuildOfAnotherPart(
    buildOfServer, step: #""run": ["env", "-C", "server", ".build/release/judge"]"#)
  #expect(taken?.contains("runs on a build that the check a/build makes") == true, "\(taken ?? "")")
}

/// A folder may have the name of the program.
@Test(arguments: [
  #"["sh", "-c", "env -C swift swift build -c release"]"#,
  #"["sh", "-c", "env --chdir swift swift build -c release"]"#,
  #"["sh", "-c", "cd swift && swift build -c release"]"#,
  #"["sh", "-c", "env -C swift $*", "x", "swift", "build", "-c", "release"]"#,
  #"["sh", "-c", "env -C swift $*", "x", "sh", "-c", "swift build -c release"]"#,
  #"["env", "-C", "swift", "swift", "build", "-c", "release"]"#,
])
func aBuildInAFolderNamedSwiftIsThatFoldersPackages(words: String) {
  let refused = onABuildOfAnotherPart(
    "\"run\": \(words), \"fix\": \"b\"",
    step: #""run": ["scripts/fuzz.sh", "swift/.build/release/judge"]"#)
  #expect(
    refused?.contains("runs on a build that the check a/build makes") == true, "\(refused ?? "")")
}

/// A package that the line does not tell is none that a refusal could name.
@Test(arguments: [
  "cd scripts && swift build -c release", "cd \\\"$1\\\" && swift build -c release",
  "cd && swift build -c release --package-path server", "cd - ; swift build -c release",
  "cd server; pushd ../scripts; swift build -c release", "cd server; popd; swift build -c release",
  "cd server; pushd; swift build -c release", "cd server; pushd +1; swift build -c release",
  "cd server; pushd +1; popd; swift build -c release",
  "cd server; env -C ../scripts swift build -c release",
  "cd server; env --chdir=$1 swift build -c release",
  "swift build -c release --package-path $1", "swift build -c release --scratch-path /kites",
])
func aBuildInAFolderThatTheLineDoesNotTellIsPassedOver(line: String) {
  let refused = onABuildOfAnotherPart(
    "\"run\": [\"sh\", \"-c\", \"\(line)\"], \"fix\": \"b\"",
    step: #""run": ["scripts/fuzz.sh", "server/.build/release/judge"]"#)
  #expect(refused == nil, "\(refused ?? "")")
}

/// What another part's check makes and this entry does not take, or makes itself, is none of its concern.
@Test(arguments: [
  // another configuration, a build of its own, another folder, and what runs no build
  #""run": ["scripts/fuzz.sh", "server/.build/debug/judge"]"#,
  #""run": ["sh", "-c", "swift build -c release --package-path server; server/.build/release/judge"]"#,
  #""run": ["swift", "test", "-c", "release", "--package-path", "server"]"#,
  #""run": ["swift", "test", "--skip-build", "-c", "release", "--package-path", "server"]"#,
  #""run": ["scripts/fuzz.sh", "scripts/.build/release/judge"]"#,
  // the folder a build of its own is told to use, one that is printed alone, and one built just before
  #""run": ["swift", "test", "-c", "release", "--package-path", "server", "--scratch-path", "server/.build/release/a"]"#,
  #""run": ["sh", "-c", "swift build -c release --package-path server --show-bin-path"]"#,
  #""run": ["sh", "-c", "(cd server && swift build -c release --show-bin-path); echo `pwd`/judge"]"#,
  #""run": ["sh", "-c", "$(cd server && swift build --show-bin-path)/judge"]"#,
  #""run": ["sh", "-c", "cd server && swift build -c release && $(swift build -c release --show-bin-path)/judge"]"#,
  #""run": ["sh", "-c", "$(swift build --package-path server --show-bin-path)/judge"]"#,
  #""run": ["scripts/fuzz.sh", "/server/.build/release/judge", "server/.build"]"#,
])
func anEntryThatTakesNoBuildOfAnotherPartIsTaken(step: String) {
  let refused = onABuildOfAnotherPart(buildOfServer, step: step)
  #expect(refused == nil, "\(refused ?? "")")
}

/// Each builds the one program that it runs, whose name stands behind a quote, or is not told where a variable holds the
/// folder.
@Test(arguments: [
  "bin=$(swift build -c release --show-bin-path) && $bin/judge",
  "\\\"$(swift build -c release --show-bin-path)\\\"/judge --all",
  "\\\"$(swift build -c release --show-bin-path)/judge\\\"",
  "$(swift build -c release --show-bin-path)/$1",
])
func aProgramRunByTheFolderThatSwiftPrintsIsOfTheBuildThatTheLineOrItsPartMakes(line: String) {
  let build = "swift build -c release --product judge"
  func step(_ line: String) -> String {
    "\"run\": [\"sh\", \"-c\", \"\(line)\"], \"in\": \"server\""
  }
  func refused(checks: String = "", _ line: String) -> String? {
    onABuildOfAnotherPart(buildOfServer, checks: checks, step: step(line))
  }
  #expect(refused(line)?.contains("runs on a build that the check a/build makes") == true)
  #expect(refused("\(build) && \(line)") == nil)
  let check = "{\"check\": \"own\", \(step(build)), \"fix\": \"b\"}"
  #expect(refused(checks: check, line) == nil)
  // one of another configuration makes nothing that is taken
  let debug = check.replacing("release", with: "debug")
  #expect(refused(checks: debug, line)?.contains("the check a/build makes") == true)
}

/// Any build there may be the one whose program such a line runs: it is held to run first as one by the name is.
@Test func aProgramWithNoNameToldIsOfAnyBuildThatLiesThere() {
  let reads = #""reads": ["server", "scripts"]"#
  let always = #""always-runs": true"#
  func built(_ words: String, _ keys: String, as step: String = "build") -> String {
    "{\"step\": \"\(step)\", \"run\": [\"swift\", \"build\"\(words)], \"in\": \"server\", \(keys), \"fix\": \"b\"}"
  }
  let judge = #", "--product", "judge""#
  func smoke(_ keys: String) -> String {
    #"{"step": "smoke", "run": ["sh", "-c", "bin=$(swift build --show-bin-path) && $bin/judge"], "in": "server", \#(keys), "fix": "b"}"#
  }
  func refused(_ parts: [String]...) -> String? {
    let all = parts.enumerated().map {
      "{\"part\": \"p\($0)\", \"steps\": [\($1.joined(separator: ", "))]}"
    }
    return refusal("{\"systems\": [\"linux\"], \"parts\": [\(all.joined(separator: ", "))]}")
  }
  let skipped = built(judge, reads)
  for (refused, why) in [
    (refused([skipped, smoke(reads)]), "step p0/build makes, and that step may be skipped by"),
    (refused([smoke(reads), skipped]), "step p0/build makes, and that step stands after this one"),
    (refused([skipped], [smoke(always)]), "step p0/build makes, and that step may be skipped, as"),
    (refused([smoke(always)], [skipped]), "step p1/build makes, and that part stands after this"),
  ] {
    #expect(refused?.contains(why) == true, "\(why): \(refused ?? "nothing was refused")")
  }
  let neverSkipped = built(judge, always)
  let whole = built("", reads)
  for right in [
    refused([skipped, smoke("\"needs\": [\"build\"], \(reads)")]),
    refused([neverSkipped], [whole], [smoke(always)]),
    refused([whole], [neverSkipped], [smoke(always)]),
  ] { #expect(right == nil, "\(right ?? "")") }
}

/// A key no place takes may be a later version's, on a machine that has it not yet, so the refusal says so beside its fix.
@Test func aKeyThatIsNotKnownIsRefusedWithTheNearestOrEachTaken() {
  #expect(
    refusal(
      file(
        steps:
          #"{"step": "unit", "run": ["a"], "read": ["server"], "always-runs": true, "fix": "b"}"#))
      == "one-gate.json:2: the step server/unit has the key \"read\", which a step does not take in OneGate "
      + "\(oneGateVersion): write \"reads\"; a key of a later OneGate needs that version installed here"
  )
  #expect(
    refusal(file(checks: #"{"check": "build", "run": ["a"], "needs": ["server"], "fix": "b"}"#))
      == "one-gate.json:2: the check server/build has the key \"needs\", which is a key of a step alone: delete it, or write "
      + "one that a check takes: check, run, swift-test, xcodebuild-test, gradle-test, node-test, detekt, gradle-detekt, "
      + "refuse-lines, in, environment, stops-after, stops-when-silent, only-on, reads, tested-by, "
      + "simulator, under, must-fail, prints, leaves-unchanged, says, why, fix, prints-its-fix")
  #expect(
    refusal(
      #"{"systems": ["linux"], "owner": "x", "parts": [{"part": "a", "steps": [{"step": "b", "run": ["c"], "always-runs": true, "fix": "d"}]}]}"#
    )
      == "one-gate.json:1: the file has the key \"owner\", which the file does not take in OneGate \(oneGateVersion): "
      + "delete it, or write one that the file takes: systems, lock, frozen, simulator-keepers, not-reviewed, hosts-closed-to-reviews, parts"
      + "; a key of a later OneGate needs that version installed here"
  )
}

/// A `swift-test` that writes `"stops-when-silent"` is held under its own `"stops-after"`, which is the library's where none is
/// written; this version takes the key as lacking, as the installed 0.58.0 refuses it on a `swift-test`, and the step says
/// what to write as it runs (`aSwiftTestWithNoSilenceIsToldAsItBeginsAndOnceMoreAtItsBound`); the next version refuses the
/// entry without it. The key is one any kind takes, and of the others it is not required.
@Test func aSwiftTestsSilenceWhereWrittenIsHeldUnderItsStopsAfter() throws {
  let build =
    #"{"check": "build", "run": ["swift", "build", "--build-tests"], "in": "server", "fix": "f"}"#
  let tests = #""swift-test": {"package": "server"}, "reads": ["server"]"#
  let key = "\"stops-when-silent\""
  let line = "one-gate.json:3: "
  // not required in this version: the entry is read, and nothing is refused
  let bare = try read(file(checks: build, steps: "{\"step\": \"unit\", \(tests)}"))
  #expect(bare.parts.first?.steps.first?.stopsWhenSilent == nil)
  #expect(refusal(file(checks: build, steps: "{\"step\": \"unit\", \(tests)}")) == nil)
  #expect(
    refusal(
      file(
        checks: build,
        steps:
          #"{"step": "unit", "swift-test": {"package": "server"}, "stops-after": 120, "stops-when-silent": 120, "reads": ["server"]}"#
      )
    )
      == line
      + "\(key) of the step server/unit is 120, which is not less than the 120 s its "
      + "\"stops-after\" gives the whole step: write one under that, as \(key): 60"
  )
  #expect(
    refusal(
      file(
        checks: build,
        steps:
          #"{"step": "unit", "swift-test": {"package": "server"}, "stops-when-silent": 3600, "reads": ["server"]}"#
      )
    )
      == line
      + "\(key) of the step server/unit is 3600, which is not less than the 3600 s its "
      + "\"stops-after\" gives the whole step, the library's own where none is written: write one under that, as \(key): 1800"
  )
  // under "stops-after": 1 no whole number of seconds is, which the key takes: the fix raises that bound
  #expect(
    refusal(
      file(
        checks: build,
        steps:
          #"{"step": "unit", "swift-test": {"package": "server"}, "stops-after": 1, "stops-when-silent": 1, "reads": ["server"]}"#
      )
    )
      == line
      + "\(key) of the step server/unit is 1, which is not less than the 1 s its "
      + "\"stops-after\" gives the whole step: no whole number of seconds is under 1, so raise \"stops-after\" and write "
      + "one under that, as \"stops-after\": 2 and \(key): 1"
  )
  #expect(
    refusal(
      file(
        checks: build,
        steps:
          #"{"step": "unit", "swift-test": {"package": "server"}, "stops-when-silent": 1.5, "reads": ["server"]}"#
      )
    )?.contains(
      "\(key) of the step server/unit is the number 1.5, and takes a whole number of seconds over 0: "
    ) == true)
  let made = try read(
    file(
      checks: build,
      steps:
        #"{"step": "unit", "swift-test": {"package": "server"}, "stops-after": 7200, "stops-when-silent": 3600, "reads": ["server"]}"#
    ))
  let unit = try #require(made.parts.first?.steps.first)
  #expect(unit.stopsAfter == 7200)
  #expect(unit.stopsWhenSilent == 3600)
  #expect(
    unit.does
      == #"{"reads":["server"],"step":"unit","stops-after":7200,"stops-when-silent":3600,"swift-test":{"package":"server"}}"#
  )
  // of another kind the key is not required, and a step with it is read
  let ofARun = try read(
    file(steps: #"{"step": "a", "run": ["true"], "always-runs": true, "fix": "f"}"#))
  #expect(ofARun.parts.first?.steps.first?.stopsWhenSilent == nil)
}

private struct Wrong: Sendable, CustomTestStringConvertible {
  let text: String
  let why: String
  var testDescription: String { text }

  init(_ text: String, _ why: String) { (self.text, self.why) = (text, why) }
}

/// A step may read one target of the package it runs a program of, and the same words with all it reads are taken.
@Test(arguments: [
  #""in": "server", "reads": ["server/Package.swift", "server/Sources/a.swift"]"#,
  #""in": "server", "reads": ["server"]"#,
])
func aStepThatReadsItsProgramsSourcesIsTaken(words: String) {
  #expect(
    refusal(
      file(
        checks: #"{"check": "tests", "run": ["a"], "fix": "b"}"#,
        steps:
          "{\"step\": \"judge\", \"run\": [\"swift\", \"run\", \"judge\"], \"tested-by\": [\"tests\"], \(words), \"fix\": \"b\"}"
      )) == nil)
}

/// What one key says against another, or against the files: each with the whole refusal, as those below.
private let wrongTogether: [Wrong] = [
  Wrong(
    #"{"parts": [{"part": "a", "steps": [{"step": "b", "run": ["c"], "always-runs": true, "fix": "d"}]}]}"#,
    "1: the file names no system its gate runs on: add \"systems\": [\"linux\", \"macOS\"], or one of them"
  ),
  Wrong(
    #"{"systems": ["linux"], "parts": [{"part": "a", "steps": [{"step": "b", "run": ["c"], "always-runs": true, "fix": "d"}]}, {"part": "a", "steps": [{"step": "b", "run": ["c"], "always-runs": true, "fix": "d"}]}]}"#,
    "1: two parts are named a: name each another way"),
  Wrong(
    #"{"systems": ["linux"], "lock": "a b", "parts": [{"part": "a", "steps": [{"step": "b", "run": ["c"], "always-runs": true, "fix": "d"}]}]}"#,
    "1: " + (nameRefusal("a b", of: "gate lock") ?? "")),
  Wrong(
    #"{"systems": ["linux"], "frozen": {"a": 1}, "parts": [{"part": "a", "steps": [{"step": "b", "run": ["c"], "always-runs": true, "fix": "d"}]}]}"#,
    "1: \"frozen\" of the file holds the number 1, and takes an object of strings: write it as \"frozen\": { \"server/migrations/0001.sql\": \"<its SHA-256>\" }"
  ),
  Wrong(
    #"{"systems": ["linux", "macOS"], "parts": [{"part": "a", "only-on": "linux", "steps": [{"step": "b", "run": ["c"], "only-on": "macOS", "always-runs": true, "fix": "d"}]}]}"#,
    "1: the step a/b runs on macOS alone, in a part that runs on linux alone, so nothing runs it: delete one of the two \"only-on\""
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "environment": ["A"], "always-runs": true, "fix": "b"}"#),
    "2: \"environment\" of the step server/unit is a list, and takes an object that is not empty: write it as \"environment\": { \"TZ\": \"UTC\" }"
  ),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": 3}"#),
    "2: \"fix\" of the step server/unit is the number 3, and takes a string that is not empty: write it as \"fix\": \"mend what the compiler says above\""
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "ships": {"files": ["b"], "tested-by": ["smok"]}, "always-runs": true, "fix": "b"}"#
        + ",\n" + #"{"step": "smoke", "run": ["a"], "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit ships files tested by \"smok\", which is no step of server after it: name one of \"smoke\""
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "ships": {"files": ["/b"], "tested-by": ["smoke"]}, "always-runs": true, "fix": "b"}"#
        + ",\n" + #"{"step": "smoke", "run": ["a"], "always-runs": true, "fix": "b"}"#),
    "2: \"ships\" of the step server/unit names \"/b\", which is no path from the repository's root: write it as the step leaves it there, as \"files\": [\"server/.build/release/server\"]"
  ),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a"], "in": ".", "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit runs in \".\", which names no folder of the repository: a program runs at the root with no \"in\": delete the key"
  ),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["./scripts/fuzz.sh"], "reads": ["server"], "fix": "b"}"#),
    "2: the step server/unit runs with scripts/fuzz.sh, which its \"reads\" do not hold, so a change of it would not run the step: add \"scripts/fuzz.sh\" to them"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["./fuzz.sh"], "in": "scripts/", "reads": ["server"], "fix": "b"}"#
    ),
    "2: the step server/unit runs with scripts/fuzz.sh, which its \"reads\" do not hold, so a change of it would not run the step: add \"scripts/fuzz.sh\" to them"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["../scripts//fuzz.sh"], "in": "server", "reads": ["server"], "fix": "b"}"#
    ),
    "2: the step server/unit runs with scripts/fuzz.sh, which its \"reads\" do not hold, so a change of it would not run the step: add \"scripts/fuzz.sh\" to them"
  ),
  Wrong(
    file(
      checks: #"{"check": "tests", "run": ["a"], "fix": "b"}"#,
      steps:
        #"{"step": "unit", "run": ["swift", "run", "judge"], "in": "server", "reads": ["scripts"], "tested-by": ["tests"], "fix": "b"}"#
    ),
    "3: the step server/unit runs a program built from server/Package.swift and server/Sources, which its \"reads\" do not hold, so a change of it would not run the step: add \"server/Package.swift\", \"server/Sources\" to them"
  ),
  Wrong(
    file(
      checks: #"{"check": "tests", "run": ["a"], "fix": "b"}"#,
      steps:
        #"{"step": "unit", "run": ["swift", "run", "judge"], "in": "server/Sources", "reads": ["scripts"], "tested-by": ["tests"], "fix": "b"}"#
    ),
    "3: the step server/unit runs a program built from server/Package.swift and server/Sources, which its \"reads\" do not hold, so a change of it would not run the step: add \"server/Package.swift\", \"server/Sources\" to them"
  ),
  Wrong(
    file(
      checks: #"{"check": "tests", "run": ["a"], "fix": "b"}"#,
      steps:
        #"{"step": "unit", "run": ["swift", "run", "--package-path", "server", "judge"], "reads": ["scripts"], "tested-by": ["tests"], "fix": "b"}"#
    ),
    "3: the step server/unit runs a program built from server/Package.swift and server/Sources, which its \"reads\" do not hold, so a change of it would not run the step: add \"server/Package.swift\", \"server/Sources\" to them"
  ),
  Wrong(
    file(
      steps: #"{"step": "build", "run": ["a"], "reads": ["server"], "fix": "b"}"# + ",\n"
        + #"{"step": "unit", "run": ["a"], "needs": ["build"], "reads": ["scripts"], "fix": "b"}"#),
    "3: the step server/unit has \"needs\" \"build\", which reads \"server\", and its own \"reads\" do not, so a change there would run \"build\" and not this step: add \"server\" to them"
  ),
  Wrong(
    file(
      steps: #"{"step": "build", "run": ["a"], "always-runs": true, "fix": "b"}"# + ",\n"
        + #"{"step": "unit", "run": ["a"], "needs": ["build"], "reads": ["scripts"], "fix": "b"}"#),
    "3: the step server/unit has \"needs\" \"build\", which always runs, so what it leaves may change while no file does: give this one \"always-runs\": true in place of \"reads\""
  ),
  Wrong(
    file(
      steps:
        #"{"step": "tests", "run": ["a"], "only-in-all": true, "reads": ["server"], "fix": "b"}"#
        + ",\n"
        + #"{"step": "unit", "run": ["a"], "tested-by": ["tests"], "always-runs": true, "fix": "b"}"#
    ),
    "3: the step server/unit has \"tested-by\" \"tests\", which runs in one-gate test --all alone, so a run of the changed steps would trust the program untested: give this one \"only-in-all\": true too, or take it from \"tests\""
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "leaves-unchanged": ["server/made"], "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit leaves \"server/made\" unchanged, which names no file of the repository: write a file or folder from the root, as git ls-files prints them, or run its program once where it has not written the file yet"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "leaves-unchanged": ["README.md"], "reads": ["server"], "fix": "b"}"#
    ),
    "2: the step server/unit leaves \"README.md\" unchanged, which its \"reads\" do not hold, so an edit of it would not run the step: add \"README.md\" to them"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "simulator": "iPhone 17", "only-on": "macOS", "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit is given a simulator and says nowhere which one, so it would run on another: write {udid} where its words or \"environment\" take the id"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a", "{udid}"], "simulator": "iPhone 17", "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit is given a simulator, which a Mac alone can make, and runs on linux too: add \"only-on\": \"macOS\""
  ),
]

@Test(arguments: wrongTogether)
private func whatDoesNotFitTogetherIsRefusedWithTheTextToWrite(_ wrong: Wrong) {
  #expect(refusal(wrong.text) == "one-gate.json:" + wrong.why)
}

/// Each with the whole refusal, as an agent mends the file from it alone.
private let wrong: [Wrong] = [
  Wrong(
    "{,}",
    "1: , stands in the object opened on line 1, where a key has to: write the key in double quotes"
  ),
  Wrong("[]", "1: a list stands where the file has to: write an object, { … }"),
  Wrong(
    "{\"systems\": [\"linux\"]}",
    "1: the file has no part, so its gate checks nothing: add \"parts\": [{ \"part\": \"server\", \"steps\": [ … ] }]"
  ),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": "b"}"#,
      systems: #"["Linux"]"#),
    "1: \"systems\" of the file names \"Linux\", which is no system a gate runs on: write \"linux\" or \"macOS\""
  ),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": "b"}"#,
      systems: #"["linux", "linux"]"#),
    "1: \"systems\" of the file names \"linux\" twice: delete one"),
  Wrong(
    "{\"systems\": [\"linux\"], \"parts\": [{\"part\": \"server\"}]}",
    "1: the part server has neither checks nor steps, so it does nothing: add \"steps\": [{ \"step\": \"unit\", \"run\": "
      + "[\"scripts/test.sh\"], \"reads\": [\"server\"], \"fix\": \"mend the test\" }], or delete the part"
  ),
  Wrong(
    file(steps: #"{"run": ["a"], "always-runs": true, "fix": "b"}"#),
    "2: a step has no name: add \"step\": \"unit\""),
  Wrong(
    file(steps: #"{"step": "a b", "run": ["a"], "always-runs": true, "fix": "b"}"#),
    "2: the step name \"a b\" is empty or holds a space or a slash: join its words with -, as the gate's lines list names "
      + "with spaces between, a part's with its own after a slash"),
  Wrong(
    file(
      checks: #"{"check": "unit", "run": ["a"], "fix": "b"}"#,
      steps: #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": "b"}"#),
    "3: two entries of the part server are named unit: name each another way"),
  Wrong(
    file(steps: #"{"step": "unit", "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit does not say what it runs: add \"run\": [\"scripts/test.sh\", \"--all\"], or "
      + "\"swift-test\": { \"package\": \"server\", \"targets\": [\"ServerTests\"] }, or "
      + [
        DescriptionKey.xcodebuildTest, .gradleTest, .nodeTest, .detekt, .gradleDetekt, .refuseLines,
      ].map(\.example)
      .joined(separator: ", or ")
  ),
  Wrong(
    file(steps: #"{"step": "unit", "run": "a b", "always-runs": true, "fix": "b"}"#),
    "2: \"run\" of the step server/unit is the string \"a b\", and takes a list that is not empty: write it as \"run\": "
      + "[\"scripts/test.sh\", \"--all\"]"),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a", 3], "always-runs": true, "fix": "b"}"#),
    "2: \"run\" of the step server/unit holds the number 3, and takes a list of strings, none empty: write it as \"run\": "
      + "[\"scripts/test.sh\", \"--all\"]"),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a"], "always-runs": true}"#),
    "2: the step server/unit does not say what to do when it fails: add \"fix\": \"mend what the compiler says above\", in "
      + "words of this step, or \"prints-its-fix\": true where each failure of its run prints its own"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "always-runs": true, "fix": "b", "prints-its-fix": true}"#),
    "2: the step server/unit has both \"fix\" and \"prints-its-fix\", which says that the run prints what to do: delete "
      + "one"),
  // the key of a program's own fix goes with "run" alone
  Wrong(
    file(checks: #"{"check": "lines", "refuse-lines": {"pattern": "a", "among": ["server"]}}"#),
    "2: the check server/lines does not say what to do when it fails: add \"fix\": \"mend what the compiler says above\", in "
      + "words of this check"),
  Wrong(
    file(
      checks:
        #"{"check": "lines", "refuse-lines": {"pattern": "a", "among": ["server"]}, "prints-its-fix": true, "fix": "b"}"#
    ),
    "2: the check server/lines has \"prints-its-fix\", which goes with \"run\" alone: delete it"),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a"], "fix": "b"}"#),
    "2: the step server/unit does not say which files it reads: add \"reads\" with each file and folder a change of which "
      + "may fail it, as \"reads\": [\"server\", \"README.md\"], or \"always-runs\": true where it looks at something "
      + "outside the repository"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "reads": ["server"], "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit has both \"reads\", which says when it runs, and \"always-runs\": delete one"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "always-runs": true, "only-in-all": true, "fix": "b"}"#),
    "2: the step server/unit has both \"only-in-all\" and \"always-runs\": give it \"reads\" in place of \"always-runs\", "
      + "as its last end is kept for the files it reads"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "always-runs": false, "reads": ["server"], "fix": "b"}"#),
    "2: \"always-runs\" of the step server/unit is false, and takes true, or no such key: write it as \"always-runs\": true"
  ),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a"], "reads": ["./server"], "fix": "b"}"#),
    "2: the step server/unit reads \"./server\", which names no file of the repository: write it from the root with nothing "
      + "before it, \"server\""),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a"], "reads": ["serve"], "fix": "b"}"#),
    "2: the step server/unit reads \"serve\", which names no file of the repository: write \"server\""
  ),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a"], "reads": ["pages"], "fix": "b"}"#),
    "2: the step server/unit reads \"pages\", which names no file of the repository: write a file or folder from the "
      + "root, as git ls-files prints them"),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "in": "README.md", "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit runs in \"README.md\", which names no folder of the repository: it is a file at the "
      + "root, where a program runs with no \"in\": delete the key"),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "in": "README.md/", "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit runs in \"README.md/\", which names no folder of the repository: it is a file at the "
      + "root, where a program runs with no \"in\": delete the key"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "leaves-unchanged": ["README.md/"], "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit leaves \"README.md/\" unchanged, which names no file of the repository: write "
      + "\"README.md\", or run its program once where it has not written the file yet"),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "in": "serve", "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit runs in \"serve\", which names no folder of the repository: write \"server\""
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "in": "scripts/fuzz.sh", "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit runs in \"scripts/fuzz.sh\", which names no folder of the repository: it is a file: write "
      + "its folder, \"scripts\""),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["scripts/fuzz.sh"], "reads": ["server"], "fix": "b"}"#),
    "2: the step server/unit runs with scripts/fuzz.sh, which its \"reads\" do not hold, so a change of it would not run the "
      + "step: add \"scripts/fuzz.sh\" to them"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "under": ["scripts/with-db.sh"], "reads": ["server"], "fix": "b"}"#
    ),
    "2: the step server/unit runs with scripts/with-db.sh, which its \"reads\" do not hold, so a change of it would not run "
      + "the step: add \"scripts/with-db.sh\" to them"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["server/.build/debug/judge"], "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit runs server/.build/debug/judge, which may be of a build before the last change: run it by "
      + "swift run, as \"run\": [\"swift\", \"run\", \"judge\"]"),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["swift", "run", "judge"], "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit trusts a program of the project that no entry is said to test: add \"tested-by\" with the "
      + "earlier check or step that runs its tests"),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "needs": ["build"], "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit has \"needs\" \"build\", which names no earlier step of the part server: none stands before "
      + "it, so write that entry before it"),
  Wrong(
    file(
      checks: #"{"check": "build", "run": ["a"], "fix": "b"}"#,
      steps:
        #"{"step": "unit", "run": ["a"], "tested-by": ["tests"], "always-runs": true, "fix": "b"}"#),
    "3: the step server/unit has \"tested-by\" \"tests\", which names no earlier check or step of the part server: name one "
      + "of \"build\""),
  Wrong(
    file(
      steps: #"{"step": "a", "run": ["a"], "only-on": "macOS", "always-runs": true, "fix": "b"},"#
        + "\n"
        + #"{"step": "b", "run": ["a"], "needs": ["a"], "always-runs": true, "fix": "b"}"#),
    "3: the step server/b has \"needs\" \"a\", which runs on macOS alone: give this one \"only-on\": \"macOS\" too, or take "
      + "it from \"a\""),
  Wrong(
    file(
      steps:
        #"{"step": "a", "run": ["a"], "ships": {"files": ["b"], "tested-by": ["smoke"]}, "always-runs": true, "fix": "b"},"#
        + "\n"
        + #"{"step": "smoke", "run": ["a"], "only-on": "macOS", "always-runs": true, "fix": "b"}"#),
    "2: the step server/a has \"tested-by\" \"smoke\", which runs on macOS alone: give this one \"only-on\": \"macOS\" "
      + "too, or take it from \"smoke\""),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "refuse-lines": {"pattern": "a", "among": ["Source"]}, "always-runs": true, "fix": "b"}"#
    ),
    "2: \"refuse-lines\" of the step server/unit names \"Source\" in \"among\", which is no file of the repository: "
      + "write a file or folder from the root, as git ls-files prints them"),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "must-fail": true, "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit must fail and does not say with which words, so a failure of any cause would pass it: add "
      + "\"prints\": [\"error: no such member\"]"),
  Wrong(
    file(steps: #"{"step": "unit", "run": ["a", "{udid}"], "always-runs": true, "fix": "b"}"#),
    "2: the step server/unit holds {udid} and has no simulator made for it: add \"simulator\": \"iPhone 17\""
  ),
  Wrong(
    file(
      steps: #"{"step": "unit", "run": ["a"], "stops-after": 1.5, "always-runs": true, "fix": "b"}"#
    ),
    "2: \"stops-after\" of the step server/unit is the number 1.5, and takes a whole number of seconds over 0: write it as "
      + "\"stops-after\": 600"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "only-on": "macOS", "always-runs": true, "fix": "b"}"#,
      systems: #"["linux"]"#),
    "2: the step server/unit runs on macOS alone, which the file's \"systems\" do not name, so nothing runs it: add "
      + "\"macOS\" to them"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "ships": {"files": ["b"]}, "always-runs": true, "fix": "b"}"#
    ),
    "2: \"ships\" of the step server/unit has no \"tested-by\": add \"tested-by\": [\"unit\"]"),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "ships": {"files": [], "tested-by": []}, "always-runs": true, "fix": "b"}"#
    ),
    "2: \"files\" of \"ships\" of the step server/unit is a list, empty, and takes a list that is not empty: write it as "
      + "\"files\": [\"server/.build/release/server\"]\none-gate.json:2: \"tested-by\" of \"ships\" of the step server/unit "
      + "is a list, empty, and takes a list that is not empty: write it as \"tested-by\": [\"unit\"]"
  ),
  Wrong(
    file(
      steps:
        #"{"step": "unit", "run": ["a"], "ships": {"files": ["b"], "tested-by": ["smoke"]}, "always-runs": true, "fix": "b"}"#
    ),
    "2: the step server/unit ships files tested by \"smoke\", which is no step of server after it: name a step, and write it "
      + "after this one"),
]

@Test(arguments: wrong)
private func eachMistakeIsRefusedWithItsLineAndTheTextToWrite(_ given: Wrong) {
  #expect(refusal(given.text) == "one-gate.json:\(given.why)")
}

/// An agent that met one mistake a run would pay a round for each.
@Test func everyMistakeIsToldAtOnceInTheOrderOfTheLines() {
  let said = refusal(
    file(
      steps:
        "{\"step\": \"a\", \"run\": [\"b\"], \"fix\": \"c\"},\n{\"step\": \"d\", \"run\": [\"b\"], \"reads\": [\"server\"]}"
    ))
  #expect(
    said?.split(separator: "\n").map { $0.prefix { $0 != " " } } == [
      "one-gate.json:2:", "one-gate.json:3:",
    ])
}

/// What a refusal says to write is taken as it is written, but for the paths and names of the example's own.
@Test func eachKeysExampleIsJSONOfTheKeysType() throws {
  for key in DescriptionKey.allCases where !key.example.contains("…") {
    let read = try jsonWithLines(Data("{\(key.example)}".utf8))
    guard case .object(let members) = read.value else {
      Issue.record("\(key.example)")
      continue
    }
    #expect(members.map(\.key) == [key.rawValue], "\(key.example)")
  }
}

/// Both are told at once, as the first alone would send its writer round again.
@Test func aRuleOnLinesWithTheKeyOfAProgramsFixAloneIsToldToDeleteItAndToSayItsOwn() throws {
  let refused = try #require(
    refusal(
      file(
        checks:
          #"{"check": "lines", "refuse-lines": {"pattern": "a", "among": ["server"]}, "prints-its-fix": true}"#
      )))
  #expect(refused.contains("which goes with \"run\" alone: delete it"), "\(refused)")
  #expect(
    refused.contains(
      "does not say what to do when it fails: add \"fix\": \"mend what the compiler says above\", in words of this check"
    ), "\(refused)")
  #expect(!refused.contains("prints its own"), "\(refused)")
}

/// To write it as true, which its value would be told, is what the look at the kind refuses.
@Test(arguments: ["false", "true", "\"yes\""])
func theKeyOfAProgramsFixIsToldToBeDeletedAloneWhereTheKindDoesNotTakeIt(value: String) throws {
  let refused = try #require(
    refusal(
      file(
        checks:
          #"{"check": "lines", "refuse-lines": {"pattern": "a", "among": ["server"]}, "prints-its-fix": \#(value), "fix": "b"}"#
      )))
  #expect(refused.contains("which goes with \"run\" alone: delete it"), "\(refused)")
  #expect(!refused.contains("write it as"), "\(refused)")
  let ofARun = try #require(
    refusal(
      file(
        steps: #"{"step": "unit", "run": ["a"], "always-runs": true, "prints-its-fix": false}"#)))
  #expect(ofARun.contains("write it as \"prints-its-fix\": true"), "\(ofARun)")
}

/// xcodebuild bounds no test's time unless it is told to, so a test that waits for ever is run for as long as the step is.
@Test(
  arguments: [
    (#"["xcodebuild", "test", "-scheme", "App"]"#, "test"),
    (
      #"["env", "A=b", "xcrun", "xcodebuild", "-scheme", "App", "test-without-building"]"#,
      "test-without-building"
    ),
    (#"["xcodebuild", "test", "-test-timeouts-enabled", "NO"]"#, "test"),
    (
      #"["one-gate", "simulator", "iPhone 17", "newest", "--", "xcodebuild", "test", "-scheme", "App"]"#,
      "test"
    ),
    (#"["xcodebuild", "test", "-scheme", "App", "-test-timeouts-enabled", "YES"]"#, nil),
    (#"["xcodebuild", "build-for-testing", "-scheme", "test"]"#, nil),
    (#"["xcodebuild", "test-without-building", "-enumerate-tests"]"#, nil),
    (#"["npm", "test"]"#, nil),
  ] as [(String, String?)])
func anXcodebuildTestOfARunWithNoBoundOfATestsTimeIsRefused(words: String, verb: String?) {
  let said = refusal(
    file(checks: "{\"check\": \"c\", \"run\": \(words), \"fix\": \"m\"}", systems: #"["macOS"]"#))
  let wanted = verb.map {
    "one-gate.json:2: the check server/c runs xcodebuild \($0) with no bound of a test, so a test that waits for ever runs "
      + "on: add \"-test-timeouts-enabled\", \"YES\" to the words of xcodebuild in its \"run\""
  }
  #expect(said == wanted)
}
