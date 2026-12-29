import Foundation

/// Reads the file of JSON it is given (`tools`, the node_modules of OneGate's lock, and `files`, each a `component` and
/// the file `made` of it), writes each component as svelte2tsx makes TypeScript of it, and prints one line of JSON for
/// each: what `WhatWasMade` reads. The compiler that reads a component is the repository's `svelte`, as the content
/// mapper of tsc has it; nothing else of a repository is asked for, and no configuration.
private let translation = #"""
  import { readFileSync, writeFileSync } from "node:fs";
  import { createRequire } from "node:module";

  const { tools, files } = JSON.parse(readFileSync(process.argv[2], "utf8"));
  const require = createRequire(`${tools}/svelte2tsx/`);
  // its main entry asks for a TypeScript older than 7
  const { createTsgoFacade, svelte2tsx } = require("svelte2tsx/tsgo");
  const compiler = require("svelte/compiler");

  /** Where each $props() stands that has a type written beside it. */
  function typedProps(node, found) {
    if (Array.isArray(node)) {
      for (const part of node) typedProps(part, found);
    } else if (typeof node === "object" && node !== null) {
      if (
        node.type === "VariableDeclarator" && node.init?.type === "CallExpression" &&
        node.init.callee.name === "$props" && node.id.typeAnnotation
      ) found.push(node.id.start);
      for (const part of Object.values(node)) typedProps(part, found);
    }
    return found;
  }

  function isTypeScript(script) {
    const language = script.attributes.find((one) => one.name === "lang")?.value;
    return ["ts", "typescript"].includes(language?.[0]?.data);
  }

  const typescript = await createTsgoFacade({ typescript: `${tools}/typescript` });
  for (const { component, made } of files) {
    let said;
    try {
      const text = readFileSync(component, "utf8");
      const { code, spanMappings, spanMapIssues } = await svelte2tsx(text, {
        filename: component, isTsFile: true, mode: "ts", generateSpanMapping: true,
        noSvelteComponentTyped: true, typescript, parse: compiler.parse, version: compiler.VERSION,
      });
      if (spanMapIssues) throw new Error(`its map has faults: ${spanMapIssues.join(", ")}`);
      const tree = compiler.parse(text, { modern: true });
      const scripts = [tree.module, tree.instance].filter((script) => script);
      writeFileSync(made, code);
      said = {
        spans: spanMappings.map((span) => span.slice(0, 5)),
        typedProps: typedProps(scripts, []),
        isJavaScript: scripts.length > 0 && !scripts.some(isTypeScript),
      };
    } catch (error) {
      said = { failure: `${error.start?.line ?? 1}: ${error.message}` };
    }
    console.log(JSON.stringify({ component, ...said }));
  }
  typescript.dispose();

  """#

/// The TypeScript svelte2tsx made of a component, and which of it the component's writer wrote. Places are counted in
/// UTF-16, as JavaScript does.
struct ComponentAsTypeScript {
  /// The component's path in the repository.
  let component: String
  let isJavaScript: Bool
  private let written: [UInt16]
  private let made: Data
  /// What stands in both, letter by letter, in the order it stands in what was made.
  private let same: [(made: Range<Int>, written: Int)]
  private let typedProps: Set<Int>

  /// Where a finding of what was made belongs.
  enum Place: Equatable {
    /// Its first and last letter are the component's own; the component's line, and whether it begins at the names that a
    /// `$props()` with a type beside it gives.
    case own(line: Int, isTypedProps: Bool)
    /// It begins or ends in what svelte2tsx wrote around the component's own text, whose first line this is.
    case around(line: Int)
    /// Nothing the component's writer wrote is in it, or it is of a call that svelte2tsx alone writes.
    case ofNoOne
  }

  fileprivate init(_ said: WhatWasMade.Read, component: String, written: String, made: Data) throws
  {
    self.component = component
    self.written = Array(written.utf16)
    self.made = made
    isJavaScript = said.isJavaScript
    typedProps = Set(said.typedProps)
    let code = Array(String(decoding: made, as: UTF8.self).utf16)
    var same: [(made: Range<Int>, written: Int)] = []
    for span in said.spans {
      guard span.count == 5, span.allSatisfy({ $0 >= 0 }) else {
        throw Refused("\(component): \(span) is no place of its map")
      }
      // 1 is a sign that stands for one of the component, 2 another name of it
      if span[4] != 0 { continue }
      let (from, count, to) = (span[0], span[1], span[2])
      guard count == span[3], from >= same.last?.made.upperBound ?? 0, count <= code.count,
        from <= code.count - count, count <= self.written.count,
        to <= self.written.count - count,
        code[from..<from + count] == self.written[to..<to + count]
      else { throw Refused("\(component): its map gives other text than it has at \(to)") }
      if count > 0 { same.append((from..<from + count, to)) }
    }
    self.same = same
  }

  /// The place of the `length` bytes from `offset` of what was made, as oxlint counts; nil where it has none there.
  func place(offset: Int, length: Int) -> Place? {
    guard offset >= 0, length >= 0, offset <= made.count, length <= made.count - offset else {
      return nil
    }
    func letters(_ bytes: Range<Int>) -> [UInt16] {
      Array(String(decoding: made[bytes], as: UTF8.self).utf16)
    }
    let start = letters(0..<offset).count
    let found = letters(offset..<offset + length)
    let last = start + max(found.count, 1) - 1
    let within = same.filter { $0.made.lowerBound <= last && $0.made.upperBound > start }
    guard let first = within.first else { return .ofNoOne }
    func line(_ place: Int) -> Int { written[..<place].count { $0 == 10 } + 1 }
    if first.made.contains(start), same.contains(where: { $0.made.contains(last) }) {
      let begins = first.written + start - first.made.lowerBound
      return .own(line: line(begins), isTypedProps: typedProps.contains(begins))
    }
    var around: [UInt16] = []
    for (number, letter) in found.enumerated()
    where !within.contains(where: { $0.made.contains(start + number) }) {
      around.append(letter)
    }
    // the names svelte2tsx keeps for itself: Svelte takes none that begins with $$ from a component
    if String(decoding: around, as: UTF16.self).contains(/__sveltets_|svelteHTML|\$\$/) {
      return .ofNoOne
    }
    return .around(line: line(first.written))
  }
}

/// A line of what `translation` prints.
private struct WhatWasMade: Decodable {
  struct Read: Decodable {
    let spans: [[Int]]
    let typedProps: [Int]
    let isJavaScript: Bool
  }
  let component: String
  /// `line: why`, of a component that was not read.
  let failure: String?
  let read: Read?

  private enum CodingKeys: String, CodingKey { case component, failure }

  init(from decoder: any Decoder) throws {
    let line = try decoder.container(keyedBy: CodingKeys.self)
    component = try line.decode(String.self, forKey: .component)
    failure = try line.decodeIfPresent(String.self, forKey: .failure)
    read = failure == nil ? try Read(from: decoder) : nil
  }
}

/// Writes each of `components`, by its path in the repository, as TypeScript at `made`, all by one start of node.
func componentsAsTypeScript(
  _ components: [(name: String, made: String)], writtenByHand: Set<String>, tools: String,
  environment: ProgramEnvironment, root: String
) throws -> [ComponentAsTypeScript] {
  try inFolder { folder in
    let program = "\(folder)/translation.mjs"
    let asked = "\(folder)/asked.json"
    let files = components.map { ["component": "\(root)/\($0.name)", "made": $0.made] }
    try Data(translation.utf8).write(to: URL(fileURLWithPath: program))
    try JSONSerialization.data(withJSONObject: ["tools": tools, "files": files]).write(
      to: URL(fileURLWithPath: asked))
    let (end, output, errors) = try attempt(
      ["node", program, asked], in: folder, environment: environment)
    return try componentsAsTypeScript(
      printed: output, errors: errors, end: end, of: components, writtenByHand: writtenByHand,
      root: root)
  }
}

/// What the translation printed of `components`. One that failed, left a component out or is not understood is refused, as
/// what a component's findings are brought back by would be missing.
func componentsAsTypeScript(
  printed output: String, errors: String, end: End, of components: [(name: String, made: String)],
  writtenByHand: Set<String>, root: String
) throws -> [ComponentAsTypeScript] {
  func refused(_ why: String) -> Refused {
    Refused(
      "\(errors)\nsvelte2tsx ended with \(end.whatHappened) and \(why), so oxlint does not read the components"
    )
  }
  var read: [String: WhatWasMade.Read] = [:]
  var failed: [String] = []
  for line in output.split(separator: "\n") {
    guard let said = try? JSONDecoder().decode(WhatWasMade.self, from: Data(line.utf8)) else {
      throw refused(
        "a line that is not understood: \(cutWithoutKeys(String(line), to: .firstCharacters(200)).text)"
      )
    }
    if let failure = said.failure {
      let component = pathInTheRepository(said.component, root: root)
      failed.append("\(component):\(failure)")
      if !writtenByHand.contains(component) {
        failed.append(
          "  \(component) is frozen, generated or ignored by git, so svelte-check's words on it are not told: mend what "
            + "writes it, or leave it out of the program with what imports it")
      }
    }
    read[said.component] = said.read
  }
  if !failed.isEmpty { throw refused("could not read\n\(failed.joined(separator: "\n"))\n") }
  let left = components.filter { read["\(root)/\($0.name)"] == nil }
  guard end == .exited(0), left.isEmpty, read.count == components.count else {
    throw refused(
      "told of \(read.count) of the \(components.count) components it was given; left out: "
        + "\(left.isEmpty ? "none" : left.map(\.name).joined(separator: " "))")
  }
  return try components.compactMap { component in
    guard let said = read["\(root)/\(component.name)"] else { return nil }
    do {
      return try ComponentAsTypeScript(
        said, component: component.name,
        written: try textOfAll(ofFile: "\(root)/\(component.name)"),
        made: try bytes(ofFile: component.made))
    } catch let error as Refused { throw refused("a map that cannot be read: \(error)") }
  }
}
