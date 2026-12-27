import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func found(in body: String) -> [String] {
  swiftFindings(
    in: "func f() throws {\n\(body)\n}\n", of: "Sources/A/A.swift", builtOnMacOS: false,
    by: [.folderListIsSorted])
}

private let names = "files.contentsOfDirectory(atPath: p)"
private let urls = "files.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)"

@Test(arguments: [
  ("print(try \(names))", "the list is printed"),
  ("let a = try \(names).first", "the first of the list is taken"),
  ("let a = (try? \(names))?.last", "the last of the list is taken"),
  (
    "let a = try \(names).filter { $0.hasSuffix(\".a\") }[0]",
    "one of the list is taken by its number"
  ),
  ("let a = try \(names).prefix(2)", "a part of the list is taken by its place"),
  (
    "let a = try \(names).map { \"\\($0)/\" }.joined(separator: \" \")",
    "its names are joined to one text"
  ),
  ("let a = ((try? \(names)) ?? []).joined()", "its names are joined to one text"),
  (
    "let all = try \(names).joined()\nif all.contains(\"a\") { print(all) }",
    "its names are joined to one text"
  ),
  ("#expect(try \(names).joined() == all)", "its names are joined to one text"),
  ("Kite.record(\"left: \\(try \(names))\")", "the list is written into a text"),
  ("for name in try \(names) { if name != \".a\" { print(name) } }", "a loop prints its names"),
  ("throw Torn(\"\\(try \(names)) are left\")", "the list is written into a text"),
  ("#expect(try \(names) == [\"a\", \"b\"])", "the list is compared name by name"),
  ("#expect(try \(names) == all.sorted())", "the list is compared name by name"),
  ("let a = try JSONEncoder().encode(\(names))", "the list is written"),
  ("let a = files.subpaths(atPath: p)?.first", "the first of the list is taken"),
  ("for name in try \(names) { print(name) }", "a loop prints its names"),
  (
    "for url in try \(urls) { let a = url.path; hash.update(data: Data(a.utf8)) }",
    "a loop hashes them one after another"
  ),
  (
    "for name in try \(names) where a { text += \"\\(name) \" }",
    "a loop writes its names into a text"
  ),
  (
    "for name in try \(names) { out.write(Data(name.utf8)) }",
    "a loop writes them one after another"
  ),
  ("let all = try \(names)\nprint(all.count)\nlet other = 1\n", ""),
  // of one ending there may be several
  (
    "let a = try \(urls).filter { $0.pathExtension == \"json\" }.first",
    "the first of the list is taken"
  ),
  (
    "let a = try \(urls).filter { url in \"json\" == url.pathExtension }.first",
    "the first of the list is taken"
  ),
  (
    "for url in try \(urls) where url.pathExtension == \"json\" { print(url) }",
    "a loop prints its names"
  ),
  (
    "for url in try \(urls) { guard url.pathExtension == \"json\" else { continue }; print(url) }",
    "a loop prints its names"
  ),
  (
    "for url in try \(urls) { let ending = url.pathExtension; if ending == \"json\" { print(url) } }",
    "a loop prints its names"
  ),
  (
    "for url in try \(urls) { if url.pathExtension != \"json\" { continue }; print(url) }",
    "a loop prints its names"
  ),
  (
    "for url in try \(urls) { switch url.pathExtension { case \"json\": print(url)\ndefault: break } }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { if !known.contains(where: { $0 == name }) { print(name) } }",
    "a loop prints its names"
  ),
  ("for name in try \(names) { text += name + \"\\n\" }", "a loop writes its names into a text"),
  (
    "for name in try \(names) { text += (\"- \" + name) }", "a loop writes its names into a text"
  ),
  (
    "for name in try \(names) { text += name.isEmpty ? \"\" : name }",
    "a loop writes its names into a text"
  ),
  (
    "let a = try #require(files.enumerator(at: u, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.first",
    "the first of the list is taken"
  ),
  ("print(try #require(files.subpaths(atPath: p)))", "the list is printed"),
  // where the first match stands hangs on the order
  ("let a = try \(names).joined().range(of: \"a\")", "its names are joined to one text"),
  (
    "let a = try \(names).joined().firstMatch(of: /a./)?.output == \"ab\"",
    "its names are joined to one text"
  ),
  (
    "var all = \"\"\nfor name in try \(names) { all += \"\\(name)\\n\" }\n#expect(all.contains(\"a\"))\nprint(all)",
    "a loop writes its names into a text"
  ),
  (
    "var all = \"\"\nfor name in try \(names) { all += \"\\(name)\\n\" }",
    "a loop writes its names into a text"
  ),
  (
    "all = \"\"\nfor name in try \(names) { all += \"\\(name)\\n\" }\n#expect(all.contains(\"a\"))",
    "a loop writes its names into a text"
  ),
  (
    "for p in all { var all = \"\"; for name in try \(names) { all += name + \"\\n\"; if all.count > 9 { break } }; #expect(all.contains(\"a\")) }",
    "a loop writes its names into a text"
  ),
  // the first alone is kept
  (
    "var all = \"\"\nfor name in try \(names) { if all.isEmpty { all += name + \"\\n\" } }\n#expect(all.contains(\"a\"))",
    "a loop writes its names into a text"
  ),
  (
    "var all = \"\"\nfor name in try \(names) { if more, all.isEmpty { all += \"- \"; all += name + \"\\n\" } }\n#expect(all.contains(\"a\"))",
    "a loop writes its names into a text"
  ),
  // which names it holds hangs on the order where the loop asks how much it holds yet
  (
    "var all = \"\"\nfor name in try \(names) { if all.count > 9 { break }; all += name + \"\\n\" }\n#expect(all.contains(\"a\"))",
    "a loop writes its names into a text"
  ),
  (
    "for url in try \(urls) where url.standardizedFileURL.pathExtension == \"a\" { print(url) }",
    "a loop prints its names"
  ),
  // what runs for every name but the one
  (
    "for name in try \(names) { if name == \".DS_Store\" { g() } else { print(name) } }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { if name == \"a\" { g() } else if name == \"b\" { h() } else { print(name) } }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { switch name { case \"a\": g()\ndefault: print(name) } }",
    "a loop prints its names in line 3"
  ),
  (
    "for name in try \(names) { switch name { case \"a\": g()\ncase let other: print(other) } }",
    "a loop prints its names in line 3"
  ),
  (
    "for name in try \(names) { switch name { case \"a\": g()\ncase let other where other.hasSuffix(\".b\"): print(other)\ndefault: g() } }",
    "a loop prints its names in line 3"
  ),
  (
    "for name in try \(names) { switch name { case \"a\": g()\ncase _ where more: print(name)\ndefault: g() } }",
    "a loop prints its names in line 3"
  ),
  (
    "for name in try \(names) { switch name { case \"a\": g()\n#if os(Linux)\ndefault: print(name)\n#endif\n} }",
    "a loop prints its names in line 4"
  ),
  // the one name that a nested block goes on with is not that of what stands after it
  (
    "for name in try \(names) { if more { guard name == \"a\" else { continue }; g() }; print(name) }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { if more { if name != \"a\" { continue } }; print(name) }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { if more { g() } else if name != \"a\" { continue }; print(name) }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { for b in all { guard name == \"a\" else { continue }; g(b) }; print(name) }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { all.forEach { guard name == \"a\" else { return }; g($0) }; print(name) }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { switch more { case true: guard name == \"a\" else { continue }\ndefault: g() }; print(name) }",
    "a loop prints its names in line 3"
  ),
  (
    "for name in try \(names) { do { try g(); guard name == \"a\" else { continue } } catch {}; print(name) }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { one: do { guard name == \"a\" else { break one } }; print(name) }",
    "a loop prints its names"
  ),
  (
    "for name in try \(names) { guard name == \"a\" else { print(name); continue } }",
    "a loop prints its names"
  ),
  // the name that a case gives the entry is another's past the case, and an if on that one is no one name of the list
  (
    "for name in try \(names) { switch name { case let other: g(other) }; if other == \"a\" { print(name) } }",
    "a loop prints its names"
  ),
  ("print(try \(names)\n.dropFirst()\n.last ?? \"\")", "a part of the list is taken by its place"),
  (
    "let a = files.enumerator(atPath: p)?.compactMap { $0\nas? String }.first",
    "the first of the list is taken"
  ),
  ("let all = try \(names)\nlet other = 1\nprint(all)", "the list is printed in line 4"),
  ("guard let all = try? \(names) else { return }\nprint(all)", "the list is printed in line 3"),
  ("if let all = try? \(names) {\nprint(all)\n}", "the list is printed in line 3"),
])
func aListUsedInTheSystemsOrderIsFound(body: String, use: String) {
  #expect(
    found(in: body).map { $0.split(separator: "\n")[0].split(separator: ", and ").last ?? "" }
      == (use.isEmpty ? [] : ["\(use) [folder-list-is-sorted]"]))
}

