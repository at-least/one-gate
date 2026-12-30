import Foundation

/// A jar fetched at a pinned version, so that the project's build gains no plugin: a library detekt resolves types
/// against (`detekt(reading:classpath:…)`'s classpath), and OneGate's own ktfmt and detekt.
package struct Jar: Sendable {
  package let url: String
  package let sha256: String

  package init(url: String, sha256: String) {
    self.url = url
    self.sha256 = sha256
  }

  /// The detekt OneGate runs, whose rules its configuration (`detektConfiguration`) name. `detekt(reading:…)` names
  /// it where it is kept, and it is fetched as detekt's program starts (writeStandardFiles(namedIn:)), so that a test
  /// that reads the words fetches nothing.
  package static let detekt = Jar(
    url:
      "https://github.com/detekt/detekt/releases/download/v\(detektVersion)/detekt-cli-\(detektVersion)-all.jar",
    sha256: "ccd64e300167dea08270c51b67d5aee0cf1d5f89b1be9f03da8a9dfd4f7dcc4c")

  package static let detektVersion = "2.0.0-alpha.8"

  /// The last part of the jar's URL, under which it is kept.
  package var name: String { url.split(separator: "/").last.map(String.init) ?? "" }

  /// Where the jar is kept in `folder` once fetched, under the last part of its URL: the words of a program that runs it
  /// name this before it is there.
  package func kept(in folder: String) -> String { "\(folder)/\(name)" }

  /// A file kept there was checked when it was kept.
  package func fetched(into folder: String) throws -> String {
    let kept = kept(in: folder)
    if FileManager.default.fileExists(atPath: kept) { return kept }
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let part = "\(kept).\(UUID().uuidString)"
    defer { try? FileManager.default.removeItem(atPath: part) }
    // a server's passing refusal (a 504, a 429) is asked again, as a run in a new container fetches every tool anew.
    // curl 8.14.1, macOS 27's, ends with 0 after a failure that --retry asks no second time (a 404), and says it in words
    // alone, so that the file is looked for too; one cut short is refused by its sum
    let fetch = try attemptInOneLog(["curl", "-fsSL", "--retry", "5", "-o", part, url])
    guard fetch.end == .exited(0), FileManager.default.fileExists(atPath: part) else {
      throw Refused(
        "\(fetch.log)\n\(url) was not fetched into \(folder): the first run needs the network, or put the "
          + "file there")
    }
    // the module's function: the Jar's own sha256 is the hash it is given
    let sum = try OneGateSteps.sha256(of: part)
    guard sum == sha256 else {
      throw Refused(
        "\(url) is not the file its sha256 names, \(sha256), but \(sum): "
          + "a jar of \(descriptionFile) has the one its release page gives as its \"sha256\"; any other file is "
          + "one this version of OneGate names, so what was fetched is not it: run it again, and if it stays so, "
          + "tell OneGate's repository"
      )
    }
    guard unsafe rename(part, kept) == 0 else {
      throw Refused("\(kept) cannot be kept: \(systemsWords())")
    }
    return kept
  }
}

/// The folder under a user's home of the jars a gate fetches, as a cleaner of the temporary folder deletes old files.
package let jarsFolderInHome = ".cache/one-gate/jars"

package var jarFolder: String { "\(NSHomeDirectory())/\(jarsFolderInHome)" }
