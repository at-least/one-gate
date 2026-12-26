import Foundation

/// shellcheck's optional checks, all but `require-variable-braces` (`${x}` for `$x` finds no fault) and
/// `check-set-e-suppressed` (it refuses `if f; then`, which has no other way to be written).
private let shellcheckOptional = [
  "add-default-case", "avoid-negated-conditions", "avoid-nullary-conditions",
  "check-extra-masked-returns", "check-unassigned-uppercase", "deprecate-which",
  "quote-safe-variables", "require-double-brackets", "require-double-equals", "useless-use-of-cat",
]

/// Three of its checks name what is as often meant: a `$` in single quotes for another program to read (awk, perl, jq),
/// a variable this shell fills in a command for ssh, and a function never called by its name, as one given to a function
/// that runs it (`step "gzip" gzip_tools`).
private let shellcheckLeftOut = ["SC2016", "SC2029", "SC2329"]

/// Two spaces, the cases of a `case` in by one more. Given as flags, so shfmt reads no `.editorconfig`.
private let shfmtStyle = ["--indent=2", "--case-indent"]

func shellWrittenByHand(
  repository: String, frozen: Set<String>,
  whereNotRead: (NotRead) throws -> Void = { throw $0 }
) throws -> [String] {
  // Gradle writes gradlew and says so past its first line
  try scripts(
    endingIn: [".sh", ".bash"], runBy: shells, repository: repository, frozen: frozen,
    whereNotRead: whereNotRead
  )
  .filter { ($0 as NSString).lastPathComponent != "gradlew" }
}

/// What a first line may name for a file to be read as shell; shellcheck reads all but zsh, which is refused.
private let shells = ["sh", "bash", "dash", "ksh", "zsh"]

/// Refuses a shell script that turns a check off in its file, that goes on after a command of its own failed, that
/// shellcheck reports or that is not laid out as shfmt does.
func refuseShellOffTheStandard(repository: String, frozen: Set<String>) throws {
  let written = try shellWrittenByHand(repository: repository, frozen: frozen)
  if written.isEmpty { return }
  let shell = try written.filter { try textInUTF8(ofFile: "\(repository)/\($0)") != nil }
  try refuseTogether([
    { try refuseShellThatGoesOnAfterAFailure(shell, repository: repository) },
    { try refuseExceptionsInShell(shell, repository: repository) },
    { try refuseWhatTheLintersOfShellReport(written, repository: repository) },
  ])
}

/// What shellcheck and shfmt report of `written`, and each file they are not asked of, as it is no text in UTF-8.
func refuseWhatTheLintersOfShellReport(_ written: [String], repository: String) throws {
  let shell = try written.filter { try textInUTF8(ofFile: "\(repository)/\($0)") != nil }
  try refuseTogether([
    {
      let unread = written.filter { !shell.contains($0) }
      if !unread.isEmpty {
        throw Refused(
          "\(unread.joined(separator: " ")) is no text in UTF-8, and was checked for nothing else: write it in UTF-8"
        )
      }
    },
    { try refuseWhatShellcheckReports(shell, repository: repository) },
    {
      if shell.isEmpty { return }
      let (end, output) = try attemptLayout(
        by: "shfmt",
        [try PinnedTool.shfmt.fetched(), "--list"] + shfmtStyle, on: shell, in: repository)
      guard end == .exited(0), output.isEmpty else {
        throw Refused(
          "\(output)\nshfmt would change the files above, which one-gate format rewrites, or cannot read one, "
            + "as it says of it, which is mended by hand")
      }
    },
  ])
}

