// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
  .treatAllWarnings(as: .error),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .strictMemorySafety(),
]

let package = Package(
  name: "OneGate",
  platforms: [.macOS(.v26)],
  products: [.executable(name: "one-gate", targets: ["one-gate"])],
  dependencies: [
    // starts each program a gate runs, and ends it with every process it started; a library of the owner's, which
    // knows nothing of a gate
    .package(url: "https://github.com/at-least/process-runner.git", exact: "0.14.0"),
    // reads the Swift its own rules check, in the toolchain's version
    .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0"),
    // reads YAML (a project.yml, a gate.yml) by libyaml, the parser xcodegen reads a project.yml by; exact, as what it
    // reads is what the standard refuses
    .package(url: "https://github.com/jpsim/Yams.git", exact: "6.4.1"),
  ],
  targets: [
    // what runs a step of a gate and judges how it ended, told apart by the compiler from the standard, the notes, the
    // reviews and the commands, of which it takes nothing
    .target(
      name: "OneGateSteps",
      dependencies: [.product(name: "ProcessRunner", package: "process-runner")],
      swiftSettings: strict),
    .target(
      name: "OneGate",
      dependencies: [
        "OneGateSteps",
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "Yams", package: "Yams"),
      ], swiftSettings: strict),
    // the program one-gate, which runs a repository's one-gate.json
    .executableTarget(name: "one-gate", dependencies: ["OneGate"], swiftSettings: strict),
    // a gate a test interrupts: a signal to the test process would end every test under way
    .executableTarget(
      name: "interrupted-gate", dependencies: ["OneGate", "OneGateSteps"],
      path: "Tests/InterruptedGate", swiftSettings: strict),
    .target(
      name: "OneGateFixtures", dependencies: ["OneGate"], path: "Tests/Fixtures",
      swiftSettings: strict),
    .testTarget(
      name: "OneGateAcceptance",
      dependencies: ["OneGate", "OneGateFixtures", "interrupted-gate", "one-gate"],
      swiftSettings: strict),
    // the tests that make a simulator of the Mac's own, of which one is at work at a time for all its gates: a step of
    // their own runs them, so that no other test waits for that turn
    .testTarget(
      name: "OneGateOnASimulator", dependencies: ["OneGate"], swiftSettings: strict),
    .testTarget(
      name: "OneGateTests",
      dependencies: [
        "OneGate", "OneGateFixtures", "OneGateSteps", "one-gate",
        .product(name: "ProcessRunner", package: "process-runner"),
        .product(name: "Yams", package: "Yams"),
      ],
      swiftSettings: strict),
  ]
)
