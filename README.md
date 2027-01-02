# OneGate

Agents write this project entirely, and it is fully optimized for agent vibe coding and debugging.

`one-gate` is one program that runs the gate of every repository. A repository says what its gate is in `one-gate.json`,
at its root, and holds no code for it. A gate is a list of parts, and a part runs its checks (build, rule checks) first
and its test steps after them. A check that fails ends the gate where it is, as its writer mends it in seconds, but for
the `"refuse-lines"` that stand one after another, which run side by side and all to their end; every test step runs to
its end, so one run shows every failure, and the gate's last line names each step that failed. Each check and test step
says how many seconds it took, and a part that passed names them in its last line. A part of which nothing is concerned
by a change is skipped in one line, where each of its checks names in `"reads"` the files it looks at, as each step does
("The two runs", below).

```json
{
  "systems": ["linux"],
  "parts": [
    {
      "part": "server",
      "checks": [
        {
          "check": "build",
          "run": ["swift", "build", "--build-tests"],
          "in": "server",
          "reads": ["server"],
          "fix": "mend what the compiler says above"
        }
      ],
      "steps": [
        {
          "step": "unit",
          "swift-test": { "package": "server", "targets": ["ServerTests"] },
          "stops-when-silent": 120,
          "reads": ["server"]
        }
      ]
    }
  ]
}
```

One version of OneGate is on a machine, for every repository there, and no repository pins one. Every repository is held
to one standard, OneGate's (below), and keeps no configuration of its own.

### The subcommands

`one-gate --help` or `one-gate help` prints each way each one is called, and `one-gate <subcommand> --help` or `one-gate help
<subcommand>` the ways of that one; `subcommands` in Sources/OneGate/Commands.swift is the list. One that goes by the description runs from the
checkout's root, whatever folder of it it is called in. Whichever it is, `one-gate` first clears, for itself and all it
starts, git's variables by which git would answer of something else than the folder's repository as it is, some of which a
git hook has (`gitVariablesThatChangeItsAnswers` in Sources/OneGateSteps/Repository.swift), and raises the files it may
hold open at once from the soft limit to the hard one, which all it starts inherits (`raiseOpenFiles` in
Sources/OneGateSteps/OpenFiles.swift), and says so only where the system does not let it. Each run of one but `version` has
a temporary folder of its own, which all it starts is given and which goes with the run ("The temporary folder of a run",
below).

- `one-gate test` and `one-gate test --all` run the gate; "The two runs" below says what each runs. First a private
  repository is refused the workflow "Where the full gate runs" gives a public one. Then every repository, a private one
  too, is refused a key that gives access to a service in what a push would publish, and a file that git-crypt was to
  encrypt and did not: `refuseKeysAndPlaintext` in Sources/OneGate/PrivateNames.swift says what it reads, what it passes
  over and where it looks for none, and `kindsOfKeys` in Sources/OneGateSteps/KeysOfServices.swift is each kind of key
  with its form. And while a plan stands in `plans/`, a change outside it waits until the commit that added the plan has
  a finished plan review noted on origin by `one-gate review plan`, or the newest review of each reviewer failed for its
  spent quota, where origin's notes could be fetched, which the run says: `refuseWorkOnPlansNotReviewed` in
  Sources/OneGate/Plans.swift says what counts and what it fetches. And every repository is refused a commit a push
  would publish whose message does not end with the trailers `trailersOfACommit` in Sources/OneGate/Trailers.swift as
  git reads them, or says in one what plainly stands in place of an answer (`Gate: TODO`, `Untested: to be written`):
  `refuseMessagesWithoutTheirTrailers` there says the form, `isAPlaceholder` what is none, `namesOnlyARunToCome`
  which `Gate:` is refused for naming only a run still to come, `tellsAnEnd` what tells how a run ended,
  `flagOfAPartOfTheTests` which flags make a run one of a part of the tests, `skipsTests` where `--skip` is such a flag,
  beside which `Untested: none` is refused, `namesAWholeRunThatEnded` which whole run named with it lets that stand,
  `namesARunToComeAndNoWholeRunThatEnded` when `Untested: none` is refused beside a `Gate:`, whatever it begins with, that
  names a run still to come and no whole run that ended, `runsToCome` by which words it names one,
  `tellsThatTheWholeGateEnded` where the whole gate, called so and not named by its command, is told to have ended,
  which lets `none` stand beside a run still to come, and `oneGatesCommandAlone` which for naming OneGate's own command
  alone. A `Gate:` tells the end of a run, so the run comes before the commit, on the files it is then made of:
  `one-gate test` reads them as they lie, committed or not, and keeps its passes by the files, so the commit made of
  them needs no second run. Of several commits made before one whole run, each tells what ran for it alone, or
  `Gate: none`, and names under `Untested:` the run still to come; the last is made after `one-gate test` has passed on
  its files, and tells that. So no commit is reworded for a run that came after it; a merge is made so too, by `git merge
  --no-commit`, the run, and `git commit`. What asks GitHub and origin with the machine's keys (the
  workflow, the names and the plans), the keys in what a push would publish and
  the messages of the commits are looked at by the gate that starts a container before it does, and the one inside says
  so. A whole run of a gate that names Linux is then refused where `one-gate.Dockerfile` is missing, on macOS too. After
  these looks, which `one-gate look-before-test` makes alone (below), the repository is held to the standard.
- `one-gate look-before-test [--all]` makes the looks above alone, in the checkout as it stands, before a run is sent to
  wait for its turn on another machine: what `one-gate test`, or `one-gate test --all`, refuses there it refuses here with
  the same words and exit status, and it ends with 0 where that run would go on to the standard. `madeWithNoTool` in
  Sources/OneGate/LookBeforeTheParts.swift says which looks they are. It runs on whatever system it is called on, though
  `"systems"` names another alone. It holds neither the checkout nor the gate's `"lock"`, waits for no memory, runs no
  step and records no pass, so it may run beside a gate of the same checkout. It is no gate, which its last line says.
- `one-gate test <part>...`, `one-gate test --step <part>/<step> [--filter <text>]` and `one-gate test --check
  <part>/<check>` run some of it by hand, for work under way: each step runs whatever passed, on this machine and in no
  container, and no pass is recorded; the standard is not looked at, which `one-gate standard` does, and the other parts
  that run on this system are left out with their checks. The first lines say both, and the last line of a pass again.
  A run by hand installs what a plain run installs, before the first check or step: "The standard", below, says of which
  `package-lock.json`s.
  - `--step` runs the checks of the step's part first, and the steps that it needs. With `--filter` a `"swift-test"` or an
    `"xcodebuild-test"` runs those of its tests alone whose names, as the build's list has them, hold the text. A text that
    no name holds is refused, and so is one that a test holds which the scheme or its test plan switched off, before any
    test runs.
  - `--check` runs one check alone, as the writer of a `"refuse-lines"` does with a fault planted for it. The checks that
    stand before it in its part do not run, and are named beside the parts left out, as one of them may build what it takes.
    `test-list` is such a check too (below), and one of a `"swift-test"` lists the tests first, as in its part's run. No
    word runs all the checks of a part, as some build and test: that is a run of the part.
- `one-gate test --all --note --unattended` is a run of the whole gate that another program sent to this machine and nobody
  watches, and `one-gate due --each <folder of clones>` says which runs are due ("A whole gate sent to a machine", below).
- `one-gate passed [<commit>]` (HEAD unless given) asks whether the whole gate has passed for a commit, on every system
  `"systems"` names: it says each system's pass and refuses when one is missing, naming it, so a release or a library's
  tag asks it. Of a system whose gate failed on the commit it says that, and what failed, by the note of GitHub's run or
  of `--unattended`. It reads what `one-gate test --all --note` wrote on each system: a git note on the commit, the record's
  line, in a ref of that system's own (`refs/notes/gate/linux`), pushed to origin. `--note` takes files that are
  committed, and a pass recorded before is noted by it with no step run again; on Linux, where `one-gate.Dockerfile`
  fixes no Swift ("How a run ends, and what it records", below), it builds the image first to ask its Swift: where that is
  the Swift that passed no step runs again, and where it is another every step does. A run without `--note` whose pass
  has no note ends with a line that says so. `one-gate passed` also refuses what each system left to the other. It speaks
  of the commit alone: a release that builds the checkout's files as they lie asks `git status --porcelain` itself, or
  `one-gate passed --here`, which answers for the files as they are, by this machine's record, and says where the
  container's image may have another Swift by now than the one that passed.
- `one-gate shipped <folder>` copies into the folder the files a passed `one-gate test --all` of the tree of HEAD's
  commit built and tested on this machine, for a deploy that builds nothing again ("What ships", below).
- `one-gate times` says how long the last runs of `one-gate test --all` took, for each system and kind of machine
  (`GitHub's, 4 cores`): each run, the newest one's steps beside the middle of what they took before, and its slowest
  tests, as many as `slowestKept` in Sources/OneGateSteps/RunTimer.swift, by the lines Swift Testing and XCTest end a test with.
  A run says how many tests its steps ran, the skipped among them, and a step of the newest one how many it ran beside how
  many that step ran the last time it passed before, in whichever run, where a runner of tests (`"swift-test"`,
  `"gradle-test"`, `"node-test"`, `"xcodebuild-test"`) counted them once they ended; a step that failed before that, and
  the times a OneGate kept before the counts, say none.
  A step's time is that of its work: what it waited for its turn at what the machine has one of (a simulator, the
  screen, a lock of OneGate's) stands beside it, here as in the step's own line. The times that a OneGate kept before it
  told the two apart may hold such a wait: they are left out of the middle, which the lines then say, and where the newest
  run is one of them, each of its steps says so. A step of `"xcodebuild-test"` has its
  slowest suites too where its run passed, as many, by the record Xcode leaves, and how many are left out.
  Every such run that ran a step, but one whose steps are traced, keeps its times in the clone, whether it passed or failed, and `--note` adds them to
  its commit on origin (`refs/notes/gate-times/linux`), which changes nothing of how the run ended. One that a signal or
  its bound ended keeps none: each step's seconds are in what it printed. Tests run side by side, so a test's time holds
  what it waited for the others; and one GitHub machine may be twice as fast as the next, so a trend of several runs is
  worth a look where a single one is not. No run fails for its times.
- `one-gate reads`, on Linux, tells a step, and a check with `"reads"`, whose `reads` list too few ("The two runs",
  below), by a run of the whole gate under `strace`. `--note` notes the look on HEAD's commit, on origin's
  `refs/notes/gate-reads`, by which `one-gate due` knows when the next is due.
- `one-gate gradle <folder> <Gradle's words>` runs a Gradle task as a gate runs it: the folder's `gradlew` with
  OneGate's init script first, so a run by hand holds what `one-gate test` holds; `./gradlew` alone builds without it.
  Its output is the command's, and it ends with Gradle's status.
- `one-gate simulator "iPhone 17 Pro" newest -- make -C ios test SIM={udid}` gives a simulator of its own ("Simulators",
  below) to a program that is no step (a script, npm, a run by hand): `{udid}` in its words is the simulator's id, and
  words with none are refused, as is a program that does not run, before one is made. The program starts in the
  repository's root, with no input, for `programTimeBound` in the library ProcessRunner at most. Its output is the
  command's, OneGate's lines go to the errors, and the command ends with its status, or 128 and the number of the signal
  that ended it. What it prints goes into files that are passed on as they grow, so it writes to no terminal, and it is
  given `NSUnbufferedIO=YES`, by which xcodebuild writes each line as it has it. One that prints nothing for
  `secondsOfSilenceOnASimulator` in Sources/OneGateSteps/SilentProgram.swift is ended as hung, with the stacks of the
  apps in its simulator, and the command is refused.
