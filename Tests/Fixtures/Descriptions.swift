import Foundation
package import OneGate

/// A `one-gate.json` of one part, laid out as the standard has it, whose checks and steps are written by
/// `describedCheck` and `describedStep`.
public func describedGate(
  _ steps: String..., part: String = "src", systems: [String] = ["linux", "macOS"],
  checks: [String] = []
) -> String {
  func list(_ entries: [String]) -> String { entries.joined(separator: ",\n") }
  let checks = checks.isEmpty ? "" : "\n      \"checks\": [\n\(list(checks))\n      ],"
  return """
    {
      "systems": [\(systems.map(quotedInJSON).joined(separator: ", "))],
      "parts": [
        {
          "part": \(quotedInJSON(part)),\(checks)
          "steps": [
    \(list(steps))
          ]
        }
      ]
    }

    """
}

/// The workflow by which GitHub runs the gate of a public repository, as the standard takes it.
public let workflowOfAPublicGate = """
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

  """

/// A step that runs `script` in a shell.
public func describedStep(_ name: String, _ script: String, reads: String = "src") -> String {
  """
          {
            "step": \(quotedInJSON(name)),
            "run": \(shell(script)),
            "reads": [\(quotedInJSON(reads))],
            "fix": \(quotedInJSON("mend \(name)"))
          }
  """
}

/// A check that runs `script` in a shell.
public func describedCheck(_ name: String, _ script: String, reads: String? = nil) -> String {
  let reads = reads.map { "\n          \"reads\": [\(quotedInJSON($0))]," } ?? ""
  return """
            {
              "check": \(quotedInJSON(name)),
              "run": \(shell(script)),\(reads)
              "fix": \(quotedInJSON("mend \(name)"))
            }
    """
}

/// The words that run `script`, on one line where the layout has them there: ten spaces, the key and the comma with them
/// in 120 characters.
private func shell(_ script: String) -> String {
  let words = ["sh", "-c", script].map(quotedInJSON)
  let line = "[\(words.joined(separator: ", "))]"
  if 10 + "\"run\": ,".count + line.count <= 120 { return line }
  return "[\n\(words.map { "            \($0)" }.joined(separator: ",\n"))\n          ]"
}

/// The words that start the program `one-gate` these tests were built with, by its name, as it is called: it then has no
/// path of its own among its words, so that what a line tells of its command, which is cut, is the same wherever the
/// checkout lies. It is given `environment` beside them.
package func oneGateByItsName(givenBeside environment: [String: String] = [:]) throws -> [String] {
  let path = environment["PATH"] ?? ProcessInfo.processInfo.environment["PATH"] ?? ""
  return ["env"] + onThisMachine(environment)
    + ["PATH=\(try folderOfOneGate()):\(path)", "one-gate"]
}

/// Runs `one-gate` by its name (`oneGateByItsName`). It takes itself to be on the machine, whatever runs the tests, unless
/// `environment` says otherwise.
/// `first` is a command of the shell that starts it, run before it: `ulimit -Sn 128`.
package func oneGate(
  _ words: String..., in folder: String, environment: [String: String] = [:],
  first: String? = nil, stoppingAfter bound: Duration = programTimeBound
) throws -> (end: End, log: String) {
  try oneGate(words, in: folder, environment, first, bound)
}

/// As `oneGate`, on a machine whose temporary folder is this call's own, where no other run has left anything. Before all else
/// `one-gate test` tells, in lines of its own, which runs that were killed left their folder in the machine's, and other tests
/// kill theirs at any time: a test that compares all that it prints, or that goes by where a line stands in it, runs it so.
package func oneGateOnAMachineOfItsOwn(
  _ words: String..., in folder: String, first: String? = nil
) throws -> (end: End, log: String) {
  try inFolder { try oneGate(words, in: folder, ["TMPDIR": $0], first, programTimeBound) }
}

private func oneGate(
  _ words: [String], in folder: String, _ environment: [String: String], _ first: String?,
  _ bound: Duration
) throws -> (end: End, log: String) {
  let limited = first.map { ["sh", "-c", "\($0) && exec \"$@\"", "sh"] } ?? []
  return try attemptInOneLog(
    limited + oneGateByItsName(givenBeside: environment) + words, in: folder,
    environment: .ofThisProcess(adding: environment), stoppingAfter: bound)
}

public func folderOfOneGate() throws -> String {
  (try besideTheTests("one-gate") as NSString).deletingLastPathComponent
}

/// `env`'s words that have a program take itself to be on the machine, where a whole gate in a container runs the tests.
public func onThisMachine(_ environment: [String: String] = [:]) -> [String] {
  environment["ONE_GATE_CONTAINER"] == nil ? ["-u", "ONE_GATE_CONTAINER"] : []
}

/// The last line of a `one-gate format` in a repository that has moved to one-gate.
public let lastOfAFormat =
  "gate: one-gate format asks the formatters and the linters of the layout alone, and the rest of the standard was not "
  + "looked at: one-gate standard looks at it"
