import Foundation

/// A tool that OneGate itself starts for a step of a kind, and how its version is asked: a step's pass is of it, as it is of
/// the Swift. What a `"run"` starts nobody knows, and README's "The two runs" says what its writer does.
package struct ToolOfAStep: Hashable, Sendable {
  package enum Name: String, Sendable {
    case java
    case node
    case xcode = "Xcode"
  }

  /// The step or the check it is started for, `<part>/<step>`. Two may start another of one name, of one kind too: each has a
  /// `JAVA_HOME`, a folder or an `"under"` of its own.
  let step: String
  let question: Question

  /// How the version is asked, the same for two steps that start the same.
  struct Question: Hashable {
    let name: Name
    /// The program asked, with the step's own variables and in the folder it runs in, by the root: a version may be chosen by
    /// either.
    let words: [String]
    let environment: [String: String]
    let folder: String?
  }

  init(
    _ name: Name, for step: String, askedBy words: [String], environment: [String: String],
    in folder: String?
  ) {
    self.step = step
    question = Question(name: name, words: words, environment: environment, folder: folder)
  }

  /// As a record names it, before its version: `app/unit's java`.
  var named: String { "\(step)'s \(question.name.rawValue)" }

  /// The version in what the tool printed; nil where it has none.
  static func version(of name: Name, in printed: String) -> String? {
    switch name {
    // a JAVA_TOOL_OPTIONS is told before it
    case .java: printed.firstMatch(of: /\ version "([^"\s]+)"/).map { String($0.1) }
    case .node: printed.firstMatch(of: /^(v\d\S*)$/.anchorsMatchLineEndings()).map { String($0.1) }
    // two betas of one Xcode differ in the build alone
    case .xcode:
      printed.firstMatch(of: /^Xcode (\S+)\s+Build version (\S+)/.anchorsMatchLineEndings()).map {
        "\($0.1) \($0.2)"
      }
    }
  }
}

extension DescribedEntry {
  /// The tool this entry's kind starts for it as an entry of `part`, beside Swift, whose version every record holds; nil of a kind that starts none, and
  /// of `"run"`.
  func tool(in part: String) -> ToolOfAStep? {
    let step = "\(part)/\(name)"
    return switch kind {
    case .run, .swiftTest, .refuseLines: nil
    case .nodeTest:
      ToolOfAStep(
        .node, for: step, askedBy: ["node", "--version"], environment: environment, in: folder)
    case .xcodebuildTest:
      ToolOfAStep(
        .xcode, for: step, askedBy: ["xcodebuild", "-version"], environment: environment,
        in: nil)
    case .gradleTest(let tests):
      javaOfGradle(of: step, running: under + tests.words, in: tests.project)
    case .gradleDetekt(let detekt):
      javaOfGradle(of: step, running: gradle([detekt.task]), in: detekt.project)
    case .detekt:
      ToolOfAStep(
        .java, for: step, askedBy: ["java", "-version"], environment: [:], in: nil)
    }
  }

  /// The Java that Gradle's wrapper starts Gradle with, as `javaRefusal` finds it.
  private func javaOfGradle(of step: String, running words: [String], in project: String)
    -> ToolOfAStep
  {
    let home = homesOfJava(startedBy: words, environment: environment).first ?? nil
    return ToolOfAStep(
      .java, for: step, askedBy: [home.map { "\($0)/bin/java" } ?? "java", "-version"],
      environment: environment, in: project)
  }
}

/// The tools of a step, or of every step of a run, as they are on this machine.
package struct ToolsHere: Equatable, Sendable {
  /// The version of each by its name (`ToolOfAStep.named`), which tells the step it is started for: a step goes by no other's.
  var known: [String: String] = [:]
  /// The names of those of which no program is found, as in a shell that no login's file set up: what the step passed with
  /// is not run here, and nothing says that it is another now.
  var notFound: Set<String> = []
  /// Why the version of each other is not known, by its name.
  var unknown: [String: String] = [:]

  /// As a record holds them, `web/unit's node v22.1.0`: one of no known version as `web/unit's node unknown`, by which no
  /// pass serves.
  package var written: Set<String> {
    Set(known.map { "\($0) \($1)" } + notFound.union(unknown.keys).map { "\($0) \(noVersion)" })
  }

  /// Whether a pass with `tools` serves by them: it names each that is known, and some version of one that is not found
  /// here. None serves a step of whose tools one's version is not known, now or then. A look for a commit that serves every
  /// step passes over those of now (`leavingOutTheUnknown`), as no commit serves their steps.
  package func areServed(byAPassWith tools: Set<String>, leavingOutTheUnknown: Bool = false) -> Bool
  {
    (leavingOutTheUnknown || unknown.isEmpty) && differences(from: tools).isEmpty
  }

  /// Whether a step's own pass with `tools` was of these, whatever version of one that is not found here it names.
  func are(those tools: Set<String>) -> Bool {
    let then = versionsByName(tools)
    return Set(then.keys) == notFound.union(known.keys).union(unknown.keys)
      && known.allSatisfy { then[$0] == $1 }
      && unknown.keys.allSatisfy { then[$0] == noVersion }
  }

  /// How a pass with `tools` was of others, each as the end of a sentence on it: `it ran with web/unit's node v22.1.0, and
  /// v24.0.0 runs here`.
  package func differences(from tools: Set<String>) -> [String] {
    let all = versionsByName(tools)
    return notFound.union(known.keys).sorted().compactMap { name in
      let (here, then) = (known[name], all[name])
      if let then, then != noVersion, here == nil || here == then { return nil }
      let ran =
        switch then {
        case nil: "it names no version of \(name)"
        case noVersion?: "it ran with \(name) of a version not known"
        case let then?: "it ran with \(name) \(then)"
        }
      return "\(ran), and " + (here.map { "\($0) runs here" } ?? "none is found here")
    }
  }

  /// What the line of a step says that is skipped by a pass with `tools`, where one of its own is not found here.
  func saidOfThoseNotFound(goingBy tools: Set<String>) -> String {
    let then = versionsByName(tools)
    return notFound.sorted().map {
      "; \($0) is not found here, so it goes by the pass with \(then[$0] ?? noVersion)"
    }.joined()
  }
}