/// Whether a command of the line is a `set` with +e, +u or their like, after its other words too (`set -x +e`).
private func turnsOffWhatStops(_ line: some StringProtocol) -> Bool {
  let command = Substring(line).replacing(/(?:^|\s)#.*/, with: "")
  return command.contains(
    /(?:^|[;&|(\{]|\b(?:then|do|else)\s)\s*set\s+(?:[^\s;&|]+\s+)*?\+(?:[a-zA-Z]*[eu]|o\s+(?:errexit|nounset|pipefail))/
  )
}

/// A script with a first line runs alone, so its first command is what stops it; one without is sourced by one that does.
private func refuseShellThatGoesOnAfterAFailure(_ shell: [String], repository: String) throws {
  let found = try shell.flatMap { file -> [String] in
    let lines = try linesOfText(ofFile: file, repository: repository)
    let goingOn = lines.enumerated().filter {
      turnsOffWhatStops($0.element)
    }.map {
      "\(file):\($0.offset + 1): \($0.element.trimmingCharacters(in: .whitespaces)): the script goes on after a command fails\n"
        + "  fix: say where one may fail: status=0; command || status=$?"
    }
    guard let first = lines.first, let program = program(runningAFileThatStarts: first) else {
      return goingOn
    }
    if program == "zsh" || program == "ksh" || program == "dash" {
      return [
        "\(file):1: \(first): a script is written in bash, or in sh where no bash is\n  fix: #!/usr/bin/env bash, and "
          + "what bash writes another way mended"
      ]
    }
    if program == "bash", first != "#!/usr/bin/env bash" {
      return goingOn + [
        "\(file):1: \(first): macOS's /bin/bash is 3.2, of 2007, and a flag here is lost when the file is run as bash "
          + "\(file)\n  fix: #!/usr/bin/env bash"
      ]
    }
    let stops = program == "bash" ? "set -euo pipefail" : "set -eu"
    let command = lines.first {
      let line = $0.trimmingCharacters(in: .whitespaces)
      return !line.isEmpty && !line.hasPrefix("#")
    }
    // with -E too, a trap on ERR runs in functions
    if command == Substring(stops) || program == "bash" && command == "set -Eeuo pipefail" {
      return goingOn
    }
    return goingOn + [
      "\(file):1: its first command is no \(stops), so it goes on after one fails\n  fix: the line \(stops) before every "
        + "other command, and what may fail said where it may (if ! a; then …, a || b)"
    ]
  }
  if !found.isEmpty { throw Refused(found.joined(separator: "\n")) }
}

private func refuseExceptionsInShell(_ shell: [String], repository: String) throws {
  let excepted = try shell.flatMap {
    try lines(matching: /#\s*shellcheck\s.*disable=/, inFile: $0, repository: repository)
  }
  if !excepted.isEmpty {
    throw Refused(
      "\(excepted.joined(separator: "\n"))\nthe standard takes no exception written in a file: delete each disable= above "
        + "and mend what shellcheck then reports (words to split are an array, \"${words[@]}\"; a variable another "
        + "script reads is exported); a check that fights the design is OneGate's configuration to change"
    )
  }
}

private func refuseWhatShellcheckReports(_ shell: [String], repository: String) throws {
  struct Report: Decodable {
    struct Finding: Decodable {
      let file: String
      let line: Int
      let code: Int
      let message: String
    }
    let comments: [Finding]
  }
  if shell.isEmpty { return }
  let words =
    withoutVariables(startingWith: "SHELLCHECK_") + [
      try PinnedTool.shellcheck.fetched(), "--norc", "--format=json1", "--external-sources",
      "--source-path=SCRIPTDIR", "--enable=\(shellcheckOptional.joined(separator: ","))",
      "--exclude=\(shellcheckLeftOut.joined(separator: ","))",
    ]
  let comments = try portions(of: shell.map(asAPath), after: words).flatMap { some in
    let (end, output, errors) = try attempt(words + some, in: repository)
    guard let start = output.firstIndex(of: "{"),
      let report = try? JSONDecoder().decode(Report.self, from: Data(output[start...].utf8)),
      !report.comments.isEmpty || end == .exited(0)
    else {
      throw Refused(
        "\(output)\n\(errors)\nshellcheck ended with \(end.whatHappened) and no finding it reports as JSON"
      )
    }
    return report.comments
  }
  if comments.isEmpty { return }
  // a file two scripts source is reported once for each
  let findings = Set(
    comments.map { finding in
      "\(withoutThePath(finding.file)):\(finding.line): \(finding.message) [SC\(finding.code)]"
        + (shellcheckFixes[finding.code].map { "\n  fix: \($0)" } ?? "")
    })
  throw Refused(
    "\(findings.sorted().joined(separator: "\n"))\nshellcheck reports the above; each code is explained at "
      + "https://www.shellcheck.net/wiki/<code>")
}

/// What mends a finding whose message does not say it.
private let shellcheckFixes = [
  2154:
    "a variable of the environment is read as ${NAME:?what it is for}, or ${NAME:-} where it may be missing",
  2312:
    "name=$(command) on a line of its own, which stops the script when the command fails, then \"$name\", or <<<\"$name\" "
    + "for < <(command); || true inside, where the command may fail and the script is to go on",
  2337: "found=$(command) then grep -q a <<<\"$found\"",
  2148:
    "#!/usr/bin/env bash for one that is run; # shellcheck shell=bash as the first line of one that is sourced",
  1091:
    "# shellcheck source=<path from the script's folder> on the line above, or source=/dev/null for a file of the machine's",
  1090: "# shellcheck source=<path from the script's folder> on the line above",
]

func layOutShell(_ files: [String], repository: String) throws {
  // shfmt reads a script's language from its name and its first line, both of which a copy has
  try layOutCopies(of: files, in: repository, by: "shfmt") { copies in
    let refused = try refusalOfALayout(
      by: "shfmt", [try PinnedTool.shfmt.fetched(), "--write"] + shfmtStyle, on: files, in: copies,
      fix: "it cannot lay out the files above: mend them")
    // each copy is replaced in one go or left
    return LayoutOfCopies(files: files, refused: refused)
  }
}

/// The files written by hand that end in a suffix given, in capitals too, or whose first line names a program given. One
/// whose first line is not read may be such a script: it is in no list, and refused, unless `whereNotRead` takes it to tell
/// it once the others are looked at.
func scripts(
  endingIn suffixes: [String], runBy programs: [String], repository: String, frozen: Set<String>,
  whereNotRead: (NotRead) throws -> Void
) throws
  -> [String]
{
  try filesWrittenByHand(endingIn: [""], repository: repository, frozen: frozen).filter { file in
    if suffixes.contains(where: file.lowercased().hasSuffix) { return true }
    let lines: [Substring]
    do throws(NotRead) { lines = try firstLines(ofFile: "\(repository)/\(file)") } catch {
      try whereNotRead(error)
      return false
    }
    guard let first = lines.first,
      let program = program(runningAFileThatStarts: first)
    else { return false }
    return programs.contains(program)
  }
}

/// The program a `#!` line names, without its version: `python` of `#!/usr/bin/env python3`, and of `uv run`, which
/// runs a Python script.
func program(runningAFileThatStarts line: Substring) -> String? {
  guard line.hasPrefix("#!") else { return nil }
  var words = line.dropFirst(2).split(whereSeparator: \.isWhitespace)
    .map { String($0.split(separator: "/").last ?? "") }
  if words.first == "env" {
    words.removeFirst()
    words = Array(words.drop { $0.hasPrefix("-") || $0.contains("=") })
  }
  guard let program = words.first else { return nil }
  if program == "uv" { return "python" }
  return String(program.prefix { $0.isLetter })
}

/// The lines of a file, one that ends in a carriage return and a line feed too.
func linesOfText(ofFile file: String, repository: String) throws -> [Substring] {
  guard let text = try textInUTF8(ofFile: "\(repository)/\(file)") else {
    throw Refused("\(file) is no text in UTF-8: write it in UTF-8")
  }
  return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
}

/// Each line of a file that matches, as `file:line: the line`.
func lines(matching pattern: some RegexComponent, inFile file: String, repository: String) throws
  -> [String]
{
  try linesOfText(ofFile: file, repository: repository).enumerated()
    .filter { $0.element.firstMatch(of: pattern) != nil }
    .map { "\(file):\($0.offset + 1): \($0.element.trimmingCharacters(in: .whitespaces))" }
}
