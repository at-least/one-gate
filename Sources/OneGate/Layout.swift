import Foundation

extension Jar {
  static let ktfmt = Jar(
    url:
      "https://github.com/Kotlin/ktfmt/releases/download/v0.65.1/ktfmt-0.65.1-with-dependencies.jar",
    sha256: "97caf2a7f78fe4d129e96b53d6df238d00540c2fc35cb930a86548ebfeb36da1")
}

/// How many passes of a formatter a file may take before it is left as it is: one pass can leave a file the next pass
/// changes again.
private let formatterPasses = 4

/// What a formatter that was given copies of files left of them.
struct LayoutOfCopies {
  /// The files whose copies are as it has them, so that they may be written back: not one it refused, whose copy it may
  /// have cut short, as where the disk was full.
  let files: [String]
  /// What it refused in others, beside which those are laid out.
  let refused: Refused?
}

/// Lays out `files` of `repository`, for every language: `layOut` is given a folder of copies of them, each by its path,
/// and runs `formatter`, which writes nothing in the repository. Then OneGate alone writes, by `writeWhole`, each file
/// whose copy was changed and that still holds what was copied; `written` is told of each at once. One that was saved or
/// taken away meanwhile is refused, whether its copy was changed or not, as what stands there now is not laid out.
///
/// Where `layOut` throws, as for a formatter that crashed, no file is written. Each refusal leaves the other files laid
/// out, and one error holds them all. After a signal no further file is written.
func layOutCopies(
  of files: [String], in repository: String, by formatter: String,
  written: @escaping (_ file: String) -> Void = { _ in },
  _ layOut: (_ copies: String) throws -> LayoutOfCopies
) throws {
  if files.isEmpty { return }
  do {
    try withCopies(of: files, in: repository, for: formatter) { copies, asCopied in
      let made = try layOut(copies)
      try refuseIfInterrupted()
      try refuseTogether(
        made.files.map { file in
          {
            let laidOut: Data
            do throws(NotRead) { laidOut = try bytes(ofFile: "\(copies)/\(file)") } catch {
              throw Refused(
                "\(file): its copy, which \(formatter) laid out, was not read back, as the system answered \(error.why): the "
                  + "file is left as it was, so run one-gate format again")
            }
            func isAsCopied(_ now: Data) -> Bool { HashOfBytes(now) == asCopied[file] }
            if isAsCopied(laidOut) {
              try refuseOneSavedMeanwhile(file, in: repository, while: formatter, isAsCopied)
            } else {
              try writeWhole(laidOut, as: file, in: repository, while: formatter, over: isAsCopied)
              written(file)
            }
          }
        } + [{ if let refused = made.refused { throw refused } }])
    }
  } catch let error as NotRead where error.isGone {
    let file = error.path.replacing("\(repository)/", with: "", maxReplacements: 1)
    throw Refused(
      "\(file) was taken away before \(formatter) read it, so \(formatter) read none: run the command again"
    )
  }
}

/// `work`'s answer, given a folder of copies of `files` of `repository`, each by its path, and what each file held.
/// `tool`, which reads them there, is named where one cannot be copied: that is a refusal and no `NotRead`, so that the
/// files of the other languages are checked and laid out all the same. One that is gone is a `NotRead`, which
/// `refuseTogether` tells beside what the others refuse.
func withCopies<Made>(
  of files: [String], in repository: String, for tool: String,
  _ work: (_ copies: String, _ asCopied: [String: HashOfBytes]) throws -> Made
) throws -> Made {
  try inFolder { scratch in
    let copies = "\(scratch)/files"
    for folder in Set(files.map(folderHolding)) {
      try FileManager.default.createDirectory(
        atPath: "\(copies)/\(folder)", withIntermediateDirectories: true)
    }
    let hashes = try atOnce(files) { file in
      let held: Data
      do throws(NotRead) { held = try bytes(ofFile: "\(repository)/\(file)") } catch {
        if error.isGone { throw error }
        throw Refused("\(error)")
      }
      do { try makeFile("\(copies)/\(file)", holding: held) } catch {
        throw Refused(
          "\(file) cannot be copied for \(tool): \(systemsWords(of: error)): mend that in the temporary folder "
            + "\(temporaryFolder()), whose room df -h tells, and run the command again"
        )
      }
      return HashOfBytes(held)
    }
    return try work(copies, Dictionary(uniqueKeysWithValues: zip(files, hashes)))
  }
}

