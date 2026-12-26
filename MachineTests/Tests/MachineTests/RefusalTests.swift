import ProcessRunner
import Testing

/// A run of the program by itself says nothing of a program that passes whatever fails: it is asked here, outside any run.
@Test func aStepThatFailsAndAFileOffTheStandardAreRefusedAndWhatIsWellPasses() throws {
  let steps = [try step("unit", "grep -q 1 src/a"), try step("more", "true")]
  try inRepository([
    "src/a": "1", "one-gate.json": describedGate(steps, systems: "\"linux\", \"macOS\""),
  ]) { folder in
    let laidOut = try oneGate("format", in: folder)
    #expect(laidOut.end == .exited(0), "\(laidOut.log)")
    let passed = try oneGate("test", in: folder)
    #expect(passed.end == .exited(0), "\(passed.log)")
    #expect(passed.log.contains("src: passed unit more"), "\(passed.log)")

    try write(["src/a": "2"], in: folder)
    let failed = try oneGate("test", in: folder)
    #expect(failed.end == .exited(1), "\(failed.log)")
    #expect(failed.log.contains("src/unit"), "\(failed.log)")

    try write(["src/a": "1", "b.sh": "echo  'laid out otherwise'\n"], in: folder)
    let off = try oneGate("test", in: folder)
    #expect(off.end == .exited(1), "\(off.log)")
    #expect(off.log.contains("b.sh"), "\(off.log)")
  }
}
