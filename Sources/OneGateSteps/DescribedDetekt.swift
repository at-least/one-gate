import Foundation

/// A println and a Java platform type detekt must report, in a file written in `folder` and removed.
struct DescribedPlant: Equatable, Sendable {
  package let package: String
  let folder: String
}

/// The file of the repository in which a version is chosen, and the text that chooses it.
struct DescribedChoice: Equatable, Sendable {
  package let file: String
  let holds: String
  /// Where `one-gate.json` says so.
  let line: Int

  /// Refuses a build that has moved to another version than `what`, which detekt would resolve types by, naming where
  /// each says its own.
  /// `isCode` where `holds` is of the build's own language, on which a call may follow: JavaVersion.VERSION_17.toString().
  func refuseAnother(than what: String, fix: String, in root: String, isCode: Bool = false) throws {
    let text = try String(contentsOfFile: "\(root)/\(file)", encoding: .utf8)
    // a version grown by a digit, 1.2 in 1.20 or in 1.2-beta, is another one
    let held = text.ranges(of: holds).contains { place in
      guard place.upperBound < text.endIndex else { return true }
      let after = text[place.upperBound...]
      if isCode, after.contains(/^\.[A-Za-z]/) { return true }
      return !after.contains(/^[\p{L}\p{N}._+-]/)
    }
    guard held else {
      throw Refused(
        "\(file) holds no \(holds), by which \(what) was chosen at \(descriptionFile):\(line)\(holdsNow(text)): \(fix)"
      )
    }
  }

  /// The line that says the version now: the first with what stands before the version in `holds`.
  private func holdsNow(_ text: String) -> String {
    guard let version = holds.firstMatch(of: /[0-9]+([._][0-9]+)*[^0-9]*$/) else { return "" }
    let before = holds[..<version.range.lowerBound]
    let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard !before.isEmpty, let index = lines.firstIndex(where: { $0.contains(before) }) else {
      return ""
    }
    return "; \(file):\(index + 1) has \(lines[index].trimmingCharacters(in: .whitespaces))"
  }
}

struct DescribedJar: Equatable, Sendable {
  package let url: String
  package let sha256: String
  let chosenBy: DescribedChoice
}

struct DescribedAndroidPlatform: Equatable, Sendable {
  /// Its folder's in the SDK's `platforms`.
  package let name: String
  let chosenBy: DescribedChoice
}

struct DescribedJvmTarget: Equatable, Sendable {
  /// As detekt's `--jvm-target` takes it: 1.8, 17.
  package let version: String
  let chosenBy: DescribedChoice

  /// Gradle writes 1.8 as JVM_1_8 too.
  var isNamedByItsChoice: Bool {
    [version, version.replacing(".", with: "_")].contains { written in
      chosenBy.holds.ranges(of: written).contains { place in
        !(chosenBy.holds[..<place.lowerBound].last?.isNumber ?? false)
          && !(chosenBy.holds[place.upperBound...].first?.isNumber ?? false)
      }
    }
  }
}

