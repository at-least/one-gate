/// A repository's description of its gate, at its root.
package let descriptionFile = "one-gate.json"

/// What holds keys in `one-gate.json`.
enum DescribedPlace: String, CaseIterable, Sendable {
  case file = "the file"
  case notReviewed = "an entry of \"not-reviewed\""
  case part = "a part"
  case check = "a check"
  case step = "a step"
  case ships = "\"ships\""
  case swiftTest = "\"swift-test\""
  case refuseLines = "\"refuse-lines\""
  case xcodebuildTest = "\"xcodebuild-test\""
  case gradleTest = "\"gradle-test\""
  case nodeTest = "\"node-test\""
  case detekt = "\"detekt\""
  case gradleDetekt = "\"gradle-detekt\""
  case jar = "a jar"
  case androidPlatform = "\"android-platform\""
  case jvmTarget = "\"jvm-target\""
  case plant = "\"plant\""
}

/// Each key `one-gate.json` takes, the places it stands in and how it is written. The reader knows no key but by this
/// table, so one that is not here is refused.
package enum DescriptionKey: String, CaseIterable, Sendable {
  case systems
  case lock
  case frozen
  case simulatorKeepers = "simulator-keepers"
  case notReviewed = "not-reviewed"
  /// A wall of the sandbox of `one-gate review` alone, and none of the gate, its checks and its steps, which reach every host.
  case hostsClosedToReviews = "hosts-closed-to-reviews"
  case parts

  case path

  case part
  case checks
  case steps

  case check
  case step
  case run
  case swiftTest = "swift-test"
  case xcodebuildTest = "xcodebuild-test"
  case gradleTest = "gradle-test"
  case nodeTest = "node-test"
  case detekt
  case gradleDetekt = "gradle-detekt"
  case refuseLines = "refuse-lines"
  case inFolder = "in"
  case environment
  case stopsAfter = "stops-after"
  case stopsAfterEachTest = "stops-after-each-test"
  case stopsWhenSilent = "stops-when-silent"
  case onlyOn = "only-on"
  case onlyInAll = "only-in-all"
  case reads
  case readsItsSources = "reads-its-sources"
  case alwaysRuns = "always-runs"
  case ships
  case needs
  case testedBy = "tested-by"
  case simulator
  case under
  case mustFail = "must-fail"
  case prints
  case leavesUnchanged = "leaves-unchanged"
  case says
  case why
  case fix
  case printsItsFix = "prints-its-fix"

  case files

  case package
  case targets
  case suites
  case oneAtATime = "one-at-a-time"
  case testsPerCore = "tests-per-core"
  case buildSystem = "build-system"

  case pattern
  case among
  case endings
  case except

  case project
  case scheme
  case destination
  case derivedData = "derived-data"
  case onlyTesting = "only-testing"
  case skipTesting = "skip-testing"

  case task
  case sources

  case sourceSets = "source-sets"
  case jars
  case androidPlatform = "android-platform"
  case jvmTarget = "jvm-target"
  case version
  case plant
  case url
  case sha256
  case name
  case file
  case holds
  case kotlinPackage = "kotlin-package"
  case folder

  var places: Set<DescribedPlace> {
    switch self {
    case .systems, .lock, .frozen, .simulatorKeepers, .notReviewed, .hostsClosedToReviews, .parts:
      [.file]
    case .path: [.notReviewed]
    case .part, .checks, .steps: [.part]
    case .check: [.check]
    case .step, .onlyInAll, .readsItsSources, .alwaysRuns, .ships, .needs: [.step]
    case .run, .swiftTest, .refuseLines, .xcodebuildTest, .gradleTest, .nodeTest, .detekt,
      .gradleDetekt, .inFolder, .environment, .stopsAfter, .stopsAfterEachTest, .stopsWhenSilent,
      .simulator, .under,
      .mustFail, .prints,
      .leavesUnchanged, .says, .fix, .printsItsFix, .reads:
      [.check, .step]
    case .onlyOn: [.part, .check, .step]
    case .why: [.notReviewed, .part, .check, .step]
    case .testedBy: [.check, .step, .ships]
    case .files: [.ships]
    case .package, .targets, .suites, .oneAtATime, .testsPerCore, .buildSystem: [.swiftTest]
    case .pattern, .endings: [.refuseLines]
    case .among, .except: [.refuseLines, .nodeTest]
    case .project: [.xcodebuildTest, .gradleTest, .gradleDetekt]
    case .scheme, .destination, .derivedData, .onlyTesting, .skipTesting: [.xcodebuildTest]
    case .task: [.gradleTest, .gradleDetekt]
    case .sources: [.gradleTest]
    case .sourceSets, .jars, .androidPlatform, .jvmTarget: [.detekt]
    case .plant: [.detekt, .gradleDetekt]
    case .url, .sha256: [.jar]
    case .name: [.androidPlatform]
    case .version: [.jvmTarget]
    case .file, .holds: [.jar, .androidPlatform, .jvmTarget]
    case .kotlinPackage, .folder: [.plant]
    }
  }

  /// The key with a value of its type, as a refusal shows what to write.
  package var example: String {
    switch self {
    case .systems: #""systems": ["linux", "macOS"]"#
    case .lock: #""lock": "example""#
    case .frozen: #""frozen": { "server/migrations/0001.sql": "<its SHA-256>" }"#
    case .simulatorKeepers: #""simulator-keepers": ["scripts/simulators.sh"]"#
    case .notReviewed:
      #""not-reviewed": [{ "path": "Sources/Renderer/", "why": "the port stands still until the user opens it" }]"#
    case .hostsClosedToReviews: #""hosts-closed-to-reviews": ["api.example.com"]"#
    case .parts: #""parts": [{ "part": "server", "steps": [ … ] }]"#
    case .path: #""path": "Sources/Renderer/""#
    case .part: #""part": "server""#
    case .checks:
      #""checks": [{ "check": "build", "run": ["swift", "build"], "fix": "mend the errors above" }]"#
    case .steps:
      #""steps": [{ "step": "unit", "run": ["scripts/test.sh"], "reads": ["server"], "fix": "mend the test" }]"#
    case .check: #""check": "build""#
    case .step: #""step": "unit""#
    case .run: #""run": ["scripts/test.sh", "--all"]"#
    case .swiftTest: #""swift-test": { "package": "server", "targets": ["ServerTests"] }"#
    case .refuseLines:
      #""refuse-lines": { "pattern": "Task\\.detached", "among": ["server/Sources"] }"#
    case .inFolder: #""in": "server""#
    case .environment: #""environment": { "TZ": "UTC" }"#
    case .stopsAfter: #""stops-after": 600"#
    case .stopsAfterEachTest: #""stops-after-each-test": 120"#
    case .stopsWhenSilent: #""stops-when-silent": 600"#
    case .onlyOn: #""only-on": "linux""#
    case .onlyInAll: #""only-in-all": true"#
    case .reads: #""reads": ["server", "README.md"]"#
    case .readsItsSources: #""reads-its-sources": true"#
    case .alwaysRuns: #""always-runs": true"#
    case .ships: #""ships": { "files": ["server/.build/release/server"], "tested-by": ["smoke"] }"#
    case .needs: #""needs": ["release-build"]"#
    case .testedBy: #""tested-by": ["unit"]"#
    case .simulator: #""simulator": "iPhone 17""#
    case .under: #""under": ["scripts/with-database.sh"]"#
    case .mustFail: #""must-fail": true"#
    case .prints: #""prints": ["error: no such member"]"#
    case .leavesUnchanged: #""leaves-unchanged": ["server/API.generated.swift"]"#
    case .says: #""says": "news: ""#
    case .why: #""why": "its tests read README.md's example""#
    case .fix: #""fix": "mend what the compiler says above""#
    case .printsItsFix: #""prints-its-fix": true"#
    case .files: #""files": ["server/.build/release/server"]"#
    case .package: #""package": "server""#
    case .targets: #""targets": ["ServerTests"]"#
    case .suites: #""suites": ["AccountTests"]"#
    case .oneAtATime: #""one-at-a-time": true"#
    case .testsPerCore: #""tests-per-core": 4"#
    case .buildSystem: #""build-system": "native""#
    case .pattern: #""pattern": "Task\\.detached""#
    case .among: #""among": ["server/Sources"]"#
    case .endings: #""endings": [".swift"]"#
    case .except: #""except": ["server/Sources/Server/Main.swift"]"#
    case .xcodebuildTest:
      #""xcodebuild-test": { "project": "app/App.xcodeproj", "scheme": "App", "destination": "platform=macOS", "derived-data": "app/.build/xcode" }"#
    case .gradleTest:
      #""gradle-test": { "project": "android", "task": ":app:testDebugUnitTest", "sources": ["android/app/src/test"] }"#
    case .nodeTest: #""node-test": { "among": ["web/src"] }"#
    case .detekt:
      #""detekt": { "source-sets": [["sdk/src"]], "jars": [ … ], "jvm-target": { … }, "plant": { … } }"#
    case .gradleDetekt:
      #""gradle-detekt": { "project": "android", "task": ":app:detektDebug", "plant": { … } }"#
    case .project: #""project": "app/App.xcodeproj""#
    case .scheme: #""scheme": "App""#
    case .destination: #""destination": "platform=iOS Simulator,id={udid}""#
    case .derivedData: #""derived-data": "app/.build/xcode""#
    case .onlyTesting: #""only-testing": ["AppUITests/LaunchTests"]"#
    case .skipTesting: #""skip-testing": ["AppUITests"]"#
    case .task: #""task": ":app:testDebugUnitTest""#
    case .sources: #""sources": ["android/app/src/test"]"#
    case .sourceSets: #""source-sets": [["sdk/src/main", "sdk/src/test"]]"#
    case .jars:
      #""jars": [{ "url": "https://repo1.maven.org/…/junit-4.13.2.jar", "sha256": "<its SHA-256>", "file": "sdk/build.gradle", "holds": "junit:junit:4.13.2" }]"#
    case .androidPlatform:
      #""android-platform": { "name": "android-37.0", "file": "sdk/build.gradle", "holds": "compileSdk = 37" }"#
    case .jvmTarget:
      #""jvm-target": { "version": "17", "file": "sdk/build.gradle", "holds": "JvmTarget.JVM_17" }"#
    case .version: #""version": "17""#
    case .plant: #""plant": { "kotlin-package": "app.api", "folder": "sdk/src/main/java/app/api" }"#
    case .url: #""url": "https://repo1.maven.org/…/junit-4.13.2.jar""#
    case .sha256: #""sha256": "<its SHA-256>""#
    case .name: #""name": "android-37.0""#
    case .file: #""file": "sdk/build.gradle""#
    case .holds: #""holds": "junit:junit:4.13.2""#
    case .kotlinPackage: #""kotlin-package": "app.api""#
    case .folder: #""folder": "sdk/src/main/java/app/api""#
    }
  }

  static func taken(in place: DescribedPlace) -> [DescriptionKey] {
    allCases.filter { $0.places.contains(place) }
  }
}

/// The name nearest to `written` among `names`, nil where none is near: a letter left out, added or changed, or a few in
/// a long name.
func nearest(to written: String, among names: [String]) -> String? {
  let near = names.map { (name: $0, distance: distance(from: written, to: $0)) }
    .min { $0.distance < $1.distance }
  guard let near, near.distance <= max(1, near.name.count / 3) else { return nil }
  return near.name
}

/// How many letters are added, taken out or changed to make one of the other, the case aside.
private func distance(from one: String, to other: String) -> Int {
  let (one, other) = (Array(one.lowercased()), Array(other.lowercased()))
  var row = Array(0...other.count)
  for (i, letter) in one.enumerated() {
    var before = row[0]
    row[0] = i + 1
    for (j, against) in other.enumerated() {
      let changed = before + (letter == against ? 0 : 1)
      before = row[j + 1]
      row[j + 1] = min(changed, row[j] + 1, before + 1)
    }
  }
  return row[other.count]
}