/// One pass of a formatter can leave a file the next pass changes again: passes are run until one changes nothing. Answers
/// the refusal of a formatter that still changes one on its last pass.
func rewriteUntilUnchanged(by tool: String, _ pass: () throws -> String?) throws -> Refused? {
  var said = ""
  for _ in 1...formatterPasses {
    guard let changed = try pass() else { return nil }
    said = changed
  }
  let fix =
    "\(tool) still changed a file on its pass \(formatterPasses): git diff shows what its passes changed; write it in a "
    + "shape \(tool) leaves as it is"
  return Refused(said.isEmpty ? fix : "\(said)\n\(fix)")
}

/// Those of `kotlin`, files of `folder`, that ktfmt can be given, and the refusal of the others, each by its name: it reads
/// a file that is no UTF-8 with another character in the place of each byte it cannot read, and writes that, with no word;
/// and what it did of a file it tells by a line that holds the name, which a line feed cuts in two.
func givenToKtfmt(_ kotlin: [String], in folder: String) throws -> (
  files: [String], refused: Refused?
) {
  let named = kotlin.filter { !$0.utf8.contains(UInt8(ascii: "\n")) }
  let onTwoLines = Set(kotlin).subtracting(named).sorted().map {
    "\($0.debugDescription): ktfmt is not given a file whose name holds a line feed, as it tells what it did of one by a "
      + "line that holds the name: rename it"
  }
  let files = try named.filter { try textInUTF8(ofFile: "\(folder)/\($0)") != nil }
  let noText = Set(named).subtracting(files).sorted().map {
    "\($0): ktfmt is not given a file that is no text in UTF-8, as it would write another character in the place of each "
      + "byte it cannot read: write it in UTF-8"
  }
  let said = onTwoLines + noText
  return (files, said.isEmpty ? nil : Refused(said.joined(separator: "\n")))
}

/// Lays out `copies`, a folder of copies of `kotlin`, by ktfmt, which `words` start.
func layOutByKtfmt(_ kotlin: [String], copies: String, words: [String]) throws -> LayoutOfCopies {
  let (files, notGiven) = try givenToKtfmt(kotlin, in: copies)
  if files.isEmpty { return LayoutOfCopies(files: [], refused: notGiven) }
  var refused: Refused?
  var laidOut = files
  let unsettled = try rewriteUntilUnchanged(by: "ktfmt") {
    let run = try attemptLayout(by: "ktfmt", words, on: files, in: copies)
    do { return try ktfmtChanged(run, files: files) } catch let refusal as Refused {
      refused = refusal
      // it cuts a file and then writes it, and names it so once it is written
      let done = Set(run.text.split(separator: "\n").map(String.init))
      laidOut = files.filter { done.contains(doneByKtfmt($0)) }
      return nil
    }
  }
  let all = [notGiven, refused ?? unsettled].compactMap(\.self)
  return LayoutOfCopies(
    files: laidOut,
    refused: all.count > 1
      ? Refused(all.map(\.description).joined(separator: "\n\n")) : all.first)
}

private func doneByKtfmt(_ file: String) -> String { "Done formatting \(file)" }

/// ktfmt ends with 1 as well when it cannot read a file or java fails, so an end of 1 is a change only when each
/// line names one of `files`, `Done formatting <file>` or, dry, the file alone, and one names one.
func ktfmtChanged(_ run: (end: End, text: String), files: [String]) throws -> String? {
  if run.end == .exited(0) { return nil }
  let named = Set(files + files.map(doneByKtfmt))
  let lines = run.text.split(separator: "\n")
  let changed = !lines.isEmpty && lines.allSatisfy { named.contains(String($0)) }
  guard run.end == .exited(1), changed else {
    let said = "ktfmt ended with \(run.end.whatHappened): mend what it says above"
    let why = why(run.text)
    throw Refused(why.isEmpty ? said : "\(why)\n\(said)")
  }
  return run.text
}

/// Runs a formatter on `files`, each named from `folder`, in which it runs: by as many commands as take their names
/// (`portions`), one after another, and answers what they said together with the highest status that one ended with. A run
/// that did not read each file is refused (`refuseARunThatDidNotRead`). Where the files are copies and `folder` is not
/// where they stand, `copies` is that folder, by which they are named then.
///
/// Where it begins to speak of a file, it names it as `files` does, so as the one to mend.
func attemptLayout(
  by formatter: String, _ words: [String], on files: [String], in folder: String,
  copies: String? = nil
) throws -> (end: End, text: String) {
  var highest: Int32 = 0
  var said: [String] = []
  let named = files.map { file in copies.map { "\($0)/\(file)" } ?? asAPath(file) }
  for some in portions(of: named, after: words) {
    let (end, text) = try attemptInOneLog(words + some, in: folder)
    // of both, as each formatter says on a stream of its own choice what it did and what it could not
    let run = (
      end: end,
      text: copies.map { withoutTheFolder("\($0)/", in: text) } ?? withoutThePath(text)
    )
    try refuseARunThatDidNotRead(
      formatter, run, files: some.count, openAtOnce: try openFilesAllowed())
    guard case .exited(let status) = run.end else {
      fatalError("refuseARunThatDidNotRead let \(run.end) of \(formatter) pass")
    }
    highest = max(highest, status)
    if !run.text.isEmpty { said.append(run.text) }
  }
  return (.exited(highest), said.joined(separator: "\n"))
}

