import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func found(in text: String, of file: String = "Sources/kite/main.swift") -> [String] {
  swiftFindings(in: text, of: file, builtOnMacOS: false, by: [.entryCatches])
}

private func lines(_ found: [String]) -> [String] {
  found.map { String($0.split(separator: ":")[1]) }
}

@Test(arguments: [
  "try f()", "let a = try f()", "a = try f()", "if try f() == 1 { g() }", "if b { try f() }",
  "for a in try f() { g() }", "while true { try f() }", "do { try f() }", "throw Kite.torn",
  "guard let a = try f() else { exit(1) }", "for try await a in b { g() }",
  "#if os(Linux)\ntry f()\n#endif",
  "do { g() } catch { try f() }", "switch try f() { default: break }",
  // a try? takes what stands to its right, but no argument beside it and no other value of a ? :
  "let a = b ? (try? f()) : (try g())", "let a = b ? try? f() : (try g())",
  "h(try f(), try? g())", "let a = (try f()) + ((try? g()) ?? 0)",
])
func whatThrowsAtTheTopLevelIsFound(statement: String) {
  let one = statement.contains("#if") ? "\(statement)\n" : "// a comment\n\(statement)\n"
  #expect(lines(found(in: one)) == ["2"])
  // a file of declarations alone is no program's top level, whatever its name, and any other is
  let isDeclared = statement.hasPrefix("let")
  #expect(lines(found(in: one, of: "scripts/kite.swift")) == (isDeclared ? [] : ["2"]))
  // what a function holds is its caller's to catch
  #expect(found(in: "func h() throws {\n\(one)}\n") == [])
}

@Test(arguments: [
  "do { try f() } catch { exit(1) }", "do { try f() } catch let error as Kite { exit(1) }",
  "let a = try? f()", "exit(exitOnError { try f() })", "struct A { func f() throws { try g() } }",
  "var a: Int { get throws { try f() } }", "async let a = try f()",
  "do { throw Kite.torn } catch {}",
  "let text = \"try f()\"",
  // a try? gives nil for what a try in it throws, and a try! ends the program by words of its own
  "let a = try? f(try g())", "let a = try! f(try g())", "a = try? f([try g()])",
  "let a = try? f() + (try g())", "a = try? f() + h(try g())", "let a = try? b ? f() : (try g())",
  "let a = unsafe try? f() + (try g())", "if let a = try? f(try g()) { h(a) }",
  // what a closure in it throws is its caller's
  "let a = try? later { try g() }", "let a = try? later(f(), { try g() })",
])
func whatIsCaughtOrThrownElsewhereIsPassedOver(statement: String) {
  #expect(found(in: "\(statement)\n") == [])
}

@Test func theMainOfTheTypeThatIsMainIsFoundWhereItThrows() {
  let main = "static func main() async throws {}"
  for text in [
    "@main struct A {\n  \(main)\n}\n", "@main public enum A {}\nextension A {\n  \(main)\n}\n",
    "#if os(macOS)\n  @main final class A { \(main) }\n#endif\n",
    "@main struct A {\n  static func main() throws(Kite) {}\n}\n",
  ] {
    #expect(found(in: text, of: "Sources/kite/Kite.swift").count == 1, "\(text)")
  }
  for text in [
    "struct A {\n  \(main)\n}\n", "@main struct A {}\nstruct B {\n  \(main)\n}\n",
    "@main struct A: ParsableCommand { func run() throws {} }\n",
    "@main struct A { static func main() async {} }\n",
    "@main struct A { func main() throws {} }\n",
    "@main struct A { static func main() {}; static func main(_ words: [String]) throws {} }\n",
    "@main struct A { static func main() throws(Never) {} }\n",
  ] {
    #expect(found(in: text, of: "Sources/kite/Kite.swift") == [], "\(text)")
  }
}

private let torn = """
  struct Torn: Error, CustomStringConvertible { let description = "the kite is torn: mend it" }

  """

