import Foundation

/// Before a second try in the checkout that the first left: deletes what a `swift build` built that is one of `checks`,
/// each as `<part>/<check>`, which failed in the first. A build that goes on from a failed one can pass with nothing
/// changed, though no fresh clone builds: Swift 6.4.3's refused a member of a C struct for an import that was missing, and
/// the same command took it once more. The folder of the build goes and nothing else of the scratch folder it is in, where
/// packages as fetched and what others built there stay. A check whose words are another program's builds nobody knows
/// where, so it runs on what is there, and that is said.
package func deleteWhatFailedToBuild(
  _ checks: [String], of parts: [DescribedPart], in root: String, say: (Line) -> Void
) throws {
  for part in parts {
    for check in part.checks where checks.contains("\(part.name)/\(check.name)") {
      guard !check.run.isEmpty else { continue }
      let name = "\(part.name)/\(check.name)"
      guard check.run.starts(with: ["swift", "build"]), check.under.isEmpty,
        !check.filledIn.contains(where: { $0.contains("{folder}") || $0.contains("{udid}") })
      else {
        say(
          .passed(
            "gate: \(name) failed in the first try and runs on what that left, as only what a check builds whose words "
              + "are swift build is known"))
        continue
      }
      let words = check.run + ["--show-bin-path"]
      let (end, printed, errors) = try attempt(
        words, in: check.folder.map { "\(root)/\($0)" } ?? root,
        environment: .ofThisProcess(adding: check.environment))
      guard end == .exited(0), let build = folderOfTheBuild(withItsPrograms: printed) else {
        // what keeps swift from the answer keeps it from the build too
        say(
          .failed(
            "gate: \(name) failed in the first try and runs on what that left, as \(named(words)) ended with \(end.whatHappened) and "
              + "named no folder of a build: \(printed)\(errors)"))
        continue
      }
      let withNoLinks = URL(fileURLWithPath: build).resolvingSymlinksInPath().path
      guard !isInside(try ownProgram(), folder: withNoLinks) else {
        say(
          .failed(
            "gate: \(name) failed in the first try and runs on what that left, as \(build) holds the program this gate "
              + "is run by: run the gate by one that is built elsewhere"))
        continue
      }
      try removeFolder(build)
      say(
        .passed(
          "gate: deleted \(build), as \(name) failed in the first try and a build that goes on from a failed one can "
            + "pass with nothing changed: it builds from nothing"))
    }
  }
}

/// The folder that all of a build is in, by the one that `swift build --show-bin-path` says its programs are in:
/// `.build/out` of `.build/out/Products/Debug`, as Swift's own build system has it, and `.build/<the system>/debug` itself
/// of the native one. Nil for any other path, of which nothing is to be deleted.
func folderOfTheBuild(withItsPrograms path: String) -> String? {
  let names = path.split(separator: "/", omittingEmptySubsequences: false)
  guard path.hasPrefix("/"), names.count > 4 else { return nil }
  if names.suffix(3).starts(with: ["out", "Products"]) {
    return names.dropLast(2).joined(separator: "/")
  }
  return ["debug", "release"].contains(names[names.count - 1])
    && names[names.count - 2].contains("-") ? path : nil
}