/// Runs a formatter that writes the copies of `files` as it lays them out, and answers its refusal of those it cannot:
/// `fix` says what is to be done then, and the rest is as `attemptLayout` takes it.
func refusalOfALayout(
  by formatter: String, _ words: [String], on files: [String], in folder: String,
  copies: String? = nil, fix: String
) throws -> Refused? {
  let run = try attemptLayout(by: formatter, words, on: files, in: folder, copies: copies)
  if run.end == .exited(0) { return nil }
  return Refused(
    failure(
      run.text, why: why(run.text), said: "\(formatter) ended with \(run.end.whatHappened): \(fix)"),
    end: run.end)
}

/// A file named from the folder a program runs in, so that one that starts with a dash is no option.
func asAPath(_ file: String) -> String { "./\(file)" }

/// What stands before a file's name in what the formatters say of one.
private let beforeAName = [
  "", "<unknown>: error: Unable to open ", "<unknown>: error: Unable to lint ", "open ", "lstat ",
  "Done formatting ", "Error formatting ",
]

/// `said` with each file that `asAPath` named, where a line begins to speak of it, by its own name.
func withoutThePath(_ said: String) -> String {
  said.split(separator: "\n", omittingEmptySubsequences: false).map { line in
    for before in beforeAName where line.hasPrefix("\(before)./") {
      return before + line.dropFirst(before.count + "./".count)
    }
    return String(line)
  }.joined(separator: "\n")
}

/// Refuses the run of a formatter that crashed, was ended or could not open a file, with its own words: what it says
/// then is not to be told as files to lay out another way. A crash may show in its words alone, as the `swift` a
/// toolchain's manager puts on the PATH ends with 1 after one.
func refuseARunThatDidNotRead(
  _ formatter: String, _ run: (end: End, text: String), files: Int, openAtOnce: rlim_t
) throws {
  // what swift-format says of a file that does not open, shfmt, ruff as it checks and as it writes, and Biome's findings,
  // which are of the same kind for a file it read that is no UTF-8
  let unopened = run.text.contains(
    /(?m)^(?:<unknown>: error: Unable to open |(?:open|lstat) .*: |(?:.*: io: |error: Failed to (?:read|write) ).* \(os error \d+\)$|.* \(os error \d+\) \[fs\/io\]$)/
  )
  let crashed =
    switch run.end {
    // over 128 is a shell's status for a program a signal ended; Swift's backtrace begins with that line, whether it
    // comes to its end or not
    case .exited(let status): status > 128 || run.text.contains(/(?m)^\*\*\* Signal \d+:/)
    case .signaled: true
    case .stoppedByThisProcess: false
    }
  let what: String
  switch (run.end, crashed, unopened) {
  case (.stoppedByThisProcess, _, _): what = "\(formatter) ended with \(run.end.whatHappened)"
  case (_, true, true):
    what = "\(formatter) could not open a file and crashed, and ended with \(run.end.whatHappened)"
  case (_, true, false): what = "\(formatter) crashed, and ended with \(run.end.whatHappened)"
  case (_, false, true):
    what = "\(formatter) could not open a file, and ended with \(run.end.whatHappened)"
  case (_, false, false): return
  }
  let next =
    if case .stoppedByThisProcess = run.end {
      ""
    } else if run.text.isEmpty {
      ". It printed nothing, so its cause is not known: look at whether the machine's memory ran out, as a signal 9 often "
        + "comes of that"
    } else {
      ". It was given \(files) files, and a program of this run may hold \(openAtOnce) open at once: where the files are "
        + "nearly as many or more, \(howToAllowMoreOpenFiles); otherwise the cause is in its own words above, as a file it "
        + "may not read"
    }
  throw Refused(
    failure(
      run.text, why: why(run.text),
      said: "\(what); this run does not tell how the files are laid out\(next)"),
    end: run.end)
}