/// `text` with what each finding says done to it.
private func mended(_ text: String, of file: String) throws -> String {
  var text = text
  var functions: [String] = []
  for finding in found(in: text, of: file) {
    let fix = try #require(finding.split(separator: "\n  fix: ").last)
    if let said = fix.firstMatch(
      of: /^write (.*) in place of (.*), with import Foundation and once in the file (.*)$/)
    {
      text = text.replacing(said.2, with: said.1)
      if !functions.contains(String(said.3)) { functions.append(String(said.3)) }
    } else if let said = fix.firstMatch(
      of: /^write (.*) in place of (.*), and beside it, with import Foundation, (.*)$/)
    {
      text = text.replacing("\(said.2) {", with: "\(said.3)\n  \(said.1) {")
    } else if let said = fix.firstMatch(of: /^write (do.*), with import Foundation; … is/) {
      let loop = try #require(text.firstMatch(of: /(?m)^for try .*$/)).output
      text = text.replacing(loop, with: said.1.replacing("…", with: loop))
    } else {
      let said = try #require(fix.firstMatch(of: /^write (.*), with import Foundation$/), "\(fix)")
      text = text.replacing("{ throw Torn() }\n", with: "{ \(said.1) }\n")
        .replacing("\nthrow Torn()\n", with: "\n\(said.1)\n")
    }
  }
  return "import Foundation\n" + text + functions.joined(separator: "\n") + "\n"
}

/// A script's statements are the program, whatever its name.
@Test func aScriptIsReadAsAMainSwift() {
  #expect(lines(found(in: "#!/usr/bin/env swift\ntry f()\n", of: "scripts/a.swift")) == ["2"])
}

/// Built by the standard's settings, the program ends as a crash before its mend, and after it says the error alone and
/// ends with 1.
@Test(
  arguments: [
    (
      "main.swift",
      """
      final class Kite { var length = 0 }
      let kite = Kite()
      @discardableResult func length(_ isTorn: Bool) throws -> Int { if isTorn { throw Torn() }; return 2 }
      @MainActor func later() async throws -> Kite { kite }
      struct Own: ~Copyable { let length = 2; init() throws { if CommandLine.arguments.isEmpty { throw Torn() } } }
      func length(of name: UnsafePointer<CChar>) throws -> Int { unsafe Int(strlen(name)) }
      let one = try length(false) + 1
      let same = try await later()
      if try length(false) == 2 { print("flies", one, same.length) }
      guard case let two = try length(false), two == 2 else { exit(3) }
      try length(false)
      let own = try Own() // a kite of no copy
      let marked = unsafe try length(of: "a")
      if own.length + marked != 3 { exit(4) }
      kite.length = try length(true)

      """
    ),
    ("main.swift", "print(\"flies\")\nthrow Torn()\n"),
    (
      "main.swift",
      """
      print("flies")
      func later(_ n: Int) async -> Int { n }
      func serve(_ work: @escaping (Int) async -> Int) throws -> Int { 1 }
      let got = try serve { await later($0) }
      // it is not to be called where the program awaits, which it does not by the await of the closure
      RunLoop.main.run(until: Date())
      if got == 1 { throw Torn() }

      """
    ),
    (
      "Kite.swift",
      """
      @MainActor func fly() { print("flies") }
      @main struct Kite {
        @MainActor static func main() async throws { fly(); throw Torn() }
      }

      """
    ),
    (
      "main.swift",
      """
      print("flies")
      for try await _ in AsyncThrowingStream<Int, any Error>(unfolding: { throw Torn() }) {}

      """
    ),
    (
      "Kite.swift",
      """
      @MainActor func fly() { print("flies") }
      @main struct Kite {
        static func main() async throws { fly(); throw Torn() }
      }

      """
    ),
    (
      "Kite.swift",
      """
      @main enum Kite {
        static func main() throws(Torn) { print("flies"); throw Torn() }
      }

      """
    ),
  ] as [(String, String)])
func theMendSaysTheErrorAndEndsWithOne(file: String, text: String) throws {
  let texts = ["import Foundation\n\(torn)\(text)", try mended(torn + text, of: file)]
  #expect(found(in: texts[1], of: file) == [])
  let ran = try atOnce(texts) { text in
    try inFolder { folder in
      try write([file: text], in: folder)
      try buildByTheStandard(
        [file], options: file == "main.swift" ? [] : ["-parse-as-library"], in: folder)
      // the stack that a crash prints takes seconds to make
      return try attempt(
        ["env", "SWIFT_BACKTRACE=enable=no", "\(folder)/main"], in: folder)
    }
  }
  let (before, after) = (ran[0], ran[1])
  #expect(before.errors.contains("Fatal error: Error raised at top level: the kite is torn"))
  #expect(before.end != .exited(1))
  #expect(after.output.hasPrefix("flies"))
  #expect(after.errors == "the kite is torn: mend it")
  #expect(after.end == .exited(1))
}
