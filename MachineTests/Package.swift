// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
  .treatAllWarnings(as: .error),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .strictMemorySafety(),
]

// The tests of the program one-gate that no run of its own can hold: those that start containers and sandboxes, as the
// container of a whole run has no docker and no user manager, and that the program refuses what fails, which it would not say of itself if it did not.
// `make test` runs them on the machine itself, by swift test, the program named by ONE_GATE.
let package = Package(
  name: "MachineTests",
  platforms: [.macOS(.v26)],
  dependencies: [
    .package(url: "https://github.com/at-least/process-runner.git", exact: "0.14.0")
  ],
  targets: [
    .testTarget(
      name: "MachineTests",
      dependencies: [.product(name: "ProcessRunner", package: "process-runner")],
      swiftSettings: strict)
  ]
)
