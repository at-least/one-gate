import Foundation
import OneGate
import OneGateFixtures
import Testing

/// Each rule a detekt configuration states, by its rule set, read as both files are written: a rule set at the left
/// edge; its `active` and `excludes` under it by two spaces, with their values on the line; each rule by two spaces, a
/// name alone, with `active: true` or `active: false # why` under it by two more. A key at the left edge that states no
/// rule is no rule set (`config` and `console-reports` in detekt's own).
private struct RulesStated {
  struct Rule {
    /// Nil where the rule is stated with no `active` line.
    let on: Bool?
    /// What stands after the `#` of the rule's `active: false` line.
    let reason: String?
    /// Where the rule's name stands in the text, its first line being 1.
    let line: Int
  }

  var byRuleSet: [String: [String: Rule]] = [:]

  init(inText text: String) {
    var ruleSet: String?
    var rule: String?
    for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
    {
      let indentation = line.prefix { $0 == " " }.count
      let words = line.drop { $0 == " " }
      guard let name = words.firstMatch(of: /^([A-Za-z0-9-]+):/)?.1 else { continue }
      let rest = words.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
      let afterTheHash = rest.firstMatch(of: /#\s*(.*)$/)?.1
      switch (indentation, ruleSet, rule) {
      case (0, _, _) where rest.isEmpty:
        ruleSet = String(name)
        rule = nil
      case (2, let set?, _) where rest.isEmpty:
        rule = String(name)
        byRuleSet[set, default: [:]][String(name)] = Rule(on: nil, reason: nil, line: index + 1)
      case (4, let set?, let rule?) where name == "active":
        byRuleSet[set, default: [:]][rule] = Rule(
          on: rest.hasPrefix("true"),
          reason: afterTheHash.map { String($0).trimmingCharacters(in: .whitespaces) },
          line: byRuleSet[set]?[rule]?.line ?? index + 1)
      default:
        continue
      }
    }
    byRuleSet = byRuleSet.filter { !$0.value.isEmpty }
  }

  /// Only the keys said on or off: in detekt's own file a key under a rule set that holds a list and no `active`
  /// (`exclude` of console-reports) is no rule.
  var stated: [String: [String: Rule]] {
    byRuleSet.mapValues { $0.filter { $0.value.on != nil } }.filter { !$0.value.isEmpty }
  }
}

/// detekt ships each of its rules in the default configuration inside its jar, `default-detekt-config.yml`: the text
/// `--build-upon-default-config` builds on and `--generate-config` copies out. This reads it from the pinned jar, by
/// `unzip -p`, a package of every machine that runs these tests (one-gate.Dockerfile's and dotfiles' packages.txt).
/// OneGate's configuration states each rule under its rule set, `active: true` or `active: false` with its reason on
/// that line, and names none that detekt has not: whoever raises detekt's version decides on each new rule here.
///
/// It stands in the target of the step `acceptance`, whose tests run detekt's program and fetch the jar already, and
/// not in `unit`: a fetch of the jar, 99 MB, prints nothing from its start to its end, and a step is ended as hung where
/// no test begins or ends for its "stops-when-silent", 60 s in `unit` and 120 s in `acceptance`, so on a slow network a
/// sound run of `unit` could be ended by it.
@Test func everyRuleOfThePinnedDetektIsStatedOnOrOffWithItsReason() throws {
  let jar = try Jar.detekt.fetched(into: jarFolder)
  let shipped = RulesStated(inText: try answer(["unzip", "-p", jar, "default-detekt-config.yml"]))
    .stated
  let ours = RulesStated(inText: detektConfiguration)
  let place = "detektConfiguration of Sources/OneGateSteps/Gradle.swift"
  func byName(_ rules: [String: RulesStated.Rule]) -> [(key: String, value: RulesStated.Rule)] {
    rules.sorted { $0.key < $1.key }
  }
  var notStated: [String] = []
  for (set, rules) in shipped.sorted(by: { $0.key < $1.key }) {
    for name in rules.keys.sorted() where ours.byRuleSet[set]?[name] == nil {
      notStated.append(
        "detekt \(Jar.detektVersion) ships \(set).\(name), and \(place) states it not: write under \(set): `\(name):` "
          + "with `active: true`, or with `active: false # ` and why, in one line")
    }
  }
  var notShipped: [String] = []
  var notSaidOnOrOff: [String] = []
  var offWithNoReason: [String] = []
  for (set, rules) in ours.byRuleSet.sorted(by: { $0.key < $1.key }) {
    guard let theirs = shipped[set] else {
      notShipped.append(
        "\(set) is a rule set in \(place) that detekt \(Jar.detektVersion) does not ship: delete it, or write the name "
          + "detekt gives its rule set")
      continue
    }
    for (name, rule) in byName(rules) {
      guard theirs[name] != nil else {
        notShipped.append(
          "\(set).\(name) is stated in \(place) (line \(rule.line) of its text), and detekt \(Jar.detektVersion) ships no "
            + "rule so named, by a name or an alias: delete it, or write it as detekt names it")
        continue
      }
      guard let on = rule.on else {
        notSaidOnOrOff.append(
          "\(set).\(name) is stated in \(place) (line \(rule.line) of its text) with no `active`: write `active: true`, "
            + "or `active: false # ` and why, in one line")
        continue
      }
      if !on, (rule.reason ?? "").isEmpty {
        offWithNoReason.append(
          "\(set).\(name) is off in \(place) (line \(rule.line) of its text) with no reason on its line: write "
            + "`active: false # ` and why, in one line")
      }
    }
  }
  #expect(notStated + notShipped + notSaidOnOrOff + offWithNoReason == [])
}

/// A rule is read where it stands: by its rule set, with whether it is on and the reason on the line of its being off;
/// a key at the left edge without a rule is no rule set, and a value on a rule set's line is no rule.
@Test func rulesAreReadAsDetektWritesThem() {
  let read = RulesStated(
    inText: """
      # a comment
      config:
        validation: true
      console-reports:
        active: true
        exclude:
          - 'NotificationReport'
      comments:
        active: true
        excludes: ['**/test/**']
        DeprecatedBlockTag:
          active: true
          aliases: ['x']
        UndocumentedPublicClass:
          active: false
          searchInNestedClass: true
        # AComment: is no rule
      style:
        MaxLineLength:
          active: false # a line's width shapes text for a reader
        ForbiddenMethodCall:
          active: false #reason without a space
        NotSaid:
          excludes: []
      """)
  #expect(read.byRuleSet.keys.sorted() == ["comments", "console-reports", "style"])
  #expect(read.byRuleSet["console-reports"]?.keys.sorted() == ["exclude"])
  #expect(
    read.byRuleSet["comments"]?.keys.sorted() == ["DeprecatedBlockTag", "UndocumentedPublicClass"])
  #expect(read.byRuleSet["comments"]?["DeprecatedBlockTag"]?.on == true)
  #expect(read.byRuleSet["comments"]?["UndocumentedPublicClass"]?.on == false)
  #expect(read.byRuleSet["comments"]?["UndocumentedPublicClass"]?.reason == nil)
  #expect(read.byRuleSet["comments"]?["DeprecatedBlockTag"]?.line == 11)
  #expect(
    read.byRuleSet["style"]?["MaxLineLength"]?.reason == "a line's width shapes text for a reader")
  #expect(read.byRuleSet["style"]?["ForbiddenMethodCall"]?.reason == "reason without a space")
  #expect(read.byRuleSet["style"]?["NotSaid"]?.on == nil)
  #expect(read.stated.keys.sorted() == ["comments", "style"])
  #expect(read.stated["style"]?.keys.sorted() == ["ForbiddenMethodCall", "MaxLineLength"])
}

