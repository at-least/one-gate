# Plan: one program, `one-gate`, with subcommands, and a description of each repository's gate in place of a program

Status: stages 1 to 5 have landed; `one-gate review` is built but for the last stage of R3, which is no work of this repository. For the agent that builds it: read AGENTS.md and
README.md first; this plan says what changes and why, and the code and its tests say the rest once it is built. When a
stage lands, this file says so; when the last one lands, this file goes.

## Why

Today the command `gate` builds a Swift package, `Gate/`, in each repository and runs the program it makes. Read on
2026-12-19, 15 repositories have one, and this is what that costs:

- The standard is not one. The 15 pin 10 versions of OneGate, from 0.26.0 to 0.35.2, and each holds its files to the
  rules of its pin: 10 of them lack the check for private repositories' names (0.33.7), though some of those are public.
- The same program is compiled in each: the standard, the runner and swift-syntax. On one machine 13 of the `.build`
  folders take 6.4 GB.
- The same steps are written in each: build, list the tests, run them, refuse a run that held fewer.
- Two programs are named `gate`, the launcher and each repository's. SwiftPM refuses a package graph with two targets of
  that name, and where only a product of OneGate has it, `swift build --product gate` in a repository's `Gate/` builds
  OneGate's program and says nothing (tried with Swift 6.4.3, native build system).

## The design

### One program, `one-gate`

`one-gate` is OneGate's one product, installed on a machine, and every feature is a subcommand of it: `test`, `format`,
`standard`, `passed`, `reads`, `shipped`, `times`, `systems`, `simulator`, `gradle`, `private-names`, `running`
and `version` (`subcommands` in Sources/OneGate/Commands.swift has them all).

- It is not named `gate`, a common word: of 2,199 lines that hold it in 13 repositories, 308 are the command. It is
  named as OneGate is, its two words joined by a hyphen, which is found by search and is taken for nothing else. Until
  0.42 it had the library's name in small letters, which differs from `OneGate` by case alone: one name for two things
  to a search that heeds no case, and to a Mac's file system. The gate stays the word for what a repository has to pass,
  so the `Gate:` trailer and the notes under `refs/notes/gate` keep their names, and a pass noted before a repository
  moves still counts after it.
- The library product `OneGate` goes, with `gateMain`, `TestCommand`, `Command` and every `public` made for a gate's
  code, and so does `gate-launcher`.
- The executable's target has the product's name, `one-gate`. A target whose name differs from the library's, `OneGate`,
  by case alone is not to be: on a Mac the default build system then does not find the library. With the hyphen both of
  SwiftPM's build systems build it there (tried on a Mac with Swift 6.4.2).
- The program that looked for private names becomes `one-gate private-names`, with the same words, output and exit
  statuses. It was a program of its own so that no pin held it back, and there is no pin any more.
- The program that held this repository alone to the standard goes: it gets a description too, and `make test` becomes
  `one-gate test --all` run by the program just built from the checkout, so that a fault in OneGate is met by its own
  gate.
- A repository adds no subcommand. What four of them have today (generate an API, serve test data, build a release) is a
  script or a program of that project, run by its own name. Two things they each wrote become OneGate's:
  - `one-gate test <part>...` runs the parts named, and `one-gate test --step <part>/<step> [--filter <text>]` one step,
    for work under way. Neither is recorded as a pass, and a filter that matches no test is refused.
  - `one-gate passed --here` asks whether this machine recorded a pass of the whole gate for the files as they are.

### One version on a machine

- No repository names a version of OneGate. The installed `one-gate` is the one that counts, `one-gate version` prints
  it, and each run's first line says it.
