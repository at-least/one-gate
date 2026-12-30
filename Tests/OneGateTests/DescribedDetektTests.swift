import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A run of detekt with no detekt and no Java: OneGate's jar is in the run's own home, and `java` a script that reports
/// the plant, each `println` it is given and each `Missing` it cannot resolve, as detekt would. Where `oneGatesJarKept`
/// is false the jar is not there and `curl` a script that fails, as the step fetches the jar as detekt's program starts.
/// `body` is given the repository's folder, the home the child is given, and the run.
private func withDetektInPlace(
  detektKeys: String = "", under: [String] = [], environment: [String: String] = [:],
  oneGatesJarKept: Bool = true,
  _ body: (_ folder: String, _ home: String, _ detekt: () throws -> (end: End, log: String)) throws
    ->
    Void
) throws {
  let java = """
    #!/bin/sh
    case " $* " in *" --debug "*) debug=true ;; *) debug=false ;; esac
    unresolved=false
    while [ $# -gt 0 ]; do
      [ "$1" = --input ] && input=$2
      [ "$1" = --classpath ] && echo "$2" >>"$0.classpath"
      shift
    done
    status=0
    for folder in $(echo "$input" | tr : ' '); do
      for file in $(find "$folder" -name '*.kt'); do
        if grep -q Missing "$file"; then
          unresolved=true
          $debug && echo "$file:1:9: error: unresolved reference 'Missing'."
        fi
        case $file in
          */DetektPlant.kt)
            echo "$file:4:5 The method println is forbidden. [ForbiddenMethodCall]"
            echo "$file:7:1 It has a platform type. [HasPlatformType]"; status=2 ;;
          *) if grep -q println "$file"; then
            echo "$file:1:1 The method println is forbidden. [ForbiddenMethodCall]"; status=2; fi ;;
        esac
      done
    done
    $unresolved && echo "There were 1 compiler errors found during analysis. This affects accuracy of reporting."
    exit $status

    """
  let entry = #"""
    {"step": "detekt", "reads": ["sdk"], "detekt": {"source-sets": [["sdk/main"], ["sdk/test"]], 
      "jvm-target": {"version": "17", "file": "sdk/build.gradle", "holds": "JvmTarget.JVM_17"},
      "jars": [{"url": "https://example.org/a.jar", "sha256": "00", "file": "sdk/build.gradle", "holds": "a:a:1"}],
      "plant": {"kotlin-package": "a", "folder": "sdk/main"} DETEKT_KEYS}}
    """#.replacing("DETEKT_KEYS", with: detektKeys)
  try inRepository([
    "sdk/main/A.kt": "val a = 1\n", "sdk/test/B.kt": "val b = 1\n",
    "sdk/build.gradle": "implementation 'a:a:1'\njvmTarget = JvmTarget.JVM_17\n",
    "one-gate.json":
      "{\"systems\": [\"linux\", \"macOS\"], \"parts\": [{\"part\": \"p\", \"steps\": [\(entry)]}]}",
  ]) { folder in
    // the child's home beside the repository, named as the child is given it, with no `..` in it: each system reads it as
    // its own, where macOS's `/var` is a link to `/private/var`
    let home = "\(folderHolding(folder))/home"
    var files = ["bin/java": java, ".cache/one-gate/jars/00/a.jar": ""]
    if oneGatesJarKept {
      files[".cache/one-gate/jars/detekt-cli-\(Jar.detektVersion)-all.jar"] = ""
    } else {
      files["bin/curl"] = "#!/bin/sh\nexit 1\n"
    }
    try write(files, in: home)
    try makeExecutable("\(home)/bin/java")
    if !oneGatesJarKept { try makeExecutable("\(home)/bin/curl") }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    try body(folder, home) {
      try attemptInOneLog(
        under + [try besideTheTests("one-gate"), "test", "p"], in: folder,
        environment: .ofThisProcess(
          adding: [
            "CFFIXED_USER_HOME": home, "HOME": home, "PATH": "\(home)/bin:\(path)",
          ].merging(environment) { $1 }))
    }
  }
}

@Test func eachSourceSetIsReadByDetektAndThePlantIsFound() throws {
  try withDetektInPlace { folder, _, detekt in
    let passed = try detekt()
    #expect(passed.end == .exited(0), "\(passed.log)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/sdk/main/DetektPlant.kt"))

    // beside the plant, whose set is read in a copy: the file is named where it is mended
    try write(["sdk/main/A.kt": "println(1)\n"], in: folder)
    let found = try detekt()
    #expect(found.end == .exited(1))
    #expect(
      found.log.contains(
        "sdk/main/A.kt:1:1 The method println is forbidden. [ForbiddenMethodCall]\ndetekt reported the lines above beside the plant"
      ), "\(found.log)")
    #expect(!found.log.contains("/detekt-"), "\(found.log)")

    try write(["sdk/main/A.kt": "val a = 1\n", "sdk/test/B.kt": "println(1)\n"], in: folder)
    let other = try detekt()
    #expect(other.end == .exited(1))
    #expect(
      other.log.contains("sdk/test/B.kt:1:1 The method println"), "\(other.log)"
    )
  }
}

/// Where OneGate's jar is not kept under the run's home, a "detekt" fetches it as detekt's program starts, not as its
/// words are made: a fetch that fails is refused before detekt runs, naming the jar and where to put it, and the plant
/// is removed though no program read it.
@Test func theJarIsFetchedAsDetektsProgramStartsWhereItIsNotKept() throws {
  try withDetektInPlace(oneGatesJarKept: false) { folder, home, detekt in
    let refused = try detekt()
    #expect(refused.end == .exited(1), "\(refused.log)")
    #expect(
      refused.log.contains(
        "\(Jar.detekt.url) was not fetched into \(homeAsTheChildReads(home))/\(jarsFolderInHome): the first run needs the "
          + "network, or put the file there"), "\(refused.log)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/sdk/main/DetektPlant.kt"))
  }
}

/// The home as the child names it by NSHomeDirectory(): Foundation takes `/private` off a path under `/private/var` on
/// macOS, where the run's folder is the resolved one, as `(home as NSString).standardizingPath` does where the folder
/// stands, and changes nothing on Linux. Both name one folder, and the refusal is right to name the child's.
private func homeAsTheChildReads(_ home: String) -> String { (home as NSString).standardizingPath }

/// The set read in a copy beside the plant, and one read where it is: the compiler's lines name the repository's files,
/// and the command typed by hand reads them.
@Test(arguments: ["sdk/main/A.kt", "sdk/test/B.kt"])
func aSourceDetektCannotResolveIsRefusedWithTheCompilersLinesAndTheCommandToType(file: String)
  throws
{
  try withDetektInPlace { folder, _, detekt in
    try write([file: "val a = Missing()\n"], in: folder)
    let refused = try detekt()
    #expect(refused.end == .exited(1))
    #expect(
      refused.log.contains(
        "\(file):1:9: error: unresolved reference 'Missing'.\nThere were 1 compiler errors found during analysis."
      ), "\(refused.log)")
    let root = try answer(["realpath", folder])
    let set = (file as NSString).deletingLastPathComponent
    #expect(refused.log.contains(" --input \(root)/\(set) "), "\(refused.log)")
    let typed = try #require(
      refused.log.split(separator: "\n").first { $0.contains("java -jar ") },
      "\(refused.log)")
    let command = typed[try #require(typed.range(of: "java -jar ")).lowerBound...]
    #expect(command.hasSuffix(" --debug"), "\(command)")
    // as it stands, by a shell; from a file, as OneGate starts no shell with detekt's words
    try write(["typed.sh": String(command)], in: folder)
    let byHand = try attemptInOneLog(
      ["sh", "\(folder)/typed.sh"],
      environment: .ofThisProcess(adding: ["PATH": "\(folder)/../home/bin:\(pathWhereNoneIsSet)"]))
    #expect(
      byHand.log.contains("\(file):1:9: error: unresolved reference"),
      "\(byHand.log)")
  }
}

@Test func wordsAreShownAsAShellTakesThem() {
  #expect(
    typedInAShell(["java", "--classpath", "", "a b", "it's", "/a/b.jar:c"])
      == #"java --classpath '' 'a b' 'it'\''s' /a/b.jar:c"#)
}

@Test func aJvmTargetTheBuildMovedFromIsRefusedWithBothPlaces() throws {
  try withDetektInPlace { folder, _, detekt in
    try write(
      ["sdk/build.gradle": "implementation 'a:a:1'\njvmTarget = JvmTarget.JVM_21\n"], in: folder)
    let refused = try detekt()
    #expect(refused.end == .exited(1))
    #expect(
      refused.log.contains(
        "sdk/build.gradle holds no JvmTarget.JVM_17, by which the JVM target 17 was chosen at one-gate.json:2; "
          + "sdk/build.gradle:2 has jvmTarget = JvmTarget.JVM_21: give \"jvm-target\" the version"),
      "\(refused.log)")
  }
}

/// The jar of the platform the build compiles against is in the SDK that ANDROID_HOME names, and is read with the
/// others, so what is missing of it is refused before detekt reads a source.
@Test func theAndroidPlatformsJarIsTakenFromAndroidHomeIntoTheClasspath() throws {
  let platform =
    #", "android-platform": {"name": "android-37.0", "file": "sdk/build.gradle", "holds": "a:a:1"}"#
  try withDetektInPlace(detektKeys: platform, under: ["env", "-u", "ANDROID_HOME"]) {
    _, _, detekt in
    let unset = try detekt()
    #expect(unset.end == .exited(1), "\(unset.log)")
    #expect(
      unset.log.contains("ANDROID_HOME is not set: it is the Android SDK's folder"), "\(unset.log)")
  }
  try inFolder { sdk in
    try withDetektInPlace(detektKeys: platform, environment: ["ANDROID_HOME": sdk]) {
      folder, _, detekt in
      let jar = "\(sdk)/platforms/android-37.0/android.jar"
      let missing = try detekt()
      #expect(missing.end == .exited(1), "\(missing.log)")
      #expect(
        missing.log.contains(
          "the Android SDK has no \(jar): install it, sdkmanager \"platforms;android-37.0\""),
        "\(missing.log)")
      let given = "\(folder)/../home/bin/java.classpath"
      #expect(!FileManager.default.fileExists(atPath: given))

      try write(["platforms/android-37.0/android.jar": ""], in: sdk)
      let passed = try detekt()
      #expect(passed.end == .exited(0), "\(passed.log)")
      let classpaths = try String(contentsOfFile: given, encoding: .utf8).split(separator: "\n")
      #expect(!classpaths.isEmpty, "\(passed.log)")
      for classpath in classpaths {
        let jars = classpath.split(separator: ":").map(String.init)
        #expect(jars.first == jar, "\(jars)")
        #expect(jars.dropFirst().allSatisfy { $0.hasSuffix("/a.jar") }, "\(jars)")
        #expect(jars.count == 2, "\(jars)")
      }
    }
  }
}
