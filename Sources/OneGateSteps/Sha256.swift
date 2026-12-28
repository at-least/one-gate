import Foundation

/// The hash of the file's bytes, by `sha256sum` (Linux) or `shasum -a 256` (macOS), each printing it before the path,
/// with a `\` before it where the path holds a `\` or a line's end; the path comes after `--`, so one that begins with
/// `-` is no option.
package func sha256(of path: String) throws -> String {
  let words = hashing([path])
  return try hash(in: try answer(words), printedBy: words)
}

/// The same of each of the files, in their order, as many named to one program as its words have room for. One
/// that is not read is refused by `NotRead`.
package func sha256(ofEach paths: [String]) throws -> [String] {
  try portions(of: paths, after: hashing([])).flatMap { named in
    let words = hashing(named)
    let printed: String
    do { printed = try answer(words) } catch let refused as Refused
      where refused.isOfTheProgramItself
    {
      try refuseIfInterrupted()
      // it says of a file it could not read neither what for nor the mend, which the reading of it here does
      for path in named { try eachPiece(ofFile: path) { _ in true } }
      throw refused
    }
    let lines = printed.split(separator: "\n")
    guard lines.count == named.count else {
      throw Refused("\(words[0]) printed \(lines.count) lines for \(named.count) files")
    }
    return try lines.map { try hash(in: String($0), printedBy: words) }
  }
}

/// The same of a file that may be gone or no longer be read: nil then.
package func sha256(ofWhatIsLeftOf path: String, in root: String) throws -> String? {
  let words = hashing(["\(root)/\(path)"])
  return try answerWhereItPasses(words, in: root).map { try hash(in: $0, printedBy: words) }
}

private func hashing(_ paths: [String]) -> [String] {
  #if os(macOS)
    ["shasum", "-a", "256", "--"] + paths
  #else
    ["sha256sum", "--"] + paths
  #endif
}

private func hash(in line: String, printedBy words: [String]) throws -> String {
  let first = line.split(separator: " ").first ?? ""
  let hash = first.hasPrefix("\\") ? first.dropFirst() : first
  guard hash.count == 64 else {
    throw Refused(
      "\(words.joined(separator: " ")) printed \(line), with no hash of 64 digits first")
  }
  return String(hash)
}