/// Each has no order, is given one, or goes where the syntax does not follow it.
@Test(arguments: [
  "print(try \(names).sorted())", "print(try \(names).count)", "let a = try Set(\(names))",
  "for name in try \(names).sorted() { print(name) }", "let a = try \(names).contains(\"a\")",
  "let a = try \(names).first { $0.hasSuffix(\".a\") }", "let a = try \(names).isEmpty",
  "let a = try \(names).filter { $0 == \"a\" }.first", "#expect(try \(names) == [\"a\"])",
  "#expect(try \(names) == [])", "#expect(try Set(\(names)) == [\"a\", \"b\"])",
  "#expect(a, \"\\(try \(names))\")", "Issue.record(\"left: \\(try \(names))\")",
  "Issue\n.record(\"left: \\(try \(names))\")",
  "let all = try \(names).joined()\n#expect(all.contains(\"a\"))\n#expect(!all.contains(\"b\"), \"\\(all)\")",
  "let files = try \(names)\nlet all = try files.map(text).joined()\nif all.contains(\"a\") { g() }",
  "if (try? \(names))?.joined().contains(\"a\") == true { g() }",
  "let all = ((try? \(names)) ?? []).joined()\nlet a = all.isEmpty",
  "#expect(try \(names).joined().range(of: \"a\") == nil)",
  "let a = try \(names).joined(separator: \" \").firstMatch(of: /a.*b/) != nil && more",
  "let all = try \(names).joined()\nlet a = more || nil != all.range(of: \"a\")",
  "var all = \"\"\nfor name in try \(names) { all += \"\\(name)\\n\" }\n#expect(all.contains(\"a\"))\n#expect(all.range(of: \"b\") == nil)",
  "var all = \"\"\nif more { for name in try \(names) { all += name + \" \" } }\nall += \"-\"\nif all.isEmpty { g() }",
  "var all = \"\"\nfor name in try \(names) { if !all.isEmpty { all += \", \" }; all += name + \".\" }\n#expect(all.count == 9)",
  // each name is kept, whichever the first is
  "var all = \"\"\nfor name in try \(names) { if all.isEmpty { all += name + \".\" } else { all += \", \" + name } }\n#expect(all.count == 9)",
  "var all = \"\"\nfor name in try \(names) { if all.isEmpty { all += name + \".\"; continue }; all += \", \" + name }\n#expect(all.count == 9)",
  "var all = \"\"\nif all.isEmpty { for name in try \(names) { all += name + \".\" } }\n#expect(all.count == 9)",
  "for p in all { var all = \"\"; for name in try \(names) { all += name + \"\\n\" }; if all.count == 9 { g() } }",
  "let a = try \(urls).filter { $0.standardizedFileURL == u }.first",
  "let a = try \(urls).filter { u.path == $0.resolvingSymlinksInPath().path }.first",
  "for url in try \(urls) where url.resolvingSymlinksInPath() == u { print(url) }",
  "for name in try \(names) { try files.removeItem(atPath: name) }",
  "for name in try \(names) { size += sizes[name] ?? 0 }",
  "for name in try \(names) { print(\".\") }",
  "for name in try \(names) { size += name == \"a\" ? 1 : 0 }",
  "for name in try \(names) { size += sizes[name] ?? count(of: name + \".a\") }",
  "for name in try \(names) { all += [name + \".a\"] }",
  "let a = try \(urls).filter { $0.lastPathComponent == \"a\" }.first",
  "let a = try \(urls).filter { (url: URL) in url.path() == p }.first",
  "for url in try \(urls) where p == url.path { print(url) }",
  "for url in try \(urls) { let name = url.lastPathComponent; guard name == \"a\" else { continue }; print(url) }",
  "for url in try \(urls) { switch url.lastPathComponent { case \"a\": print(url)\ndefault: break } }",
  "let all = try #require(files.subpaths(atPath: p))\n#expect(all.contains(\"a\"))",
  "for name in try \(names) { try Data().write(to: at(name)) }", "return try \(names)",
  "try use(\(names))", "for name in try \(names) where name == \"a\" { print(name) }",
  "for name in try \(names) { if name == \"a\" { print(name) } }",
  "for name in try \(names) { guard name == \"a\" else { continue }; print(name) }",
  "for name in try \(names) { if name != \"a\" { continue }; print(name) }",
  // the one name alone, beside what runs for every other
  "for name in try \(names) { if name == \"a\" { print(name) } else { g() } }",
  "for name in try \(names) { if name == \"a\" { g() } else if name == \"b\" { print(name) } else { h() } }",
  "for name in try \(names) { if name != \"a\" { g() } else { print(name) } }",
  "for name in try \(names) { switch name { case \"a\": print(name)\ndefault: g() } }",
  // past its case the name that it gave is another variable, also where nothing of the case was looked at
  "for name in try \(names) { switch name { case let other: g(other) }; print(other) }",
  "for name in try \(names) { switch name { case let other where other == \"a\": g(other)\ndefault: g() }; print(other) }",
  "for name in try \(names) { switch name { case let other where other == \"a\": print(other)\ndefault: g() } }",
  "for name in try \(names) { if more { guard name == \"a\" else { continue }; print(name) } }",
  "for name in try \(names) { if more { if name != \"a\" { continue }; print(name) } }",
  "for name in try \(names) { if name != \"a\" { continue } else { print(name) } }",
  "for name in try \(names) { guard name == \"a\" else { continue }; if more { g() }; print(name) }",
  "for name in try \(names) { do { guard name == \"a\" else { continue } }; print(name) }",
  "for name in try \(names) { guard name != \"a\" else { print(name); continue } }",
  "for name in try \(names) { var one = SHA256(); one.update(data: Data(name.utf8)); all[name] = one.finalize() }",
  "for url in try \(urls) { let own = try FileHandle(forWritingTo: url); try own.write(contentsOf: Data(url.path.utf8)) }",
  "for name in try \(names) { var line = \"\"; line += \"\\(name).\"; lines.insert(line) }",
  "for name in try \(names) { texts[name] += \"\\(name).\" }", "#expect(try \(names).first == nil)",
  "guard try \(names).first != nil else { return }", "let a = try \(names).dropFirst().isEmpty",
  "let all = try \(names)\nif let first = all.first, all.dropFirst().isEmpty { print(first) }",
  "var all = try \(names)\nall.sort()\nprint(all)",
  "let all = try \(names)\nif let first = all.first, all\n.dropFirst()\n.isEmpty { print(first) }",
  "let all = try \(names)\n#expect(all.count == 1)\nprint(all[0])",
  "let all = try \(names)\nlet g = { (all: [Int]) in print(all) }",
  "let all = try \(names) + more\nprint(all)",
  "let a = zip.contentsOfDirectory(named: \"a\").first",
  "let a = try contentsOfDirectory(atPath: p).first",
  // an enumerator that is asked more than its names, and one whose names are not cast
  "guard let walk = files.enumerator(atPath: p) else { return }\nfor case let a as String in walk { print(a); walk.skipDescendants() }",
  "for a in files.enumerator(atPath: p)! { print(a) }",
  "while let a = walk?.nextObject() as? String { print(a) }", "let a = try \(names) == other",
])
func aListWithNoOrderToHoldIsPassedOver(body: String) {
  #expect(found(in: body) == [])
}

