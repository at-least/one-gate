import Foundation

/// `linesByHand` is what is typed to see the compiler's lines, for a run whose analysis could not resolve some.
package func refuseADetektThatMissesThePlant(
  package: String, in folder: String, linesByHand: String,
  detekt: (_ plant: String) throws -> (end: End, text: String)
) throws {
  guard !package.isEmpty else {
    throw Refused(
      "the plant's package is empty: give the package of the sources detekt reads, as app.api")
  }
  let plant = "\(folder)/\(detektPlantFile)"
  guard !FileManager.default.fileExists(atPath: plant) else {
    throw Refused(
      "\(plant) is there already, and the plant is written there and removed: rename that file, or plant in "
        + "another folder")
  }
  let planted = """
    package \(package)

    internal fun detektPlant() {
        println("plant")
    }

    fun detektPlantOfJava() = System.getProperty("plant")

    """
  try Data(planted.utf8).write(to: URL(fileURLWithPath: plant))
  let ran = Result { try detekt(plant) }
  do {
    try FileManager.default.removeItem(atPath: plant)
  } catch {
    throw Refused("\(plant), the plant, cannot be removed: \(error); remove it")
  }
  let (end, text) = try ran.get()
  // first, as it may be why the plant is not reported, and then names the lines
  if let blind = analysisRefusal(text, linesByHand: linesByHand) { throw Refused(blind) }
  guard end != .exited(0) else {
    let said =
      "detekt passed with a println and a Java platform type planted in \(plant): its type-resolving rules are "
      + "silent, as they are without the build's classpath and JDK, or detekt is not given OneGate's "
      + "configuration; give detekt both, "
      + "by the \"jars\" of a \"detekt\", or by the task of the Gradle build that compiles them"
    throw Refused(text.isEmpty ? said : "\(text)\n\(said)")
  }
  guard detektReportsThePlant(text) else {
    let said =
      "detekt ended with \(end.whatHappened) without reporting both plants in \(plant), the println as ForbiddenMethodCall at "
      + "4:5 and the Java platform type as HasPlatformType at 7:1: mend what the lines above say"
    throw Refused(failure(text, why: why(text), said: said))
  }
  // the run reads the sources beside the plant, so what it reports of them is refused as a run of their own is
  let found = findingsBesideThePlant(text)
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\ndetekt reported the lines above beside the plant: mend each as its rule asks"
    )
  }
}

/// The lines of detekt's output that report a finding: `path:line:column message [Rule]`.
func detektFindings(_ output: String) -> [String] {
  output.split(separator: "\n").map(String.init).filter { line in
    line.hasSuffix("]") && line.range(of: #"\.kts?:\d+:\d+ "#, options: .regularExpression) != nil
  }
}

/// The findings in a file but the plant.
func findingsBesideThePlant(_ output: String) -> [String] {
  detektFindings(output).filter { plantPlace(of: $0) == nil }
}

/// Where a finding is in the plant, as `line:column`: nil for a finding in another file, one whose name only ends
/// in the plant's included.
private func plantPlace(of line: some StringProtocol) -> String? {
  let pattern =
    #"(?:^|[\s/])"# + NSRegularExpression.escapedPattern(for: detektPlantFile) + #":(\d+:\d+) "#
  guard let match = line.range(of: pattern, options: .regularExpression) else { return nil }
  return line[match].split(separator: ":").dropFirst().joined(separator: ":")
    .trimmingCharacters(in: .whitespaces)
}

let detektPlantFile = "DetektPlant.kt"

func detektReportsThePlant(_ output: String) -> Bool {
  let lines = output.split(separator: "\n")
  func reported(_ place: String, _ rule: String) -> Bool {
    lines.contains { plantPlace(of: $0) == place && $0.hasSuffix("[\(rule)]") }
  }
  // the println needs the Kotlin library on the classpath, the platform type the JDK
  return reported("4:5", "ForbiddenMethodCall") && reported("7:1", "HasPlatformType")
}

/// detekt passes and reports a plant though its analysis could not resolve some lines, whose rules then check
/// nothing: the refusal of a run whose output says so.
private func analysisRefusal(_ text: String, linesByHand: String) -> String? {
  guard let line = lineOfCompilerErrors(text) else { return nil }
  let errors = text.split(separator: "\n").filter {
    $0.hasPrefix("error: ") || $0.contains(": error: ")
  }
  return (errors + [line]).joined(separator: "\n")
    + "\ndetekt's type-resolving rules are blind on the lines it could not resolve: mend each: a library missing from the "
    + "classpath, a source read twice (a source set that declares what another does, read in a run of its own), a call "
    + "to what a compiler plugin generates, which detekt never sees (X.serializer() is written serializer<X>())\n"
    + linesByHand
}

private func lineOfCompilerErrors(_ text: String) -> Substring? {
  text.split(separator: "\n").first { $0.contains("compiler errors found during analysis") }
}

/// Runs detekt's program, and again with `--debug` where its analysis could not resolve some lines, as it says which
/// with that word alone, and much else.
func attemptDetekt(_ words: [String]) throws -> (end: End, text: String) {
  let (end, log) = try attemptInOneLog(words)
  if lineOfCompilerErrors(log) == nil { return (end, log) }
  let (endOfTheSecond, whole) = try attemptInOneLog(words + [detektDebug])
  return (endOfTheSecond, whole)
}

let detektDebug = "--debug"

/// How the lines detekt could not resolve are seen again, by its program's words.
func linesByHand(_ words: [String]) -> String {
  "to see them again, type:\n\(typedInAShell(words + [detektDebug]))"
}

/// Runs detekt's program on `input` by `detekt(reading:classpath:jdkHome:jvmTarget:)`'s words and refuses what it
/// reports, and a run whose analysis could not resolve some lines: each source set is read so once, but the one
/// `refuseADetektThatMissesThePlant` reads with the plant, whose run refuses the same.
package func refuseWhatDetektReports(
  reading input: String, classpath: String, jdkHome: String, jvmTarget: String
)
  throws
{
  let words = try detekt(
    reading: input, classpath: classpath, jdkHome: jdkHome, jvmTarget: jvmTarget)
  let (end, text) = try attemptDetekt(words)
  if let refusal = detektRunRefusal(end: end, text: text, linesByHand: linesByHand(words)) {
    throw Refused(refusal)
  }
}

/// Why a run of detekt's program is refused: an analysis that could not resolve some lines, then a finding.
func detektRunRefusal(end: End, text: String, linesByHand: String) -> String? {
  if let blind = analysisRefusal(text, linesByHand: linesByHand) { return blind }
  guard end == .exited(0) else {
    // every finding, as one round mends them all; with none, the end of what detekt said
    let found = detektFindings(text)
    let lines = found.isEmpty ? why(text) : found.joined(separator: "\n")
    return failure(
      text, why: lines,
      said:
        "detekt ended with \(end.whatHappened), reporting the lines above: mend each as its rule asks"
    )
  }
  return nil
}