#if os(Linux)  // Java is on the Linux machines alone, as KindsOfStepsTests and TimesTests say of Gradle
  /// A `when` over kotlinx.serialization.descriptors.SerialKind may hold an `else` case, by ignoredSubjectTypes of
  /// ElseCaseInsteadOfExhaustiveWhen in detektConfiguration, and one over a sealed class of a project's own may not: the pinned
  /// detekt, by the words of a step with OneGate's configuration, reads sources that declare the library's class and a class of
  /// their own, resolves each `when`'s subject (no line is left to the compiler's errors, which would blind the rule) and reports
  /// the `else` of the second alone. Each class takes a constructor parameter, as AbstractClassCanBeInterface, on, refuses a sealed
  /// class with no state of its own, and has three subtypes, so that UseIfInsteadOfWhen, which asks `if` for a `when` of two
  /// branches, says nothing. The detekt jar is the classpath, as it holds the Kotlin library.
  @Test func aWhenOverSerialKindMayHoldAnElseCaseAndOneOverASealedClassOfTheProjectMayNot() throws {
    let jar = try Jar.detekt.fetched(into: jarFolder)
    let jdk = URL(fileURLWithPath: try programOnPath("java")).resolvingSymlinksInPath()
      .deletingLastPathComponent().deletingLastPathComponent().path
    let files = [
      "kotlinx/serialization/descriptors/SerialKind.kt": """
      package kotlinx.serialization.descriptors

      sealed class SerialKind(val number: Int)

      data object A : SerialKind(1)

      data object B : SerialKind(2)

      data object C : SerialKind(3)

      """,
      "example/Local.kt": """
      package example

      sealed class Local(val number: Int)

      data object One : Local(1)

      data object Two : Local(2)

      data object Three : Local(3)

      """,
      "example/Checks.kt": """
      package example

      import kotlinx.serialization.descriptors.A
      import kotlinx.serialization.descriptors.B
      import kotlinx.serialization.descriptors.C
      import kotlinx.serialization.descriptors.SerialKind

      fun overSerialKind(kind: SerialKind): Int =
        when (kind) {
          A -> 1
          B -> 2
          C -> 3
          else -> 0
        }

      fun overLocal(value: Local): Int =
        when (value) {
          One -> 1
          Two -> 2
          Three -> 3
          else -> 0
        }

      """,
    ]
    try inFolder { folder in
      try write(files, in: folder)
      // started in the folder of the sources, as a step starts detekt in the repository's root: it names each finding by its
      // path from there
      let ran = try attemptInOneLog(
        detekt(reading: folder, classpath: jar, jdkHome: jdk, jvmTarget: "21"), in: folder)
      #expect(!ran.log.contains("compiler errors found during analysis"), "\(ran.log)")
      #expect(ran.end == .exited(2), "\(ran.log)")
      // at the `when` of overLocal, and nowhere else
      let checks = try #require(files["example/Checks.kt"]).split(
        separator: "\n", omittingEmptySubsequences: false)
      let overLocal = try #require(checks.firstIndex { $0.contains("when (value)") }) + 1
      #expect(
        findings(in: ran.log)
          == [
            "e: \(folder)/example/Checks.kt:\(overLocal):3 When expression with sealed class subject should not contain an "
              + "`else` case. [ElseCaseInsteadOfExhaustiveWhen]"
          ], "\(ran.log)")
    }
  }

  /// The lines of detekt's output that report a finding: `e: path:line:column message [Rule]`.
  private func findings(in log: String) -> [String] {
    log.split(separator: "\n").filter {
      $0.hasSuffix("]") && $0.range(of: #"\.kt:\d+:\d+ "#, options: .regularExpression) != nil
    }.map(String.init)
  }
#endif