/// What a `detekt` reads: each set of sources in a run of its own, as the build compiles it, by detekt's program.
package struct DescribedDetekt: Equatable, Sendable {
  var sourceSets: [[String]] = []
  var jars: [DescribedJar] = []
  var androidPlatform: DescribedAndroidPlatform?
  let jvmTarget: DescribedJvmTarget?
  var plant: DescribedPlant?

  /// `folder` is the run's own: the set that takes the plant is read in a copy there, so that a run that ends early
  /// leaves none among the sources.
  func refuseFindings(in root: String, folder: String) throws {
    guard let jvmTarget else { throw Refused("no JVM target is named") }
    try jvmTarget.chosenBy.refuseAnother(
      than: "the JVM target \(jvmTarget.version)",
      fix:
        "give \"jvm-target\" the version it builds for now, and in \"holds\" the text that says it",
      in: root, isCode: true)
    let classpath = try self.classpath(in: root)
    let jdk = URL(fileURLWithPath: try programOnPath("java")).resolvingSymlinksInPath()
      .deletingLastPathComponent().deletingLastPathComponent().path
    guard let plant,
      let planted = sourceSets.firstIndex(where: { set in
        set.contains { isInside(plant.folder, folder: $0) }
      })
    else { throw Refused("no source set holds the plant's folder") }
    for (index, set) in sourceSets.enumerated() where index != planted {
      try refuseWhatDetektReports(
        reading: set.map { "\(root)/\($0)" }.joined(separator: ":"), classpath: classpath,
        jdkHome: jdk, jvmTarget: jvmTarget.version)
    }
    func words(_ input: String) throws -> [String] {
      try detekt(reading: input, classpath: classpath, jdkHome: jdk, jvmTarget: jvmTarget.version)
    }
    let copy = "\(folder)/detekt-\(UUID().uuidString)"
    do {
      try refuseFindings(
        of: sourceSets[planted], plant: plant, in: root, copiedTo: copy, words: words)
    } catch let refused as Refused {
      // a finding is named where it is mended
      throw Refused("\(refused)".replacing("\(copy)/", with: ""), end: refused.end)
    }
  }

  private func refuseFindings(
    of set: [String], plant: DescribedPlant, in root: String, copiedTo copy: String,
    words: (_ input: String) throws -> [String]
  ) throws {
    for source in set {
      let to = URL(fileURLWithPath: "\(copy)/\(source)")
      try FileManager.default.createDirectory(
        at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.copyItem(at: URL(fileURLWithPath: "\(root)/\(source)"), to: to)
    }
    // by hand it reads the sources where they are, as the copy goes with the run
    try refuseADetektThatMissesThePlant(
      package: plant.package, in: "\(copy)/\(plant.folder)",
      linesByHand: linesByHand(words(set.map { "\(root)/\($0)" }.joined(separator: ":")))
    ) { _ in
      try attemptDetekt(words(set.map { "\(copy)/\($0)" }.joined(separator: ":")))
    }
  }

  private func classpath(in root: String) throws -> String {
    var paths: [String] = []
    if let platform = androidPlatform {
      try platform.chosenBy.refuseAnother(
        than: "the Android platform \(platform.name)",
        fix: "give \"android-platform\" the one it builds with now", in: root)
      guard let sdk = environmentOfTheGate["ANDROID_HOME"], !sdk.isEmpty else {
        throw Refused("ANDROID_HOME is not set: it is the Android SDK's folder")
      }
      let jar = "\(sdk)/platforms/\(platform.name)/android.jar"
      guard FileManager.default.fileExists(atPath: jar) else {
        throw Refused(
          "the Android SDK has no \(jar): install it, sdkmanager \"platforms;\(platform.name)\"")
      }
      paths.append(jar)
    }
    for jar in jars {
      try jar.chosenBy.refuseAnother(
        than: jar.url, fix: "give the jar the url and the sha256 of the version it has now",
        in: root)
      // a folder for each sha256, as a file kept is not read again and two jars may have one name
      paths.append(
        try Jar(url: jar.url, sha256: jar.sha256).fetched(into: "\(jarFolder)/\(jar.sha256)"))
    }
    return paths.joined(separator: ":")
  }
}

/// What a `gradle-detekt` runs: a detekt task of the project's build, with the plant among its sources.
package struct DescribedGradleDetekt: Equatable, Sendable {
  let project: String
  let task: String
  var plant: DescribedPlant?

  func refuseFindings(in root: String) throws {
    guard let plant else { throw Refused("no plant is named") }
    try refuseADetektThatMissesThePlant(
      package: plant.package, in: "\(root)/\(plant.folder)",
      linesByHand:
        "to see them, write detekt { debug = true } in the build file of \(task)'s project, type, at the repository's "
        + "root:\n\(typedInAShell(["one-gate", "gradle", project, task]))\nand take the debug = true out again"
    ) { _ in
      // the plant fails its own module's task, at which Gradle would start no other
      let (end, text) = try attemptInOneLog(
        gradle([task, "--continue", "--console=plain"]), in: inPackage(root, project))
      let others = tasksFailedButByFindings(text)
      guard others.isEmpty else {
        throw Refused(
          failure(
            text, why: why(text, marks: ["FAILED", "e: ", "What went wrong"]),
            said:
              "\(others.joined(separator: " ")) failed by no finding of detekt's, so what it was to read was not "
              + "read: mend what the lines above say"), end: end == .exited(0) ? nil : end)
      }
      return (end, text)
    }
  }
}

/// The tasks a Gradle run failed but those detekt failed by what it found, whose findings are judged by themselves.
func tasksFailedButByFindings(_ output: String) -> [String] {
  let lines = output.split(whereSeparator: \.isNewline)
  var byFindings: Set<Substring> = []
  for (line, next) in zip(lines, lines.dropFirst()) where next.hasPrefix("> Analysis failed with") {
    if let task = line.firstMatch(of: /^Execution failed for task '([^']+)'/) {
      byFindings.insert(task.1)
    }
  }
  return lines.compactMap { $0.firstMatch(of: /^> Task (\S+) FAILED/)?.1 }
    .filter { !byFindings.contains($0) }.map(String.init)
}