/// The versions in what a record holds, by the tools' names, which are the first two words of each: a part and a step have
/// no space in theirs, and a version may.
private func versionsByName(_ tools: Set<String>) -> [String: String] {
  let read = tools.map { $0.split(separator: " ", maxSplits: 2).map(String.init) }
  return Dictionary(
    read.filter { $0.count == 3 }.map { ("\($0[0]) \($0[1])", $0[2]) }, uniquingKeysWith: { $1 })
}

/// Whether a pass with `tools` was with those of a failure with `failed`, as records hold them: of the same tools, each of the
/// version the failure names, and of any where it names none.
func areTools(_ tools: Set<String>, thoseOfAFailureWith failed: Set<String>) -> Bool {
  let (passed, failed) = (versionsByName(tools), versionsByName(failed))
  return Set(passed.keys) == Set(failed.keys)
    && failed.allSatisfy { $0.value == noVersion || passed[$0.key] == $0.value }
}

/// What stands for a version that is not known.
private let noVersion = "unknown"

/// Whether a record holds the tool with no version.
func isOfNoVersion(_ tool: String) -> Bool { versionsByName([tool]).values.contains(noVersion) }

/// The versions of the tools that the steps of one run are of, each asked once, when the first step of it is looked at.
package final class VersionsOfTools: ~Sendable {
  private enum Answer {
    case version(String)
    case notFound
    case unknown(why: String)
  }

  private let root: String
  private var asked: [ToolOfAStep.Question: Answer] = [:]

  package init(root: String) { self.root = root }

  package func here(_ tools: Set<ToolOfAStep>) throws -> ToolsHere {
    var here = ToolsHere()
    for tool in tools {
      let name = tool.named
      switch try answer(to: tool.question) {
      case .version(let version): here.known[name] = version
      case .notFound: here.notFound.insert(name)
      case .unknown(let why): here.unknown[name] = why
      }
    }
    return here
  }

  private func answer(to question: ToolOfAStep.Question) throws -> Answer {
    if let known = asked[question] { return known }
    let answer = try ask(question)
    asked[question] = answer
    return answer
  }

  private func ask(_ tool: ToolOfAStep.Question) throws -> Answer {
    // what they stand for is made as the step runs, which is after its passes are looked at
    for placeholder in ["{folder}", "{udid}"]
    where (tool.words + tool.environment.values).contains(where: { $0.contains(placeholder) }) {
      return .unknown(
        why:
          "the step gives it \(placeholder) by a variable, which stands for nothing before the step runs"
      )
    }
    let program = tool.words[0]
    if program.hasPrefix("/"), !FileManager.default.isExecutableFile(atPath: program) {
      return .notFound
    }
    let words = named(tool.words)
    do {
      let (end, printed) = try attemptInOneLog(
        tool.words, in: tool.folder.map { "\(root)/\($0)" } ?? root,
        environment: .ofThisProcess(adding: tool.environment),
        stoppingAfter: .seconds(secondsForAQuestion))
      if end == .exited(0), let version = ToolOfAStep.version(of: tool.name, in: printed) {
        return .version(version)
      }
      return .unknown(
        why: inOneLine(
          (end == .exited(0)
            ? "\(words) ended well and named no version"
            : "\(words) ended with \(end.whatHappened)\(saidOfTheLoad(where: end))")
            + (printed.isEmpty ? ", and printed nothing" : ", and printed: \(printed)")))
    } catch {
      try refuseIfInterrupted()
      if (error as? Refused)?.notOnThePath?.program == program { return .notFound }
      return .unknown(why: inOneLine("\(error)"))
    }
  }
}

/// What a program said of its version, or why it said nothing, as part of a line of the gate's.
private func inOneLine(_ text: String) -> String {
  cutWithoutKeys(onOneLineWithoutKeys(text), to: .firstCharacters(500)).text
}

/// What stands before the tools in the line of a whole run's pass, after its parts' names.
private let toolsMark = "; run by "

/// The most bytes that the tools take in that line, some 400 steps' of them: the line is given to git as one word, of which
/// Linux takes 128 KiB, and is read of each of HEAD's last commits. What is past them is left out.
package let bytesOfToolsAtMost = 16_000

/// The end of a whole run's pass that names the tools its steps ran with, before what it left to another system, and how
/// many it leaves out; empty where none is known but Swift.
package func saidOfTools(_ tools: Set<String>) -> (said: String, leftOut: Int) {
  var bytes = 0
  let named = tools.sorted().prefix {
    bytes += $0.utf8.count + 2
    return bytes <= bytesOfToolsAtMost
  }
  return (named.isEmpty ? "" : toolsMark + named.joined(separator: ", "), tools.count - named.count)
}

/// The tools that the line of a whole run's pass names, as `saidOfTools` wrote them.
package func tools(in line: String) -> Set<String> {
  guard let from = line.range(of: toolsMark)?.upperBound else { return [] }
  let rest = line[from...]
  let end = rest.range(of: leftMark)?.lowerBound ?? rest.endIndex
  return Set(rest[..<end].components(separatedBy: ", "))
}