- An upgrade therefore holds every repository to the new rules at once. So that this is met before and not after,
  `one-gate standard --each <folder>` holds the tip of main of each clone in a folder to the standard and ends with the
  findings by repository. It is run on each system, as some rules are asked on one alone (Kotlin's layout on Linux, an
  Xcode project's settings on macOS), and for each folder that holds clones.
- A clone in no such folder is named by `--repository`, as `one-gate due` takes one. `standard --each` runs no
  step and reads no commit, so it does not meet a rule held there (detekt's configuration, the compiler's flags of a
  Gradle build, the list of a package's tests, the labels of an image): a version that changes one is tried by the
  candidate's `one-gate test --all` in a clone of each repository it is of, where the files that its image's label
  `one-gate.reads` names are put first. Main has no commit that waits for a push, so a rule on commits (a name, a
  trailer, a plan's review) is tried on a commit of code made in that clone.
- The order of a version whose findings the installed one takes mended too, as most are: the candidate's `standard
  --each`, its findings mended on each main, the tag, the machines' `one-gate`, and then `released`.
- What the installed version refuses cannot be on a main before: a Swift setting that becomes required, a key of
  `one-gate.json` that is new or renamed, another layout of a formatter. Such a rule comes in two versions where the
  program can take both ways: the first takes the old and the new and is installed, each main moves, and the second
  refuses the old. Where it can take only one, as of a formatter's layout, each repository's mend is made ready on a
  branch, and the tag, the machines' `one-gate`, `released` and the mends are one sitting, with the schedules stopped
  meanwhile. Which of the two a version needs is said by its mended clones, held to the installed version.
- The first rule to come in two versions is `"stops-when-silent"` of a `swift-test`, the silence of its tests (README.md,
  the `"swift-test"` among the kinds). 0.58.0, installed, refuses the key on a `swift-test` ("which goes with `run`,
  `xcodebuild-test`, `gradle-test`, `node-test` alone"), and d63f3301, which gave the key that meaning, refused its
  absence, so no `one-gate.json` could move from one version to the other. In two steps:
  - **Done, the first version:** a `"swift-test"` runs with the key and without. Each run of one without it says, as the
    step begins and once more where it came to its `"stops-after"`, that no `"stops-when-silent"` is written, so a test that
    hangs is ended by `"stops-after"` alone, after how many seconds, with the text to write, and that the next version
    refuses an entry without it (`saidOfNoSilence` in Sources/OneGateSteps/DescribedParts.swift, held by
    `aSwiftTestWithNoSilenceIsToldAsItBeginsAndOnceMoreAtItsBound`). The reader refuses a value not under the step's
    `"stops-after"` as before.
  - **Ahead, the second version:** the next version refuses a `"swift-test"` with no `"stops-when-silent"` as the file is
    read, by the refusal as it stood in d63f3301 (`refuseTheSilenceOfSwiftTests` in Sources/OneGateSteps/Description.swift,
    whose test was `aSwiftTestIsHeldToTheSilenceOfItsTests` there and is `aSwiftTestsSilenceWhereWrittenIsHeldUnderItsStopsAfter`
    now): `one-gate.json:<line>: the step <part>/<step> runs swift test with no "stops-when-silent": write
    "stops-when-silent": 120, which ends the step once no test began or ended for that long in its event stream, above the
    longest time in which one test of it runs alone (one-gate times names the slowest)`. With it go the line said at each
    run, the README's words on what this version takes, this bullet's first step and the row of the key above; and the
    step's own guard, which refused at run time what the reader refused as it read, comes back with the refusal. Before
    that version is installed each repository writes the key, which the line names; OneGate's own `one-gate.json` has it
    since d63f3301.
- A key that the installed version does not know is refused with that version's number, as a newer one may know it.
- On GitHub, `gate-on-github.yml` is called at the branch `released`, which moves to a version's tag last, and builds
  `one-gate` from the tag of its own version, which is written in it. A repository's workflow then names no version, and
  OneGate's rule on that workflow, which asks for the version the gate pins, asks for `released`.

### What a repository keeps: `one-gate.json`

`one-gate.json` at the repository's root, named as the command that reads it. The container of the full run is made from
`one-gate.Dockerfile` beside it, where there is one: today's `Gate/Dockerfile` moved, its lines unchanged. `Gate/` goes,
as no Swift is left in it. The image is built with an empty folder as its context, as none of the six there are copies a
file in, and a `COPY` or `ADD` from the context is refused: the run's files reach the container as they do today.

```json
{
  "systems": ["linux", "macOS"],
  "lock": "example",
  "parts": [
    {
      "part": "server",
      "checks": [
        {
          "check": "build",
          "run": ["swift", "build", "--build-tests"],
          "in": "server",
          "fix": "the server does not build: mend the errors above"
        },
        {
          "check": "generated",
          "run": ["scripts/generate.sh"],
          "leaves-unchanged": ["server/API.generated.swift"],
          "fix": "keep the files it wrote again with the change"
        }
      ],
      "steps": [
        {
          "step": "unit",
          "why": "its tests compare README.md's example with the library's",
          "swift-test": { "package": "server", "targets": ["ServerTests"] },
          "reads": ["server", "README.md"]
        },
        {
          "step": "fuzz",
          "run": ["scripts/fuzz.sh", "{folder}"],
          "only-on": "linux",
          "only-in-all": true,
          "stops-after": 120,
          "reads": ["server"],
          "fix": "mend what the seed it prints fails on"
        }
      ]
    }
  ]
}
```

- JSON, as agents write it and read it: it has one way to write a value, its types are seen, no indentation carries
  meaning, and what an agent knows of it holds here with no exception. YAML would need rules of OneGate's own on what it
  may not hold (anchors, tags, `016` as 14), each to be learnt by being refused. `one-gate format` lays the file out.
- A reason stands in a `why`, which a part, a check and a step may have, as JSON holds no comment. It is better than
  one: it belongs to one entry, and the gate prints it with that entry's failure.
- The reader is strict JSON that keeps each value's line, as Foundation's decoder names no line for a key it does not
  know and lets a key given twice pass. It refuses a key given twice.
- Parts, checks and steps are lists, as they run in the order written, and JSON gives an object's keys no order.
- A key that is not known is refused with the known ones nearest to it. So are a step with two kinds or none, a name
  used twice, a `reads` that names no file, and a `needs` that names no earlier step. Each refusal gives the file, the
  line, what stands there, what was wanted and the text to write. `one-gate standard` reads the file first, so a mistake
  costs seconds.
- A step has `reads` or `"always-runs": true`, and one with neither or both is refused. Leaving `reads` out says the
  second today, in silence.
- What a step does is part of what it reads: its own entry, so that a change of another entry does not run it again.
  Today that is the whole source file that writes it. With it go the entries it rests on, so a change of one runs it
  again: the checks of its part, and the steps its `needs` and `tested-by` name.
- A program of the repository that a step starts, in `run` or `under`, and that stands outside its `reads` is refused,
  with the path to add.
- A whole run's pass holds for the program that ran it, as the standard and the checks are the installed program's:
  OneGate's version and the start of the program's own SHA-256 stand in the record beside Swift's. A step's pass holds
  for the counts of what every step goes through, one of its kind and those it rests on, which stand in
  Sources/OneGateSteps/TableOfCounts.swift, whichever version gave it, and for the tools that OneGate starts for them
  (Sources/OneGateSteps/ToolsOfSteps.swift); a note on origin serves a step by both too.
- `one-gate passed --here`, and `one-gate shipped` where it says why it gives nothing, take the pass of a whole run on
  Linux whatever its Swift, and the first says which, as that run is in a container, whose image may have another Swift
  than the machine. On a Mac the Swift counts, as the run is the machine's own. `one-gate test` takes a whole run's pass
  of the machine's own Swift alone on both systems: its steps run by that Swift, and one that passed by another says
  nothing of it. So where an image has another Swift than the machine, `one-gate test` finds no whole run to go by: it
  asks origin for one each time, some two seconds, and goes by each step's own pass. An image is kept at the machine's
  Swift for that, and at its Node and its Java where a kind of step starts one.
- A value has one type. Where a kind takes more than one thing it is an object each time, never a string when there is
  one.
- `{folder}` is the part's own temporary folder, made once and shared by its checks and steps as today, and `{udid}` the
  simulator made for the step, as `one-gate simulator` has it. They are read in the words and in `environment`. There is
  no other substitution, no condition and no loop: what needs one calls a program of the project.
- No entry hands a value to another. A program that needs what an earlier one found asks for it again, as `swift build
  --show-bin-path` answers at once.

Keys of the whole file, beside `parts`:

| key | says |
|---|---|
| `systems` | every system the gate's test runs on |
| `lock` | the name runs on one machine wait for each other by; left out, they go side by side |
| `frozen` | each file that may never change, and its SHA-256 |
| `simulator-keepers` | the files of the one repository that keeps a Mac's own simulators |

Keys of a check and a step, beside its kind:

| key | says |
|---|---|
| `in`, `environment`, `stops-after` | the folder, variables added, the bound in seconds |
| `only-on`, `only-in-all`, `reads`, `ships` | as `on:`, `onlyInAll:`, `reads:` and `ships:` say today; `reads`, `only-in-all` and `ships` are a step's alone |
| `needs` | earlier steps of the part: where one failed this one is not run, and where one was skipped it is run first, as its files may be gone. A step runs whenever one it needs does, so its `reads` hold theirs, or it is refused |
| `tested-by` | the earlier entry that tests the project's own program this one runs; required where the words start `swift run`, whose package is then among the step's `reads`, and a program under `.build` is refused with the `swift run` to write. A step that runs in `one-gate test --all` alone tests only another such step's |
| `stops-when-silent` | the seconds without a line of output after which the program is ended as hung; of a `swift-test`, which the next version requires and this one takes as lacking, the seconds in which no test began or ended in Swift Testing's event stream |
| `simulator` | the device, made for the step and deleted after it: on a Mac alone, and with its `{udid}` in the words or a variable |
| `under` | a program of the project that is given the words, adds what it has to (a variable, a setting, a server or database beside them) and runs them |
| `why` | the reason for the entry, or for what it reads; printed when it fails |
| `fix` | what to do when it fails; required of `run` |

### The kinds

Each is what several gates wrote for themselves, taken into OneGate:

| kind | does | replaces |
|---|---|---|
| `run` | runs the words; `must-fail`, `prints` (texts its output holds) and `leaves-unchanged` (files it writes again and may not change, which the step reads) say what else a pass is; `says` is the start of the output lines shown in the gate's own output | `passing`, `attempt` and a comparison, the stale-file checks, the planted fault a compiler must refuse |
| `swift-test` | runs the built tests of the `targets` named, or of the `suites` named of one target, and refuses a run that held other than `swift test list` lists; `one-at-a-time`, `tests-per-core` and `build-system` are its options. It builds nothing, so a check of its part before it builds the same package's tests by the same build system, with no option that puts the build elsewhere, or it is refused. A run that skipped each of its tests is refused, as `swift test` counts a skipped test as one that passed; the skipped are named | the pair `swiftTests` and `refuseSwiftTestsOtherThan`, in all 13 gates of a Swift package |
| `xcodebuild-test` | builds and runs a scheme's tests in the folder `derived-data`, and compares the names in its result bundle with those xcodebuild lists: each ran, none failed, the skipped, those that fail as they say they do, and those the test plan switched off are named; a test that failed a try and passed the next is refused. The list names a class that holds no test, as one others inherit from, which is said, and a target that holds none by its name alone, which is refused | the ways four gates count xcodebuild's tests |
| `gradle-test` | deletes the task's reports, as an old one would stand for a test that did not run, runs the task and reads its reports against the tests its `.kt` and `.java` files declare | `refuseKotlinTestsOtherThan` and the reading of its folder |
| `node-test` | runs files of node's tests and holds each file to node's own summary of it: one that holds no test, that ended early (`process.exit`), or whose test marked `todo` failed is refused, each of which node lets pass | the two gates that read node's counts |
| `detekt`, `gradle-detekt` | detekt with its plant, by its jar and the jars named with their sha256, or by a Gradle task; each jar, and the Android platform, names the `file` of the project that sets its version and the text that file `holds`, so a version raised there alone is refused (`1.2` is not held by `1.20`). Gradle goes on past the plant's own failure (`--continue`), so every module is read, and a task that failed by anything but a finding is refused | `refuseADetektThatMissesThePlant`, `refuseWhatDetektReports` |
| `refuse-lines` | refuses each line that a pattern takes in the files of `among`, `.` for the whole repository, whose names end in one of `endings`, but for those of `except`; a file whose lines cannot be read is refused by its name, as it would pass unseen | the line rules six gates wrote |

Every test that `swift test list` gives for a package has to be in a step of some system: a target or a suite no step
names is refused. A name that the list does not hold is refused where its step runs on this system, as a target for the
Mac alone is not listed on Linux. Three gates hold this for targets by hand today. A step for each target is written
out, one entry each, as length costs nothing and each has its own `reads`. The list is read just before a package's
first `swift-test`, by a check of OneGate's own named `test-list` and the package, as the check that builds it stands
before it; the check says how many tests built there are left to the other system.

What a package's tests are built from is asked of SwiftPM, `swift package describe` and `dump-package`: the manifests
git lists, the folder of each target named and of those it depends on, and, of each package of the repository it takes
by path, and those that one takes, every target but the tests. `"reads-its-sources": true` adds them to a step's
`reads`, and a step that writes its `reads` out is refused while they leave one out. A step that another `needs` writes
them out, as what it reads has to be known before a manifest is read.

A step of another kind is refused while its `reads` leave out what its kind reads by its description: the folders of
`among` and `sources`, the source sets and the files that choose a version; the Gradle project's folder, or for one at
the root its wrapper and build files; the Xcode project's own files and the `project.yml` beside it. Which folders an
Xcode project's targets are built from is not held: the project alone names them, in a file most repositories do not
keep. A step that leaves one out is found as today, by the run of every step on the tip of main, which says so.

### What the 15 gates do, and where it goes

Read step by step. What is not named here is a build, a test run or a script, which `run` and the test kinds say as they
stand.

| what a gate does | where |
|---|---|
| tests one target or a group of targets in each step, with their own `reads` (seven gates) | `swift-test`, `targets` |
| tries some 30 scripts, a step each, with its own `reads` and some on Linux alone | one test package, a suite for each, `swift-test` with `suites` |
| computes a target's `reads` from the manifest | `reads-its-sources` |
| bounds how many tests run at once by the machine's cores, or runs one at a time | `tests-per-core`, `one-at-a-time` |
| tests against a Postgres, a stats server, a fixture's server | `under` |
| signs the app ad hoc on a Mac that lacks the certificate | `under`, whose program adds the setting |
| runs the same tests against one program for each architecture | a step each, the program in `environment` |
| plants a fault that the compiler must refuse in stated words | `run`, `must-fail`, `prints` |
| writes generated files again and refuses one that was stale | `run`, `leaves-unchanged` |
| asks a tool of another network, and says its news without judging it | `always-runs`, `says` |
| builds what ships, tests it after, and builds it first where a run skipped it | `ships`, `needs` |
| ends a UI run that prints nothing for minutes, or samples an app that hangs | `stops-when-silent` |
| copies sources into a folder several steps build in | `{folder}` |
| finds files git ignores, checked against the sums of a tracked file | a script of the project, which each step that reads them runs |
| reads a release build for what only tests may hold, reads Playwright's report, judges a manifest | a program of the project, `swift run` with `tested-by` |
| refuses lines that hold a word, but for some files | `refuse-lines` |
| holds a migration's bytes | `frozen` |
| runs some parts, or a few tests by a filter, or asks for this machine's pass | `one-gate test <part>`, `--step`, `--filter`, `passed --here` |

### Names

Every name is lowercase words joined by hyphens, whole words, with no alias and no second spelling. What it is named
after depends on what it is:

- A kind that runs one tool has that tool's command as its name, as it is typed: `swift test` is `swift-test`,
  `xcodebuild test` is `xcodebuild-test`, a Gradle test task `gradle-test`, `detekt` is `detekt`. An agent knows the
  tool by that name, meets it in the output and finds it by search. It is not named after the language: Gradle runs
  Kotlin's tests and Java's alike, and Swift's are run by two tools. A kind added later is named the same way
  (`node-test`, `playwright-test`).
- A kind that is OneGate's own says what it does, a verb first: `run`, `refuse-lines`. `refuse-` says that what it finds
  fails the gate.
- A subcommand that runs one tool has the tool's name too (`one-gate gradle`). The others keep the names they have,
  which the repositories' documents and the machines' schedules hold.
- A part is named for what it holds of the project (`server`), and a check or a step for what it shows (`unit`,
  `generated`), never for the tool, which its kind says already.

### What a description cannot say

Some checks are one project's alone: rules on its source, how it tells an unreachable test host from a failed test, a
case by case trial of its scripts. They stay compiled Swift, but as that project's own code, not the gate's:

- A check of the project's files or scripts is an ordinary test in a test target of the project, run by `swift-test`
  with its own `reads`. The largest gate, 7,251 lines that try a repository's scripts one by one, becomes such a
  package.
- A program that judges sources is a product of the project's own package, run by `run`. Two gates already do this. What
  such a program needs alone (swift-syntax, ProcessRunner) is kept from the server's and the app's build by a package of
  its own, as the trials have it in `checks/`, built and tested by the first checks of the part that runs it.
- `tested-by` holds that such a program is tested before it is trusted, as the old gate held for all of its own code.

That code starts programs through OneGate's library today: in the largest gate `attempt` 34 times, `answer` 23 and
`Running` 8. It still needs a way to run one with a bound, read its output with its errors, and end it with all it
started. It cannot be OneGate's library, or each repository would pin OneGate again.

swiftlang's `Subprocess` 1.0.3 is not enough (tried on the Mac, a bound of 1 s, its signals sent to the whole session):
it stops ending things once the program itself has ended, so a grandchild that ignores SIGTERM is left running, and so
is one in a process group of its own, which is how `swift test` starts the process that holds the tests. OneGate's own
code ends both, each held by a test (Tests/OneGateAcceptance/ProgramTests.swift). So that code becomes `ProcessRunner`,
a public library in a repository of its own, github.com/at-least/process-runner, with no dependency, which OneGate uses
too. It holds what starts a program, waits for it with a bound and ends it with all it started, at a signal too, and
nothing of a gate: the lines a signal's end says, the refusal of a Gradle with the project's own settings, the
container's and the kept output's stay OneGate's, which hands the library what it adds to a signal. Of its functions
only those a project's own program calls are public (`Running`, `run`, `answer`, `attempt`, `programOnPath`, the end and
the refusal), as a public name is not taken back.

## Stages

Each is committed once `make test` passes, and the Mac's part by `make mac`.

### Stage 1, landed: `one-gate` runs `one-gate.json`

- The reader of the file, each refusal above held by a test that gives the text and compares the whole message.
- The program `one-gate`, which runs the `one-gate.json` of the checkout it is called in.
- The kind `run`, every key of the two tables of keys, and records and passes kept for a step by its entry, the entries
  it rests on, its `reads` and OneGate's version.
- The full run's container from `one-gate.Dockerfile`, with the running `one-gate` copied in, as the launcher is today.
- `one-gate reads` names `one-gate.json` and the line of the step whose `reads` miss a path.

### Stage 2, landed: the other kinds, tried on four repositories before anything is tagged

- The kinds of the second table, and `one-gate test <part>`, `--step`, `--filter` and `one-gate passed --here`.
  `xcodebuild-test` samples on a Mac what an app that hangs was doing, before it ends it, as its process is none that
  `run` started.
- `xcodebuild-test` lists by `xcodebuild test-without-building -enumerate-tests -test-enumeration-style flat
  -test-enumeration-format json`, tried on a Mac (Xcode 27.2) with XCTest and Swift Testing, nested suites, raw names,
  arguments, and tests switched off and skipped, on macOS and on an iOS simulator: each name is the one that `xcrun
  xcresulttool get test-results tests` gives the test, so names are compared, not counts. It took 1.5 s after a build
  and ran no test. It ends with 0 where the build failed, saying so in the `errors` of its JSON alone, so those are
  read.
- `ProcessRunner`, in this order: a target of OneGate that imports nothing of OneGate's, with OneGate on it and the
  tests of signals unchanged, passed on both systems; then its repository, a copy of that target with its tests; then
  OneGate on its tag. The tag comes before any version of OneGate, as SwiftPM refuses a package required by version that
  depends on one by branch. Its gate is a `one-gate.json`, run by the `one-gate` built from OneGate's main on each
  machine: a `Gate/` would be a 16th to move. It has no run on GitHub before stage 3.
- Four repositories are written as descriptions, each on a branch, chosen by the keys they use: TypedHTML, for steps by
  target; vigil, for programs of its own, planted faults, detekt by its jar and a simulator; one whose `reads` are
  computed and which reads files git ignores; and one that ships files and runs UI tests against a server of its own.
  `frozen` and `simulator-keepers` are held by OneGate's own tests.
- The workflow of a trial's branch names `gate-on-github.yml@released`, as `one-gate standard` asks by the words alone.
  That branch of OneGate is made in stage 3, so nothing of a trial runs on GitHub, and no trial is merged before.
- For each, on one tree, the old gate and the new one are compared: the same parts and steps, the same number of tests
  in each, and one fault planted per check and per step, which both refuse. A difference is mended in OneGate, or stated
  here with its reason.

What the four trials came to: each passes by `one-gate` on every system its gate runs on, a whole run in a container
among them, and no planted fault that the old gate refuses passes the new one. What differs, and stays:

- A test target that no step names is refused by `one-gate` at the check that lists the package's tests (`test-list`),
  before any step runs; an old gate refused it by a rule of its own, or ran all its steps and did not see it.
- A fault in what tests the project's own rules is refused at the step that runs those tests, which stands before the
  rules it tests; in an old gate they were the gate's own tests, or one step with the rules.
- The tests of an old gate that read its Swift (that the package as it is passes every check, that an allowance allows
  something) have nothing left to read, and go with it. Those of a rule the project keeps stay with that rule.

A fault for each step shows a difference only where the step is reached: one that a general rule refuses first says
nothing of the steps after it, so each fault was planted past the rules, and the steps that failed were compared by
name.

### Stage 3, landed: the versions from 0.36.0

- The products and names that go, as above, and with them `TheGate`, which says which of the two programs runs, and each
  `gate <subcommand>` in a refusal, which becomes `one-gate <subcommand>`; and `one-gate private-names`, `one-gate
  standard --each` and `one-gate version`.
- `one-gate running` prints the gates that run on the machine, so that another program which waits for them looks for no
  process by its name.
- OneGate's own gate is a `one-gate.json` too, which `make test` runs by the program it has just built. What a run of
  the program cannot hold of itself is a package of its own, `MachineTests/`, run by `swift test` on the machine: the
  tests that start containers, as the container of a whole run has no docker, and that a failing step is refused at all.
  A run of OneGate's gate by itself, as a timer starts it, says that it ran none of them. It is also by the
  `one-gate` installed, so OneGate's own `one-gate.json` uses a new key only once the version that reads it is
  installed, and a commit that changes the standard and follows it is refused there until its version is. So such a
  commit is pushed to main with its version, tagged and installed the same day, as 0.36.0 was pushed; one that has to
  stand there longer fails each whole run of main until then. A pass noted so is of `one-gate.json` alone:
  what OneGate is tagged on is `make test` on both systems.
- A step's pass is kept by what `one-gate.json` says of it and by nothing of a file its code stands in, as no step has
  code in the gate any more.
- `gate-on-github.yml` builds the tag of its own version, which is written in it and held to it by a test. So it and the
  program are of one version wherever `released` stands by the time a run starts. Its first run on GitHub is the first
  public repository's that moves: `released` is made at the tag while nothing calls it yet, and moves on where that run
  shows a fault: to a new version's tag, whether the fault is the program's or the workflow's, as the two are of one
  version.
- README.md is written anew around the description. Its keys and kinds are generated from the reader's own table, or
  held to it by a test.
- A minor version is tagged.

### Stage 4, landed: the repositories moved

Each repository's gate is a description, and no branch of any has a `Gate/` package since 2026-12-23.

### Stage 5, landed: what was left went

The program `gate` is uninstalled on every machine, and nothing here knows of it or of a `Gate/` package.

### After stage 3: `one-gate review`

The reviews of pushed commits by models, until now a program outside OneGate (commit-review), become a subcommand,
written anew and smaller, and take over that program's findings. commit-review runs nowhere since 2026-12-21, so no
review of either is held beside the other's.

#### Its stages

- **R1, what commit-review has to be gone for.** With no reviewer, a plan committed in a moved repository holds back all
  work outside `plans/` in it, as no note of a finished review or of a spent quota is written, and the refusal names a
  command of the old program. So this stage comes first, and holds three things.
  - The findings stay where they are and as they are: the private repository the machine's file names, a file for each
    point with its proofs beside it, and the same front matter. One field is added, the system the review was of
    (`linux` or `macos`), written into every file there by one commit of a program that takes it from the file's machine,
    so there is one format and no reader of two. The repository's address is the machine's to give, as this one is public.
  - `one-gate review findings`, which a session's start runs, shows the open findings of the repository it runs in and
    how each is closed: every one, or with `--newest <n>` the newest n, their number and the command that shows them all.
    `one-gate review close <id> mended <commit>` and `one-gate review close <id> no-fault "<why>"` close one, from any
    machine, by a commit pushed to the findings' repository from a clone of OneGate's own.
  - A plan's review: a commit of documents alone that adds one is reviewed on the Linux machine that reviews,
    away from the rest of it, as below, and noted as the old program noted it, so every gate reads it; a spent quota writes the note that
    holds nothing back. The refusal of a plan with no review names `one-gate review plan <commit>`. The second agent joined
    in 0.39.0.
  Built in 0.37.0. Tried with the agent of plans in a container: it was signed in there by a copy, and answered that
  its quota was spent, which was noted so; a finished answer by it waits for its quota. What the machines are to give
  it (the file `~/.config/one-gate/review.json`, its prompt, a timer of `one-gate review waiting --each` on the Linux machine that
  reviews, and the hook of a session's start) is dotfiles'.
- **R2:** the reviews of pushed ranges, the Linux part, their points written as findings in the same repository, and
  their notes. A range begins after the newest commit that a finished review of a range by the same reviewer noted, so
  a range whose review failed is in the next; a hole the old program left behind a later finished range of the same
  reviewer is not looked for. No repository is read whole again unless someone asks.
- **R3:** the macOS part, on the Mac in the system's own sandbox ("The sandbox of a review", below), in four stages:
  1. built: the sandbox itself, `ReviewSeatbelt` in Sources/OneGate/ReviewSeatbelt.swift;
  2. built: the reviews of plans, ranges and parts of a path in it, whose prompts name the folders where macOS has them
     (`ReviewSandboxLayout` in Sources/OneGate/ReviewSandbox.swift), and whose findings name the system they were made on;
  3. built: the division of a range and of a branch by the system its files are of (`rangeDivision` in
     Sources/OneGate/SystemOfReviewedFiles.swift), with a line, a turn and failures for each, and `{system}` in the `given-to`
     of an entry, by which its command learns where a review is to be made. README's "The review of each system" says how it
     goes. A repository that someone asks to have read whole is not divided: Linux reads its parts, or macOS where the gate
     runs there alone;
  4. ahead: the command that reviews are given to sends those for macOS to the Mac, and the machines' files name `{system}`.
     Until then what is macOS's in a repository of both waits, as each look of `one-gate review waiting` says, and its
     branches are reviewed by `one-gate review branch --system linux`.

#### R2's build

What R2 is made of, in the order it is built; the points under "What is decided" and "What its own plan has to answer"
hold where this says nothing.

- **Which commits.** Those of origin's default branch alone, of each clone `one-gate review waiting --each` is
  given: a branch is reviewed once it is merged, and a branch's plan is still reviewed alone by R1.
- **Where a range begins.** After every commit that a finished line of the same reviewer covers: the old program wrote
  `<reviewer> <model> range <A>[,<A>…]..<B> <points>`, the same for each part `range-part-<i>-of-<k>` of one range, on
  each commit of the range, and R2 writes the first form on B. So the range is the default branch's tip less what each
  B of such a line reaches (`git rev-list <tip> ^<B>…`), a range whose review failed being in the next. A hole that the
  old program left behind a later finished range of the same reviewer is not looked for. The old program's baselines
  wrote no note on the commits looked at (their findings name the commit read), so no line of a baseline is read. A repository with no finished line of the reviewer has its
  ranges begin where R2 first finds its default branch: a line `<reviewer> <model> start <B>` is noted on that tip, and
  the history before it waits for someone to ask. The gate takes plan lines alone (`isOfAPlan`, `isAPlanReviewWithNoQuota`
  read the word `plan`), so a range's line on a commit that added a plan, and a `start` line, release no plan; a test
  holds that.
- **When a range is taken.** Its last commit is the branch's tip, once the tip's committer date or that of the range's
  first commit is 24 hours old, as the old program waited for no commit to come on top for a day; where more commits
  wait than one review is given, the range waits for none and is due at once. One range of a
  repository by a reviewer at a time, under the lock R1 has. A run of `one-gate review waiting
  --each <folder of clones> [--repository <folder>]…`, the timer's one command in place of `plans --each`, has as many
  reviews of a reviewer under way as the machine's file says, the plans waiting first, as a plan holds work back, then the
  ranges, the one due longest first, and goes on until nothing is due, its machine's file changes to one that is refused or gives another memory of all reviews, or the
  program is replaced by another version; a range's turn has a bound of its own, longer than a plan's. `one-gate review range`, in a
  checkout, reviews its range now, due or not, for a run by hand. One review is given 50 commits at most: where more
  wait, the range ends at the last commit of the branch's first parents that no more lead to, as a range too large for
  its turn would fail each day and be larger each time. The range is looked for again once the reviewer's lock is held,
  as a run by hand may have reviewed it meanwhile.
- **Which B counts.** A finished line counts where its B is a commit of the clone that the default branch's tip
  reaches (`git merge-base --is-ancestor`), its hash given whole or short; a line whose B is gone, or stands only on
  another branch (one rebased or squashed before its merge), is passed over and said, so its commits are reviewed in
  the default branch's range, as the old program noted every branch.
- **What the reviewer is given.** The copy "What its own plan has to answer" describes: a shallow clone cut at A, with no
  remote, where the range is a line of commits on from A (one A, no merge in it) and no tree of A or of the range holds
  a file of a secret's path (R1's `leftOutOfAReview`); else a repository of one commit of the last tree without those
  files, beside it the whole difference and a file for each commit, each made with the same paths left out, as a commit
  that adds and removes a secret's file carries it in its patch. The shallow clone is fetched over `file://` with the
  depth of the range, as a clone of a local path takes every object and may link them; a test holds that the copy has
  no object of a file that stands only before A, none of a secret's path, no alternates and no remote, read over every
  object of the copy and every file beside it. The last tree and its patches are written from a repository of OneGate's
  own that borrows the clone's objects and none of its config, so each file is given as committed: git runs the programs
  a clone's config names on what it writes, and an unlocked git-crypt's give a secret in plain text. The prompt names the range, the paths left out, and what can
  be run where the review is ("The sandbox of a review", below), and, where the range has files of both systems, which are
  this review's to judge (R3's third stage).
- **What it answers.** Each point as a file `found/<n>.md` in a folder it alone writes, beside it `found/<n>/` with its
  proofs, and its last line `Points raised: <n>` as R1's protocol has it. A point file holds a title line `# …` and the
  sections the old findings have (Where, What is wrong, How checked, Proof). A last line whose count is not the number of
  `found/*.md` files is a failure, as one of the two is wrong. Only regular files are taken from `found/`:
  a link or anything else there is left out and named, as a link would bring a file of the machine into the findings'
  repository; a folder of proofs past 1 MiB is left out and the finding says so, and a point past it is a failure. The reader of findings lists the `.md`
  files of a repository's folder alone, so a proof's own `.md` in its folder is never read as a finding.
- **What is kept.** Each point becomes a finding in the findings' repository, written by `withFindings` and `change`, the
  one path that writes there: `<repository>/range-<B12>-<reviewer>-<n>.md` with the old front matter (`kind: range`,
  `reviewed: <A>..<B>`, `point: <n> of <k>`, `machine`, `system: linux`, `raised`) and its proofs beside it in
  `range-<B12>-<reviewer>-<n>/`, in the same commit. A review that failed is one finding `kind: failed` of the range, which
  says why and when it is tried again, and which the next finished review of a range holding B closes with a third
  outcome, `reviewed <A>..<B>`, beside `mended` and `no-fault`. The findings of a review are one commit, its points
  and their proofs, pushed before the note on B, which is written as R1 writes its own (`appendNote`); where another
  machine's push came first, the findings are worked out anew over what then stands and pushed again, a few times, and
  where the push is refused all the same the review is lost but for its answer, and the next run reviews the range again. A run that finds findings of B and its reviewer
  standing with no note on B (the last run ended between its two pushes) writes the note from them, the count of their
  points, closed ones too, and reviews nothing. Findings of ranges are shown at a session's start and sent to no
  session.
- **A failure, a spent quota.** A failure is noted on B with its time, `<reviewer> <model> range <A>..<B> failed at
  <time>: <why>`, and is tried again only with the next range taken, which holds B: a new tip that is due, or the same
  tip once a day has passed since the time noted. There is no other try of a failure in this stage: a turn that a stop
  or a spent quota ended is not resumed by its id but begun again, and resuming is a stage of its own, after this one. A
  spent quota says nothing of the commits, so it is said by the run, noted nowhere and written as no finding, and its
  range stays due as it was. It ends the run's reviews by that reviewer, as each turn would be spent too, and the next
  run tries again; a line of one that an earlier version noted on B delays nothing. What is wrong with the machine for
  every range (no program, no prompt, no sandbox) is refused and noted nowhere; any other error once a range is begun is
  that range's failure, noted in general words and told in full in its finding, as a range with no note would be the one
  due longest at each run and hold back every other.
- **The machine's file.** The key `plans` becomes `reviewer`, as it reviews plans and ranges, and in it the reviewer's
  own name is `name` and the prompt of plans `plan-prompt`, beside which ranges take a `range-prompt` of their own, as
  the machine's words for a plan ask what a plan misses; the version that reads it refuses `plans` and names the change,
  and dotfiles changes the file of the Linux machine that reviews with that version. Since 0.39.0 the
  key is `reviewers`, a list in whose order they review, as a second agent joined: each has its own notes, ranges,
  findings and lock, one's spent quota or failure leaves the others their turn, and a plan is released by the first
  finished review of any, as the gate has read the notes all along; the others' points are told as they come. A spent
  quota or a failure is noted on a plan once each reviewer has answered, as "What its own plan has to answer" says.
  Each entry's `at-once` is how many of its reviews a run of the timer has under way at the most.
  The key `memory` is the most that all reviews of the machine take together, by a slice that each sandbox stands in.
  The key `shown` lists the paths of the machine's own tools that a review's sandbox shows.
- **A sign-in that is renewed in use** (Claude's, whose renewal gives a new token to renew by) is not copied, as a copy
  renewed in a sandbox may end the machine's own. Such a reviewer's key `environment` gives variables, each by the name
  of the one it is read from: the value, a token that is not renewed, comes from the environment the command is started
  with, by the program that keeps the machine's keys, and stands in no file of the machine's. An output, a point or a
  proof that holds such a value is a failure of which nothing is kept: that keeps a mistake from the findings, and no
  reviewer that means to send its token away.
- **Its tests.** As R1's: a fake reviewer in a real sandbox in MachineTests (the copy, its left-out paths, the found
  files, the findings written and closed, the note), the rest without one: where a range begins, when it is taken,
  which copy, the front matter, the closing of a failed one. A name of a private repository stands in none of them.

#### The sandbox of a review

Since 0.39.0 a review on Linux runs in a unit of the user's systemd (`systemd-run --user`) on the machine itself and in no
container: `ReviewSandbox` in Sources/OneGate/ReviewSandbox.swift says each property. It took the place of the image the
reviews had and of the second stage planned here, a build in each repository's own image, as one thing does both: the
machine that reviews has the tools every repository is gated with, so no image is built, held under a lock, made anew
after some days or missing what an agent's program needs, and a sandbox starts in a fifth of a second.

- **What it is given.** Its root is empty and read-only, and what stands in it is named: the system's programs and
  libraries (`/usr`), the few files of `/etc` a program starts with, the paths of `shown`, the reviewer's program, the
  copy, `found/`, a home and a `/tmp` of its own. So nothing of the machine is there because a list forgot to hide it.
  The home stands at the home folder's own path, as the machine's tools look for their own there. It has no process of
  another session (`PrivatePIDs`), no socket of docker, of systemd or of an ssh agent, no setuid program's rights, and
  limits of memory and of processor weight.
- **Its network is its own**, by `pasta` (Debian's `passt`), which opens the internet and no port the machine listens on
  at its loopback address, a production's among them. A port that listens at every address of the machine is reached by
  another of its addresses, as from docker's own network and from any machine beside it. A unit of the user's systemd
  has no wall of its own for that: `IPAddressDeny` has no effect without root, as tried.
- **A range's reviewer builds and runs tests** there, so that a point is proved by a run and not by reading alone. The
  range's copy is writable, as a build writes beside its sources; OneGate runs no git in it afterwards and reads
  `found/` alone, as the reviewer may have written a config or a hook there. A repository of a `one-gate.json` has one
  way to run a test, `one-gate test --step <part>/<step> --filter <text>`, which runs in both forms of copy with no
  origin and no gh. A public package is fetched in the sandbox. A test that needs docker, a key or a service of the
  machine fails there, and the prompt says that this is no fault of the range. A plan's tree stays read-only, as nothing
  of a plan is built.
- **What a finding says.** The prompt asks each point for the command it ran and the end of its output, or that it ran
  none and why. A proof that is a test stands in the point's folder.
- **What a killed run leaves**, a unit that runs on and a folder, is named by the number of its program, and stopped and
  deleted by the next review once no program has that number.
- **On macOS** it is `sandbox-exec` with a profile that `ReviewSeatbelt` writes, on the machine itself and in no virtual
  machine. It hides by path and mounts nothing, so the folders of a review stand where they are. The home but for `shown`, the
  other volumes and the other reviews are hidden, and nothing is written but the review's own folders, those by which gates
  wait for each other, and the system's of temporary files, which it shares with the user's other programs, as it does the
  network and the list of processes. Nothing bounds its memory or its weight on the processors. A repository that closes hosts
  to its reviews is refused there (`whyMacOSClosesNoHost`).
- **On a machine that starts none** (a Linux with no user manager, or an older systemd; macOS inside another sandbox) a
  review is refused with what is wanted, before any begins.

commit-review is gone from the machines, as no repository is left whose pinned OneGate names its command in a refusal.

#### What is decided

- **One review is one session of the reviewing agent.** A range of commits is given to one session on each system that
  has files of it to judge; what is kept is a line: the repository, the range, the system, the session's id and whether
  it ended. One that a stop or a spent quota ended is
  resumed by its id. The agent divides a large range itself, so nothing shows that it read each file; a whole repository
  is read only when someone asks, and no commit waits for that.
- **It runs in a sandbox**, as "The sandbox of a review" says: a build a reviewer starts reaches no daemon the
  machine runs (Gradle's and Kotlin's, which a reviewer's Gradle build reached through commit-review's wall).
- **It is apart from the gate:** a schedule of its own, and a model's failure or finding fails no gate. The one thing a
  gate asks of it stays the review of a plan before the work the plan describes.
- **What is one user's stays with the user:** the reviewers' commands to start and to resume, the prompts, the names of
  keys, and the program that tells a session are read from a file of the machine. This repository names none.
- **Linux reviews the Linux part of a repository, and macOS the macOS part**, as a reviewer builds and runs the tests
  that check its points, and Linux cannot build what macOS alone builds: the apps of repositories whose servers run on
  Linux are reviewed today by reading alone. Whose a file is, `one-gate.json` says: macOS's where steps of macOS alone
  read it, and Linux's in every other case, which are a step of Linux that reads it, steps of both, and none. So a
  repository with no `one-gate.json` is Linux's whole, and a plan, which no step reads, is too. A range, or a whole
  repository that someone asked for, with files of both is two reviews, one on each system: each is given the whole
  tree and the whole difference to read, is told which files are its own to judge, and is a session and a kept line of
  its own.
- On macOS a review runs in the system's own sandbox and in no virtual machine, which was planned here first: an image
  with Xcode and the simulators to make anew for each Xcode, and its start for each turn, are saved by walls that are
  weaker than Linux's, as "The sandbox of a review" says.

Tried on 2026-12-20 with one of the two reviewing agents: a first turn in a container, the container deleted, a file
changed, and a new container of the same image and the same folder for the session, which resumed by the id, knew what
it had been told and read the file as it was now. With an empty folder the id is not found, so the folder is the
session. What that asks of the design:

- The repository stands at the same path in each container of a review, as a session is kept by the path it ran in.
- The sign-in is a copy, made before a turn and deleted after it: an agent writes its own anew by a rename, which a
  mounted file refuses. What an agent looks for in a container is not all that it looks for outside one, so each agent
  is signed in there once, by a command of its own, before a schedule starts it.
- The reviewer's home is a folder in the container with an account of its own in `/etc/passwd`. One of the agents looks
  there for another file beside its sign-in than it does outside a container, and without it asks for a login.
- Three reviews of one change ran side by side so, each of one part of it (its tests, its documents, its sources), with
  the tree before, the tree after and the difference mounted read-only and nothing built: 10 to 13 minutes each, some 30
  findings of which all but a few held, among them faults that no test and no comparison had met.
- A review stopped by a signal takes what it had started with it, as its container is deleted. One resumed outside a
  container, after its agent was killed, ran beside the check that the first had left running.

What its own plan has to answer, found by a review of this one:

- The copy of a sign-in that an agent renewed is lost with the sandbox. Whether the renewal ends the older one is the
  provider's: where it does, the reviewer is given a token by its `environment` and no copy.
- `refuseWorkOnPlansNotReviewed` reads a note on the very commit that added a plan, of one finished plan review, or of a
  quota spent. So such a commit is reviewed alone beside its range, and its note is written as today. The gate does not
  know how many reviewers there are, and takes a quota spent for an answer where no other note says otherwise. So one
  program writes the notes of all of them, from what it knows of each: a review that ended is noted at once, and the
  others once none is still to answer, each as it stands then, a quota spent or a failure. One that waits for its quota
  until it is given up is a quota spent. A commit that also holds code, or a merge, is no such commit. The notes' ref
  stays `refs/notes/commit-review/`, as the notes of the standing plans are there; the command a refusal names is
  `one-gate review plan <commit>`.
- All that a review may write is in one folder of its own on the machine: the copy of a range, the agent's home and
  session, the caches, what it found, `/tmp`. The folder is deleted once its review has ended. One review of a
  repository by a reviewer runs at a time, under a lock of the two whose file stays.
- The agent reads the range's commits, and a file that holds a secret may stand in any of them, so a clone with that
  file taken out of the checkout still gives it. Where the range is a line of commits on from its first one's parent, as
  most are, and no tree of it or of that parent holds such a file, the copy is a shallow clone cut at that parent, with
  no remote, and every commit keeps its id. Any other range (a merge of what left main before it, a branch written anew,
  a secret) is given with no history, as a clone cut at several commits answers `A..B` with more than the range holds:
  the copy is a repository of one commit, of the last tree without those files, and beside it stand the whole difference
  and a file for each commit, numbered in their order, with its id, its parents, its message and its difference from its
  first parent. The agent is told of every path left out. A file is a secret's by its path, but for one whose every blob
  in the range begins as git-crypt's do: it stays as it is stored, its filter turned off.
- Which steps read a file is the question `one-gate test` asks of a change, and is answered by the same code, by the
  folders a step's `reads` name, but for three things. A step of `"reads-its-sources"` counts for the folder of its
  package, and where that is the repository's root for its `Package.swift`, `Sources` and `Tests` alone, as `"."` would
  hold every file: the folders of its targets are known only on a system that runs the step, and by running the commit's
  `Package.swift`. So Linux divides the files alone, from `one-gate.json`, and asks the Mac nothing. What that misses
  goes to Linux, to be read and not built, and the review says so: the targets of macOS alone in a package that Linux
  tests too, and a package beside it that only a macOS package depends on. A file the range deleted is looked for in the
  `one-gate.json` the range began from, read with the files of that commit, as a commit that deletes the last file of a
  `reads` takes its entry out too; every other file in that of the range's last commit. And `one-gate.json` itself,
  which each step reads, is Linux's in a repository of both systems.
- A `one-gate.json` of the range's last commit that the installed version refuses divides nothing: the range is Linux's
  whole, and what it found says so and why. Where the range began from none that can be read (a repository that moved in
  it, one of an older version, a branch with no commit before it), or a merge brought the deletion, a deleted file is
  looked for in the last commit's, and the rest of the range is divided as ever.
- A range is divided when it is reviewed, by the `one-gate.json` of its own last commit, so its line keeps no list of
  files. Each system has ranges of its own, which need not be the other's: one that waits for the Mac grows with what lands
  meanwhile, and its files are those of macOS as of its end.
- A range of a repository of macOS alone is never divided, and is macOS's whole, documents and plans with the rest: a
  file no step reads (its documents, a file only a check or a step of `"always-runs"` holds) would go to Linux by the
  rule above, which builds nothing of that repository, and one commit would have two reviews.
- A quota is an account's, whichever machine spends it, so the lock that lets one turn run at a time and the time a
  spent quota comes back are kept by account, not by reviewer. One machine starts the reviews of both systems and keeps
  their lines, and the state stands in one place. While the Mac does not answer, the macOS part waits, as one whose
  quota is spent does, and the Linux part does not wait for it.
- A connection that drops leaves the turn on the Mac running. So the turn is a program there that does not depend on the
  connection, and it writes the session's id as soon as there is one, and how it ended, to a file of its review on the
  Mac. The line on Linux stands as under way there until that file was read or the Mac answers that the program is gone,
  and the account's lock is not free until then: the next look asks for that turn and starts no other. What a
  killed program leaves, its review's folder, is deleted by the next review on the Mac, as on Linux.
- The sign-in of an account whose renewal ends the older one cannot be on both machines. Such a reviewer has an account
  for each, or reviews on one system alone, and then no line of the other system is made for it. What a
  system for which no reviewer is left has to review waits, and each look says so and what would have it reviewed: a line of
  Linux's for files that it could not build would hide that nobody did.
- What a repository's tests need beside Xcode (xcodegen, node, packages read with a key) is named by no file of the
  repository for macOS, as `one-gate.Dockerfile` does for Linux: a review has what `shown` of the Mac's file lists.
  And a review that runs takes memory and processors from a gate on the Mac, so each has to see the other, as `one-gate
  running` tells of gates alone.
- What a full run's image asks for by its labels (`boots`, `devices`, `reads`), a review's sandbox has not, and the
  review says which tests it could not run.

Untried: the same with the other agent, a session that a spent quota ended, and a resumed session on macOS.
An agent that cannot resume in a sandbox begins its review again.

## What gets worse, and is accepted

- A range's review that builds runs the build scripts and the tests of the repository and of every package it depends
  on, as the user the reviewer runs as, with the reviewer's sign-in in the same sandbox and the network open. A package
  gone bad could send that sign-in away: it cannot be kept from what the reviewer starts, which runs as the same user.
- Nothing but the disk limits what a review writes in its folder, for as long as its turn is bound.
- A mistake in `one-gate.json` is refused by OneGate's reader and not by the Swift compiler, so each refusal must be as
  exact as a compiler's. That is why stage 1 compares whole messages.
- A new rule holds every repository from the day of an upgrade, so its findings are mended in all of them before the
  tag.
- A repository's old commit is gated by today's rules, so an old tree that passed may be refused when run again. A pass
  recorded on origin stands, as `one-gate passed` reads the note and runs nothing.