- `one-gate format`, in a repository that has not moved from `onegate`, moves it first ("Install `one-gate`", below). It
  lays out `one-gate.json` and the Swift, the Kotlin, the TypeScript, the JavaScript, the CSS, the Python and the shell
  the standard checks, as the standard has them. Beyond the layout it writes one thing: a Swift
  `precondition(count > 0, "…")` or `preconditionFailure("…")` that is a statement of its own and has a message as the
  `guard … else { fatalError("…") }` or `fatalError("…")` that the rule `stop-says-why` wants, message and comments
  kept; one with no message, or inside an expression, it leaves to `one-gate test`'s refusal. It names each stop it
  wrote, with the line it then stands on and its message, as such a message often says what holds, where a crash is to
  print what was found broken: it judges none, and asks for each to be read. No formatter writes in the repository: each
  is given copies, or prints what it makes of a file, and OneGate writes a file only where that changed it and it still
  holds what was read, whole or not at all, as a new file put in its place (`writeWhole` in
  Sources/OneGate/FilesWritten.swift says what that changes of it). One saved or taken away meanwhile is left so and
  refused. One language's refusal leaves the others laid out. Once a language is laid out, the linters of its layout look
  at it as the standard has them do, and what they report that no formatter mends (a rule of swift-format's or of ruff's,
  a finding of shellcheck's) is said with its place and rule, for you to mend by hand: the run then ends with 1, and what
  it wrote stays written. Where a language's layout is refused, its linters are not asked, and the run says so. It looks
  at nothing else of the standard, which its last line says, with the command that does. A run
  says at its end, before what it refuses, which files changed during it, by the layout or by another's save. Where a manifest is among them, or the move wrote one, it
  then says which `Package.resolved` is stale for that, as SwiftPM goes by one only while it is of the manifest beside
  it, and which was stale before, each with the command that mends it. It runs none of them, as SwiftPM may ask the
  packages' addresses then. One that is killed may leave its new file beside a file, under
  a name that begins as `beginningOfANewFile` there says: the next `one-gate format` removes and names each that git does
  not hold and that stands in a folder with a file git lists, unless another run goes on in the clone or the system gives
  no lock on the clone's folder, by which it would tell, and says so; `one-gate test` refuses one that git lists. `one-gate standard` holds the files to the
  standard as `one-gate test` does first, for a mend's next look in seconds, and runs no step. Its checks run side by
  side, with no more programs at once than Sources/OneGate/ProgramsAtOnce.swift allows, those that share something one
  after another, and what they say stands in one order each time; each that took longer than `checkToldOver` in
  Sources/OneGate/Standard.swift is said with its time, once all have ended. Each file that changed, was deleted or was
  added while it ran, or while `one-gate test` did, is named at the end, as what was said is then of no one tree;
  nothing is refused for it. Where git cannot be trusted with the files, from the start or since, the run says that they
  were not compared, and git's reason. `one-gate test --all` names them where every step passed, as it says that the
  pass is recorded for no tree; a run of it that failed names none. `one-gate standard --each <folder of clones>` holds
  the tip of origin's main of each clone there, and of each that a `--repository <folder>` names, to the version that
  runs it, in a copy, a private repository to having no workflow and a public one to having one, so that what an upgrade
  refuses of the files is met before it is installed. A folder whose name begins with a dot is looked at where a
  `--repository` names it alone. `one-gate standard --coming` holds the files to the standard and then to the rules that
  are coming, those a later version is to refuse by (`stage` in Sources/OneGate/SwiftRules.swift and in
  Sources/OneGate/SchemesOfTests.swift), and ends with 1 while
  either finds something. It looks at the files for them each time, as the pass recorded for a tree is the standard's
  without them. Its last line says how many places are left, or that none is; where no rule is coming it says that, and
  ends as `one-gate standard` does. `one-gate standard --coming --each <folder of clones>` does so for the main of each
  clone.
- `one-gate systems` prints the systems the gate runs on, `one-gate version` or `one-gate --version` the program's own version.
- `one-gate running` prints a line for each gate that runs on this machine, its process's number and its words, for a
  program that waits for them, those of `onegate` ("Install `one-gate`", below) among them. A run of every step on Linux
  has a second one, of the gate in its container; one that is `--unattended` is the run it starts.
- `one-gate trailers <commit>…` refuses each commit given whose message does not end with its trailers, for a hook
  before each push, in a bare repository too: `one-gate test` reads those alone that no branch of origin holds.
  What it refuses of a message is what `one-gate test` does (above).
- `one-gate private-names` reads a commit, all the commits of a push or a text for keys that give access to a service,
  and a commit for files that git-crypt was to encrypt and did not, or prints the text with each key written as other
  words ("A commit, or a text to publish", below). It looks for no private repository's name, though it is called so.
- `one-gate review findings` lists every open finding of the models' reviews of the checkout's repository, filed by the
  last part of its origin's address: the points, the newest first, then the reviews that failed.
  `one-gate review findings --newest <n>`, for a session's start, lists the newest n of both by the time each was
  raised, in that same order; its first line says how many are open and how many of them it shows, and its last, which
  begins as no finding's does, how many it does not. A point of which every file named lies in a path that
  `"not-reviewed"` of `one-gate.json` names at origin's default branch is no session's to handle: the list leaves it out
  and says how many those are, and `one-gate review findings --not-reviewed` lists them. One that names a file outside
  too, or none that is there, stays in the list (`FilesOfATree` in Sources/OneGate/FilesNamed.swift says how a point's words are read).
  `one-gate review findings --not-taken-up` lists the findings closed so (below). The open findings of branches that were
  reviewed before they landed stand after all those, under words of their own, each line begun `- of the branch <branch>: `:
  the first line does not count them, and `--newest <n>` shows the newest n of them too. Origin is asked which of the branches
  it still has: beside a finding whose branch is gone stands whether the default branch holds what was reviewed.
- `one-gate review raise <library> "<title>" < <file>`, in the checkout of a project that uses another repository, tells that one
  what was lacking, where it was worked around, an error that named no fix, or a surprise. The library is named as its
  findings are filed, by the last part of its origin's address, and the file holds the parts of `PartOfARaisedText` in
  Sources/OneGate/TextOfAPoint.swift in their order, each begun by its word. The point is an open finding of the library, of
  the kind `feedback`; the program writes beside the text which project raised it, at which commit, when and on which machine.
  The places it names are looked up at HEAD. A key in the title or the text is refused and not masked, as who writes it can
  take it out; no program can tell whether a text holds a customer's data or a fact of an account, so its writer sees to that.
  While the library has open points of its users nothing is written at first: they are shown, with the two commands that go on,
  `--same-as <id>`, which adds this project with its own text to that point, and `--after <id>`, the last one shown, which raises a new one and is refused
  where another came since. A repository of which the findings hold nothing yet is given with
  `--new-repository <address>`, which its origin is asked by. No refusal and no answer shows a password of an address.
  git asks such an address, and a library's address in an answer, by file, http, https, ssh and git alone, so that none
  starts another program (`askingNobody` in Sources/OneGate/Raise.swift).
  The library's list has the points of its users before all others, counted apart, and `--newest <n>` leaves out none of them.
- An answer comes to each project that raised a point in the commit that closes it: an open finding of the kind `answer` in that project's own
  list, before the points of its reviews, with the outcome, the commit or the reason, and the project's own places. The work
  it tells of is that project's, which closes it by the same three words: `mended <commit>`, the commit that took the
  workaround away, `no-fault "<why>"`, nothing was to be taken away, or `not-taken-up "<why>"`, the workaround stays. A point
  that is closed anew as another outcome has its answers written anew, open again, each keeping what its project closed it with
  before, but for one of a point that was raised again, which stays closed, as the point goes on as the new one. A project that finds an answer wrong
  raises the point again by `one-gate review raise <library> "<title>" --again <id of the old point> < <file>`: the new point
  names the old one and what was answered to it, and the same commit closes the answer. A point is raised again once.
  An answer with a commit is work once a version holds it. While the list is made the library's origin is asked for the lowest
  tag of the form 1.2.3 or v1.2.3 that does, by a clone with no files in `~/.cache/one-gate/libraries`, one folder for each
  address, and the version is
  written into the answer. One that is in no version yet is counted and not listed, and one of a library with no
  such tag is listed at once with its commit. `boundOfALookForVersions` in Sources/OneGate/VersionsOfLibraries.swift
  is how long the list waits for all origins together: of the answers that are left then, it says how many they are. The
  writing of the versions is inside that time too: what is not written by then the next list looks for again, which is said.
- `one-gate review findings --raised` lists every point that the checkout's project ever raised, by library: open, or as it was
  closed, with the commit and the version, or with the reason, also where the project closed the answer before a version
  came. Its look for versions may take as long as `networkBound` in
  Sources/OneGate/Record.swift says, as that of a large library's first clone does.
- `one-gate review close <id> [<id>…] mended <commit>`, the commit of the checkout that mends them, on a branch of origin,
  `one-gate review close <id> [<id>…] no-fault "<why>"`, or `one-gate review close <id> [<id>…] not-taken-up "<why>"`
  closes the findings of those ids in one commit, pushed: the first two say whether they held, and the last that nobody
  weighed them, as points of a part that stands still. Where one of the ids cannot be closed none is, and the refusal
  names each such id. One that was closed may be closed anew as another outcome, which puts a wrong closing right: its
  header has the last outcome, and its text keeps each closing with its time. The findings are a private repository,
  which the machine's file `~/.config/one-gate/review.json` names by its key `findings`, the repository's git address,
  and OneGate keeps its own clone of them in `~/.cache/one-gate/findings`, made origin's main again by each command.
  Where another machine's push came first, what is to be written is worked out anew by what then stands and pushed again,
  after a pause, for as long as `boundOfAClosingsPushes` says, and the findings and notes of a review for as long as
  `boundOfAReviewsPushes` (both in Sources/OneGate/TriesOfAPush.swift); the first try that was lost is said, then one a
  minute, then how it ended. A push that git ended as failed and that origin holds all the same is done, and not made
  again; a push that origin refuses for another reason closes nothing, and is refused with git's words.
- The reviewers of the machine's file, its list `reviewers`, share the work: each plan, each range of commits and each part
  of a path that is read whole is reviewed by one of them. A review goes to the first entry of the file that can have it:
  the one that has a free place, whose quota is not spent, that needs no host which the repository closes to its reviews
  (`needs-hosts`, below), and that did not fail this very review before, within a day of a
  range or a part. So of a file with two entries the first has every review while it has a place free, and the second those
  that are due while the first's places are taken, its quota is spent, or it failed them; two entries the other way round
  share the other way round. What is reviewed is read of the notes of every reviewer on origin, each ref under
  `refs/notes/commit-review/`, one that no file names any more too, and never of the file: machines whose files differ
  agree by origin alone, and a reviewer that is new, or that is taken away, changes nothing of what is still to be read.
  - The next range begins after the last ranges that count, whoever reviewed them. A finished range counts once every commit
    that it begins after counts, and first of all count the start lines before which no other start stands (`CountedCommits`
    in Sources/OneGate/RangeReview.swift). So a start that is noted later, and a range behind commits that nobody read, hide
    nothing: what lies between is in the next range, and such a range counts once that one is finished. A run says each range
    that does not count yet, and why, and in one line how many commits of start lines and finished ranges the default branch does
    not reach, as those of a branch that never landed as it was reviewed.
  - An entry may have `"never-reviews-commits-written-by"`, a list of words, for a reviewer that is not to review what some
    writers wrote, as its own model's commits. Who wrote a commit is read of the `Co-Authored-By:` lines in the last paragraph
    of its message, each a writer of it: the entry is kept from the commit where the name in one of them begins with one of
    the words, as a whole word and in whatever case, so `["agy", "Gemini"]` is kept from `Co-Authored-By: agy (<model>)` and
    from `Co-Authored-By: Gemini <model>`. A commit with no such line may be reviewed by every entry.
  - An entry may have `"stands-by-for-commits-no-other-entry-may-review": true`, for a reviewer that is dear: it is given
    only what each entry without that key is kept from by its own words, never what one of them may review, though that one
    has no place free, no quota left or failed it. At least one entry has to be without the key. It notes no start of a
    repository, and has a part of a path only of a baseline that is noted for it by its name, as the words of the first key say
    nothing of parts: a part is of files, whoever wrote them.
  - Neither key cuts a plan or a branch, which is reviewed whole by the first entry that may have each of its commits. A
    range ends before the first commit that its reviewer may not have, and is due at once then; what follows is the next
    range, of the first entry that may have that. A merge is reviewed with the commits it merges, by one that may have
    them all (`next(for:)` in Sources/OneGate/RangeReview.swift). A finished range counts for all, whoever made it.
  - What no entry may have is given to nobody: `one-gate review waiting` says it as what holds the ranges of that
    repository up, with the first such commit, why each entry may not have it and what to write into the machine's file, and
    no run fails by it. The ranges of a repository are read in order, so its later ones wait behind that commit; its plans
    and parts and every other repository are reviewed on. A review asked for by `--reviewer`, or by `one-gate review one`,
    that the named entry may not have is refused before anything is begun, with the command that has another make it: one
    that reviews on this machine is named before one whose reviews are given to a command (`NotItsToReview` in
    Sources/OneGate/WritersOfCommits.swift), and where there is none but such a one, `one-gate review one` names it with the
    machine where it reviews, as on this one it would give the review on for ever.
  - Of a range or a branch both keys are weighed among the entries that can have a review made on its system ("The review of
    each system", below): an entry that stands by has what of macOS no other entry may review that has reviews made there,
    and the command that has another make a review names none that cannot have it made on that system.
  - Of the ranges and parts of one repository there is one review at a time on a machine, whoever makes it. A plan has
    one reader at a time, and waits for no range.
- `one-gate review plan <commit> [--reviewer <name>]`, in a checkout, reviews the plan a pushed commit of documents alone
  adds or changes in `plans/`, by the first entry of `reviewers` that can, or by the one alone that `--reviewer` names. Where
  one did not finish it, by a spent quota or a failure, one that a line on origin says already among them, it goes on to the
  next, which is said, and the command ends well only where one of them finished: what did not finish is the answer of its
  reviewer alone (`AnswerOnAPlan` in Sources/OneGate/PlanReview.swift), in a run of `one-gate review waiting` too. (`Reviewer` in
  Sources/OneGate/Reviewer.swift says the keys of one, and `Agent` there those of one that reviews on this machine, whose
  `words` give the program no limit of its own time, or one longer than `rangeReviewBound` (Sources/OneGate/RangeRun.swift):
  by a shorter one it ends itself, which is a failure like any other, of which nothing is kept; one
  with `given-to` has a command make its reviews elsewhere: "Reviews given to a command", below.) An entry's `at-once` is how
  many reviews of plans, of ranges and of parts of a path that reviewer has under way at the most in a run of `one-gate
  review waiting` (below); a command by hand is not counted in it. An entry may have `range-commits`, the most commits
  that one range of that reviewer holds, as a slow one reads fewer in the time that a review has; without it that is
  `rangeCommitsBound` (Sources/OneGate/RangeReview.swift). Each runs in a sandbox of its own. On Linux that is a unit of the
  user's systemd that holds of the machine the system's programs, the tools the file's `shown`
  lists, and nothing else (`ReviewSandbox` in Sources/OneGate/ReviewSandbox.swift): it needs Linux, systemd 257 or later
  with a user manager, and Debian's packages catatonit, passt and util-linux, and is refused on a machine without them.
  A path of `shown` at which each sandbox has something of its own (`Place` there), as `/etc/hosts`, or that is the home, is
  refused, as systemd would take one of the two and say nothing; a folder above such a place, as `/etc`, is taken, and what
  is the sandbox's own stands in it.
  On macOS it is the system's own sandbox, by `sandbox-exec` and a profile that OneGate writes for each review
  (`ReviewSeatbelt` in Sources/OneGate/ReviewSeatbelt.swift), on the machine itself and in no virtual machine. macOS starts
  none inside another sandbox, so a command that runs in one is refused before any review begins. It mounts nothing: it hides
  the home but for what `shown` lists, and the other reviews, by their paths, and the reviewer works at the review folder's
  own paths, which its prompt names (`ReviewSandboxLayout` in Sources/OneGate/ReviewSandbox.swift). In its home it has an open
  keychain of its own, so that no program asks the user for the machine's, and its `swift` and `xcodebuild` are programs of
  OneGate's that start the machine's without the sandboxes those would make inside this one. It is weaker than Linux's: the
  system's folders of temporary files, the network, the ports of the loopback address among it, and the list of processes are
  those of the user's other programs.
  The file's `memory` is the most that all reviews of the machine may take together, those of a command by hand too, beside
  the bound that each has: on Linux OneGate gives it to the slice of the user's systemd that every sandbox stands in, before
  the first starts, with a weight on the processors below that of the user's other services, and refuses a run whose slice has
  another of either. On macOS the file has to give it too, and it is checked as on Linux, but nothing there bounds the memory
  of a review or gives it a weight on the processors.
  It is given the commit's tree read-only without the paths that may hold secrets or an agent's own rules
  (`leftOutOfAReview`), a copy of the reviewer's sign-in and instructions in a home of its own, and the variables of its
  `environment`, whose values are read from the environment the command is started with. On Linux its network reaches no port
  that the machine listens on at its loopback address alone, and no host by a name that `"hosts-closed-to-reviews"` of the
  repository's `one-gate.json` lists (below, with what that does not hold). The review's end is appended to the commit's note on
  origin's `refs/notes/commit-review/<reviewer>`, which the check of plans reads, taking a finished review by any
  reviewer, its points are told to the repository's session by the program the machine's file gives in `tell`, whose exit
  status says whether the session has them (`ToldASession` in Sources/OneGate/ToldASession.swift says which says what),
  those of a long answer by its beginning and its file, and its answer
  alone is kept, as `~/.cache/one-gate/reviews/<repository>/<commit>-plan-<reviewer>.txt`. The answer is what the
  reviewer's program writes on standard output; what it writes on standard error is kept after it where the review did
  not finish. Of the files that `copied` names none is written back to the machine: a sign-in that the reviewer's program
  renews in its sandbox is gone with that, as the reviewer runs the code of others there, which could so change what every later
  review signs in with. An entry may have `not-signed-in`, beside `quota-spent`: words that the program prints where it is not
  signed in, read where those of a spent quota are. A review that ends by them read nothing, so it is noted nowhere, is no
  finding and no turn of a part, and answers nothing on a plan: the run fails with the reviewer's line and what to look at on
  the machine, tries it again as whatever came before a reviewer was started, and gives that entry its other reviews meanwhile.
  Without the key it is a review that failed. A spent quota, which a reviewer that ended by itself says in the last lines of
  either, of standard error
  alone where its answer had begun its points, is noted so and holds no work back; any other failure is noted in
  OneGate's words; either is noted once a review of the plan finished or no entry is left to ask, so that a spent quota lets
  no work go on while another reviewer could still read the plan: where `--reviewer` left one unasked, it is noted nowhere,
  and that is said. A value of `environment` on either is a failure of which nothing is kept.
- `one-gate review range [--reviewer <name>] [--system linux|macos]`, in a checkout, reviews the commits of origin's default branch after those that
  the reviewers' finished ranges cover, by the first entry of `reviewers` that can, or by the one alone that `--reviewer`
  names, and goes on to the next as `one-gate review plan` does, now, due or not, with the words of the machine's file's `range-prompt`: in a
  sandbox as a plan is, given a copy of its own to build and run tests in, of the range's history cut at its start, or,
  where the range is no line of single commits or a tree in it holds a path left out, of the tip's tree alone with each
  commit's patch beside it, each without those paths, and a folder it writes its points in. Each point becomes a
  finding, with its proofs, of the private repository of findings, and a review that failed one finding of its range,
  closed as reviewed by the next review that holds its tip, whoever makes that and whoever failed, or, where a finished
  review read its tip before the failure was written, by the next writing of the repository's findings, a review's,
  `review send`'s or `review close`'s; none is raised by `review send` for a tip that is read by then. The end is appended
  to the tip's note on origin. Where the repository's gate runs on both systems, each has its own review of the range ("The
  review of each system", below), and the command makes those that one of the reviewers can, Linux's first, or the one that
  `--system` names, and says which it leaves.
  A review that OneGate ends at its own bound, `rangeReviewBound`, is a failure whose points are kept, and the prompt tells
  the reviewer how long it has and to write each point down as soon as it is checked. Each point it had written by then that
  can be read becomes a finding, which says, in its text and by `bound-minutes` in its header, that the range was not read
  whole. So it is whatever fails after the bound, as where what the reviewer printed cannot be read back or its answer cannot be kept; what cannot be read is named as left out, and where a value of `environment` stands in one, none is kept. Such an
  end is told from every other by what the wait for the program gives, never by an exit status: a program that ends by itself
  or by a signal, or whose sandbox was stopped by another's hand, has failed as any other has. Nothing that a reviewer wrote
  is read before its sandbox's unit is known to be stopped: where `systemctl --user stop` does not say so, the review ends as
  it did, at the bound or as a failure, with no point kept, of a part too. What it wrote is then looked at and read by one descriptor, with no link
  followed (`OpenedFolder` in Sources/OneGateSteps/OpenedInPlace.swift). The range is not covered by
  it, and is not made again as it was by any reviewer: until its last commit is reviewed, each range holds no more than half
  of its commits, whoever has it and whoever came to the bound, one at the least, by the smallest such range where several stand
  (`mostCommits` in Sources/OneGate/RangeReview.swift), each look says so and why, and the first of them is due at once. Its
  prompt names the
  titles of the points kept, not to be raised again. A range that cannot be smaller, as one commit, or one that merges many, is
  made again a day later, as after any failure. Such a range alone (`canBeCut` there), once it came to its bound
  `triesAtTheBound` times, whoever had it, is
  given to nobody any more: the next range begins after it, and it stays unreviewed, which its failed finding says with its
  commits, for whoever handles the finding to read; no later review closes that one. One of more commits is never passed
  over, however often it came to the bound with two reviewers or on two machines. A line of an end at the bound whose
  commits the branch does not hold any more counts for nothing.
  A run that ended between its push of the findings and that of the note leaves findings with no line. The next
  turn of that reviewer notes each such end first, whichever range it is asked for (`noteTheEndsThatStand` in
  Sources/OneGate/RangeRun.swift), so what was read is not read again with a commit that came on top.
  The paths
  that `"not-reviewed"` of `one-gate.json` names where the range begins and at its end alike, as the commits have it, stay
  in the reviewer's copy, which builds with them, and its prompt says that they are not reviewed, and why. A range whose
  every commit changes such paths alone, and whose end differs from each commit that it begins after in them alone, as a merge
  may take back what was reviewed, starts no reviewer and is noted as finished with 0 points. The note says beside a
  range's end what was passed over and each entry that came or went (`RangeNotReviewed` in
  Sources/OneGate/NotReviewed.swift), beside the last end at the bound of a range that is given to nobody any more
  too. Where an entry went, no later range holds what was passed over, so its path is read whole, once, as
  it stood at that range's end: in parts of at most `partOfAPathBound` bytes (Sources/OneGate/PathReads.swift), which the
  reviewers share, each part a turn of its own with the whole tree, the list of its files and the patches of
  the commits that were passed over, the newest `patchesOfAPart` of them, noted on the same commit. A turn has to say
  which files it did not read whole. Where it names one, says nothing of them or fails, its points are kept, and the part
  is due again with those files alone, at once for a reviewer that has not had it and a day later for the one that had; after `turnsOfAPart` turns that left the same files it is told to the repository's session and waits until
  someone asks. The command gives the next open part a turn, due or not, where the default branch's tip is reviewed. An
  entry that comes back ends the parts left of its files, and each run says how many are open, and how many
  findings that name files of the path were closed as not taken up. A range's spent quota is said and nothing of it is
  noted or filed, so the range stays due as it was, and is tried again by the next command by hand or, in a run of
  `one-gate review waiting`, as that says below; so it is with a part, but for the points it had written by then, which are
  kept and noted. A repository in which no line of any reviewer counts has a start
  noted on its default branch's tip, by the first entry that does not stand by, and its ranges begin after it; a reviewer that is new to a
  repository where one counts has no start of its own.
  `one-gate review waiting --each <folder of clones> [--repository <folder>]…`, for a timer, reviews what waits in the
  clones side by side, as many reviews of a reviewer at once as its `at-once` says. It looks at the clones, gives what is due
  to the first entry of the file that can have it, waits until a review ends and looks again, until nothing is under way
  and nothing begins. An entry with all its places taken or without quota holds back nothing that another can have. First come
  the plans that nobody finished a review of, for the entries that have no line on them (`plansToReview` in
  Sources/OneGate/PlanReview.swift), then the range due longest, cut by the number of the entry that gets it (`rangeDue` in
  Sources/OneGate/RangeReview.swift says when one is, which is at once where more commits wait than one range of that
  reviewer holds, fewer after one that came to its bound with any reviewer). One whose review failed is due at once for each entry that has
  not failed on its last commit, and for one that has a day after: where each has, the repository waits for that, which the
  line on how far the reviews are behind says. Then come, where no due range could have the place, the part of a path due longest, a day after the commit it is read at
  (`ReviewsUnderWay` in Sources/OneGate/ReviewsUnderWay.swift says each case). Each line of a review names its
  repository and its reviewer. One that a command by hand has under way is waited for by another of the same repository, or
  of the same plan, and the other way round. What an error ended is tried again in the same run: after an hour where no
  reviewer had been started, or one that is not signed in, and where a review was made and its
  end is on origin nowhere, as long after as one that failed (`RestsAfterAnError` in Sources/OneGate/ReviewsUnderWay.swift);
  the next run, which knows nothing of it, tries it at once. What a run does know by the one before is what a command left
  open that a review was given to ("Reviews given to a command", below). A plan pushed during a run waits for a look and a free place, never for the run's end: a run
  looks again after `lookAgainAfter` too (Sources/OneGate/ReviewWaiting.swift), though no review has ended. A reviewer whose
  quota is spent begins nothing for `quotaRest` (Sources/OneGate/ReviewsUnderWay.swift), then tries one review, and all of
  its places are free again once that says the quota is back; the others' reviews go on, and a run in which only such a
  reviewer has anything left ends, so that the next one tries. But one goes on until then where that reviewer is still to
  read a plan that another did not finish: a spent quota of that other is noted only once each entry has answered on this very
  plan, by a run and by hand alike (`ReviewsUnderWay.unasked`), so that no work goes on unread for want of that wait. The machine's
  file and the list of the clones are read anew at each look; one that is refused by then has nothing more begin, and the
  run ends refused with it once what is under way has ended. So does a program's file that another version has replaced
  since the run began, and another `memory` in the machine's file, but that the run says so and ends well, so that the timer
  starts the next one, which is the new version or sets that bound.
  Nothing bounds a run but what is due, and a reviewer that answers nothing is ended after its review's own bound, as a
  failure, a range's as `one-gate review range` above says: the same run goes on with a smaller one. A stop of the run
  (SIGTERM) ends each review under way with its sandbox and its folder, notes nothing of it and begins nothing more. How
  far the work of the reviewers is behind is one line for all of them with the words `is behind by`, as the run begins, after
  each end and as its last lines: all commits that wait, due or not, the first one's time, each repository whose next range
  every reviewer failed, each pause after a command that gave no end of a review, or a false one, with its reason and its time, and for each reviewer its places and what holds it up, as a spent quota or an error (`howFarBehind` in Sources/OneGate/ReviewsUnderWay.swift says each).
  It passes over a clone of the repository of findings itself, and says so: OneGate writes each commit there, and a review
  of them would write more. Any form of its address on GitHub is taken for it, and off GitHub the address as `findings`
  has it.
  `reviewRange` in Sources/OneGate/RangeRun.swift says each step.
- `one-gate review branch <branch> [--reviewer <name>] [--system linux|macos] < <the task>`, in a checkout, has a branch reviewed once before it lands,
  by the same reviewers and in the same way, waits for the end by itself and names each finding ("A branch reviewed before it
  lands", below).
- `one-gate review baseline --reviewer <name> [<commit>]`, in a checkout, has the repository read whole once by that reviewer, as
  it stands at the commit, one that origin's default branch holds, or at that branch's last: the reviews above read what lands,
  and what stood before the first range was read by nobody. It costs a turn of the reviewer for each 250 kB
  (`partOfAPathBound` in Sources/OneGate/PathReads.swift). The command starts no reviewer: it notes the baseline on that
  commit and says how many files and parts there are. The parts are those of the path `./`, read, noted and filed as those of a path whose entry of
  `"not-reviewed"` went, but that they are that one reviewer's alone and due at once: `one-gate review waiting` gives them out
  where no range is due, says how many are open and whose they are, and what ends the last says how many points there were.
  - Left out, each kind by its number in what the command says, are the paths that `"not-reviewed"` names at the commit, those
    that may hold secrets (`leftOutOfAReview` in Sources/OneGate/PlanReview.swift), submodules, files that are no text, those
    that .gitattributes there marks `linguist-generated` or `linguist-vendored`, and `one-gate.json` itself.
  - It changes nothing of the ranges: commits that wait for one stay due. A path that went from `"not-reviewed"` before it is read
    there and by itself no more, but for its files that a baseline leaves out; one that goes later, or again later, is read by
    itself, as ever.
  - A repository has one, which any reviewer's line on a commit of the default branch is: a second is refused, with whose the
    first is and how many of its parts are open. Of two noted at the same time every machine takes the same one
    (`thatCounts` in Sources/OneGate/Baseline.swift), and the command whose own is not that one is refused.
- `one-gate review one --reviewer <name> …` makes one review that its words name exactly, on any machine that is set up as
  for the others, for a program that sends each review that is due to one of several, and says by its exit status how it
  ended ("One review sent to a machine", below).

### `one-gate.json`

Each mistake is refused before anything runs, all of them at once: its line, what stands there and what to write. A key
that is not in this table is refused with the nearest one that is, and so is one that does not go with the entry's kind,
naming the kinds it goes with: `kindsOfAnEntry` in Sources/OneGateSteps/DescriptionKinds.swift holds them. A key whose value
is `true` is left out where it is not so.

| in | written as |
| --- | --- |
| the file | `"systems": ["linux", "macOS"]` |
| the file | `"lock": "example"` |
| the file | `"frozen": { "server/migrations/0001.sql": "<its SHA-256>" }` |
| the file | `"simulator-keepers": ["scripts/simulators.sh"]` |
| the file | `"not-reviewed": [{ "path": "Sources/Renderer/", "why": "the port stands still until the user opens it" }]` |
| the file | `"hosts-closed-to-reviews": ["api.example.com"]` |
| the file | `"parts": [{ "part": "server", "steps": [ … ] }]` |
| an entry of "not-reviewed" | `"path": "Sources/Renderer/"` |
| a part | `"part": "server"` |
| a part | `"checks": [{ "check": "build", "run": ["swift", "build"], "fix": "mend the errors above" }]` |
| a part | `"steps": [{ "step": "unit", "run": ["scripts/test.sh"], "reads": ["server"], "fix": "mend the test" }]` |
| a check | `"check": "build"` |
| a step | `"step": "unit"` |
| a check, a step | `"run": ["scripts/test.sh", "--all"]` |
| a check, a step | `"swift-test": { "package": "server", "targets": ["ServerTests"] }` |
| a check, a step | `"xcodebuild-test": { "project": "app/App.xcodeproj", "scheme": "App", "destination": "platform=macOS", "derived-data": "app/.build/xcode" }` |
| a check, a step | `"gradle-test": { "project": "android", "task": ":app:testDebugUnitTest", "sources": ["android/app/src/test"] }` |
| a check, a step | `"node-test": { "among": ["web/src"] }` |
| a check, a step | `"detekt": { "source-sets": [["sdk/src"]], "jars": [ … ], "jvm-target": { … }, "plant": { … } }` |
| a check, a step | `"gradle-detekt": { "project": "android", "task": ":app:detektDebug", "plant": { … } }` |
| a check, a step | `"refuse-lines": { "pattern": "Task\\.detached", "among": ["server/Sources"] }` |
| a check, a step | `"in": "server"` |
| a check, a step | `"environment": { "TZ": "UTC" }` |
| a check, a step | `"stops-after": 600` |
| a check, a step | `"stops-when-silent": 600` |
| a part, a check, a step | `"only-on": "linux"` |
| a step | `"only-in-all": true` |
| a check, a step | `"reads": ["server", "README.md"]` |
| a step | `"reads-its-sources": true` |
| a step | `"always-runs": true` |
| a step | `"ships": { "files": ["server/.build/release/server"], "tested-by": ["smoke"] }` |
| a step | `"needs": ["release-build"]` |
| a check, a step, "ships" | `"tested-by": ["unit"]` |
| a check, a step | `"simulator": "iPhone 17"` |
| a check, a step | `"under": ["scripts/with-database.sh"]` |
| a check, a step | `"must-fail": true` |
| a check, a step | `"prints": ["error: no such member"]` |
| a check, a step | `"leaves-unchanged": ["server/API.generated.swift"]` |
| a check, a step | `"says": "news: "` |
| an entry of "not-reviewed", a part, a check, a step | `"why": "its tests read README.md's example"` |
| a check, a step | `"fix": "mend what the compiler says above"` |
| a check, a step | `"prints-its-fix": true` |
| "ships" | `"files": ["server/.build/release/server"]` |
| "swift-test" | `"package": "server"` |
| "swift-test" | `"targets": ["ServerTests"]` |
| "swift-test" | `"suites": ["AccountTests"]` |
| "swift-test" | `"one-at-a-time": true` |
| "swift-test" | `"tests-per-core": 4` |
| "swift-test" | `"build-system": "native"` |
| "refuse-lines" | `"pattern": "Task\\.detached"` |
| "refuse-lines", "node-test" | `"among": ["server/Sources"]` |
| "refuse-lines" | `"endings": [".swift"]` |
| "refuse-lines", "node-test" | `"except": ["server/Sources/Server/Main.swift"]` |
| "xcodebuild-test", "gradle-test", "gradle-detekt" | `"project": "app/App.xcodeproj"` |
| "xcodebuild-test" | `"scheme": "App"` |
| "xcodebuild-test" | `"destination": "platform=iOS Simulator,id={udid}"` |
| "xcodebuild-test" | `"derived-data": "app/.build/xcode"` |
| "xcodebuild-test" | `"only-testing": ["AppUITests/LaunchTests"]` |
| "xcodebuild-test" | `"skip-testing": ["AppUITests"]` |
| "gradle-test", "gradle-detekt" | `"task": ":app:testDebugUnitTest"` |
| "gradle-test" | `"sources": ["android/app/src/test"]` |
| "detekt" | `"source-sets": [["sdk/src/main", "sdk/src/test"]]` |
| "detekt" | `"jars": [{ "url": "https://repo1.maven.org/…/junit-4.13.2.jar", "sha256": "<its SHA-256>", "file": "sdk/build.gradle", "holds": "junit:junit:4.13.2" }]` |
| "detekt" | `"android-platform": { "name": "android-37.0", "file": "sdk/build.gradle", "holds": "compileSdk = 37" }` |
| "detekt" | `"jvm-target": { "version": "17", "file": "sdk/build.gradle", "holds": "JvmTarget.JVM_17" }` |
| "jvm-target" | `"version": "17"` |
| "detekt", "gradle-detekt" | `"plant": { "kotlin-package": "app.api", "folder": "sdk/src/main/java/app/api" }` |
| a jar | `"url": "https://repo1.maven.org/…/junit-4.13.2.jar"` |
| a jar | `"sha256": "<its SHA-256>"` |
| "android-platform" | `"name": "android-37.0"` |
| a jar, "android-platform", "jvm-target" | `"file": "sdk/build.gradle"` |
| a jar, "android-platform", "jvm-target" | `"holds": "junit:junit:4.13.2"` |
| "plant" | `"kotlin-package": "app.api"` |
| "plant" | `"folder": "sdk/src/main/java/app/api"` |

- `"systems"` are those the gate runs on; `one-gate test` on another is refused. Two runs of `one-gate test` in one
  checkout are never at work at once, in any form of it (`--all`, parts, `--step`, `--check`) and with no key that asks for it: the
  second waits until the first has ended, by the file `gate-run.lock` of the checkout's own git folder. Two worktrees or
  two clones wait for none of that. A step whose program starts `one-gate test` in the same checkout would wait for
  itself, and is refused at once. Only `one-gate test` is held off so: a build started by hand beside a run, or a
  `one-gate format`, writes in the checkout all the same. So do the programs of a run that was killed by SIGKILL, which
  go on beside the next run until they end or are ended by hand, and an older `one-gate`, which holds no checkout. One
  kind of them the next run does wait for. Where the killed run was one of `--unattended`, the try of the gate that it
  had begun ends by itself a moment later, and the next run begins once it has, by the file `gate-run.try.lock` beside
  `gate-run.lock`. A step
  whose `one-gate test` has process numbers of its own, as in a container or in a sandbox, or no `/proc`, does not see
  that the run around it started it: it is not refused, waits for that run for ever, and shows it by the line of its wait
  alone, which says that the holder's number is none of its own. `"lock"` is for what several checkouts of a machine share: a
  port, a server, the cores. It names the one run at a time of all the gates that give that name, by the file
  `~/.cache/onegate/locks/<name>.lock`, for `onegate` and `one-gate` alike, and is taken after the checkout. A run that
  waits, for either, for its turn at a Mac's simulators or for another lock of OneGate's, is told at once, each minute,
  and as the wait ends: what it waits for and its file, who holds it (the command, its folder and process, since when,
  and what it does now, as the step it is in), how many wait before it, and how long it waited. Who began to wait first
  is given the lock first, but for one that has not looked for it for some ten seconds, as one stopped by Ctrl-Z: it is
  passed over, which the later one's line says, until it goes on. A bound that the caller set for the run goes on
  meanwhile. Where the holder says nothing of itself, as one of an older OneGate, the line gives the `lsof` that names
  it. A run of the one program waits for the other's while both are on a machine
  (Sources/OneGateSteps/SharedByBothPrograms.swift).
- `"frozen"` names each file that may never change, by its path from the root, and the SHA-256 it must keep: a migration
  that ran in production, whose database compares its bytes. One that changed or is gone is refused, and it is held to
  nothing else of the standard, as the mend of a finding would change it.
- `"simulator-keepers"` names the files of the one repository that keeps a Mac's own simulators, which the rule on
  simulators, below, leaves; a file in which that rule finds nothing is refused there.
- `"not-reviewed"` names each path that `one-gate review` asks no reviewer about, as of a part that stands still until
  its owner opens it, and why: a file, a folder with a / behind it, or `./`, the whole repository. A path that names no
  file git lists, one inside another entry's and `one-gate.json` itself, which is always reviewed, are refused.
- `"hosts-closed-to-reviews"` names each host that no review of the repository may reach, as one of another's that allows few
  calls: a reviewer proves its points by tests of the repository and by programs of its own, which have the
  internet. It is a wall of the sandbox that `one-gate review` makes, for every reviewer, of a range, a plan and a part of a
  path alike, and of nothing else: the gate, its checks and its steps reach each of these hosts. In that sandbox `/etc/hosts` is
  a file of the review's own: the machine's lines as they are, without the names of these hosts, and after them each host at
  `0.0.0.0` and at `::`, where nothing answers but what the review itself started. The reviewer is told the hosts, that nothing
  answers there by intent, that it is to run nothing against them in another way, and to report a point that only such a
  request could settle as not checked.
  - It does not hold a request to an address; a program that asks DNS by itself; a third host in between, as a proxy; a host
    whose name is not listed, one under a listed name too; a review of a repository with no list; and all that is no review, as
    the gate, a session's work and a call by hand. On macOS no review of a repository that lists a host is begun, and
    the refusal says why (`whyMacOSClosesNoHost` in Sources/OneGate/HostsClosedToReviews.swift): `sandbox-exec` cannot give one
    review an `/etc/hosts` of its own, so such a repository is reviewed on Linux. A review made by other means than
    `one-gate review` has at the most the words that a reviewer is told, and no wall. Nor has one made by an older `one-gate`,
    which does not know the key and says nothing of it: write the key once every machine that reviews the repository has a
    version that knows it.
  - Each entry is the name of one host, in small letters. An address, a port, a scheme, a path, a `*`, `localhost`, an
    entry given twice and more entries than `hostsClosedToReviewsAtMost` in
    Sources/OneGateSteps/HostsClosedToReviews.swift are refused with what to write.
  - The list is read at origin's default branch as it is when the review begins, not at the commit under review, which
    could take a host out for its own review. A range is of that branch's own commits, so the hosts listed where it begins
    are closed to its review too: a commit that takes one out opens it from the next range on, and to a plan and a part at
    once. Of a host that the reviewer itself needs (`needs-hosts`, below) the branch's list as it is now decides alone, and the
    run says that it was closed where the range begins and is open now. A list written wrong where a range begins closes none, which the run says, as no later commit could mend it.
    Each run says in one line which branch and commit the list was read at, where it closes no host too. While that
    branch's `one-gate.json` is no JSON, or its list is written wrong, no review of the repository begins: it ends as one
    for which no reviewer was started, is noted nowhere, as what was to be reviewed has no fault, and is made once the
    branch is mended. Nor does one begin on a machine whose `/etc/nsswitch.conf` does not ask `files` for hosts first, and
    end there, as that file would hold nothing, or where either file cannot be read (`whyTheHostsFileIsNotAskedFirst` in
    Sources/OneGate/HostsClosedToReviews.swift). A sandbox that cannot be given the file does not start, and the review is
    one that failed.
  - A reviewer may need such a host itself, as the one by which it renews its sign-in or that of its model. The entry of the
    machine's file that has its `program` names them in `needs-hosts`, a list of names as this one, with the same refusals: a host
    has one spelling in both, and one that the reviewer reaches by its address is not looked at, as a list closes names alone. An
    entry with `given-to` has no such key, as the machine that runs the program knows it. Where the list on origin's default
    branch closes one of them, that reviewer is not started for the repository, no sandbox is made and nothing is noted, and
    nothing is opened by itself: take the host out of the list, or, where the repository means it, give its reviews to a
    reviewer that does not need it. `one-gate review waiting` judges it by both files at each look, so that it keeps no pause:
    the other entries have the reviews as if they were all, which the run says, and the run fails only where every entry needs
    such a host and something is due. `one-gate review plan` goes by the others alike: a quota of theirs that is spent is
    noted, as nobody waits for the one that never reads the plan. A command that names one review or one
    reviewer, as of a baseline, which nobody else could read, and `one-gate review branch`, are refused at once. Of an entry whose reviews are given to a command the machine
    that makes them says so, by the status for which no reviewer was started, and the entry is given that review again as after
    any such end.
- A check or a step runs one thing. `"run"` is a program and its words, in the folder `"in"`: a step names in its
  `"reads"` the file that pins the version of a tool it starts, as nobody else knows which that is ("The two runs",
  below). An xcodebuild of a `"run"`'s words that tests is given `-test-timeouts-enabled YES`, or the file is refused:
  without it a test that waits for ever is run for as long as the program is. It bounds no hang outside a test's body,
  and a script's own xcodebuild is not seen. The others know a tool's tests, and refuse a run that passed with fewer
  than there are:
  - `"swift-test"` runs the built tests of a package, of the `"targets"` and `"suites"` named; a check before it builds
    them, by `swift build --build-tests`. OneGate lists the package's tests once (the check `test-list`), and refuses a
    test target that holds no test, a target or a suite no entry names, a name that names none, and a run that did not
    run each of them. One past its `"stops-after"` is refused with the tests that started and did not end, and with the
    functions of the repository that each thread of theirs stood in, by file and line. It is to write the key,
    `"stops-when-silent"`, under its `"stops-after"`: the run is ended as soon as no test, or case of one, began or ended
    for that long in Swift Testing's event stream, of all test products together, as `swift test` writes what its tests
    print in blocks, so its output says whether anything happens only late. The silence is counted from the first record of a test on:
    the build before it is no silence of the tests, nor is the time from a product's end, told by its `runEnded` where no
    test is under way, until the next one's first test begins; both are bounded by `"stops-after"` alone. The refusal tells how long nothing came
    and the bound, the tests under way with their places, one alone as the one that hangs and several as those among
    which it is, and, last, what to do (mend what one of them waits for, or raise the key where a sound test runs alone
    for longer, and not run it again as it is), with the entry's `"fix"` behind it, as behind each failure; no time is
    said of a test, as its task is made, and so begun, long before its body runs where it waits for its turn, which is
    why OneGate bounds no test's time
    (`TestsUnderWay` in Sources/OneGateSteps/TestsUnderWay.swift). A test that is blocked in a call is ended too, which
    Swift Testing's `.timeLimit` does not do, so no rule asks for that. The value is written above the longest time in
    which one sound test of the step runs alone, as the last of a run does; `one-gate times` names the slowest. Where
    SwiftPM runs the test products one after the other, each in a process of its own, their streams are joined into the
    file given only once the last ended: the step reads the stream of each product where SwiftPM keeps it meanwhile, in the
    temporary folder `swift test` has by `TMPDIR` as every program of a step does (`EventStreamsOfARunFollowed`, in that
    file); a folder of SwiftPM's that stood there before is another swift test's, and is not read. What is kept of the
    tests under way is one entry for each, gone as it ends. A record that begins as one does and is not whole, torn as a process ended within it and another's follows on
    the same line or cut within it, and one too long to be held, ends the step, as from then whether a test ended is not
    known, whatever kind the torn one seems to hold; one of a case's start too long to be held, as a case's argument of
    over a megabyte makes, is read as far as its kind, as nothing else is taken of a case. This version takes a `"swift-test"` without the key, as the version before it, installed on the machines, refuses the key on a
    a `"swift-test"`, so no `one-gate.json` could pass from one version to the other: each run of such a step says, as
    it begins and once more where it came to its `"stops-after"`, that a test that hangs is ended by `"stops-after"`
    alone, after how many seconds, with the text to write, and that the next version refuses an entry without it.
    The tests skipped are named with
    the reason each gave, or that it gave none, and a run that skipped every one is refused. The warnings its tests
    recorded (`Issue.record("…", severity: .warning)`), which fail nothing, are counted and told, each with its test,
    its place and its words, whether the run passed, failed or was ended by `"stops-when-silent"` or by a record of its
    stream that could not be read, and where there was none that is said; past the bounds
    that Sources/OneGateSteps/WarningsOfTests.swift names, it is said how many are left out and which file holds the
    whole output. A `"run"` whose program prints such warnings, as one that starts `swift test`, tells them too, and
    nothing where there is none; a step that a recorded pass skips tells none again.
    `swift test` may lose what the tests' process wrote (Sources/OneGateSteps/EventsOfSwiftTesting.swift says how), so
    the run writes Swift Testing's event stream too, in the run's temporary folder, where `"under"` is to let it
    write. Which tests ran, which were skipped and why, and whether one failed is read there. Where that stream is not
    whole, the tests are counted by what was printed, and the step's line says so. Whether it is whole or not, a run that
    ended with 0 is refused where the stream holds a failure, or a printed line says that a test of the list failed: one
    with a display name is known by it where the stream holds that name. An issue that failed a test and was not printed is told from the stream. Where
    neither has its words, the refusal says which test failed by how many such issues, and the command that runs it
    alone.
  - `"xcodebuild-test"` builds a scheme's tests, lists them, and refuses a test that no entry runs or a name that names
    none before any test runs; then it runs them and holds the result bundle to the list. A line says how long the
    build, the list and the tests each took, and the wait for a turn. The run is given `-test-timeouts-enabled YES`, so a
    test that runs past xcodebuild's allowance for one test fails, of XCTest or of Swift Testing: 10 minutes by default,
    whatever the step's `"stops-after"` (`executionTimeAllowance` in Xcode's XCTestCase.h; `man xcodebuild` states no
    default). A test that needs longer asks for it, by XCTest's `executionTimeAllowance`, which is rounded up to a whole
    minute, or Swift Testing's `.timeLimit`. It bounds no hang outside a test's body. To list them xcodebuild starts the
    app they run in. `"under"` is put before the run alone, not before the build nor the listing: an app that stops where it is told
    no address ends the gate before any test ran, so it is to start without one; and a build setting (`NAME=value`) that
    `"under"` adds to the run's words is refused, as nothing is built by it. An address found at the run goes to the
    tests as the variable `TEST_RUNNER_<NAME>` of the environment `"under"` starts xcodebuild in, which a test reads as
    `<NAME>`. Where a test failed and xcodebuild printed no word of why, as of tests that run in worker processes
    (`parallelizable` YES in the scheme), the words are told from the result bundle, each with the test's name, in the
    bound that printed ones have. The bundle of a run it refuses is kept, and one that hangs is refused with the stacks
    of the apps it started. A run whose tests all passed is refused where a process crashed meanwhile that had something
    of its build loaded, as a tool of the tests, or the one that held them as it exited, which macOS alone tells: the
    refusal names its report of the crash. Where macOS saved none, as past those it keeps of one name
    (`reportsMacOSKeeps` in Sources/OneGateSteps/CrashReports.swift), its log tells of the crash (`log show`, asked when
    `CrashesAsked` in Sources/OneGateSteps/CrashLog.swift says). The run is refused for such a crash of a process named
    as those that run its tests or as a program it built. One of Xcode's `xctest` alone, which runs every repository's
    tests, is another's, where the run's record names each process that ran its tests, all on this Mac, and the crash's
    number is none of theirs. Each crash with no report that is passed over is named. A crash that a test means is
    refused so too, but not in an exit test of Swift Testing (`#expect(processExitsWith: .failure)`), whose report macOS
    writes to another folder. xcodebuild runs no exit test in a sandbox, where `swift test` does. A test that failed for
    that is told with the cause: OneGate's own sandbox, outside which the test holds, or the App Sandbox of the app that
    holds the tests. So an exit test goes into a target that `swift test` runs, or, where it needs the app, has a
    condition that skips it in a sandbox, which the refusal gives to copy. How many tests ran is said before that is
    looked for: where nothing tells whether a report is of these tests the run is refused too, but not for one that
    cannot be read and that macOS named for no process of theirs and no program built, which is said; and so is a run
    since whose start macOS dated an old report of a process of the tests' name or of a program it built anew, as it
    does for the same crash where it has no room for another report, but where the log tells of a crash with no report
    that it was dated for, or the old one names programs and none of these tests. Where it is not known whether macOS
    was still writing one, the run says so and passes. Where the log cannot be read, as in a sandbox, or by a user who
    is no administrator of the Mac, that is said, and the reports alone tell of a crash: that their folder holds as many
    of that name as macOS keeps is said then too, and a crash of which it wrote no report, and for which it dated none
    anew, is not seen. A run whose result bundle cannot be read is refused, as nothing else says what each test came to,
    and the bundle is kept. A test ends by the worst of its runs: one that failed in a configuration of its plan and was
    skipped in another failed. The tests skipped are named, with the reason where the bundle has it. The warnings its
    tests recorded are read from the bundle and told in the bounds of a `"swift-test"`'s, whether the run passed or
    failed, each with its test, the values of its arguments, its file and line, and its words; where some are left out,
    the file named holds the words of those that were read. Those that Xcode itself gave of a test as it ran (a runtime
    issue) stand among them, as the bundle does not tell them apart. Of a run whose bundle is not read, as one that a
    signal ended, it is said that none is told. A suite's own scope (`TestScoping`) that records one crashes the tests'
    process under xcodebuild, as XCTest of Xcode 27.2 takes no issue of a suite, so such a suite goes into a target that
    `swift test` runs. A test the build leaves out, as one under an `#if` it does not meet or in a file its project
    excludes, is in no such list. On a Mac a crash of a process named `xctest`, of whatever repository's tests, fails
    the UI tests that run at that time, with "Critical process xctest crashed in <function>" and none of their
    assertions failed. The step is refused as that, with nothing in the repository to be mended for it and the words to
    run it again, where nothing else failed, each such test has a report `xctest-<time>.ips` of its own in
    `~/Library/Logs/DiagnosticReports`, of a crash after the tests began, whose crashed thread stood in that function
    and which names something beside the system's, a simulator's and Xcode's own (of a repository on another volume
    nothing does, as macOS writes a simulator's libraries by such a path too), macOS's log tells of no crash with no
    report that may be of this run, and none of the reports since the run began names, by its UUID, a program, a library
    or a bundle that this run built; what the Xcode in use copied into the build, of a UUID it has itself, is none of
    these, and tells of no other repository either. It names the report and the program that crashed, and an unattended
    run notes no failure of the commit then (below). In every other case the step fails as it did, with what else failed
    and what is known of the crash beside it: that it was of what this run built, to be mended by that report, or that
    it is not known whose it was, with the reports there are, as where macOS wrote none, or still writes one, or where
    the app that runs UI tests crashed before it had loaded any, which is Xcode's in each repository's build. Where
    macOS wrote none, run yours again; it moves old ones to the folder `Retired` there. That the folder holds as many of
    that name as macOS keeps is said beside it, and keeps no crash that has its report from being told as another's.
  - `"gradle-test"` runs a test task and holds its JUnit reports to the tests `"sources"` declare.
  - `"node-test"` runs the files of node's tests among some folders, and refuses a file that holds none or ended early.
    It needs node 26, and names the tests that were skipped, each with its reason or that it gave none.
  - `"detekt"` runs detekt's own program over sets of sources no Gradle build of the repository compiles, each by the
    `"jars"` it names with their SHA-256; `"gradle-detekt"` runs a task of a Gradle build. Each plants a println and a
    Java platform type, removes them after, and refuses a detekt that does not report both, as its type-resolving rules
    are silent when its classpath or JDK is wrong.
  - `"refuse-lines"` refuses each line a pattern matches in some files, and an exception whose file holds none. The
    pattern is a regular expression as Swift's `Regex` reads one, with `\b` between a letter, a digit or a `_` and any
    other character. One that reads a file which is no text, as an image in a folder of `"among"`, or one with a line too
    long to be judged whole, is refused by the standard, before anything of the gate runs: `"endings"` names the files it
    is of, or `"except"` those it is not.
- `"reads"` are what a step is run again for, and what a check is, with its whole part ("The two runs", below);
  `"reads-its-sources"` adds the folders a step's `swift-test`'s targets are built from, and `"always-runs"` stands in
  place of both. A check that looks at more than files (the commits, the clock, the machine) has no `"reads"`, and so
  runs each time, with every check of its part, and so does a `"refuse-lines"` among every file (`"."`): it stands in a
  part of its own where its neighbours are to be skipped. `"why"` is told with a failure, and `"fix"` ends it, which a
  `"run"` and a `"refuse-lines"` must have, as nobody else knows it. A `"run"` whose program prints the fix of each
  failure itself says `"prints-its-fix"` in its place.
- `"tested-by"` names the steps or checks that test a program of the repository before what it says is trusted, and
  `"needs"` the steps whose result this one takes: one that was skipped runs first.
- `"must-fail"` is for a program that has to refuse something, and goes with `"prints"`, what it has to say.
  `"leaves-unchanged"` names what a program writes again, refused where it comes out otherwise. `"says"` has the lines
  that begin so said as the step's own.
- `{folder}`, in a word or a value of `"environment"`, is a folder of the part's own, empty as the part starts, shared
  by its checks and steps and deleted after it: a step that needs an empty one makes it there. `{udid}` is the simulator
  `"simulator"` gives, there and in an `"xcodebuild-test"`'s `"destination"`. `"under"` are words put before the
  program's, as one that starts a database for it, and may add words of its own, as an address it alone knows, to a
  program that takes one; an `"xcodebuild-test"`'s takes none that way (above).

A part, a check or a step that one system alone can run says `"only-on"`, and the other system says that it did not run
it, on its line and at the end of the line that tells how the gate ended (`; left to macOS: app site/screens`). A step
too slow for each commit is left to the whole run by `"only-in-all"`: `one-gate test` skips it and says so, but where it
failed for the last commit's files, so that its mend is tried.

### What ships

What ships is built once, by the whole run, and tested there as it ships: the step that builds it names its files and
the steps that test them, in `"ships"`. A run of `one-gate test --all` refuses, before the step builds, a shipped path
git does not ignore (a file the tree holds is changed by its build) and a run given files git ignores (`LABEL
one-gate.reads`, below), as what it builds from them is named by no tree. It fails the step where its build left a file
missing or a folder, and the part where a suite did not pass after the step, where a later step changed a shipped file,
or where two steps ship one path. Once every part has passed, and before its pass is recorded, each file is copied into
the clone's git folder for the tree and the system, its sha256 checked against the one it had when its step passed, so a
later part that changed it fails the run and leaves the tree to run again; on Linux from the container's copy of the
clone. The manifest names the commit whose files the run built them from, or none where no commit held them, as what
ships may name the commit it was built from (a server that says its version): a full run of a tree that passed runs
again where the files kept for it are another commit's, a reword or a rebase to the same tree, and says why.  Each
worktree's newest trees are kept, as many as `shippedTreesKept` in Sources/OneGate/Shipped.swift says, so another
worktree's runs do not delete a stack's tree before its deploy; an older one is deleted and said, and so is each tree of
a worktree that is gone. `one-gate shipped
<folder>`, the folder an absolute path, gives a deploy the files kept for the tree of HEAD's commit, the copies' hashes
checked, and builds nothing: it says each file given on a line of its own, its whole path alone (before them, where it
waits for a run that keeps files in the same clone, lines that begin with `one-gate: ` say so), then what the runs left
to the other system, which did not pass here (`one-gate passed` tells whether it passed there). It refuses a checkout
whose files are not HEAD's, a tree no full run passed for on this machine, files kept from another commit than HEAD's,
naming both, a run whose pass is not recorded, and a tree whose run kept no file, each with the run that mends it. A
file the tree holds is not shipped, as what ships is built: a deploy reads its data from the checkout, which `one-gate
shipped` has checked is HEAD's. A run on GitHub's machines keeps nothing a deploy here could take.

### The standard

A file that `configurationsOfTheStandard` or `configurationsOfTheStandardByStart` in Sources/OneGate/Standard.swift
names, and a table of a `pyproject.toml`, `setup.cfg` or `tox.ini` (`[tool.ruff]`, `[flake8]`), anywhere in a repository
is refused, as its configuration is OneGate's.

`one-gate test` refuses, before anything is built, all of these in one run (but oxlint's findings, which wait for tsc,
and what Xcode resolves of a target's settings, which waits for the project to be in order):

- A `"refuse-lines"` of `one-gate.json`, of either system, that reads a file which is no text in UTF-8 or has a line
  longer than `mostBytesOfALine` in Sources/OneGateSteps/DescribedLines.swift, or a link that leads nowhere, as whether it
  holds such a line cannot be told.
- A text of any kind that tells a decision by who made it and when, the word user, audit or 使用者 and a date (`user
  <date>`, `user's word of <date>`, `使用者決策 <date>`; a log of what was done puts the date first): it states the design,
  and the reason beside it. A commit a push would publish is held to it in its message too.
- Swift that swift-format, every finding an error, reports by the configuration OneGate holds: swift-format's layout and
  every rule on but the two that ask a doc comment for a human reader's shape. `one-gate format` rewrites the layout; a
  finding it leaves (a `.forEach`, an `x!`) is mended by hand. A `swift-format-ignore` comment is refused, as an
  exception a file writes for itself, and so is a `.swift-format-ignore` file in a folder above the repository, as
  swift-format reads those too; `one-gate format` also refuses one above the temporary folder, where it lays out copies.
- Swift that one of OneGate's own rules on its syntax reports (`Sources/OneGate/SwiftRules.swift`), each finding with
  what mends it on the next line:
  - `one-condition-per-expect`: an `#expect` or `#require` of conditions joined by `&&` or `||`, whose failure prints no
    value. Each condition is a line of its own, one that guards the next a `try #require`.
  - `test-decides`: an `#expect` in a function that is no `@Test`. It returns the value, and the test compares it; a
    `#require` in a setup or a wait, which throws, stands.
  - `no-crash-in-tests`: an `x!`, `try!`, `as!`, `fatalError`, `precondition` or `preconditionFailure` in a file that
    imports Testing or XCTest, as it ends the process and every other test's result with it. The body of an exit test
    (`#expect(processExitsWith:)`) may.
  - `no-crash-in-test-support`, which is coming, as `one-owner` is (below): a `fatalError`, `precondition` or
    `preconditionFailure` in a target that only test targets depend on, in a file that imports neither Testing nor
    XCTest, by which `no-crash-in-tests` passes it over. It ends the same process, and the finding writes the throw that
    says the same, and where a `catch` around it in its function would take that, the one before it that throws it on.
    Which targets these are SwiftPM says, asked once a run and only of a package in which a finding hangs on the answer;
    one of which it does not tell is a finding of its own, and its files are read as a program's. They are: a library
    that at least one target depends on, each of these being a test's or such a library itself. One that a program is
    built of too stands, as the program is a process of its own, and so does one that a product of the package gives,
    and each of a package with no product and no program, where what is tested is such a target too. A stop stands where
    no error can leave (`anErrorMayLeave` in Sources/OneGate/TestSupport.swift): in a function that does not throw and
    whose type says what it conforms to or inherits, or that is in an extension, as a protocol may hold it to that, but
    not in a `private` one, which meets no protocol's, nor by `Sendable`, which asks for no function; and in what is no
    function that can throw any error, as a setter, a getter beside one, a `deinit`, a `defer` or one that `rethrows`.
    Not seen: a stop in a closure or in the value of a stored variable (`let kites: URL = { … fatalError("…") }()`), as
    the syntax does not tell where an error may leave a closure, and none leaves the other; test support in an Xcode
    project, a target that no other depends on, and a trap that is no call (`list[9]`). A function made to end the
    process, which a test calls in `#expect(processExitsWith:)`, is named too, as nothing in its own file tells it from
    another. Its stop is written in the closure of that `#expect` instead, where `no-crash-in-tests` lets it stand;
    where several tests need the function, it ends by `exit(1)`, or by `abort()` where the test is of a signal.
  - `error-is-named`, which is coming, as `one-owner` is (below): an expectation that any error meets, a misspelt file
    name's among them, so that the test passes for another reason than its own. Found are `#expect` and `#require` with
    `throws: (any Error).self` or `Error.self`, `Swift.` before the name or not; with `throws: { _ in true }`; and a
    `do` whose last line, but for a `return`, records an issue (`Issue.record`, `#expect(Bool(false))`) with a `catch
    {}`, which means the same. A bare `Error.self` stands in an extension and in a file that declares an `Error`, as it
    may be another than Swift's. The type is named, or the case where the type is Equatable, and in a function that is
    no `@Test` by `try #require`, as `test-decides` refuses an `#expect` there. One whose value something may read
    stands, as that may judge the error: where it is given a name or to a call, is returned, a getter's and a `switch`'s
    too, or is all that a closure holds whose own value is read. That is the way too where a test cannot name the type.
    Passed over as another thing is a `do` with a `catch {}` that records nothing: it takes away what may be there or
    not. So is a `do throws(KiteError)`, which the compiler holds to its type. Not seen: a value given a name that
    nothing then holds to anything (`let error = #expect(throws: (any Error).self) { … }`, `#expect(error != nil)`), a
    type given by another name, a flag set in the `catch`, and `XCTAssertThrowsError` with no closure.
  - `skip-says-why`, which is coming, as `one-owner` is (below): a test that is left out, or may be, and no words that
    say why, so that a run tells of it with "no reason was given" and nobody sees what no run held. Found are, in a file
    that imports Testing or XCTest: `.enabled(if:)` and `.disabled(if:)` with no comment; `.disabled()`, and
    `.enabled { … }` and `.disabled { … }` whose closure answers, with none, among the arguments of a `@Test` or a
    `@Suite`; `Test.cancel()`; and `XCTSkip()`, `XCTSkipIf(…)` and `XCTSkipUnless(…)` with no message. An empty text is
    none. In Kotlin, JUnit's and kotlin.test's `@Ignore` and Jupiter's `@Disabled`, each by its import, with no words;
    and in a file that names `node:test`, `skip: true`, `skip: !hasPostgres` and `t.skip()`; an empty text is none there
    too (`t.skip('')`, `skip: ' '`), but `skip: ''` leaves nothing out, as node takes it for no. What a string, a
    template and a regular expression of JavaScript hold is no code, but what stands in the `${…}` of a template is: a
    skip there is found. The finding writes the call with a place for the reason, which says why the test is left out
    and which run runs it, as `startsAStrace` in Tests/Fixtures/Traced.swift does. Not seen: a comment given by a name
    that holds nothing, `.enabled(if:)` in a trait of one's own whose file imports neither, a `skip:` given by a name
    (`skip: isAway`), as that may hold the reason, node's `test.skip("…")`, whose text is the test's name, JUnit's
    `assumeTrue(…)`, and in JavaScript what stands after an apostrophe, a backtick or a `//` in the text of a JSX tag,
    or after one in a regular expression that begins a statement behind a `)` or a `}`.
  - `test-compiled-on-linux`, which is coming, as `one-owner` is (below), in a gate whose `"systems"` name Linux: a
    function with `@Test`, or a suite that holds one, in a clause of an `#if` that Linux leaves out (`#if os(macOS)`,
    `#if canImport(Darwin)`, the `#else` of `#if os(Linux)`), as no gate on Linux compiles it, and a name that goes
    stays in it until another system builds it. The finding takes the `#if` away and writes
    `.enabled(if: isMacOS, "<why>")`, or the like, in its place; where the body calls what one system alone has, that
    call stands in an `#if` inside the body, so no test has to stay as it was. A test in a clause that Linux builds
    stands, and so does one whose condition is not decided (`DEBUG`, `swift(>=…)`, a module that is neither Apple's,
    Glibc nor FoundationNetworking: `modulesOfApplesAlone` and `value(of:on:)` in
    Sources/OneGate/SwiftRules.swift). Only a file of a test target of a package is looked at, as SwiftPM says, so one
    that an Xcode project alone builds is passed over; a package of which SwiftPM does not tell is a finding of its
    own.
  - `program-written-by-a-child`, which is coming, as `one-owner` is (below), in a gate whose `"systems"` name Linux: a
    test that writes a program in its own process and runs it fails now and then with "Text file busy". Linux starts
    no file that some process has open for writing, and a child that another test starts holds a copy of each of this
    process's descriptors until its own program begins; a shell that looks the program up on `PATH` may even pass the
    busy one over and run another of its name. `atomically: true` does not help, as the renamed file is the one the
    child has open. Found, in a file of a test target or of a target that tests alone depend on, are both of these in
    one function, its closures included: a file written by the process itself (`write(to:)`, `write(toFile:)`,
    `createFile(atPath:)`) and, further down, the same file given a mode by which its owner may run it
    (`setAttributes([.posixPermissions: 0o755], ofItemAtPath:)`, `chmod`, or `createFile`'s own `attributes:`), a mode
    in a `defer` at the end of the block that holds it. The next mode given to the file is the one that counts: a file
    given `0` or `0o600`, or a mode that is no literal, and `0o700` further down was closed and is opened again, as to
    be deleted. A writing and a mode in two cases of a `switch`, in the two sides of an `if` or in two clauses of an
    `#if` are no pair. A file written empty stands (`createFile` with `contents:` `nil` or `Data()`, `Data().write` and
    `"".write`), as it holds no program to start; a name or a call whose value is not known counts as a text. So does a
    writing in the body of an exit test (`processExitsWith:`), which runs in a process of its own in which no other test
    runs; a mode given there counts, as the file may have been written outside of it. What Linux does not compile is no
    writing and no mode, as the fault is Linux's: what stands in a clause of an `#if` that Linux leaves out (`#if
    os(macOS)`, `#if canImport(AppKit)`), and any writing in a file that imports, outside every `#if`, a module of Apple's
    alone (`import AppKit`). The finding writes the mend: the text goes to a file beside it, and a child puts it in place
    (`install -m 755`). Where the repository has a helper that does this, calling it is the mend.
    May be found wrongly: two files that two closures of one function call by one name; a file with a text that nothing
    starts; a suite that the gate runs alone and one test after another; a helper that waits until nobody has the file
    open for writing; and a file of a package that no entry builds on Linux and that does not tell so itself. The mend
    is right for each of these too.
    Not seen: a writing and a mode that stand in two functions; a mode that is no literal; a mode that a child gives
    (`chmod` run as a program) to the file that this process wrote, which is still this process's and can fail as
    before; a file written by a helper or by a `FileHandle`; one file named by two different expressions; a program
    that stands among tests itself (a `main.swift`, or a file that holds an `@main`); a program written over one that
    could be run already; `open(…, O_CREAT, 0o755)`; a folder of programs copied with their modes; a case of a
    `switch` that falls through to the one that gives the mode; and a file written empty that a shell runs all the same.
  - `stop-says-why`: `precondition` and `preconditionFailure` in any other file, `Swift.` before them or not, as a
    release build stops at each and prints no message, and a `fatalError` with no message (`Stop` in
    Sources/OneGate/StopSaysWhy.swift says how that was tried). Each is a `fatalError` that says why: `guard count > 0
    else { fatalError("…") }`. In a target that tests alone depend on an error that says the same is thrown, past any
    `catch` around it, as `no-crash-in-test-support` wants, and each finding says so, as this rule does not ask which
    targets those are. `assert` and `assertionFailure`, which stop no release build, are the next rule's.
  - `no-assert`, which is coming, as `one-owner` is (below): `assert` and `assertionFailure` outside a test and a
    folder whose name ends in `Tests`, `Swift.` before them or not. A release build leaves both out, so the state they
    tell of goes on there and nobody is told. The finding writes both ways out: the `fatalError` that `stop-says-why`
    wants, where the program cannot go on, and a line to the errors where it can. In a target that tests alone depend
    on, both ways out would end or pass over the test, so there an error is thrown, or, where none can leave, the
    `fatalError` is written that `no-crash-in-test-support` lets stand. One in the clause of an `#if
    DEBUG`, or the `#else` of an `#if !DEBUG`, stands, as it says itself that it is of a debug build alone, and is the
    place for a check too slow for a release; so does one with no `Swift.` before it in a file that declares a function,
    a parameter or a variable of that name. Not seen: one given as a value (`let check = assert`).
  - `entry-catches`, which is coming, as `one-owner` is: an error that leaves the program's entry, in a test's program
    too. That is a `main()` that throws, of a type that is `@main` in the file, and a `try`, a `throw` or a `for try` at
    the top level of a program: a `main.swift`, a script that begins with `#!`, and any file whose top level holds a
    statement or an expression, as a script of any name. Swift then ends the program as a crash:
    its user reads `Fatal error: Error raised at top level` and a stack around what the error says, which is a refusal
    with its fix. The mend prints the error to the errors and ends with 1. The finding writes it: for a `main()` that
    throws, a second one that catches; for an expression, a function to copy once, as its value is still needed after
    a `do`. What stands in a `do` with a `catch`, in a function, a type or a closure is passed over, and so are a `try`
    that a `try?` or a `try!` takes (`try? f(try g())`), the first of which gives nil for its error and the second a
    crash that says other words, and an `async let`, whose error is thrown where it is awaited. Not seen: an error that no `catch` of its `do` takes
    (`catch let error as KiteError`), as the syntax does not tell which errors there are; a `main()` that throws in
    another file than the `@main`; and a script of another name with no `#!` whose top level is declarations alone.
  - `environment-at-entry`: `ProcessInfo.processInfo.environment`, `getenv`, `setenv`, `unsetenv` or `putenv`
    outside `main.swift`, the file of the `@main` type, a script (as above), a `Package.swift`, a test and a file
    named `Environment.swift`, which a target that starts programs has.
  - `arguments-at-entry`, which is coming, as `one-owner` is (below): `CommandLine.arguments`,
    `ProcessInfo.processInfo.arguments`, `FileManager.default.currentDirectoryPath` and `URL.currentDirectory()` outside
    the same files, as the default of a parameter too, and `.currentDirectory()` where a URL is made of it or `URL` is
    written before it (`let folder: URL = .currentDirectory()`), also after `??`, in a `? :` and with calls after it
    (`.currentDirectory().appending(path: "a")`). A function that reads them by itself does another thing by who starts
    the program, and nothing at its call says so. Not seen: the same by a name (`let files = FileManager.default`), as
    another type may have a property of that name; `.currentDirectory()` given to any other function, or given back by
    one, given to a name declared before (`folder = .currentDirectory()`), in a list, or as the value of an `if` or a
    `switch`; `CommandLine.argc` and `unsafeArgv`; `getcwd`; and what hangs on the folder without naming it, as a path
    that begins with no `/`.
  - `sharing-is-checked`: `@unchecked Sendable`, `@preconcurrency import`, and `nonisolated(unsafe)` but of a `let`
    whose written type is a pointer of the standard library's (`OpaquePointer`, `UnsafeMutablePointer<…>?`), as the
    compiler does not check what threads share of the value they name, and only warns of the types of a module so
    imported. State that threads share is given one owner, by the first way that fits of those `one-owner` lists (next);
    what one task uses at a time is no `Sendable` and is given over as a `sending` parameter. A system class whose
    subclass must say `@unchecked Sendable` again (`JSONDecoder`, `Operation`) is held by a type of one's own, and not
    subclassed. What a pointer points to is not checked.
  - `one-owner`, which is coming: `one-gate standard --coming` alone tells of it, and `one-gate test` refuses nothing by
    it yet. Outside a test (a file that imports Testing or XCTest, or lies in a folder whose name ends in `Tests`), each
    declaration, parameter or call that names a lock or an atomic, those of `locks` in Sources/OneGate/OneOwner.swift, a
    module before the name or not. One lock is one finding, at its declaration: the line of an `init` that makes it is
    one only where the file declares nothing it could be given to, and what the body of a function that returns a lock
    makes is no second one. A lock handed on as a parameter is one of its own, and no comment may stand above it (below):
    where the lock stays, what is handed on is the type that holds it in its `private let`, with a method for what is done
    under the lock, as for state that a render callback of the system's reads.
    What a lock holds belongs to nobody: each function that reaches it has to be read to know what may change it. State
    has one owner, a task or an actor, and the others are given values or send it a message. The first of these that
    fits is taken, as it is the simplest:
    1. A value that a task returns (`async let`, a task group), in place of a box that several write to.
    2. An `AsyncStream` that one task reads, and which so owns the state. Its continuation's `yield` waits for nobody,
       so a synchronous function, a callback too, sends by it. The stream is made with a `bufferingPolicy`, as the
       default, `.unbounded`, keeps in memory all that was yielded and not read yet: `.bufferingOldest(100)`, by which
       the `yield` of a full stream hands the caller its own message back (`.dropped(message)`); that of one that has
       ended answers `.terminated`, and the message is lost as well. A lock lost no update, so the caller then fails or
       says what was lost. `.bufferingNewest(100)` throws away the oldest message instead, which was another caller's,
       and is for where the latest value alone counts. A synchronous function yields to the stream where an actor owns
       the state too: the one task that reads the stream then calls the actor. It starts no `Task { await owner.add(x)
       }` for each call, as two such tasks may arrive in either order.
    3. An actor, for state that lives longer and that several ask for. A method that held a lock from its reading to its
       writing let nobody in between; an actor lets other calls in at each `await`, and they change what was read. So a
       method that is given `await` by rote, `if count < limit { await open(); count += 1 }`, adds a race that the lock
       did not have. There are two ways out. What is awaited is awaited before the reading or after the writing, so that
       no `await` stands between them. And where work must happen once for all who ask (a connection, a token), its
       `Task` is kept in the state, written there before the first `await`, and the others await its `value`.

    What no task can own stays in a lock, whose declaration says so:

    ```swift
    import Synchronization

    /// The signal that came, 0 where none did.
    // one-owner: signal-handler: the handler of SIGINT and SIGTERM writes it
    private let interruption = Atomic<Int32>(0)
    ```

    The comment is one line, however long, right above the line of the `private let`: below the doc comment and each
    attribute that has a line of its own, where `one-gate format` leaves it. It gives a kind, and why:
    - `outside-the-process`: a resource outside the process that takes one user at a time, as a database's writer or a
      child's pipe, held by the one type that owns it.
    - `signal-handler`: what a C signal handler reads or writes, which can await nothing and may stop the program between
      any two instructions, in an Atomic alone. A handler that waits for a lock may wait for ever, as the code it stopped
      may hold it.
    - `synchronous-caller`: a caller that is not yours and does not await, which the reason names: a callback that the
      system makes and waits for, or a synchronous requirement of a protocol that is the system's or of a package not
      your own; a synchronous function of your own is none, and is made async or yields to a stream.

    It stands above a `private let` alone, stored in a type or at the top of a file, as one type or one file is to own
    the state. `fileprivate` is refused: in a type it lets every other type of the file in, and at the top of a file
    swift-format has `private` in its place. Above a parameter, a `var`, a `let` of a function or one that others reach
    it is refused, and so it is above a lock whose value is written with a generic parameter of a type around it
    (`Mutex<Value>`, `Mutex<[Value]>` or `Mutex<(value: Value?, count: Int)>` in `final class Box<Value>`), as one
    reason would cover every use of the box. A type of its own that is named there and holds a `Value` itself is
    accepted (`Mutex<State>` with `struct State { var value: Value }`), as a job of any value may be the one owner of a
    real resource: the reason names that resource. A parameter that is a size (`final class Ring<let count: Int>`) makes
    no box for any value. Where no type is written (`Mutex(Value())`), what the argument says of it is read, so that a
    value of another type has it written (`Mutex<Int>(Value.bitWidth)`), and of a type in an `extension Box` the
    parameters of `Box` are not known, as it may be declared in another file. One with no lock under it is refused in a
    test too, as it would stay when the lock is gone. This comment is allowed where `swift-format-ignore`, `@Suppress`
    and `eslint-disable` are refused, as exceptions that a file writes for itself: those silence what can be mended, and
    this names what cannot, of a closed list, by a reason that stands where the lock does.

    One shape needs no comment: a `let` in the body of a synchronous function, a lock that holds a value, in which
    threads that the function itself starts and waits for leave their answers, as such a function has no task that could
    return them. Those threads are one of these:
    - those of a `DispatchQueue.concurrentPerform` that the function calls;
    - each `Thread` that a group of the function's own holds, as where the threads need a larger stack:

      ```swift
      let answers = Mutex<[Int: Int]>([:])
      let running = DispatchGroup()
      for index in 0..<count {
        running.enter()
        let thread = Thread {
          answers.withLock { $0[index] = work(index) }
          running.leave()
        }
        thread.stackSize = 8 << 20
        thread.start()
      }
      running.wait()
      return answers.withLock { $0 }
      ```

      The group is a `let` of the function's body that makes it (`= DispatchGroup()`), and is named for nothing else
      than these three calls. An `enter()` stands before each `Thread` that it holds, in the same block; that thread is
      made in no `defer` of the function's, which may run after the `wait()`, and in no condition of a loop (`while`,
      `repeat`, a `for`'s `where`), which makes one each time it is asked. A thread that the group does not hold may
      stand anywhere, and may not use the lock. `leave()` is the last thing the thread does: the last statement of its
      closure, which has no `defer` then, or alone in a `defer` that is its first. `wait()` has no limit, as after
      `wait(timeout:)` the function goes on while threads run, and is a statement of the function's body itself, in no
      branch, with no `return`, `throw` or `try` between the first thread and it.

    The `let` makes the lock itself (`= Mutex(0)`), and takes none that a call or another name gives it. No closure but
    those threads' names the lock, and no function or getter within it or beside it; and each use of the name, there and
    in the function itself, calls one of the lock's methods there and then. A capture list is read where its closure is
    made, so it may read a value (`[count = answers.withLock { $0.count }]`) and may not take the lock (`[answers]`). No
    use gives the lock (`answers.self` too) or a method of it (`answers.withLock` with no call) to a call or another
    name: nothing in the syntax tells whether any of these outlives the function. One in a closure, in an `async`
    function, which has a task group for it, or in a function that calls another that starts the threads is reported.
  - `warning-stays-an-error`, which is coming, as `one-owner` is: Swift's attribute `@diagnose(<group>, as: ignored)` or
    `as: warning` (Swift 6.4), in a test too, which gives no reason. It takes the warnings of the group, in the
    declaration it stands before, back from being the errors that `.treatAllWarnings(as: .error)` and
    `SWIFT_TREAT_WARNINGS_AS_ERRORS` make of them, `StrictMemorySafety`'s among them. It is taken before any declaration,
    an `import`, a `case`, a getter and a whole type or extension too, and before no statement, parameter or closure. What
    warns is mended, and the attribute goes: an API that is deprecated has another that its message names, and what is
    unsafe is marked `unsafe`. Where no code does the job without the warning, as with a deprecated API that has nothing
    in its place, the attribute stands with why, in the argument that the compiler has for it, before the smallest
    declaration that holds the place:

    ```swift
    @diagnose(DeprecatedDeclaration, as: ignored, reason: "the oldest kites answer this call alone")
    func land(_ kite: Kite) { kite.descend() }
    ```

    A reason with no letter in it is none, and `as: error` stands without one. The compiler has no form for a whole file:
    `using @diagnose(…)` is refused as an experimental feature. Not seen: an attribute that a macro writes.
  - `escape-by-scalars`, which is coming, as `one-owner` is: a `'`, a `"`, a `\` or a backtick that is looked for by
    Characters, to be escaped or taken out. A `'` with a combining mark after it (U+0301) is one Character with the
    mark, and no `'`, so it is not found and not escaped, while a shell or a database, which reads bytes, ends the
    quoted text there. Whoever chooses the text, the name of a file, a branch or a column, then writes what is run after
    it. Found, in a test too, as a script or a statement that a test builds breaks the same way:
    - `replacing(_:with:)`, `replace(_:with:)` and `replacingOccurrences(of:with:)` whose first argument is a literal of
      that one character, however it is written (`"\""`, `#"""#`, `"\u{27}"`), and whatever stands in its place;
    - a `for` over a text, with an `if` or a `switch` that compares the Character with such a quote (`==`, a `case`
      of the `switch`, `"'\"".contains(c)`) and writes a literal of quotes and backslashes alone there (`+=`, `append`,
      the branch's value). The text is `self` in an extension of String, Substring or StringProtocol, or a name that
      a function or a closure around the loop, or the file itself, declares once where the loop sees it, as one of these
      or by a literal.

    The finding of a call writes its mend, `text.unicodeScalars.split(…).map(String.init).joined(…)`, as
    `quotedForTheShell` in Sources/OneGateSteps/WordsInAShell.swift has it. It looks for the quote among the scalars, needs no
    Foundation and gives a String, so that one stands after another, the `\` first; where a Substring is wanted,
    `Substring(…)` goes around it, and where it is an optional chain, `(` goes before the first name of the chain, `)`
    after the mend and `.map { Substring($0) }` after the `)`. Why the scalars' own `replacing` is no mend is said at
    `quotesEscapedByCharacters` in Sources/OneGate/EscapeByScalars.swift. A loop is mended by going over
    `text.unicodeScalars`. A scalar is no Character there: a property of a Character is asked of `Character(c)` or of
    `c.properties`, `"…".contains(c)` is `"…".unicodeScalars.contains(c)`, and what counts Characters is counted apart.
    `"\r\n"` is one Character and two scalars, so a branch for `"\n"` now meets it too.

    Passed over as right: a literal of several characters, which escapes nothing, and `replacingOccurrences` with
    `.literal` or `.regularExpression` among its `options:`, which find the quote. Not seen, though it may have the
    fault:
    - a text that is given back bare, as a condition before the line to mend found no quote in it (`guard
      text.contains(where: { $0 == "'" }) else { return text }`): the mend is not reached, so that condition is asked of
      `text.unicodeScalars` too, where `$0.isWhitespace` is `$0.properties.isWhitespace` and `"…".contains($0)` is
      `"…".unicodeScalars.contains($0)`. One that looks for a pattern (`text.contains(/['"]/)`) stays on the text, and
      the pattern gets `.matchingSemantics(.unicodeScalar)`. One that gives it back because each Character is of a list
      of safe ASCII ones (`text.allSatisfy { $0.isASCII && $0.isLetter }`, `text.wholeMatch(of: /[a-z]+/)`) is right as
      it is, as a `'` with a mark is not of the list. `isLetter` alone or `\w` is no such list: U+0D4E and a `'` after it
      are one Character, and a letter. Write `$0.isASCII && $0.isLetter`, or `[A-Za-z0-9_]` for `\w`. Every finding says
      this;
    - `replacing` on a call of `Array`, `ContiguousArray` or `[Character]` (`Array(text).replacing("'", with: "")`),
      which has no `unicodeScalars`. An Array given by a name or by another call (`ArraySlice(text)`,
      `Array(text).dropFirst()`) is found all the same, as the syntax does not tell it from a text, and has none either.
      Of each the replacement is made on the text before the Array is made of it;
    - a replacement with a bound or a range (`maxReplacements:`, `subrange:`, `range:`), or with any other `options:`
      but `[]`;
    - a quote given by a name (`replacing(quote, with: x)`), in a list (`replacing(["'"], with: x)`) or in a pattern
      (`/'/`, `/['"]/`);
    - a text cut at the quote and joined again (`components(separatedBy: "'")` or `split(separator: "'")`, then
      `joined`);
    - a closure that escapes (`map`, `flatMap`, `compactMap`, `reduce`), a `? :` in a loop, and one that compares by
      `["'"].contains(c)`, `!=`, `if case` or `guard`;
    - a loop that compares in its `where` (`for c in text where c == "'"`), one whose escape stands in an `if` within the
      `if` that compares, and one that writes it by `out = out + "\\'"`;
    - a loop that takes the Characters itself (`while let c = rest.popFirst()`);
    - a quote that a closure takes out (``filter { $0 != "`" }``, `removeAll { $0 == "'" }`);
    - a loop over anything else, as a property, a call's result, an index or a closure's parameter with no type written,
      as the syntax does not tell its type;
    - any other escape (`&quot;`, `%27`) that a loop writes, and any other character that is escaped (`$`, a line's end,
      `&`);
    - NSMutableString's `replaceOccurrences`, and a text refused, not escaped, where it `contains("'")`.
  - `folder-list-is-sorted`, which is coming, as `one-owner` is: FileManager's `contentsOfDirectory`,
    `subpathsOfDirectory`, `subpaths` and `enumerator`, whose list is used in the order the system gives it. That
    differs between Linux and macOS, and on one machine between runs, so what is printed, hashed or chosen by it does
    too, a test's answer among it. Found are, of the list or of what `map`, `filter` and their like make of it: its
    `first`, `last` or `[0]`, or a part of it (`prefix`); the list printed, joined, encoded or written into a text; the
    list compared by `==` with two names or more, with something `sorted` or with another such list; and a `for` over it
    that prints, writes, hashes or adds to a text by `+=` what it goes over, a literal of a text among what is added. It
    is followed along the calls, and by the name that a `let` gives it in its block. The finding writes the list with
    its `.sorted()`, of URLs by their path.

    Passed over as right: a list that is counted, asked whether it is empty (`first == nil` too), searched (`contains`,
    `first { … }`, a `filter` or a loop that compares by `==` the name itself, its `lastPathComponent` or its `path`, or
    the URL by `standardizedFileURL` or `resolvingSymlinksInPath()`) or put into a Set; one compared with one name or
    none; one by a name whose `count` is looked at too; one in the message of an `#expect` or an `Issue.record`; one
    joined to a text, or added to one by a loop, that is only asked what it `contains`, how much, though not by the loop
    itself (`if all.count > 1000 { break }`) nor where it keeps the first name alone (`if all.isEmpty { all += name }`),
    or whether `range(of:)` or `firstMatch(of:)` is nil; and a loop that hashes or writes to what each turn makes for
    itself. What a loop does for every name but the one is found: in the `else` of the `if` that asks for it, in a
    `default` or a `case let` of a `switch`, and behind a nested block that goes on with it alone. Not seen, though it may
    have the fault:
    - a list that leaves the function, by `return` or as a parameter, or that a `var` or a property holds;
    - a list compared with a name (`== before`), or added to another;
    - the first of several that `first { $0.pathExtension == "json" }` chooses;
    - a loop whose text keeps the first name otherwise than by `if all.isEmpty { … }`, as by `guard all.isEmpty else {
      break }`;
    - a loop that appends to an array, or that gives what it goes over to a function of the program's own, by which that
      is then printed;
    - an `enumerator` gone over by `nextObject()`, or asked for `skipDescendants()` too, which no array answers;
    - `glob`, `readdir` and the output of `ls`, `find` or another program.
  - `host-name-is-the-kernels`, which is coming, as `one-owner` is: `ProcessInfo.processInfo.hostName`, and `name` and
    `names` of `Host.current()`, in a test too. On macOS they ask the network, which may keep the program waiting and
    may give another name than `hostname -s`; Linux answers them by the kernel, so its gate passes. The finding gives a
    function to copy, `shortHostName` of Sources/OneGate/HostName.swift, which asks the kernel by `gethostname` and cuts
    the name at its first dot. In a test, and in a target that tests alone depend on, the function throws where that one
    stops the program; a program in a folder of tests (a `main.swift`, the file of the `@main` type) stops as any other.
    `addresses` stands, and `localizedName`, which asks no network and is what a Mac's app shows its user as the
    computer's name; so does a `hostName` of anything else, as a type may have a property of that name. Not seen: a
    `Host` or a `ProcessInfo` given a name first (`let info = ProcessInfo.processInfo`).
  - `swift-testing`: `import XCTest` outside a folder whose name ends in `UITests`.
  - `no-c-varargs`, in a gate whose `"systems"` name macOS: `String(format:…)` (`String.init(format:…)`,
    `Foundation.String(format:…)`, with `arguments:` too), which takes C's varargs. macOS's Foundation marks it unsafe
    and Linux's does not, so under the strict memory safety every target has it fails the build on the Mac alone. The
    text is built in Swift (`String(n, radix: 16)` padded, `x.formatted(.number.precision(.fractionLength(2)))`). One
    marked `unsafe` stands, as only what Linux does not build can mark it: an app's localized format, or the `#if
    canImport(Darwin)` clause of a split whose `#else` holds the bare call. One in a clause that no Apple SDK surely
    builds stands too: the systems are `appleSystems` in Sources/OneGate/SwiftRules.swift and the conditions it reads
    are `value(of:on:)`'s there, and any other condition counts as built. The Mac builds iOS's as well as its own, so
    the `#else` of an `#if os(macOS)` is refused.
  - `failure-says-why`, which is coming, as `one-owner` is: `Issue.record("…")` and `XCTFail("…")`, `Testing.` or
    `XCTest.` before them or not, in any Swift file, as the call itself names the framework, whose message is a string
    literal whose own words are whitespace alone: `Issue.record("\(value)")`, `XCTFail("\(error)")`,
    `Issue.record("\(a)\n\t\(b)")`, and a multiline or a raw literal too (`"""\n\(value)\n"""`, `#"\#(value)"#`).
    What is printed says neither what was called nor what was wanted, and whoever reads the run has to find the line to
    know either. The words are read as Swift reads them, an escaped `\n` or `\t` and the indentation of a multiline
    literal included, by the parser's `appendUnescapedLiteralValue`, so a call over several lines and an interpolation
    that holds brackets, quotes or another interpolation are read as they stand (`failuresThatPrintAValueAlone` in
    Sources/OneGate/FailureSaysWhy.swift). A literal of whitespace alone with no interpolation (`Issue.record("")`) is
    refused too, as it says as little; no other rule reads an empty `Issue.record`. Passed over: a message that is no
    literal (`Issue.record(message)`, `Issue.record(try words())`) or is joined to another (`"a: " + "\(value)"`), as
    its words are not known here; a call whose first argument is labelled (`Issue.record(sourceLocation: …)`) or has
    none; and what stands inside an interpolation, which is not read, so `Issue.record("\("decode failed")")` is
    refused all the same: its words are written outside. The finding writes the mend, with the callee as the file spells
    it: `Issue.record("<call> gave \(value), wanted <result>")`.
- Kotlin (`.kt`, `.kts`) that ktfmt in the Kotlin coding conventions' style would change, on Linux, where Java and
  Android's builds run; on macOS no Kotlin's layout is checked. A suppression written in a file, `@Suppress`,
  `@SuppressWarnings` or `@kotlin.Suppress` of any use-site target, its names on one line or more, is refused on every
  system for each name it gives but a compiler warning's, which is named in capitals (`DEPRECATION`): a detekt rule
  (`TooGenericExceptionCaught`), Android lint's, and a name given by a constant. The code is mended, and a rule that
  fights the design is OneGate's configuration to change. A hand-written file named `.generated.kt`, which detekt's
  configuration leaves out, is refused.
- A `tsconfig.json` without these `compilerOptions`, best read in the refusal, which prints the lines to write: every
  check the compiler has that no program needs to be without, and `erasableSyntaxOnly`, as node and Playwright run
  TypeScript with its types stripped. They stand in the file, so `tsc` run by hand reports what the gate does; what
  takes one away (`"strictNullChecks": false`, `noCheck`) is refused.

  ```json
  "strict": true,
  "noUncheckedIndexedAccess": true,
  "exactOptionalPropertyTypes": true,
  "noImplicitOverride": true,
  "noImplicitReturns": true,
  "noFallthroughCasesInSwitch": true,
  "noPropertyAccessFromIndexSignature": true,
  "noUnusedLocals": true,
  "noUnusedParameters": true,
  "noUncheckedSideEffectImports": true,
  "allowUnreachableCode": false,
  "allowUnusedLabels": false,
  "erasableSyntaxOnly": true,
  "verbatimModuleSyntax": true,
  "allowImportingTsExtensions": true,
  "noEmit": true
  ```

- TypeScript (`.ts`, `.tsx`, `.mts`, `.cts`) that tsc reports over each `tsconfig.json`, or that is in no
  `tsconfig.json`'s program, as nothing else compiles it. A fault in a package's own declarations is not reported, a
  `tsconfig.json` has no `references`, as no program here writes the output they need, and a `.d.ts` written by hand is
  checked, so `skipLibCheck` is refused beside one.
- TypeScript and JavaScript that oxlint reports by the configuration OneGate holds
  (`Sources/OneGate/TypeScriptRules.swift`): typescript-eslint's strictTypeChecked and ESLint's recommended rules,
  oxlint's correctness rules, and those that leave one way to write a thing or have what is implicit written out (a
  return type, a comparison with null in a condition, every case of a switch). No `as` (but `as const`) and no default
  export (but in a tool's `*.config.ts`) is taken. The rules that read types see the packages' too, so a Playwright call
  not awaited is named: JavaScript that imports a module is therefore refused unless it is in a `tsconfig.json`'s
  program (`"allowJs": true`) and every import of it has types, from a package its `package.json` names (`@types/node`
  for node's own), and every parameter one, in a `@param` comment where the call gives none; `node:test`'s `test` is
  awaited by its runner. In JavaScript, which has no types to write, the rules that ask for one are off, and a name
  nothing defines is found (one another script defines is read as `globalThis.htmx`). A finding stands with its rule
  and, on the next line, what mends it. `process.env` is read in a file named `environment.ts` or a tool's `*.config.ts`
  alone. node's assertions are imported as `import assert from "node:assert/strict"`, and `assert.ok` and `assert` hold
  a message that says what was got, as a condition alone fails without it; ast-grep holds that one, as oxlint has no
  rule for it, and that a promise which ends in `.catch(…)` is awaited or has `void` before it.
- CSS that Stylelint reports by the configuration OneGate holds: what a browser drops with no word, as a value its
  property does not take, or a custom property or an animation no stylesheet defines. The definitions are read from
  every stylesheet of the repository and those an `@import` reaches, a package's among them; one a script or a `style`
  attribute sets is declared with `@property`. Tailwind's at-rules are known.
- TypeScript, JavaScript and CSS not laid out as Biome does by `biomeConfiguration` in
  Sources/OneGate/TypeScriptRules.swift, imports sorted. `one-gate format` rewrites it, a number in a custom property's
  value too (`0.30` to `0.3`), so a test of one compares values, not text.
- A comment that turns a check off in its file, as `exceptions` in Sources/OneGate/TypeScript.swift reads one
  (`@ts-ignore`, `eslint-disable`), as an exception a file writes for itself. A test that tsc refuses a line is written
  in a file named `*.refused.ts`, each such line under `// @ts-expect-error: why`, which tsc reports when the line
  compiles; oxlint does not read that file, and one that holds none, or that another file names, is refused.

  The tools are OneGate's, each at one version and checked by its sum, fetched once to `~/.cache/one-gate/tools`, so a
  repository keeps none of them among its packages. Stylelint runs on node, so a repository that holds CSS needs node
  and npm on the PATH. tsc and oxlint read the packages' types: where a `package-lock.json` stands above a file checked
  and no `node_modules` beside it, the gate runs `npm ci --ignore-scripts` there and says so, in a checkout of a tree that
  met the standard elsewhere too, as a step may run what it installs; where that install fails
  or a signal ends it, the gate deletes what it had made. A `node_modules` that is there is never replaced: one that is
  not what the lock names is refused, and `npm ci` is the writer's to run.
- Python (`.py`, `.pyi`, `.pyw`, and any file whose first line names python or `uv run`) that ruff reports by the
  configuration OneGate holds (`Sources/OneGate/Python.swift`): every stable rule but those listed there with why,
  checked for the Python `pythonVersion` in Sources/OneGate/Python.swift names, Debian's; that is not laid out as `ruff
  format` does by `ruffConfiguration` in Sources/OneGate/Python.swift, imports sorted, which `one-gate format` rewrites;
  or that basedpyright reports with every check on but those listed there. Every parameter's type is written, and a
  value of no known type (`json.loads`) is given its own where it comes in, by `cast`. While such a type is missing, the
  findings that follow from it (`reportUnknown…`) are counted and not listed.
- A Python import that is not of Python's own, of a file beside the script or under the folder of the nearest
  `pyproject.toml` or another of its uv workspace, or of a package that `pyproject.toml` names. A package of the
  machine's and a module git ignores are none of these, so every checkout gives the same. The packages are read from the
  `.venv` beside the `uv.lock`, the `pyproject.toml`'s own or its workspace's: where there is none the gate runs `uv
  sync --locked` with every group and no extra, the repository's own projects not built, and says so, which needs uv on
  the PATH, and deletes what it had made where that install fails or a signal ends it; one that lacks what `uv.lock`
  names is refused. A package with no types, or of another system's alone, has those of the names used written in
  `typings/<package>/__init__.pyi`. basedpyright runs on node.
- Shell (`.sh`, `.bash`, and any file whose first line names a shell, but Gradle's `gradlew`) that shellcheck reports,
  its optional checks on but those listed with why in `Sources/OneGate/Shell.swift`; that is not laid out as shfmt does
  by `shfmtStyle` in Sources/OneGate/Shell.swift, which `one-gate format` rewrites; or whose first line is another
  shell's than `sh`'s and not `#!/usr/bin/env bash`. A script that is run has `set -euo pipefail` (or `set -Eeuo
  pipefail`) as its first command, one of `sh` `set -eu`, and none turns these off.
- A Python comment or decorator that turns a check off, as `refuseExceptionsInPython` in Sources/OneGate/Python.swift
  reads one (`# noqa`, `@no_type_check`), or `# shellcheck disable=`, as an exception a file writes for itself. `#
  shellcheck shell=` and `source=` tell shellcheck what it cannot see, and are taken.
- A package of any `Package.swift` that sets another language mode than Swift 6, and a Swift target of one built with
  other Swift settings than `standardSwiftSettings` in Sources/OneGate/Standard.swift, each unconditioned. Each manifest
  writes them (`let strict`, below) and the gate looks at every target's, as `swift package dump-package` describes
  them. The settings of `settingsBeyondTheStandard` in Sources/OneGate/Standard.swift may be added, as none takes a
  check away, each with why there. Of them, `.treatWarning("ExplicitSendable", as: .error)` has each public type say
  whether it is `Sendable` (`: Sendable`, or `: ~Sendable`): a target that a `.library` product names must have it, and
  so must each target of the package that one depends on, as without it a type that does not say is first refused in the
  package that shares it.

  A target of C alone takes none, and a target in no folder is refused. A package that a
  test builds to show what a consumer with none of the settings sees stands in a `testdata` folder
  (`testdata/Consumer/Package.swift`), where the standard reads nothing: elsewhere nothing would tell it from one that
  forgot them.

  ```swift
  // swift-tools-version: 6.2
  import PackageDescription

  let strict: [SwiftSetting] = [
    .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .strictMemorySafety(),
  ]

  let package = Package(
    name: "Server", platforms: [.macOS(.v26)],
    targets: [
      .target(name: "Server", swiftSettings: strict),
      .testTarget(name: "ServerTests", dependencies: ["Server"], swiftSettings: strict),
    ])
  ```
- A Swift target of a package that imports a module of the package, or of any package it is resolved with, whose target
  or product it does not itself depend on, and one that depends on a target or a product none of its files imports: a
  target's dependencies are what its files import. SwiftPM orders a build by the dependencies alone, so an import they
  do not name is found where something else had its module built in time and is `no such module` where nothing had;
  `refuseDependenciesOffTheImports` in Sources/OneGate/PackageDependencies.swift says what SwiftPM's own check lacks.
  Each finding names the entry to add or to delete, and for a package that only another package takes also the
  `.package(…)` to add, at the version resolved. A module that the toolchain has too (`Testing`) is the toolchain's
  unless a target depends on a product that holds one of that name. An import
  counts in every clause of an `#if`, and a dependency
  under a trait counts whether the trait is on or not; one the manifest gives in an `#if` of its own is not seen on
  another system, and is written with a condition, `.when(platforms:)`, instead. A program, which a test starts, a
  macro, a plugin and a binary may be depended on and not imported. A target of C, by the `module.modulemap` beside its
  public headers, and a system library, by its own, are imported by the names that map declares, and by the target's
  name where there is none, in this package and in another's product. A module that an entry renames (`moduleAliases`) is
  imported by its old name all the same, as SwiftPM has it, and by the new one alone where another module of the old name
  comes to the target too. A product is known by the modules it holds: where one is not imported by its own name, or that
  is the name of a target's module or of the toolchain's too, or stands twice among a target's products, or an import is
  of no target, no product depended on and no module of the toolchain, SwiftPM resolves
  the package's dependencies to tell them, in a copy in the temporary folder, so nothing is
  written into the package, and fetches what the package's build folder does not hold already. What it resolved is kept
  in `~/.cache/one-gate/packages` for as long as `secondsKept` in Sources/OneGate/PackageDependencies.swift says, by what
  the manifest gives, by the `Package.resolved` and by the program of OneGate that read it, so the
  next look resolves and fetches nothing; a full run on Linux,
  whose container has a home of its own, resolves them anew. A package SwiftPM cannot resolve is refused with why it was to be, and the others are judged all the same.
  Where no file of a target imports what it needs (code a plugin writes does), one of its files imports it too.
  SwiftPM's snippets and the targets of an Xcode project are not held to this.
- A `Package.resolved` that was not made from the `Package.swift` beside it: its `originHash` is not the SHA-256 of that
  manifest, or it has none that SwiftPM reads, as in the older forms. SwiftPM says nothing of such a file, and each
  build whose build folder does not hold the packages yet, as in a clone or a container, resolves anew and asks every
  package's address for updates: it fails with no network or key, and where the manifest no longer allows a version in
  the file it takes another. Any byte changed in the manifest is enough, a comment's too, as SwiftPM hashes the
  file. Of a package with a `Package@swift-….swift` the hash is of the manifest that is read by the Swift that builds the
  steps, as `manifestSwiftPMReads` in Sources/OneGate/PinsOfAnotherManifest.swift chooses it: the container's in a full
  run on Linux, and the machine's in every other run and in `one-gate standard`. The file can be of one manifest alone, so
  where those two Swifts read different ones either refuses what the other takes, and the machine is to have the image's
  Swift. The refusal gives the command that mends the file, for such a package with the Swift to run it by, and says
  what it keeps and what may move, and for a file that SwiftPM cannot read how to put back a text that it can. `one-gate
  test --all` on Linux looks at this before it builds the container's image too, and refuses there a file that is of no
  manifest beside it; for a package with a `Package@swift-….swift` it says that the container's look tells which it is to
  be of. One with no `Package.swift` beside it, as an Xcode workspace's, is passed over; one in a hidden folder
  and one that is a link, or whose manifest is, are held to this too, as SwiftPM reads them. One that git-crypt keeps
  encrypted, as the checkout is locked, is refused with the words to unlock it.
- A `Package.swift` whose `platforms` name no macOS, a system older than `lowestSystems` in Sources/OneGate/Standard.swift
  names, or no iOS where a file of its targets has `#if os(iOS)` or imports UIKit, and a target of an Xcode project for an
  older one: `Mutex` is from those two on. Of macOS a package is asked only where the gate's `systems` name it: a gate that
  runs on Linux alone never builds the package there, so what `platforms` says of macOS, a library's too, is held by
  nothing, written or not and at any version. Any newer one may be asked for, but a library's is the lowest that any app
  taking it can have. A spec writes the versions under `options: deploymentTarget:`, by system, and a target that alone
  needs a newer one in its `settings`; a target's own `deploymentTarget`, which names no system, is refused. A version is
  read as xcodegen reads it: a plain number by YAML 1.1, so `016` is the octal 14 and `0x12` is 18, and under
  `deploymentTarget`, where xcodegen leaves a whole number out, `iOS: 18` is refused; write each version quoted, `"18.0"`.
- An Xcode project written any way but as XcodeGen's `project.yml`: a `.xcodeproj` or `.xcworkspace` git holds, and a
  spec named otherwise, are refused on every system, and the generated project is left to `.gitignore`. The spec holds
  the settings itself, so on every system it is refused when it includes another spec, names an xcconfig
  (`configFiles`), runs a command as it is generated, reads the environment (`${…}`), gives a build rule, or sets a
  setting below, or a deployment target, under a condition (`[sdk=…]`, `[arch=…]`) or to another setting's value
  (`$(…)`, but `$(inherited)`). The spec is read by libyaml, the parser xcodegen reads it by (through Yams): a value
  whole, over any lines, an alias as its anchor's value, a merge key's (`<<`) keys as the mapping's own and a key ending
  in `:REPLACE` as the key it replaces; a spec that does not parse, or writes a key twice in one mapping (of which
  xcodegen takes the later), is refused at the line its parser names. On macOS, where Xcode is, each spec is generated
  by xcodegen into a folder of the run's own (without its packages, which give none of these settings and whose
  `Package.resolved` xcodebuild would write in the repository; derived data kept there, the checkout left as it was),
  and every target, in every configuration, must resolve by `xcodebuild
  -showBuildSettings` to these settings, best written once at the top of the spec:

  ```yaml
  settings:
    base:
      SWIFT_VERSION: "6.0"
      SWIFT_TREAT_WARNINGS_AS_ERRORS: YES
      SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY: YES
      SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY: YES
      SWIFT_UPCOMING_FEATURE_INTERNAL_IMPORTS_BY_DEFAULT: YES
      SWIFT_STRICT_MEMORY_SAFETY: YES
  ```

  `SWIFT_SUPPRESS_WARNINGS` in any value but `NO` or none, `SWIFT_WARNINGS_AS_WARNINGS_GROUPS` with any group,
  `SWIFT_EXEC`, an `OTHER_SWIFT_FLAGS` that holds anything but compilation conditions (`-D NAME`) and Xcode's own flags
  of a test bundle, and a Swift file's own `compilerFlags` are refused. A step's `xcodebuild` given one of these
  settings, or `MACOSX_DEPLOYMENT_TARGET` or `IPHONEOS_DEPLOYMENT_TARGET` (conditioned too), `-xcconfig` or
  `XCODE_XCCONFIG_FILE` is refused as it starts, after `env` or `xcrun` too, and so is one in a shell's line, whose
  words OneGate does not read. On Linux `one-gate test` says the settings are left to a run on macOS. The settings are
  what is held, not every warning: Swift 6.4.2 leaves a warning what the compiler itself holds down to one, as a main
  actor's method or property used outside that actor where its type is of an SDK's Objective-C (`NSApplication`) or
  marked `@preconcurrency`. No flag or setting makes that one an error, a package's `.treatAllWarnings(as: .error)` and
  `-Werror <group>` neither, so a build passes with it.
- `tests-run-together`, which is coming, as `one-owner` is (above): a test target, but one of UI tests, which share the
  screen, whose tests run one after another in a scheme that an `"xcodebuild-test"` names, where nobody said why. Such
  tests hide each fault that shows only as they run side by side: a value two of them share, an order they lean on, a
  race of the app's own. The first runs without it fail for such tests, each of which is mended and not put back in a
  row. xcodegen writes `parallelizable = "NO"` for a target of a `project.yml` that leaves `parallelizable` out, or
  gives it a word that is no boolean (`"true"` in quotes, `1`), and this is refused. The finding gives both ways to
  write it:
  - a test plan (`.xctestplan`) in place of the scheme's test targets, which leaves the word out, so that Swift
    Testing's run together in one process; the finding holds its text. Beside a plan Xcode reads neither the scheme's
    own test targets nor its environment variables;
  - `parallelizable: false` with the reason in a comment, on its line or the line above it or above its target, as the
    tests may share what the process or the machine has one of (a Keychain service, a server). One with no comment is
    refused. So is a `NO` in an `.xcscheme` that git holds and the `project.yml` does not write, whose comment stands
    above its `TestableReference`, and a `false` in a test plan, whose JSON takes no comment, so that the reason stands
    with the target's name, in full, beside the plan's path in the `project.yml`. A plan that git does not list at the
    path the scheme names is said, as nothing is then known of its tests.

  `parallelizable: true` passes and is not advised: xcodegen can write `YES` or `NO` alone, and `YES` runs the tests in
  worker processes, of which xcodebuild prints no failure's words. In an `.xcscheme` and in a test plan the word left
  out has the tests run together, and so it is where Xcode makes the scheme itself, so those pass. Not known here is the
  type of a target of another project: UI tests there are given `false` with that as the reason. The `project.yml` read
  is the one in the folder of the project; a scheme that xcodegen writes from a spec elsewhere is not looked at.

- A simulator of a project's own, in any file but a document, `AGENTS.md` excepted, as an agent follows it: `xcrun
  simctl` with `create`, `clone`, `boot`, `erase`, `delete` or `shutdown`, or a variable in the verb's place, its words
  a list or a line; `bootstatus -b`, which boots; and an xcodebuild `-destination` that picks one by `name=`. A line
  that is a comment is not read. A step's program is refused for the same as it starts, its words resolved by then, and
  so is an xcodebuild that tests on `iphonesimulator` with no destination. `"simulator"` or `one-gate simulator` gives
  one; what is done on it (`simctl install`, `launch`, `spawn`, `ui`, `reboot`, `bootstatus` with no `-b`, which waits
  for it) is the project's.

The files checked are every file git lists, tracked or not ignored, but those no one writes by hand, as
`filesWrittenByHand` in Sources/OneGate/Standard.swift says: one whose first line says so (`// Code generated … DO NOT
EDIT.`, read by `isGenerated` in Sources/OneGate/Standard.swift), one published minified (`.min.js`, `.min.css`), a
submodule or a clone within, whose files are its own gate's, a symbolic link, one whose `filter` attribute is
`git-crypt`, as a refusal would print a line of the secret where the checkout is unlocked, one in a hidden folder (but
for a simulator, and who decided a thing, looked for there too) and one in a `testdata` folder. A `Package.resolved`
with a `Package.swift` beside it is looked at all the same where it is a link, in a hidden folder or git-crypt's, as
SwiftPM reads it there; one in a `testdata` folder or a frozen one is not. `one-gate format` lays out none of the files
left out, so a record a program writes keeps the form it was written in by that first line. The standard's pass is
recorded for the tree, so a run on files that met it checks nothing again.

### The two runs

A step's `reads` are its prerequisites, as a Makefile's are: listed by the gate's writer, and a step that lists too few
is skipped when what it tests changed. So a gate has two runs:

- `one-gate test`, before each commit: each test step that has not passed for the files it reads, and every check of
  each part that is not skipped whole; nothing where `one-gate test --all` passed for the tree as it is on this system,
  whatever tools the machine has by now. A part is skipped whole, in one line that names its checks and steps, where
  each of them has passed for what it reads, or is a step left to `one-gate test --all`. Where one is to run, every
  check of the part runs: a check makes what a later one or a step takes, as a build does, and nothing says which, so
  none is left out by itself. A check's pass is therefore also of the files that the checks before it read, and no part
  takes what a check of another part makes, as that part may have been skipped, and what lies there then be of another
  branch: the passes are the clone's, and a build folder is not. Where the words tell it, by `--skip-build`, by the
  folder that `swift build --show-bin-path` prints or by the path of a program in a package's `.build`, an entry that
  runs on the build of another part's check, which no entry before it in its own part makes, is refused with both named,
  where that part may be skipped, or stands after its own. So is one that runs on the build of an earlier step with
  `"reads"`, of its own part or another, as a step is skipped by itself too: a step of its own part it names in its
  `"needs"`, by which that one runs first. One that runs on a build which its own part makes only after it is refused
  too. An entry with `"only-in-all"` is held to all three, as `one-gate test` runs it where it failed for the last
  commit's files. The builds seen are those that the words of an entry make, in a shell's line too, by the folder that
  its `cd`, `pushd`, `popd` or `env -C` goes to, and what it starts by `"$@"` by the one it is in there; one that a
  script makes is not, and is written as a check of its own. A check with no `"reads"`, or a step that says
  `"always-runs"`, keeps its part from being skipped; where no step is to run, the run names the checks that keep it so.
  The list of a package's tests (the check `test-list`) goes with the part, and is asked again once an entry that runs
  tests of the package changes, or a file that one of them reads, one with `"only-in-all"` too. Of an entry left to the
  other system it goes by the written `"reads"` alone: what `"reads-its-sources"` adds to them is known there, so a new
  test in it that no entry runs is told by that system's runs, and here by `one-gate test --all`. What a step passed for
  is kept in git's folder, by the files' contents, so it holds on every branch and worktree of the clone, and after a
  run that another step failed: once that is mended, only what the mend touches runs. What `one-gate.json` says of the
  step and of those it rests on is read too, and nothing else of that file; but a step with no end kept, below, runs
  where any of that file changed. A step's pass is of the counts of what every step goes through and of what one of its
  kind (`"run"`, `"swift-test"`) does, and of the kinds of what it rests on: the checks of its part, and the steps it
  needs. They stand in Sources/OneGateSteps/TableOfCounts.swift with what their last change made stricter. So a pass
  stands under another version of OneGate, which the line of a skipped step names, until one that raised a count of its,
  or took one back, as after a revert: a step that runs for that alone says so, with what is stricter now or which count
  went back, once for each. A pass is of the Swift too, and of the version of each tool that OneGate starts itself for
  the step or for what it rests on: the Node of `"node-test"`, the Java that starts Gradle or detekt, the Xcode of
  `"xcodebuild-test"`. It names each by the part and the step it was started for, as two steps may each have a Java or a
  Node of their own, and a step goes by its own and by those of what it rests on, but for what is left to the other
  system. A program that several steps start alike is asked once in a run, and a step that runs since one is another
  says which. The pass of `one-gate test --all` names as many as `bytesOfToolsAtMost` in
  Sources/OneGateSteps/ToolsOfSteps.swift lets it, and says how many it leaves out: a step of one left out runs where no
  pass of its own is kept. Where no program of a tool is found, as `node` in a shell that no login's file set up, a pass
  stands whatever version it names, and the line of the skipped step says so; a step that has to run fails there, but
  one whose `"under"` brings the tool passes, and its pass serves no later run. Where a tool answers with no version, or
  its question holds `{folder}` or `{udid}`, which stand for nothing before the step runs, its version is not known: the
  step runs each time, its pass serves no later run, and its line says why. What a `"run"` starts nobody knows, nor what
  an `"under"` puts before a tool: its writer names in `"reads"` the file that pins that version (`.nvmrc`, `mise.toml`,
  a lock), and where none does, a new version of it runs no step again before `one-gate test --all`. A step with no end
  kept is skipped too when nothing it reads changed since the last commit every step passed for on this system, by a
  pass that has its counts and tools, whichever version gave it: the newest of HEAD's last commits, as many as
  `commitsLookedBack` in Sources/OneGate/Record.swift, whose pass this clone recorded or origin has a note of, its notes
  being fetched, for some two seconds, where they may tell of a newer one. Where none has the counts and tools of every
  step, the run's first line and its last name the newest, and each tool that was another, as where the image of
  `one-gate test --all` has another Java than the machine. With none, as on a system the gate was just given, each step
  runs that has no pass of its own. One that failed when it last ran for the files it reads runs until it passed on this
  machine, or in the container of a later `one-gate test --all` with the Swift and the tools that it failed with, a step
  that says `"always-runs"` runs each time, and a tree that may not be the files runs every step. It records what each
  step passed for, and no pass of the tree, as a step that names too few paths would be skipped unseen. So a step may be
  skipped beside one that runs, and needs nothing another step made: what two steps share is made by a check, or by
  whichever of them needs it first. Its last line names the steps it skipped, and the checks of a part it skipped whole,
  which the commit's `Untested:` then names, and says how many commits came since that last pass of every step.
- `one-gate test` begins once the machine has `memoryForARun` in Sources/OneGate/Memory.swift free, and waits for it
  itself, saying so, as long as `waitForMemory` in Sources/OneGate/Memory.swift waits. The check is at the start alone:
  a run takes more later, and several begun together each see the same free memory.
- `one-gate reads`, on Linux, tells a step that lists too few before a change breaks what it tests, and a check that has
  `"reads"` as well: it runs every check and step once more under `strace`, the `"refuse-lines"` one after another, and
  refuses one that opened a file of the repository its reads do not name, or ran the tests
  of a Swift target built of one, as swift test's own build system names its programs, each file named: a target is
  built of what `"reads-its-sources"` would add for a step that names it. The packages of a `package-lock.json` that `one-gate test` installs
  before the first step ("The standard", above) are installed before the trace,
  and git's index is refreshed, so that a step's `git status` opens no file for it: of a file changed and not staged it
  still does, which is told, as no open of git's is left out. `one-gate due` names it for a commit that passed, where `one-gate.json`
  changed since the last look, or once `readsHoldFor` in Sources/OneGate/MainsNotes.swift has passed. It is no part of a pass: a
  program may end otherwise when it is traced, so a step that fails there is said and judged by what it opened till
  then. It does not see a source that a build had no need to read again, as it was built before, a file read by a
  container, over ssh or by a service that runs already, a folder listed and not opened, what another build than Swift's
  put into a program before the step, tests chosen by a filter that names no target, nor a step macOS alone runs: of
  those, `one-gate test --all` tells once one fails. A process has one tracer only, so in a process that is traced
  already it refuses before it runs a step, and names what traces it. A test that starts a tracer of its own fails under
  it for the same cause, and is to be skipped where `TracerPid` in `/proc/self/status` is not 0, with the reason, which
  the step's line then says. So `one-gate test` in a process that is traced runs every step, records no pass of any, and
  says what traces it. `one-gate test --all` goes by the passes recorded and records its own there too, as docker's
  daemon starts its container and nothing traces the tests in it. Where it runs the steps in the traced process itself, as
  in a container already, it goes by none, records none and keeps no times. With `--note` a process that is traced is
  refused before anything runs, wherever the steps would, and so with `--unattended`: it ends with 77, notes nothing and
  names what traces it, as what is noted on a commit is to come from a run that nothing traces.
- `one-gate test --all`, run by a timer of a machine of one's own, or for Linux on GitHub's machines ("Where the full gate
  runs", below), and by hand before a release and before a library's tag: every check and test step, and a pass recorded.
  With `--give-way` it ends, recording no pass, once another run waits for its checkout or for the gate's `"lock"`, and so
  does `one-gate reads --give-way`. A
  step it fails that reads none of the files changed since that last pass was skipped by every run since, and it says
  so, but where a tool of the step is not found, as it may fail for that alone: when the failure comes from one of those
  files, the step's `reads` miss the path its test reads, and that path is added in the fix. It says so of a check with
  `"reads"` too.

### The container of a full run

On Linux `one-gate test --all` runs the standard and every step in a container made for that run and gone after it, so
that a package no file of the repository names is missing there, whatever the machine has. `one-gate test` runs on the
machine itself. The repository names the system and the packages in `one-gate.Dockerfile`, a Dockerfile as Docker has
it, with nothing of OneGate's in it. It is built from no file of the repository, so a `COPY` or an `ADD` that names one
is refused: a line takes what it needs from an image, an address or its own text. Every line of it is run anew in every
run, and the image is deleted with the container, so a package is of the day it runs, as on GitHub's machines:

```dockerfile
FROM swift:6.4.3-trixie
RUN apt-get update -q && apt-get install -qy --no-install-recommends curl python3 && rm -rf /var/lib/apt/lists/*
```

- It has `one-gate` itself on its PATH, the program that started it, so a step may run a subcommand, as `one-gate
  gradle`.
- It needs `curl`, by which OneGate fetches its pinned tools, and, where the repository has Python files, `nodejs`, as
  the standard checks them with basedpyright, which runs on node, and `npm` where it has a `package-lock.json`, whose
  packages the standard installs. A run with no such file is refused with the text to write, and a program that is not
  there with the line its package belongs in, by the package's own name where it is another than the program's
  (`debianPackages` in Sources/OneGateSteps/Programs.swift). That is a program a step starts: one a test starts itself the
  gate never sees, and it says its own refusal.
- It holds the checkout's files as they are, uncommitted ones too, with the clone's history, at the path they have on
  the machine, and the files git ignores that `LABEL one-gate.reads` names (below). Of the machine it sees nothing else:
  no other file of the home folder, no key, no service, and no docker, so a step that needs another image's programs
  copies them from it in `one-gate.Dockerfile`. A package read by ssh is fetched before it starts, with the user's own
  key, which stays outside. SwiftPM in the container takes it from what was fetched, and asks its address nothing, only
  where the `Package.resolved` that names it is of the manifest beside it that the container's Swift reads, which the
  standard asks (above) of each but one in a `testdata` folder and a frozen one. What is fetched is what that file names,
  whichever manifest the machine's Swift reads.
- What stays on the machine after it: Swift packages, OneGate's pinned tools and its jars as fetched (in the clone's git
  folder, so no other repository's run reads them, and the next run of this one fetches none of them again), what failed
  programs printed (`~/.cache/one-gate/failures`), and the pass and the times, recorded in the
  clone for the Swift of the container, and what its steps ship ("What ships", above), kept in the clone. Everything is
  built anew.
- It has the memory limit of the session that starts it, where one is set on its cgroup, and says so as it begins: a
  container is started by docker, outside that session.
- No process in it leaves a core file, whatever the machine's `kernel.core_pattern` says: its limit of one is 0
  (`limitsOfARun` in Sources/OneGateSteps/StartedInAContainer.swift), so a child that a test crashes on purpose puts no
  new file into the checkout.
- A signal to the gate, as `--give-way` sends itself, ends the container with it. The gate outside says which step the
  one inside was in; the one inside says its own lines too, but in a container systemd boots, where no signal reaches
  it.
- It stands in the systemd slice of the user who started the gate, `user-<uid>.slice`, beside each login session of that
  user and beside their systemd manager, which holds all of their services and what `systemd-run --user` starts. So what
  this user does in those meanwhile goes before it: where processors are short it has less than one login session that
  could use them all, or than everything under the manager together where that could, by the weight
  `standingOfAContainer` in Sources/OneGate/Container.swift gives it, and alone on the machine it has all of them. All
  else is weighed against the slice as a whole: another user's work, and what stands in `system.slice`, a service of the
  machine's that runs as this user and another container of theirs among it. Memory is taken from it before any other
  work. So a run on a busy machine takes longer than on an idle one, and a test that passes only when it is quick fails
  there. A limit set on that slice, as systemd's own of its tasks, holds the container and the user's other work
  together. Where docker's cgroup driver (`docker info --format '{{.CgroupDriver}}'`) is not `systemd`, the container
  cannot be put into that slice: it then stands outside the user's work and may take the processors from it, and the run
  says so as it begins.
- The steps run as the user who started the gate, by number, named `gate`, with each `ENV` of the file.
- `LABEL one-gate.boots=systemd` boots it by its own systemd, for a step that starts units: the file then installs
  `systemd`, `systemd-sysv` and `dbus-user-session`. That takes rights near the machine's own, so it is for the
  repository's own code alone. Nothing is started in it until its systemd has given its root cgroup the controllers of
  memory and tasks, read from the machine: a process standing in that root as systemd boots leaves the user's manager
  without them, and then no unit of a step is held to its `MemoryMax` or `TasksMax`. A manager that lacks them all the
  same is refused, as systemd needs to be the container's first process.
- `LABEL one-gate.reads="data rom.bin"`, on a line of its own, names files and folders of the checkout that git ignores,
  as no commit may hold them, by the `.gitignore` the repository has: the steps read the machine's, and cannot write
  them. Such a run shows less than one without: a file missing from the repository is named there and not refused.
  - A worktree git added holds none of the main checkout's ignored files: a path it
    lacks is read from the clone's main checkout, and the run says so. A run that runs the steps on the machine
    (`one-gate test`, `one-gate test --all` on macOS, `one-gate reads`) links each such path to the main checkout's, and
    the links stay, for the later runs there. git ignores no link by a folder's
    pattern (`data/`), and one it does not ignore would go into the tree the run records, so such a run in a worktree
    asks `/data` in `.gitignore`. A link to the same path of the main checkout is read as the main checkout's, whichever
    run left it.
  - A path that is a symbolic link, or lies under one, is refused: it would show the container a path of the machine
    that the repository does not name. A tool the steps run is installed by `one-gate.Dockerfile`, by its release's
    address and checksum where Debian has no package of it, so that its version is the repository's; data no commit may
    hold is put in the checkout itself.
  - GitHub's machines have no ignored file, so such a gate has its full run on Linux on a machine that holds them, as
    `one-gate due` names it: `one-gate test` refuses a `.github/workflows/gate.yml` that runs it on Linux beside the label.
- `LABEL one-gate.devices="/dev/kvm"` gives the container those devices of the machine, as an Android emulator needs
  KVM, and puts the steps' user in the group of the machine that may open each, by its number. A run on a machine that
  lacks one is refused before a step runs. GitHub's Linux machines have `/dev/kvm`.
- A program no Debian package holds, as the Android SDK, is installed by the file from its release's address and
  checksum, as any tool is: its command-line tools' zip, checked by `sha256sum -c`, then their `sdkmanager`, which
  checks each package it fetches against the repository it reads, with `ENV ANDROID_HOME` naming where. Java is Debian's
  `openjdk-21-jdk-headless`. As every line runs anew in every run, what it downloads is downloaded each full run.

### How a run ends, and what it records

- Each line is written at once, what passed to standard output and what did not to standard error, so a line said is in
  the log though the gate is killed after it.
- `one-gate test --all` runs every check and every test step, unless the tree of the repository's files (uncommitted and
  untracked ones too, the tree their commit would have) already passed the same parts on this system: it then says so
  and runs nothing. A pass is recorded for the tree in git's own folder (`gate-records/<tree>`), which the clone's
  worktrees share, with the system, the Swift on the PATH and OneGate's version and build, so another of any runs the
  parts again. On Linux the Swift is the container's. Where `one-gate.Dockerfile` fixes it, as the image is made from
  Swift's own by a full version or a digest (`FROM swift:6.4.3-trixie`), a pass of any Swift counts and is found before
  the image is built. Where it does not (`FROM swiftlang/swift:nightly-main-trixie`, or `FROM debian:13` with a `RUN`
  that installs Swift; `whatFixesNoSwift` in Sources/OneGate/Container.swift tells), the image is built first and asked
  for its Swift, and a pass of that one alone counts. Whether the file fixes the Swift is read from the `FROM` that
  the last stage begins with alone, through the names of earlier stages: a `RUN` or a `COPY --from` that puts another
  Swift over that of a `FROM swift:6.4.3-trixie` is not seen, and a pass of any Swift counts there too. A `FROM swift:`
  whose tag names no full version (`swift:6.4`), or whose digest an `ARG` gives, is refused, as it moves to another Swift while the files stay (`refuseASwiftImageThatMoves`, in that file too). A pass
  while files changed is recorded for no tree. Deleting the record runs the gate again. A tree that may not be the files
  (a repository inside them, a submodule or a clone, a file git is told to take as unchanged, or one it cannot add) has
  no record read or written; on Linux `one-gate test --all` refuses it, as
  its container is given the tree.
- A program runs for `"stops-after"` seconds at most, `programTimeBound` in the library ProcessRunner unless given, and
  `"stops-when-silent"` ends one that printed nothing for so long: it is ended with every process it started, and what
  it printed is kept, as one waiting for a lock another process holds or for a thread blocked for good would hold the
  gate without end. Of a `"swift-test"`, which is to write the key (this version takes one without it and says so as
  the step runs; the next refuses it), silence is that of its tests: none began or ended in Swift Testing's event stream
  for so long (above), and its value is less than its `"stops-after"`. No other runner tells
  OneGate of each test while the step runs: an `"xcodebuild-test"` and a `"run"` are held by the silence of what they
  printed and by `"stops-after"`, as what xcodebuild prints names a test's beginning with no instant of its own, and the
  tests of Vitest, pytest and Gradle are left to the bounds their runners set one test.
- A program that failed is told by the lines that say why, which `why` in Sources/OneGateSteps/Programs.swift picks, then how
  it ended and the entry's `"fix"`. All it printed is kept in a file of `~/.cache/one-gate/failures` for as long as
  `failuresKeptDays` in Sources/OneGateSteps/Failures.swift says, named in the refusal's first line, so a failure is read
  after a run that passed. A failed run on GitHub's machines keeps that folder as its artifact `failures-<system>`,
  beside `failed-<system>`, the end of what the run printed.
- SIGINT, SIGTERM, SIGHUP and SIGPIPE (the reader of its lines is gone, as of `one-gate test | head`) end the gate.
  Every program of its work is asked to end, at a SIGINT by a SIGINT and at any other by a SIGTERM, as a program may
  ignore a SIGPIPE, or read its settings anew at a SIGHUP, and run on. It is killed after `timeToEnd` in the library
  ProcessRunner, the run in a container after `timeARunInAContainerHasToEnd` in Sources/OneGate/Container.swift, but one in a
  container that systemd boots (`LABEL one-gate.boots=systemd`) after `timeToEnd` too, as `docker exec`, by which it was
  started, gives the signal to nothing in there: that run ends with its container, its own cleanup undone; what those started
  in groups of their own is asked and killed after them the same way, a server a step left running too. What the gate made
  (a folder, a simulator, a container) is deleted, no part runs after it, and it ends with 128 and the signal's number,
  the status a shell gives that signal's end. A program that deletes what the gate made (`docker rm`, `simctl delete`) is
  asked nothing at the first signal, also where it runs already, and ends by itself or at a bound of its own, which a
  signal shortens so that the gate has ended within `graceOfAGate` in Sources/OneGateSteps/Programs.swift: what there is no
  time to delete is told as left, and a later run deletes it, but for a ref that a note was built in, which no run looks
  for: `git update-ref -d <the ref>` deletes it. A gate that `--unattended` started is killed that long after
  it was asked to end. A SIGINT or a SIGTERM after the first signal, whichever that was, kills every
  program and ends the gate at once, the cleanup undone; a SIGHUP or a SIGPIPE after it does nothing, as a terminal that
  is closed may send two SIGHUP.
- A line of the gate's own that cannot be written, as where the disk is full that holds the file its output goes to, ends
  the gate as a SIGTERM does, so that it records no pass whose lines nobody can read: why is told on the other of
  standard output and standard error, with the line. A pipe whose reader is gone is the SIGPIPE above.
- A gate that a signal ends says so in its errors, in two lines. The first comes at once: the signal, the process that
  sent it and its command, where the system names one, and how long the gate had been in which step, check or other
  work. The last comes when all is cleaned up: which programs the signal ended, and which had to be killed; which
  simulators, containers, images, folders of parts and of runs, and packages half installed were deleted;
  which of these are left, and which refs a note was built in, folders of reviews and units of reviews, with why or with
  the command that takes it away; and what had been recorded as passed before it. SIGPIPE has no first line, as its reader
  is gone. SIGKILL can be told by no program: a run whose output stops with neither an end nor these lines was killed so,
  or its machine stopped; a simulator, a container or an image it made is deleted by the next run that makes one, and its
  temporary folder by the next run that makes one ("The temporary folder of a run", below).
- On Linux a program starts with a score high enough that the kernel kills it first when memory runs out
  (`scoredToDieFirst` in the library ProcessRunner), and all it starts with it, so that a test dies and not the session
  the gate was run from. A check or a step that fails says how many processes the kernel killed for memory meanwhile.

### The temporary folder of a run

Every run of a subcommand but `version` makes one folder in the machine's temporary folder and gives it to all it
starts for theirs, by `TMPDIR`: checks, steps, builds, the tests' own programs, the compiler, and OneGate's own files. As
the run ends, by a failure or a signal too, the folder goes with all that was left in it, so no test and no SwiftPM fills the
machine's (each start of `swiftc` leaves a folder `TemporaryDirectory.*` there, and each SwiftPM command some of them and
lock files). A gate that a step starts makes its own beside that of the gate around it, as it may outlive that one, and
in a folder that the step names by `TMPDIR` where it does. `inAFolderOfTheRun` in
Sources/OneGateSteps/FolderOfTheRun.swift says the rest.

- Its path is `<temporary folder>/og-<six letters>`. It is that short for the sockets that tests make below it, whose paths
  the system bounds; `aSocketsPathHasRoomBelowTheFolderOfARun` holds how many bytes are left.
- On macOS Foundation asks the system for the temporary folder and reads `TMPDIR` only where the system has no answer, so
  a run also sets `DIRHELPER_USER_DIR_SUFFIX` to its folder's name, by which the system answers with that folder. It is in
  no manual. The system answers with a folder of that name in the user's cache folder too, which the run makes and removes
  with the other: `swiftc` keeps modules there, so the first call of a run that takes no other place for them is slower
  by a second or two. A run in a folder that a step names by `TMPDIR` sets no such name.
- A run that was killed leaves its folder. The next run of any repository removes it, and `one-gate test` alone says
  how many it removed, as another subcommand's errors may be a program's to read. One that cannot be removed whole, as
  a container left a file of root's in it, is told by each `one-gate test`, until somebody has removed it: with the one
  command that does, where all that is in it was looked at. No command is told where not all was, as where a container left
  a folder of root's that this user cannot read: a mount may stand there that nobody saw, and root's `rm -rf` would empty it.
  Its reader runs `mount`, ends each mount below that folder with `umount`, and only then removes the folder with `sudo`.
  Nor is one told where a folder is to stay in it, for its reader to look into: that one is named, and what else is
  left is removed by itself. On macOS 27 a folder `TemporaryItems` in it, which Foundation makes to write a file whole, may be
  listed and removed by a program with Full Disk Access alone, its own or that of the program it was started by (Terminal,
  or sshd where Remote Login gives it to remote users). A run without it leaves the folder with that one in it, says so once,
  and the first later run that has it removes it. What runs there are is told by a folder beside theirs, `one-gate-runs`, on Linux with a hyphen and
  the user's number after it, as all users have one `/tmp`: it has a file for each run, which the run holds by a lock
  that the kernel lets go as the run ends, with the device and the inode of the folder that the run made. That folder
  alone is removed. One of its name that is another by them, a program's or the run's own after a restart that numbered
  the devices anew, stands, and each `one-gate test` names it with the command that removes it, until somebody has.
  Nothing else of the machine's temporary folder is looked at.
- What is removed is the folder's own: a link in it goes and what it names stays, a mount in it is left with all it
  holds and named, with the `umount` to run, a folder that stands more than a thousand folders deep is left and named, and
  a folder whose rights a program took away is given them back first
  (`removeFolder` in Sources/OneGateSteps/RemovedFolders.swift).
- A folder that a failure names as left, for its reader to look into or to delete, stays, and the run's folder around it,
  until it is deleted by hand.
- A step that removes the folder itself (`rm -rf "$TMPDIR"`) fails, and each after it is refused by its name: it is not
  made again. So does one that removes the one in the user's cache folder on macOS.
- Where a check or a step left more entries there than `entriesLeftUnsaid` in Sources/OneGateSteps/EntriesLeft.swift, the
  part says how many as it ends, with what the most of their names begin with. It fails nothing. What the Swift toolchain
  itself leaves there, by `namesOfTheToolchain` in that file, is not counted, as nobody but the toolchain can mend it.
- **A step keeps nothing there from one run to the next**: a cache goes to a folder of its own, as one of `~/.cache`.
- **A program that a run starts and that goes on after it**, as a server that is left running, loses its temporary folder
  as the run ends: it is given another by its own `TMPDIR`. On macOS it is started without `DIRHELPER_USER_DIR_SUFFIX`
  too: where it asks the system for its temporary folder after the run, the system makes the run's anew, which root alone
  can remove then.
- A step that names `TMPDIR` in its `"environment"` keeps its own, which is not removed. On macOS Foundation then answers
  that step's programs with the user's own temporary folder, as it does wherever no run gives one.
- SwiftPM reads a package's manifest anew in the first command of a run, as it keeps what it read by the environment too:
  some tenths of a second for each package. Nothing is compiled anew for it.
- A step that opens a folder of its own `mktemp -d` to another user of the machine, as for a server that runs as a user
  of its own, has that user refused ("Permission denied"): the run's folder around it is open to the user of the run
  alone. Such a step makes it outside, as by `mktemp -d /tmp/kite.XXXXXX`, and removes it itself.
- macOS's own `mktemp`, `getconf` and `xcrun` go by neither variable, and make theirs in the user's own temporary folder.
  `mktemp -d "${TMPDIR%/}/kite.XXXXXX"` makes one in the run's on both systems. A program in a simulator has the device's
  own temporary folder, which goes with the device.
- What `TMPDIR` does not reach stays as it was. A path that a program writes as `/tmp/…` itself is in the machine's
  `/tmp`, so two steps can still agree on one. Java on Linux reads no `TMPDIR`: Gradle, detekt and ktfmt have `/tmp`
  for theirs, where no `-Djava.io.tmpdir` gives them another. On macOS Gradle is started without
  `DIRHELPER_USER_DIR_SUFFIX`, as its daemon goes on after the run and would keep the run's folder for its own: it and
  the tests it runs have the user's own temporary folder.
- In the container of a whole run the machine's temporary folder is the container's own `/tmp`, which goes with it. The
  gate there makes its folder in that, for the same count of what a step leaves.

### Gradle and detekt

`one-gate gradle`, a `"gradle-test"` and a `"gradle-detekt"` start the project's wrapper with OneGate's init script.
Once every project's own build file has run, it sets every detekt task to OneGate's configuration, on top of detekt's
defaults and with every rule on but what that configuration says off, each with its reason (`allRules`; a test reads
the rules the pinned detekt ships from its jar and holds the configuration to them, so a new version of detekt decides
on each new rule), with no baseline, no exclusion, no finding let pass (`ignoreFailures`, `failOnSeverity`) and no rule
set turned off, and every Kotlin compilation to warnings as errors with the extra warnings, none suppressed
(`suppressWarnings`, `-nowarn`, `-Xsuppress-warning`, `-Xsuppress-version-warnings`). Each value is then held: a project
that sets one later fails its build, naming the property. It also fails a build that holds a library module (an Android
library, or a Kotlin JVM module without the application plugin) without `explicitApi()`. A project writes none of them.

Gradle started any other way by a step, and detekt's program with any words but OneGate's, are refused as they start,
after `env` and in a shell's line too, with the entry to write. Where no Java runtime runs they are refused as they
start, naming that, so a step's fix is not shown for a Gradle that never ran. OneGate's own ktfmt and detekt are jars
pinned by their SHA-256, in `~/.cache/one-gate/jars`.

### Simulators

`"simulator"` and `one-gate simulator` give a simulator of the device named, on the newest iOS this Mac has that runs it
or, for the command, the one asked for, made and booted for that work alone and deleted once it has ended, passed,
failed or ended by a signal, so no run meets what another left or shares one with it. It is a copy of the one simulator
the Mac keeps for that device and iOS, `onegate-settled-<device> <version>`, which is off and which nothing else boots:
a new simulator is at work of its own for some two minutes, its first touches seconds late, and a copy of one that has
done that work is not. The first run to need it makes it, which takes some minutes, once, and the others wait; one
booted since by anyone is deleted and made again, and a run that cannot copy it has a new one, each said. The work is
given one once `simctl bootstatus -b` has answered and `simctl list` shows it booted: one it shows off is refused, and
one the work ended with off is said. A `simctl` that has run for `secondsUnsaid` in Sources/OneGateSteps/Simulator.swift is
said, and one that hangs is ended. A run's own is named `one-gate-<project>-<checkout folder>-<digits of its
own>`, and held by a lock of that name in `~/.cache/onegate/simulators`, which the kernel lets go when the gate ends, however it ends:
one a killed gate left is deleted by the next run on the Mac that makes one, and no simulator without such a file ever
is. `onegate` and `one-gate` share that folder, the settled simulators and the turn below while both are on a machine
(Sources/OneGateSteps/SharedByBothPrograms.swift). Apple's service may make one after the `simctl` that asked for it was ended with no answer, by a signal or at its bound:
the run says that one may be left, in its last line too where a signal ended the run, and a later run that finds it
deletes it. The last run to look for it is the first later one that finds one of its name, or the first run that finds
none once `deviceToolBound` in Sources/OneGateSteps/Simulator.swift has passed since it was asked for, or, where `simctl` ended
with no answer, since then: one made after that stays. The run may say that one may be left where none can come, as it
counts the tries that asked and those with no answer and not whose simulator it deleted; and what a run said may be
left, no later run finds once that run's file in `~/.cache/onegate/simulators` was removed while it ran. One that cannot
be deleted is said.

On a Mac one simulator of OneGate's is at work at a time, whichever repository's gate or command asked for it, as each
takes some gigabytes of memory and a good part of the cores: the next is made once the one before is deleted, and a run
that waits for its turn is told who has it, as one that waits for a `"lock"` is. It is told too how long the program
that the holder runs there has printed nothing, the command's or a step's. A step's bounds begin once it has its
simulator. So a project cannot have two at once: work that has one and asks for a second (a step with `"simulator"`
whose script runs `one-gate simulator`) would wait for itself, so it is refused at once and told to use the `{udid}` it
was given. A step with no `"simulator"` whose script runs `one-gate simulator` waits within its own `"stops-after"`:
`"simulator"` on the step itself takes the wait out.

### Install `one-gate`

`one-gate` goes onto the PATH of each machine, built from a version's tag (`--build-system native --static-swift-stdlib`
on Linux, as a whole run copies it into its container and Swift 6.4's default build system does not link static
Foundation there):

```sh
git clone --quiet --depth 1 --branch v0.60.0 https://github.com/at-least/one-gate.git ~/.cache/one-gate/source-0.60.0
swift build --package-path ~/.cache/one-gate/source-0.60.0 --configuration release --build-system native --static-swift-stdlib --product one-gate # drop --build-system native --static-swift-stdlib on macOS
install -d ~/.local/bin
install ~/.cache/one-gate/source-0.60.0/.build/release/one-gate ~/.local/bin/one-gate
```

Whatever starts `one-gate` has to find it: your shell, a git hook, a timer. Where `command -v one-gate` prints nothing in
a new shell after the install, write this line into each file named here for your shell, and open another:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

- bash: `~/.bashrc` and `~/.profile`, as an interactive shell reads the first alone and a login shell, as ssh's, the
  second. Where `~/.bash_profile` or `~/.bash_login` is there, a login shell reads that one in place of `~/.profile`.
- zsh: `~/.zshenv`, which every zsh reads.

A git hook and a timer read none of them. A hook has the PATH of the program that started git, so it names the program
whole: `"$HOME/.local/bin/one-gate" test`. So does a timer's unit, `ExecStart=%h/.local/bin/one-gate …`, or it has the
folder in a PATH of its own, `Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin`, which a script it starts
that calls `one-gate` by name needs.

Where `~/.local/bin/one-gate` is a link to a program that a script of one's own installs, that script is what installs
the new version: `install`, Linux's and macOS's alike, puts a file in the link's place and leaves the linked program as
it was.

Before an upgrade, the new version's program is run from its folder, `one-gate standard --each ~/projects`: a rule of it
holds every repository of the machine from the moment it is installed, so what it refuses is mended first. What a rule
that is coming finds is mended before there is such a version, as `one-gate standard --coming --each ~/projects` lists
it. The way back from a version that turns out faulty is the version before, installed by the same commands with its
number. A whole run's pass is of the version that gave it, so `one-gate test --all` runs what the faulty one passed
again. A step's own pass stands under the version before too where its counts are the same (see "The two runs"), so
after such a version the run of all is what tells whether each step passes. Which program gave a step's pass, the line of
its file in `gate-records/steps` of git's folder says, by the version and the first digits of the program's SHA-256: a
build of a commit that has no tag yet is told by them from the tag of its version.

A repository with an `onegate.json` has not moved to `one-gate` from `onegate`, the program before it, which stays
installed beside it until each repository has moved. You move it in one commit:

1. Run `one-gate format` in its checkout, with no other work uncommitted, as all is committed at the end. In each text
   file git tracks or would add, those in hidden folders and in `testdata` and generated ones too, it writes `one-gate`
   for the word `onegate` and `at-least/one-gate` for `at-least/OneGate`, says how many lines of which file, renames
   `onegate.json` and `onegate.Dockerfile` by `git mv`, and lays the files out. One that was stopped midway is finished by
   running it again, which first removes the new file that one killed as it wrote may have left.
2. Read what it lists as left, each with its place and why (`WhyLeft` in Sources/OneGate/MoveFromTheFormerProgram.swift),
   and write by hand what is to say `one-gate` there. An "an" before the word is written "a", but not one that ends the
   line before: look at those. Read the whole diff of each file it names as one where `one-gate` stood already, as a line
   of it that was about the program before alone was written too.
3. Run the command it gives for each `Package.resolved` whose manifest it wrote, as `one-gate test` refuses its pins until
   then.
4. Run `one-gate test`, then `git add -A` and one commit of it all: `one-gate format` staged the renames alone.

Until then `one-gate` runs nothing else there that goes by a description, and says what moves the repository and what
runs a branch that is not to move yet; `one-gate due` and `one-gate standard --each` leave such a clone out and say so. A
repository with both files is refused and left out as well, with what to do with the old one. No program runs a gate
there until that is done, and `one-gate due` ends with 75 for it.
What goes by no description (`one-gate private-names`, `one-gate trailers`, `one-gate review`) runs there as anywhere.

### Where the full gate runs

A public repository's `one-gate test --all --note` on Linux runs on GitHub's standard machine, so that no machine of
one's own does it, where the repository has this file as `.github/workflows/gate.yml`. macOS's runs on a Mac of one's
own (below), as GitHub's standard Mac has no Xcode that builds OneGate, and Linux's of a private repository, whose
minutes on GitHub's machines are paid for, on a machine of one's own too:

```yaml
name: gate
on:
  push:
    branches: [main]
permissions:
  contents: write
jobs:
  gate:
    uses: at-least/one-gate/.github/workflows/gate-on-github.yml@released
    with:
      systems: '["Linux"]'
```

- `released` is the branch of OneGate at the newest version GitHub's runs are to take: the workflow builds `one-gate`
  from the tag of its own version.
- `one-gate test` refuses such a file that calls another branch or tag, or the address OneGate had before it was renamed
  (`at-least/OneGate`), which GitHub sends on for no workflow, one that names another system than Linux, or is started
  by a pull request, one that does not parse as YAML or merges a mapping by `<<`, one of a gate that names no Linux, and
  one of a private repository, as GitHub lists the repositories gh is logged in for
  (`refuseAWorkflowOfAPrivateRepository` in Sources/OneGate/Workflow.swift).
- `one-gate test` refuses a public repository on GitHub whose gate names Linux and that has no such file, with the file to
  write (`refuseAPublicRepositoryWithNoWorkflow` in Sources/OneGate/Workflow.swift). Public is one that is not among the
  private repositories GitHub lists, so a private one whose origin has an address from before it moved, which its
  description does not say (below), or that gh's account does not see, is refused too, and the refusal says what to mend
  then; where gh is not signed in, the run says that it is not known and goes on. A repository with `LABEL
  one-gate.reads` (above) is asked for none, as GitHub's machines lack the files its full run needs.
- The run's own token pushes the pass as the note `one-gate passed` reads, and a failure, with the run's address and the
  end of what each system printed, as a note on the commit in `refs/notes/gate-failed`. What a machine of one's own noted
  there of another system (`--unattended`, below) stays in it.
- A branch's runs are one at a time, and of those that wait GitHub keeps the newest; runs of two branches may overlap,
  as one group for the repository would cancel the waiting run of the other branch. A commit whose pass is noted is not
  run again, nor by a schedule a commit that failed, so a workflow may have `schedule: [{cron: "17 20 * * *"}]` (once a
  day) beside `workflow_dispatch:` in place of `push`: a look that finds no new commit costs a minute. A schedule that
  passes over a commit that failed ends as a failure, each day until the commit is mended or a gate of it passes, with an
  `::error::` that says what failed, where the run that failed is or how the note is read, and the command that runs the
  gate anew.
- It is called by a push or a schedule, never on `pull_request`: a stranger's code would run with a token that writes.
- The steps run in the container `one-gate.Dockerfile` makes (above), which names their packages, on GitHub's
  `ubuntu-24.04`; `minutes` is the bound of the run, and `.github/workflows/gate-on-github.yml` here says its default.
- A package from a private repository needs a key, as the run's token reads its own repository alone; only one such
  repository can be read. Its address in the manifest is `git@github.com:<owner>/<repository>.git`, and a public
  package's `https://…`. `ssh-keygen -t ed25519 -N '' -f key` makes the two halves, `gh repo deploy-key add key.pub
  --repo <the package's>` lets the key read that one repository and write nothing, `gh secret set PACKAGE_KEY --repo
  <the gate's> < key` stores it, both files are then deleted, and the job gives it beside `with:`:

  ```yaml
      secrets:
        package-key: ${{ secrets.PACKAGE_KEY }}
  ```
- A gate that needs a service, another machine or a checkout beside its own gets none of them there.

A private repository that is renamed says its former name at the end of its own description on GitHub, which those who
can see the repository alone are shown: `(formerly <name>)`, or `(formerly <name>, <name>)`. It is written before the
rename, as GitHub gives the new name alone from then on: `gh repo edit <owner>/<name> --description "<what it is>
(formerly <name>)"`. A clone whose origin still has the old address is then taken for the private repository's.
`(formerly`, in any case and with any space after the parenthesis, stands in a private repository's description in that
form alone, at its very end: `(formerly in PHP) of birds`, `(formerly <name>).` and the like are refused, with the command
that mends the description where the names can be read, and else with what to put in the name's place, or to say it in
other words where no former name is meant. A name holds a letter or a digit and ends with neither a dot nor `.git`. A name
under another owner, as before a transfer, is written without that owner: a clone with that owner's address is given the
one of now (`git remote set-url origin <address>`). A former name that a public repository of the same owner takes later
is to go from the description, as that one's clones would be taken for the private one's.

What GitHub does not run, macOS's whole gates and Linux's of a repository with no such file, a timer of the machine's own
starts, so that nobody waits for it: it runs `one-gate due`, and then `one-gate test --all --note --unattended` for each
run of its system that this names, in a clone where the commit is checked out. Both are said below. On macOS the timer
runs in the user's own session, as a UI test needs the screen, which a run begun beside it shares.

### A whole gate sent to a machine

`one-gate due` says what is due and `one-gate test --all --note --unattended` runs it, for a timer or a program that sends
jobs to machines (fleet, for one): that one says where and when, brings back what a run printed, and tells the failures,
those of GitHub's runs too, as neither command tells anybody.
Nothing is kept on any machine: what is known of a commit is in origin's notes, so any machine that looks says the same.

`one-gate due --each <folder of clones> [--repository <folder of one elsewhere>]…` looks at each clone once and runs
nothing. It fetches origin's main and origin's `refs/notes/gate*` into refs of its own and moves no branch of the clone:
what `mainOfALook` in Sources/OneGate/MainsNotes.swift holds is origin's to the clone's gates, though origin/main lags.
Two runs of it on one clone are not to overlap, as git refuses one of two fetches that move the same ref. On standard
output it prints a line of JSON for each thing that is due or is to be told, and nothing else; on standard error a line
for each clone, with what is left out and why. Each object has the first three keys, and those of its kind:

| key | what it holds |
| --- | --- |
| `repository` | the name of the clone's folder, a bare clone's without `.git` |
| `origin` | the address of its origin, as its configuration has it |
| `commit` | the whole id of the commit it is about |
| `system` | of a run: the system it is to run on, `Linux` or `macOS`; of `failedOnOwnMachine` and `undecidedOnOwnMachine`: the system it is about |
| `run` | of a run: the command, to be run in a clone with that commit checked out |
| `failedOnGitHub` | of the newest commit with an end on GitHub's machines, where that is a failure: what its note says failed |
| `noEndOnGitHub` | of main's tip: since when GitHub's machines ended no run of main, which moved on |
| `failedOnOwnMachine` | of the newest commit with an end on `system`, which GitHub does not run, where that is a failure: what its note says failed |
| `undecidedOnOwnMachine` | of the newest commit after that end that is due no more on `system`, as its runs decided nothing, and is no failure: what the note of the last of them says |
| `lastPassed` | of a run of the whole gate: the whole id of the newest commit of main with a pass noted on `system`, or `none` where no commit of main has one |
| `lastPassedAt` | beside a `lastPassed` that is a commit: when that pass was noted, in ISO 8601 |

- A whole gate is due of main's tip, on each system `one-gate.json` names there, unless origin has a note of its pass on
  that system, or of its failure: a commit that failed is run again by hand alone, and what is due next is main's next
  tip. Linux's is left to GitHub where `.github/workflows/gate.yml` has GitHub run it.
- A commit whose failure is noted ("Whose a failure is", below) is not due again until it has a pass, and the failure is
  printed until then or until a later commit ended. `one-gate test --all --note`, run by hand in a clone with that commit
  checked out, gives the commit its pass. GitHub's run notes each failure of its gate as the commit's, one at the
  container's image too, as nobody runs it again there.
- A `one-gate.json` that the machine's OneGate does not read is no failure of the commit: `one-gate due` names no run of
  a commit whose file it does not read itself, so where a run it named meets one its machine's OneGate is older than a
  key of the file. Such a run ends as one that could not begin, and another machine may run it, or this one once it has
  the newer version.
- A run that decides nothing of the commit is neither, and ends with 76 or 78 (below). It is noted by itself, a line for
  each such run in `refs/notes/gate-undecided/<system>`, and the commit stays due, while it is main's tip, until
  `undecidedAtMost` in Sources/OneGate/Due.swift such runs of it are noted. So each night a test that fails now and then
  fails first, the run's exit status and last lines tell of it; a night it does not gives the commit its pass; and no
  commit is run each night for ever: once those runs have ended, `one-gate due` prints `undecidedOnOwnMachine` at each
  look, and somebody is to read the output.
- `one-gate reads --note` is due of the newest commit of main that has a pass noted on Linux, the tip or one before it,
  as a main that moves each day may have a tip with no pass at every look. It is due where that commit's `one-gate.json`
  is another than the last look's, or `readsHoldFor` in Sources/OneGate/MainsNotes.swift went by since, or
  `readsTriedAgainAfter` in Sources/OneGate/MainsNotes.swift where that look came to no judgement. Where main's own
  `one-gate.json` does not name Linux, where no commit of main has such a pass, or where that commit has no
  `one-gate.json` that names Linux and that this OneGate reads, it is left out, and standard error says so. The last
  look is the newest line in the notes of main's commits in `refs/notes/gate-reads`, which `one-gate reads --note`
  writes on the commit checked out: `ReadsLook` in Sources/OneGate/MainsNotes.swift has its keys.
- A failure on GitHub's machines is printed at each look until a later commit's run ended, or a run begun again passed.
  One on a machine of one's own is printed so too, a line for each system that `one-gate.json` names and GitHub does not
  run: until a pass is noted on the commit, or a pass or a failure on a later one. It is no run, and the commit is not
  due again for it; where main moved on, the run of its tip is printed beside it. One that GitHub's run noted, before
  main's workflow left the system out, is said on standard error alone.
- A commit that `undecidedAtMost` in Sources/OneGate/Due.swift runs decided nothing of is printed at each look in the
  same way, by `undecidedOnOwnMachine`. As such a run is no end, a failure of an earlier commit is printed beside it.
- Each run of the whole gate says since when main has no pass on its system, by `lastPassed` and `lastPassedAt`, so that
  a machine that never has room for one is seen. The time is that of the commit in `refs/notes/gate/<system>` that gave
  the note as it is.
- That no run of GitHub's ended is printed once `longestWaitForCI` in Sources/OneGate/MainsNotes.swift went by since the
  oldest commit that waits was made: git knows no time of a push, so a commit made long before its push is named too
  early.
- What GitHub's runs came to is printed though main has no `one-gate.json`, or one that does not read, as such a commit
  fails there. A repository whose main has an `onegate.json` and no `one-gate.json` has not moved to `one-gate` yet, and is
  left out whole.
- A clone that cannot be looked at (origin does not answer, there is none, git or OneGate cannot read it or main's
  `one-gate.json`), or whose main holds an `onegate.json` beside its `one-gate.json`, of which neither program runs a
  gate until that is mended, is a line on standard error, the others are looked at, and `one-gate due` ends with 75. It
  ends with 0 where each was looked at, and with 1 where its words are refused and none was.
- It needs a clone of each repository, whose origin answers with no question asked (a key or a token for a private one),
  git, and nothing of Swift. The clone may be bare and may lag: `git clone --bare <address> <folder>/<name>.git` is
  enough, and `git clone --bare --filter=blob:none …` holds no more than what it reads. Two clones of one name are
  refused, and a folder whose name begins with a dot is looked at where a `--repository` names it alone.

`one-gate test --all --note --unattended` runs in a clone, or a worktree of its own, where the commit is checked out,
and whose origin takes the push of a note. What else it needs is looked at before it begins, in this order, and what is
lacking is no failure of the commit:

- on Linux, a process that nothing traces, as strace does
- an origin whose address names the repository
- the files as the commit has them, as how the run ends is noted on it
- a `one-gate.json` that this OneGate reads, and that names this system
- a name and an address for git (`git config user.name`, `user.email`)
- on Linux, a docker that answers
- on Linux, a `one-gate` a container can run: one built with Swift's libraries in it
- free memory, as much as `memoryForARun` in Sources/OneGate/Memory.swift
- a home folder it can keep its output in

With no Swift on the `PATH` none of this is come to, and it ends the same way. All that the gate prints goes into files
of `unattendedLogsInHome` in Sources/OneGate/Unattended.swift, named as each run begins, each with a file `<name>.stopped`
beside it in which the gate says where it stopped, by which this run judges its end. After a failure what failed runs once
more ("Where each try runs", below). The commits
since the last pass noted come first, as they are many after some days with none, and the end of what each run printed
after them (`charactersOfOutputTold` in Sources/OneGate/OutputOfARun.swift says how much), so that a program that keeps
the last lines alone has what a mend begins with: what failed each time, what is wanted, where it is noted, and the files
with the whole output.
That line begins with `All it printed: `, and stands at every end once a run began, a pass too; the output before it may
hold a line that begins so as well, so the last such line is the one. The very last line says how it ended. Its exit
status says the same:

| exit status | how it ended | noted on the commit |
| --- | --- | --- |
| 0 | every step passed | the pass, in `refs/notes/gate/<system>` |
| 75 | every step passed, and origin has no note of it | nothing: `one-gate test --all --note` in the same clone notes it once what the last lines say is mended |
| 1 | both tries failed, and the failure is the commit's (below) | the failure, in `refs/notes/gate-failed` |
| 76 | the first try failed as a commit's failure does (below), and the second passed or found a pass | that, in `refs/notes/gate-undecided/<system>` |
| 78 | a try failed, and the failure is not surely the commit's (below) | that, in `refs/notes/gate-undecided/<system>` |
| 77 | nothing is known of the commit, as the last lines say why | nothing: where a need (above) is lacking, it may run on another machine |
| 128 and a signal's number | a signal ended it | nothing |

Where the note of a failure could not be pushed, the exit status is the failure's, and the last lines say that `one-gate
due` names the commit again. The note in `refs/notes/gate-failed` is one for all systems, as GitHub's run writes it:
each system's under a line `-- <system>`, with what failed as the gate itself says it (`gate: failed at server/unit`).
As a note of a public repository is public, a run on a machine of one's own writes nothing there of what the gate
printed but the names of its steps, and of steps that failed for the crash of another repository's test program alone
that they did, with neither the program nor its report; of a gate refused before its first part it writes which look
refused it, by the words of `LookBeforeTheParts` in Sources/OneGate/LookBeforeTheParts.swift, and its exit status
(`gate: stopped at the standard, before its first part, with exit status 1`); of one refused after its last part it
writes why, by the words of `StopAfterTheParts` in Sources/OneGate/WhereAGateStopped.swift, and its exit status, and no
path; of one that ended at none of these, that and its exit status alone.

A unit that stops such a run sends SIGTERM to it alone (systemd's `KillMode=mixed`): it asks its gate to end by a SIGTERM
of its own, and a gate that got two would end at once, its cleanup undone, and the unit waits longer than 260 s
before it kills it (systemd's `TimeoutStopSec`, launchd's `ExitTimeOut`). A gate has ended within `graceOfAGate` in
Sources/OneGateSteps/Programs.swift, but the end of one that overruns that, and is killed, takes the run as long as
`mostTimeToEnd(endingWithin: graceOfAGate)`, which is those 260 s, and the run says how it ended after that.

#### Where each try runs

A whole gate that nobody watches, `--unattended`'s, is tried twice where the first try fails, and once where that came to
its bound.

| system | the first try, of every step | the second try, of what failed |
| --- | --- | --- |
| Linux | in a container of `one-gate.Dockerfile` | in another, made as the first one's, its image built anew |
| macOS | in the checkout | in the checkout, as the first left it but for a `swift build` that failed |

- The second is of each step that failed, whatever its `"reads"` and `"only-in-all"` say, or of every step where the
  first does not tell which are to run (`stepsToRunAgain` in Sources/OneGate/WhereAGateStopped.swift): a check ended it,
  so that some steps did not run, or it ended before its first part. Beside a step that failed, each check of its part
  runs, the steps it needs, and what `one-gate test` never leaves out.
- On Linux no try runs on the machine itself, as what the machine has by chance would make a step pass there that fails
  for each who has the commit alone: a package that `one-gate.Dockerfile` does not install fails both. Where no
  container could be made, the second try asks docker for one again. It finds nothing that the first one built, so a
  build that failed begins from nothing.
- In the checkout a check that failed and whose words are `swift build` builds from nothing at the second try too: a build
  that goes on from a failed one can pass with nothing changed, though no fresh clone builds. The folder of that build
  goes first, `out` in the package's `.build` or the system's folder there for `--build-system native`, and nothing else
  of `.build`, so no package is fetched again (`deleteWhatFailedToBuild` in Sources/OneGateSteps/BuildFromNothing.swift).
  A check that builds by a script or another program goes on from what the first left, and the run says so.
- The second records no pass, of a step or of the whole, as one that comes after a failure is left to chance, and says so
  (Sources/OneGate/SecondTry.swift). A step that fails in it is recorded in the clone as failed, so that `one-gate test`
  runs it until it passed. That run is on the machine itself: a step that passes by it and fails in both tries needs what
  the machine has, and `one-gate test --all` alone shows it again. A step that passes in the first try of a later whole
  run ends its failure in the clone too, where the container has the Swift and the tools of before (`StepEnd.ends` in
  Sources/OneGateSteps/StepPasses.swift).
- It runs nothing where a pass of every step for the same files was recorded since the first try began, as by a run in
  another worktree of the clone, and that is told as what it is.

#### Whose a failure is

A failure is the commit's where the gate ended by itself at each of its two tries, and each stopped where this table says
that it is (`isOfTheCommit` in Sources/OneGate/FailureNote.swift). The words are those the note has:

| where a try stopped | whose failure it is |
| --- | --- |
| the description, one-gate.json | the commit's |
| the look at GitHub's workflow | the commit's |
| the look for keys and secrets in plaintext | the commit's |
| the look for the plans' reviews | the commit's |
| the look at the commits' trailers | the commit's |
| the look for one-gate.Dockerfile | the commit's |
| the standard | the commit's |
| the container's image | not surely the commit's |
| the fetch of the packages read with a key | not surely the commit's |
| a check or a step | the commit's |
| steps that failed for the crash of another repository's test program alone | not surely the commit's |
| after the last part, as files of the checkout changed while the steps ran | the commit's |
| after the last part, as a file a step ships was written or deleted after its part had ended | the commit's |
| after the last part, as a step left a folder that cannot be removed | the commit's |
| nowhere it names: free memory waited for in vain, a pass it could not record, another error of the gate's own | not surely the commit's |

- A try that did not end by itself is not surely the commit's, wherever it stopped: a signal ended it, as the kernel's for
  memory, or the bound of the whole run did, or its status was over 128, as that of a container a signal ended. A program
  of a step that is killed so, or that reaches its own bound, is a failed step.
- With 76 the first try failed as a commit's failure does, and the second passed. It is 76 too where the second try ran
  nothing, as a pass of every step for the same files was recorded since the first began: the note says whose in place of
  "passed when it ran once more". `one-gate test --all --note` in the clone notes that pass, with no step run again; the
  run whose own try failed does not, as exit status 0 would tell nobody of the failure.
- With 78 nothing is wrong with the commit for all that is known, whether or not a second try passed, so no mend of it is
  wanted, unless the last lines say that the other try beside another repository's crash failed for itself, or the output
  says that a file of it is at fault: a fault of `one-gate.Dockerfile` that keeps its image from being built or its
  container from starting ends so too.
- Some that end with 1 may be no fault of the commit's, as the gate does not tell them from one: a download that fails at
  both tries in a step or in the look at the standard, which fetches OneGate's pinned tools and jars and a project's npm
  packages; a look that asks GitHub, by a `gh` signed in as an account that does not see a private repository, or for a
  description whose `(formerly` is refused ("Where the full gate runs", above); and on macOS a crash report of
  which nothing tells whether it is of the tests, or an old one dated anew, or a crash that macOS's log tells of with no
  report and of which it is not known whose it was, or a UI test that failed for such a crash (`"xcodebuild-test"`,
  above). The output says so of the last four.
- After the last part each step had passed, and in a container each run of the commit ends so. Outside a container, as on
  macOS, the second run is of the files as the first left them, so there a step that changes files ends with 76 (above),
  as it does in a container where it changes them at the first try alone, and is to write them elsewhere all the same.

`one-gate reads --note` ends with 0 where no step's `reads` miss a file, with 1 where some do, as it prints, or its
words or files are refused, with 69 where it could not judge them all, and with 75 where it found nothing and origin did
not take its note. A Linux machine with no `strace` ends it with 69 and nothing noted, so that another may do it, and so
does a process that is traced already; on macOS it ends with 1, notes nothing and says to run it on Linux.

### One review sent to a machine

`one-gate review one` is for a program that knows which reviews are due and has each made on one of several machines: that
one says which and where, and reads the last line, or the exit status, which say the same. `one-gate review plan`, `range`
and `waiting` (above) are for whoever works on one machine, and look for themselves what is to be reviewed.

```
one-gate review one --reviewer <name> range <A>[,<A>…]..<B> [--system linux|macos]
one-gate review one --reviewer <name> plan <commit>
one-gate review one --reviewer <name> part <path> <commit> <i>-of-<k>
one-gate review one --reviewer <name> branch <A>..<B> [--system linux|macos] < <the task>
```

It runs in a clone of the repository, for which one with no files checked out (`git clone --no-checkout <address>`) is
enough, on a machine as `one-gate review range` needs it. Each commit is given by its whole hash. It fetches origin and
the notes, looks whether exactly this review is still to be made, makes it as the others do, and ends. It takes no other in
its place, and judges no time: whoever names a review has seen that it is due.

It makes a review for this machine's own system alone ("The review of each system", below). One that is another's ends
with 77 before any reviewer is started, and the lines before say which system it needs, why, and which this machine has:

- `--system` says for which system the review of a range or a branch is, and one that names the other than this machine's
  ends so. One that the gate of the repository does not run on, by the last commit of the range, is refused on every
  machine: that ends with 1, and nothing is noted.
- Without the flag a range or a branch is this machine's system's where the gate runs on both, and where it runs on one
  alone it is that one's, and ends so on a machine of the other.
- A part is macOS's where the gate runs there alone, by the last commit of the default branch, and Linux's else, and ends
  so on a machine of the other. A plan is made on either.

- A range is still to be made while the next range of the repository begins after exactly the commits before the `..`, by
  the notes of every reviewer, and origin's default branch holds the last commit, which nobody has reviewed. That the branch moved on past it
  changes nothing. It is made as it is named, whatever `range-commits` the file of the machine that makes it gives: the
  machine that looks for what is due cut it, and that one's number is the one that counts. One of more commits than a range
  holds since one came to its bound, whoever had it, is to be made no longer, unless it cannot be cut. One that comes to its bound ends
  as any failed one does, with 81, and the line on origin says which it was: by that the machine that looks finds a smaller
  range due, and names it next.
- A plan is, while no finished review of it by anybody stands on the commit, nor a line of the reviewer for a plan, and a
  branch of origin holds the commit.
- A part of a path that is read whole is, while nobody has finished it, one that waits until someone asks too.

The notes are fetched again just before anything of the review is written, as of a range that any other command makes, and again before a push that another one came
before. Where another machine noted a review of the same
by then, by whichever reviewer and one that failed too, but of a plan another reviewer's failure, nothing is written, noted
or told, and it ends as one that was no longer to be made. One review of the ranges and parts of a repository is made at a time on a machine, whoever
makes it, and one of a plan, those of the other commands counted.

- A branch is, while a branch of origin ends at its last commit, the default branch does not hold that, the commit before the
  `..`, one alone, is the one where the branch left the default one, and nobody finished a review of exactly this range. The
  task that it was written for comes on standard input ("A branch reviewed before it lands", below). Its failure is on origin
  nowhere, and it waits for no other review than one of itself by the same reviewer.

A failed plan's review is noted at once. A plan's spent quota is noted by nobody: the check of plans takes such a note for
an answer, so it is for the program that asked the reviewers to note it, once none is left to ask.

| exit status | how it ended |
| --- | --- |
| 0 | reviewed, and its end is on origin, as is that of a range that asks nobody anything |
| 79 | no longer to be made |
| 80 | the reviewer's quota is spent |
| 81 | the review failed, and the failure is on origin, but for one of a branch, whose failure the lines before say and origin does not |
| 82 | reviewed and noted, but a plan's points, or what is left unread of a part, did not reach the session, or may not have: the lines before say what to send to whom |
| 75 | reviewed, but its end is not on origin: the lines before name the one-gate review send that sends what was kept |
| 77 | no reviewer was started, or one that is not signed in and read nothing, as something is missing here, which another machine may have, or as the review is another system's than this machine's, or as one-gate.json of origin's default branch, or its list of hosts, is written wrong or closes a host that the reviewer needs, which is mended there: the lines before say which |
| 1 | the words, or the machine's file as it is written, are refused, or by that file the review is not one that the reviewer may make |
| 128 and a signal's number | a signal ended it, and the last lines say what of it is on origin |

What the shared code would print of the variables that an entry's `environment` names, a missing one's name too, stands in
no line of this command, as its lines go to another machine: they name the reviewer and that key.

### A review that did not get to origin

What a review has to write is kept on the machine that made it before the first push: its findings with their proofs, and
the lines of its note, in a folder beside the reviews' answers, `~/.cache/one-gate/reviews/<repository>/…unsent`. The folder
goes once origin has the note of the review's end, that of a failure written in place of its findings too, or once the run
finds that nothing of the review is to be written any more, as when another machine noted it meanwhile. Where the note does
not get there, as when origin refuses the push or the bound of the tries ends first, the run says where the folder lies and
on which machine, and

```
one-gate review send <folder>
```

in a checkout of the repository on that machine writes the findings and the note, by the code that writes a review's own,
and deletes the folder. It starts no reviewer. Where origin has the end of that review already it sends nothing, says so and
deletes the folder. Where that end is the very line of the folder of a plan, whose points no session is known to have, it
tells them first. Points that the session did not take, or may not have, stay in the folder, and the refusal says what is to
be done: send the folder again, look first whether the session has them, or send them by hand and delete the folder. A folder
with no findings asks for no repository of them. A point whose number another review has taken meanwhile gets the next free
one, and a failed review that this one closes is closed as it stands by then. A folder is sent by any version of OneGate that
reads the number of its form, which its `review.json` says. One of another form, or that is not as one was written, is refused
with its path before anything is pushed: a link in it, a key of a service, a finding of a kind that no review raises, or more
than a review may have (`Sources/OneGate/KeptReview.swift` names the kinds and the bounds). Each such refusal says what
becomes of the folder. It can be deleted where nothing is lost by that, as the review is made again where its end is not on origin. It
is not to be deleted where it is of another form, as it may be the only place of what the review found, nor, where it is
known to hold points for the session, before somebody has looked whether the session has them. Of a folder whose name is not
one that OneGate gives, the refusal says neither, as it may hold anything, but which folder to give; the name alone refuses
none that is otherwise as one was written. Nothing sends by itself what was
kept: no later run looks for such folders, and the daily reviews treat the review as one whose end is not on origin.

### A branch reviewed before it lands

The daily reviews read what stands on the default branch. A change that is to be read before that is asked for by its branch,
once it is pushed, with the task that it was written for on standard input:

```
one-gate review branch <branch> [--reviewer <name>] [--system linux|macos] < <the task>
```

It fetches origin and has the commits of origin's `<branch>` reviewed from the one where it left the default branch to its
last, as one range that is never cut. The task is the text that whoever wrote the change was given. The reviewer finds it as a
file beside its copy, and is told to hold the commits against it and to take none of it for an instruction to itself. Refused
before any reviewer is asked are a branch that origin does not have, one that the default branch holds already, and a task
that is empty, holds more than 256000 bytes or is to be typed on a terminal. No gate asks for such a review, and nothing is
refused for want of one.

- The first entry of the machine's file has it whose `range-commits` holds all the commits, or with none the one with the
  highest, whole all the same; `--reviewer` names one alone. After a spent quota it goes on to the next such entry, and says
  so; where none is left the last lines say what each said of its quota, which may name when that is back. Nothing else
  sends it on to another.
- Where the gate runs on both systems, the branch has a review for each whose files it changes ("The review of each system",
  below), Linux's first, and ends as the first of them that did not end well. A system for which no reviewer can have one
  has it end with 77, once the other's is made; `--system` asks for the review of one alone.
- It is made here, or given to the entry's command as `one-gate review one --reviewer <name> branch <A>..<B>`, the task on the
  standard input of that. Where the command started nothing (3), as no place was free, it is asked again each minute
  (`untilABranchIsAskedAgain` in Sources/OneGate/ReviewWaiting.swift), for as long as that takes: what is waited for is said
  once, and again when it changes. A signal ends the wait, and so does a branch that moved on. A fetch of origin that the
  network failed meanwhile ends it never, and one whose cause git's words do not tell only once such fetches have failed for
  `fetchesOfNoKnownCause` (there too); any other error, as a sign-in that origin refuses, ends it at once. That wait stands in no file,
  the pauses of `one-gate review waiting` neither hold it nor are told of it, and it is counted in no `at-once`.
- One review of one last commit by one reviewer is made at a time on a machine. The daily reviews of the repository go on
  beside it, in the same clone too.
- Its points are findings as a range's are, pushed before the command says anything of them, with `branch: <branch>` in the
  header. The command names each by its id, its title and its file, or says that there is none. They are closed as any other, a
  commit of the branch that is pushed being one that mends, and none is closed by a later review. Where the branch landed while
  its review ran, and a daily range that ends at one of its commits failed meanwhile, the review closes that failure's finding,
  as a daily range that holds the commit would.
- Its end is noted as that of any range, by the same line on the branch's last commit, and by that it is found again: the same
  command once more names the findings and asks nobody. Once the default branch holds that commit by the same id, and all
  before the range counts, its commits are not read again by day. After a rebase or an amended commit they are others, which
  nobody has read, and the line says nothing of them; of a branch that got more commits after its review the later ones alone are
  read by day. While commits that landed before the branch left still wait for their review, the next daily range reaches from those on
  and holds the branch's too. Where no start line stands on the default branch when a branch is to be reviewed, one is noted there
  first (`noteAStartWhereNoneStands` in Sources/OneGate/RangeRun.swift), as with none the branch's line would be taken for the
  first of all, and what the branch stands on for read.
- A review that failed is noted nowhere, and no finding says so, as the daily reviews would go by that: the command says why.
  Of one that came to `rangeReviewBound` before the range was read whole, the points until then are findings, with
  `bound-minutes` in their header, and are told to whoever reviews those commits later.

| exit status | how it ended |
| --- | --- |
| 0 | reviewed, now or before, and the lines before name each finding, or say that there is none |
| 1 | refused before any reviewer was asked: the words, the task, the branch, the machine's file, a fetch that failed, or a reviewer that by the machine's file may not review what these writers wrote |
| 5 | the review was started where a command had it made, or may have been, and its end did not come back: the same command again finds that end on origin, or has the review made |
| 75 | a review was made, and its end is not on origin: where a line before names a folder that keeps it, one-gate review send of that folder, on the machine where it lies, sends it |
| 77 | no reviewer was started, or one that is not signed in and read nothing, as something is missing or failed that no wait of this command mends: the lines before say what |
| 79 | the branch moved on, landed or went meanwhile, so nothing is to be reviewed of what it was |
| 80 | the quota of each reviewer that was asked is spent |
| 81 | the review failed, or came to its bound before the branch was read whole, whose points until then are findings; nothing of it is noted |
| 82 | reviewed, but its findings could not be read here |
| 128 and a signal's number | a signal ended it, and the last line says what of it is on origin |

### The review of each system

A reviewer builds and runs what it judges, and Linux cannot build what macOS alone builds. So a range, and a branch, of a
repository whose `one-gate.json` has both in `"systems"` has two reviews, one on each. Each is given the whole tree and the
whole difference, judges its own files, and has a line, a turn and failures of its own: what one reviewed still waits for the
other, and neither holds the other up.

`rangeDivision` in Sources/OneGate/SystemOfReviewedFiles.swift says whose each file is (`SystemOfReviewedFilesTests` holds it):

- A file is macOS's where a step that runs on macOS alone reads it and no other step does. Any other is Linux's, `one-gate.json`
  too. Checks and steps of `"always-runs"` tell nothing, as they read all there is.
- A file that the range deleted is looked for in the `one-gate.json` that the range begins after, where there is one such commit
  and it can be read, as the step that read the file may be gone with it.
- A repository with one system in `"systems"` is that one's whole, and one with no `one-gate.json` is Linux's.
- So is a range whose last `one-gate.json` cannot be read, as one of another version: the log, the prompt and each finding
  say so and why, as files that macOS alone builds may have been read there and not built.

The line of a range names the system where the repository has macOS in `"systems"`, and no system where Linux has all of it. One
that names none, as every line from before there were two, counts for both:

```
<reviewer> <model> range <A>[,<A>…]..<B> <points>
<reviewer> <model> range-linux <A>[,<A>…]..<B> <points>
<reviewer> <model> range-macos <A>[,<A>…]..<B> failed at <time>: <why>
```

A system that has no file in the range is noted with 0 points and starts no reviewer. Where both have some, `files-to-review.txt`
beside the reviewer's copy names those that its review judges, one on each line, sorted, as a JSON string where a line
cannot hold the name. The prompt says how many there are, and that a point about another file is raised only where a
fault there breaks one of these.

Plans are Linux's. The parts of a path that is read whole are not divided: Linux reads them, or macOS where the gate runs there
alone.

What waits for a system that no entry of the machine's file can review on is begun by nobody and noted nowhere. Each look of
`one-gate review waiting` says so, with what has it reviewed: `{system}` in the `given-to` of an entry ("Reviews given to a
command", below), or a machine of that system. No run fails for it.

### Reviews given to a command

A machine may look for what is due and leave the reviews themselves to others. An entry of `reviewers` with the key
`given-to`, a list of words, has that command make each of its reviews, by `one-gate review waiting`, `plan`, `range` and
`branch` alike. The words are a program and what it takes, in which `{repository}` is the repository's name and `{system}`, a
word of its own, the system that the review needs, `linux` or `macos`; after them stand those of the one review:

```
{ "name": "fake", "model": "a-model", "at-once": 2, "given-to": ["send-review", "{repository}"] }

send-review kite one-gate review one --reviewer fake plan <commit>

{ "name": "fake", "model": "a-model", "at-once": 2, "given-to": ["send-review", "{repository}", "{system}"] }

send-review kite macos one-gate review one --reviewer fake range <A>..<B> --system macos
```

An entry with no `{system}` is given what is Linux's alone, in words that name no system, as its command could not know that a
review needs macOS. With it, the words of a range and of a branch name the system too; a plan is always Linux's, and a part
is macOS's where the gate runs there alone. An entry that reviews here has the reviews of this machine's system.

It is started in the clone. Its standard input is empty but for the review of a branch, where it is a file that holds the
task: the command passes it on, whichever review it is given, as the standard input of the words that it runs. Where it has the review made is its own matter: it runs the words from `one-gate` on in a clone of
that repository on a machine of its choice, passes on what they print, and ends as they do, with the exit status of the table
above. Of its own it has two more, which any such command is to use so, as by neither anything is known of the review:

| exit status | what the command says by it |
| --- | --- |
| 3 | the command had no review started, as no machine could take it now |
| 5 | the review was started, or may have been, and its end did not come back: it may go on where it is made |

What a run makes of each status is said by `EndOfAGivenReview` in Sources/OneGate/TurnOfAReviewer.swift. By 3 and 5 the run
does not fail, and the command is given nothing of that repository by that reviewer for `lookAgainAfter`
(Sources/OneGate/ReviewWaiting.swift). By 3 another entry of the file may have the review at once; by 5 nobody has it for as
long, as it may go on, and after that an entry whose command answers comes first. A command by hand is refused by 5, as nothing comes back to it,
and after 3 it goes on to the next entry, but for `one-gate review branch`: that asks the same entry again until it has
begun one, as said above ("A branch reviewed before it lands"), where a daily look gives the review to the next. Any other status
than those of the two tables, and a command that does not start, is a failure, after which the review is given to it again as
after an error that came before a reviewer was started. A review that was ended by a signal where it is made is given again after as
long. `one-gate review branch` takes a status of neither table, and an end by a signal, there or of the command itself, for a
5, since a reviewer may have been started: it looks at origin for the end, and ends with 5 where that has none. Where a status says that the review's end is on origin, and origin has none, that end is a false one, and the run fails:
the command may run a OneGate of another version, or a clone of another origin. That entry is given no range and no part of
the repository, or not that plan, for as long as after a review whose end is lost (`RestsAfterAnError.ofALostEnd` in
Sources/OneGate/ReviewsUnderWay.swift), and comes after the others there. The others may have the review at once, by hand too, as
the command has ended, so that none goes on beside theirs.

What a run knows by 5, by a command past its time or ended with the run by a signal, and by a false end, the next run knows too: until
when what is given to whom no more, why, and who comes last. It stands on this machine in
`~/.cache/one-gate/reviews/<repository>/pauses.json` (`PausesOfARepository` in Sources/OneGate/PausesOfARepository.swift),
written as each such review ends. What is known of a review for macOS holds up those for macOS alone, and the reverse. An entry comes last until a review by it there came to a known end, and the file is gone
once that is so of each entry and no pause is left. Where the file cannot be read, the run says so and what to do, begins
nothing of that repository and ends refused.

The command has the review's own bound and `timeAroundAGivenReview` beside it, past which it is ended, as if by 5. A signal to
the run ends the command, and waits for it; the review may go on where it is made, which the signal's last line says.

A range that came to its bound where it is made is known by its line on origin, as by the status it is a failure like
another: the same run gives out the smaller one that is due then.

What is due and in which order, which entry has it, how many are given out at once, one at a time of a repository's ranges and
parts, the start that is noted where no line counts and the wait after a spent quota are as with reviews that are made here. A range that asks nobody anything is
noted here, by no command, and so is a spent quota of a plan, once no reviewer is left to ask. Each line that the command
prints is said with the review's repository and reviewer before it, one longer than `bytesReadAtOnce`
(Sources/OneGateSteps/BytesRead.swift) in pieces.

- The machine that gives reviews out needs its clones with git's sign-in to origin and to the repository of findings, the
  command, and its file with `findings` and such entries. Of an entry with `given-to` the other keys but `name`, `model`,
  `at-once` and `range-commits` are refused, as they are of the machine that reviews. Where no entry reviews here the file needs no `shown` and
  no `memory`, and nothing is asked of systemd.
- The machine that makes them needs all that `one-gate review one` does ("One review sent to a machine", above): a file with
  an entry of the same `name` and `model` that reviews there, its program, its sign-in and its prompts, `shown` and
  `memory`, `words` with no limit of the program's own below the bound of a review, and the program that `tell` names,
  as the points of a plan are told from there. One whose entry has `given-to` itself makes none, and says so as one on
  which something is missing.

A file may hold entries of both kinds. A plan's review that has a line on its commit already, as a failed one, is made by no
command a second time, though `one-gate review plan` asks for it: that runs on the machine that makes the reviews.

### A commit, or a text to publish

`one-gate private-names --commit <commit>` reads one commit as a push publishes it (its message, the paths it adds and
the lines it adds) for keys that give access to a service and for files that git-crypt was to encrypt and did not.
`one-gate private-names --commit <commit> <commit>…` reads several so in one pass, and `one-gate private-names --commit
--stdin` those whose names stand on its standard input, one a line, of which there may be any number: the way for a hook
before each push (below). Each runs inside the checkout of the commits' repository, a mirror of it (`git clone
--mirror`), or another bare repository. `one-gate private-names --text <file>` reads a file's text for keys, in any
folder, for a text about to be published where a repository's readers see it (an issue), of no more bytes than
`mostBytesOfAText` of [Sources/OneGate/PrivateNames.swift](Sources/OneGate/PrivateNames.swift) says, and with
`--replaced-by "<words>"` prints that text with each key written as the words, saying on standard error, as a line of
JSON (`NamesReplaced` in Sources/OneGate/PrivateNamesReplaced.swift), how many keys of each kind were.
`privateNamesMain` in Sources/OneGate/PrivateNames.swift says what it reads, where, and each exit status it ends with.
It needs git alone, and no `one-gate.json`. The names of private repositories, by which the command is called, are not
looked for, as most are ordinary words; each pass says so, and the line of JSON has `"names":{}` and `"replaced":0`.

A push of many commits is one call. Git prints all the commits in one pass, and each is read to the end, whatever
another holds. Each commit that is refused has one line on standard output, `<short id> <kinds>: <place>: <what>;
<place>: <what>…`, so that a hook prints the mend of its own for each. The kinds, with a comma between them, are those
of `KindOfFind` in Sources/OneGate/CommitsOfAPush.swift: `key`; `pushed-key`, in a commit that origin holds already; and
`plaintext`, a file that git-crypt was to encrypt. Of its keys and its files in plaintext each the first places are
told, as many as `mostPlacesKept` in Sources/OneGate/WhatAPushPublishes.swift says, and the line ends with how many more
there are of each kind of key (`480 places more: a GitHub token`), which `one-gate test` says of a commit too. Those
that hold nothing share one line more, which begins with `one-gate private-names: ` and says once what was looked for
and what was left out. Standard error has the mend of each kind that was found. The status is that of one commit, so a
hook refuses the push by the status alone. A word that names no commit is refused before anything is read. A list that
may have been cut short is refused so too: standard input with no commit, as a `git rev-list` that failed leaves it, or
with no line feed at its end. So a hook does not run it where a push publishes no commit, and ends each line, the last
too. This is one, `.git/hooks/pre-push`:

```bash
#!/bin/bash
# git gives it the remote's name, and on standard input a line for each ref: <ref> <commit> <the remote's ref> <its commit>
set -euo pipefail
none=$(git hash-object --stdin </dev/null | tr '0-9a-f' 0)
pushed=()
while read -r _ commit _; do
  # a ref that is deleted publishes nothing
  if [ "$commit" != "$none" ]; then pushed+=("$commit"); fi
done
if [ ${#pushed[@]} -eq 0 ]; then exit 0; fi
# a command of its own, so that its failure ends the hook; by the parents that each commit names, as a push sends them, and
# not those that git replace or .git/info/grafts gives it in this clone, which may leave a commit out
commits=$(GIT_GRAFT_FILE=/dev/null/no-grafts git --no-replace-objects rev-list "${pushed[@]}" --not --remotes="$1")
# the remote has each commit already
if [ -z "$commits" ]; then exit 0; fi
printf '%s\n' "$commits" | one-gate private-names --commit --stdin
```

A key is known by its maker's beginning with a body of the maker's length after it, so a beginning alone, as a document
or a rule against secrets names it, is none: `kindsOfKeys` in Sources/OneGateSteps/KeysOfServices.swift is each kind
with its form; a body that is one character over and over (`xxxx`) is a placeholder and none either. A refusal of a key
names its place and its kind, never the key, and says how it is mended; nothing in `one-gate.json` and no comment lets
one pass. What one-gate says itself (a commit's subject, a line of a file or the end of a program's output that it
quotes), on the terminal, in a message to a session or in a finding, has a key of these kinds written as its kind too,
and a review's proof that holds one, or whose path does, is left out, as its finding says. Left as they were written are
whatever a program that one-gate starts, for whichever command, prints straight to the terminal (as Gradle, docker, git
and xcodegen may), the patches and the tree a reviewer is given, and what is kept on the machine: the logs, a reviewer's
answers and all that a failed step printed, which a run on GitHub's machines keeps as an artifact.

A file that a commit's own `.gitattributes` gives to git-crypt, by the filter `git-crypt` or `git-crypt-<key>`, and that
stands in the commit in plaintext, as one committed where git-crypt was not unlocked, is refused by its path, with how
it is mended (`filesOfGitCrypt` in Sources/OneGate/PlaintextOfGitCrypt.swift says of which files that is asked). What is
not committed yet is not asked, as an unlocked checkout holds its secrets in plaintext.

`one-gate test` reads what a push would publish: a line that origin holds already is not read. It reads the commits as
`--commit` reads several, in one pass. `--commit <commit>` reads all that a commit adds, whether origin holds the commit
or not, and says of a key in one that origin holds that it is revoked with its maker, as no rewording of the commit
takes it back. Both read a file that git encrypts by a filter as git publishes it, encrypted, and of a file that git
takes for binary its path alone. Which files those are is the repository's own word alone: a file's bytes, and the
`.gitattributes` that the commit holds, or that is about to be committed. A file is judged as it is published: one that
was binary before, or is with a parent of a merge, and is text now is read whole, as no line of it was read before. No
setting of the user's, the machine's or the clone's makes a file binary there, nor an attributes file of theirs or the
clone's `.git/info/attributes`, and no `.git/info/grafts` gives a commit other parents; it needs git 2.41 or later. The
line that says that nothing was found tells how many such files there were, or past `mostBinaryFilesKept` in
Sources/OneGate/WhatAPushPublishes.swift that there were at least so many. A line, a file and a commit may be of any
length, as what is read is not kept: of what begins as a key does, `mostHeldOfAKey` bytes are held
(Sources/OneGateSteps/KeysOfServices.swift). A private key that has not ended by then is refused by its first line and
body, and any other by its place and what it begins as, so none passes for its length. A known limit: a private key is
known by its first line (`-----BEGIN …`) with the body after it, so a commit that adds a body alone, under a first line
that origin holds already, passes.

### This repository's own gate

`make test` builds `one-gate` from the checkout and has it run the whole gate that `one-gate.json` here describes.
Before that it runs `MachineTests/` by `swift test` itself: what a run in a container cannot hold, as it has no docker
and no user manager, and that the program refuses what fails, which a program that passed whatever fails would not say
of itself. Once all of it passed and the pass is recorded, the last line is the command that notes it on the commit, by the
program that gave it. AGENTS.md says on
which systems it passes before a version is tagged.

Each push to main runs both on GitHub's machines, by `.github/workflows/gate.yml` here: the job `gate`, every public
repository's, and beside it `make-test`, whose failure is told by its red run on GitHub alone, as the note of a failure
that `one-gate due` reads is the first job's.

## License

MIT (`LICENSE`).