/// The line with what the finding says done to it.
private func mended(_ line: String) throws -> String {
  let fix = try #require(found(in: line).first?.split(separator: "\n  fix: write ").last, "\(line)")
  let isAfter = !fix.contains(" in place of ")
  let parts = fix.components(separatedBy: isAfter ? " after " : " in place of ")
  try #require(parts.count == 2, "\(fix)")
  try #require(line.contains(parts[1]), "\(fix)")
  return line.replacing(parts[1], with: isAfter ? parts[1] + parts[0] : parts[0])
}

/// Each shape by its mend, built by the standard's settings, gives the names in their order; none is found again.
@Test func eachMendGivesTheNamesInTheirOrder() throws {
  let shapes = [
    "for name in try files.contentsOfDirectory(atPath: p) { print(name) }",
    "for name in try files.contentsOfDirectory(atPath: p) { switch name { case \".DS_Store\": break; case let other: print(other) } }",
    "print(try files.subpathsOfDirectory(atPath: p).joined(separator: \"\\n\"))",
    "print(files.subpaths(atPath: p)?.joined(separator: \"\\n\") ?? \"\")",
    "print((files.subpaths(atPath: p) ?? []).joined(separator: \"\\n\"))",
    "for url in try files.contentsOfDirectory(at: u, includingPropertiesForKeys: nil) { print(url.lastPathComponent) }",
    "print((try? files.contentsOfDirectory(atPath: p))?.map { \"\\($0)\" }.joined(separator: \"\\n\") ?? \"\")",
    "print(files.enumerator(atPath: p)?.compactMap { $0 as? String }.joined(separator: \"\\n\") ?? \"\")",
    "print((files.enumerator(at: u, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []).map(\\.lastPathComponent).joined(separator: \"\\n\"))",
    "guard let walk = files.enumerator(atPath: p) else { exit(1) }; for case let name as String in walk { print(name) }",
    "guard let urls = files.enumerator(at: u, includingPropertiesForKeys: nil) else { exit(1) }; for case let url as URL in urls { print(url.lastPathComponent) }",
  ]
  let mends = try shapes.map(mended)
  for mend in mends { #expect(found(in: mend) == [], "\(mend)") }
  try inFolder { folder in
    let program = """
      import Foundation
      let files = FileManager.default
      let p = CommandLine.arguments[1]
      let u = URL(fileURLWithPath: p)
      \(mends.map { "do { \($0) }\nprint(\"--\")" }.joined(separator: "\n"))

      """
    let all = (0..<40).map { "kite\($0 * 7919 % 1000)" }
    try write(Dictionary(uniqueKeysWithValues: all.map { ($0, "") }), in: "\(folder)/of")
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(in: folder)
    let said = try answer(["\(folder)/main", "\(folder)/of"], in: folder)
    let lists = said.components(separatedBy: "--").map {
      $0.split(separator: "\n").map(String.init)
    }.dropLast(said.hasSuffix("--") ? 1 : 0)
    #expect(lists.count == shapes.count)
    for (list, mend) in zip(lists, mends) { #expect(list == all.sorted(), "\(mend)") }
  }
}

#if os(Linux)
  /// Beside the macros of a test, each mend is built with those.
  @Test func eachMendInATestIsBuilt() throws {
    let list = "files.enumerator(at: u, includingPropertiesForKeys: nil)"
    let mends = try [
      "print(try #require(\(list)).compactMap { $0 as? URL }.first ?? u)",
      "for case let url as URL in try #require(\(list)) { print(url.path) }",
      "print(try #require(files.subpaths(atPath: p)))",
      "for url in try \(urls) where url.pathExtension == \"json\" { print(url) }",
      "print(try \(urls).filter { $0.pathExtension == \"json\" }.first ?? u)",
      "var text = \"\"; for name in try \(names) { text += name + \"\\n\" }; print(text)",
    ].map(mended)
    for mend in mends { #expect(found(in: mend) == [], "\(mend)") }
    let tests = mends.enumerated().map { "@Test func a\($0)() throws { \($1) }\n" }.joined()
    let text = """
      import Foundation
      import Testing
      let p = "/kites"
      let u = URL(fileURLWithPath: p)
      var files: FileManager { .default }
      \(tests)
      """
    try inFolder { folder in try buildTestsByTheStandard(text, in: folder) }
  }
#endif
