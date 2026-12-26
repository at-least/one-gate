import Foundation

/// The file that says which system and packages every step of the repository's gate runs on Linux with, beside Swift.
package let containerFile = "one-gate.Dockerfile"

/// Set inside the container to what it runs for, so that the gate there runs the steps itself.
package let insideVariable = "ONE_GATE_CONTAINER"

package var isInTheContainer: Bool { environmentOfTheGate[insideVariable] != nil }

/// The label of `containerFile` that names the files git ignores for the steps to read.
package let labelOfReads = "one-gate.reads"

/// The paths `containerFile` names by `LABEL one-gate.reads="…"` on a line of its own, the one way it is read without
/// docker; a full run refuses a file whose image says otherwise. A path is one from the repository's root.
package func readsNamed(repository root: String) throws -> [String] {
  let file = "\(root)/\(containerFile)"
  guard FileManager.default.fileExists(atPath: file) else { return [] }
  let start = "LABEL \(labelOfReads)="
  let paths = try textOfAll(ofFile: file).split(whereSeparator: \.isNewline)
    .map { $0.trimmingCharacters(in: .whitespaces) }
    .filter { $0.hasPrefix(start) }
    .flatMap { line in
      line.dropFirst(start.count).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        .split(separator: " ").map(String.init)
    }
  // each of its names one of a folder or a file: no / at an end, which would ask for a link with a slash after its
  // name and read a link to a folder as the folder, and no . or ..
  // split at each byte "/": a mark after a slash would make one character of the two
  if let path = paths.first(where: { path in
    path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).contains {
      $0.isEmpty || $0.elementsEqual(".".utf8) || $0.elementsEqual("..".utf8)
    }
  }) {
    throw Refused(
      "\(containerFile) has \(path) in LABEL \(labelOfReads), which is no path from the repository's root: write it as "
        + "git has it, with no / at an end and no . or .., as data/rom.bin")
  }
  return paths
}
