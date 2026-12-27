import Foundation

/// The build settings every target of an Xcode project resolves to, in every configuration: the standard's Swift
/// settings in Xcode's names, as `standardSwiftSettings` are SwiftPM's.
package let standardXcodeSettings: KeyValuePairs = [
  "SWIFT_VERSION": "6.0",
  "SWIFT_TREAT_WARNINGS_AS_ERRORS": "YES",
  "SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY": "YES",
  "SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY": "YES",
  "SWIFT_UPCOMING_FEATURE_INTERNAL_IMPORTS_BY_DEFAULT": "YES",
  "SWIFT_STRICT_MEMORY_SAFETY": "YES",
]

/// The settings that decide how Swift is compiled, which no condition (`[sdk=…]`), xcodebuild word or environment
/// sets apart from the spec.
package let guardedXcodeSettings =
  standardXcodeSettings.map(\.key)
  + [
    "SWIFT_SUPPRESS_WARNINGS", "SWIFT_WARNINGS_AS_WARNINGS_GROUPS", "OTHER_SWIFT_FLAGS",
    "SWIFT_EXEC",
  ]
  + lowestSystemSettings.map(\.setting)

/// The setting that holds the lowest system a target runs on, and the platform whose targets it is of.
package let lowestSystemSettings = [
  (system: "macOS", setting: "MACOSX_DEPLOYMENT_TARGET", platform: "macosx"),
  (system: "iOS", setting: "IPHONEOS_DEPLOYMENT_TARGET", platform: "iphoneos"),
]

/// An xcodebuild given a setting, an xcconfig or `XCODE_XCCONFIG_FILE` would build apart from the spec the standard
/// read, and one in a shell's line by words OneGate does not read: refused.
func xcodebuildRefusal(_ words: [String], environment: [String: String]) -> String? {
  let shown = words.joined(separator: " ")
  let starts = started(words)
  let startsXcodebuild = starts.contains {
    if case .program("xcodebuild", _, _) = $0 { return true }
    return false
  }
  for each in starts {
    switch each {
    // a shell's line that sets the variable for the words it runs (`export XCODE_XCCONFIG_FILE=…; exec "$@"`)
    case .command(let line) where startsXcodebuild && line.contains("XCODE_XCCONFIG_FILE"):
      return
        "\(shown) sets XCODE_XCCONFIG_FILE in a shell before xcodebuild, apart from the project.yml the standard "
        + "reads: delete it, and give a setting in the project.yml, where it is held"
    case .command(let line) where programsNamed(in: line).contains("xcodebuild"):
      return
        "\(shown) starts xcodebuild in a shell, whose words OneGate does not read: start it by its own words, as "
        + "[\"xcodebuild\", …]"
    case .program("xcodebuild", let rest, let setting):
      let given = rest.filter { word in
        word == "-xcconfig"
          || guardedXcodeSettings.contains { word.hasPrefix("\($0)=") || word.hasPrefix("\($0)[") }
      }
      let environed = ["XCODE_XCCONFIG_FILE"].filter {
        environment[$0] != nil || environmentOfTheGate[$0] != nil
          || setting[$0] != nil
      }
      guard given.isEmpty, environed.isEmpty else {
        return
          "\(shown) builds with \((given + environed).joined(separator: " ")), apart from the project.yml the "
          + "standard reads: delete it, and give a setting in the project.yml, where it is held"
      }
    default:
      continue
    }
  }
  return nil
}

/// The words of xcodebuild's that take the next one as their value, which is then no action whatever it reads.
private let optionsOfXcodebuildWithAName: Set = [
  "-configuration", "-derivedDataPath", "-project", "-scheme", "-target", "-testPlan", "-workspace",
]

/// The action by which an xcodebuild that the words start, or that their one-gate simulator does, runs tests with no
/// bound of one's time, nil where none does. -test-timeouts-enabled bounds a test that hangs in its own body, and no hang
/// outside one.
func testWithNoTimeouts(_ words: [String]) -> String? {
  for case .program(let name, let rest, _) in started(words) {
    if name == "one-gate", rest.first == "simulator", let dashes = rest.firstIndex(of: "--") {
      if let verb = testWithNoTimeouts(Array(rest[(dashes + 1)...])) { return verb }
    }
    guard name == "xcodebuild", !rest.contains("-enumerate-tests") else { continue }
    let verb = rest.indices.first { at in
      ["test", "test-without-building"].contains(rest[at])
        && !(at > 0 && optionsOfXcodebuildWithAName.contains(rest[at - 1]))
    }
    let isBounded = zip(rest, rest.dropFirst()).contains {
      $0 == "-test-timeouts-enabled" && $1.uppercased() == "YES"
    }
    if let verb, !isBounded { return rest[verb] }
  }
  return nil
}
