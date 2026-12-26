import Foundation

/// The memory a run of the gate begins with at least, in bytes: with less, the machine moves what every program holds to
/// its disk, and stands still for all of them.
let memoryForARun = 4 << 30

/// The memory programs may take before the system must move any to its disk, in bytes.
func freeMemory() throws -> Int {
  #if os(Linux)
    let said = try textOfAll(ofFile: "/proc/meminfo")
    guard let kilobytes = said.firstMatch(of: /MemAvailable: +([0-9]+) kB/).flatMap({ Int($0.1) })
    else {
      throw Refused(
        "/proc/meminfo has no MemAvailable, by which a run waits for the memory it begins with: each kernel since Linux 3.14 "
          + "writes it, so look at what stands in the file's place here, a container's or a sandbox's own. It holds: "
          + cutWithoutKeys(said, to: .firstCharacters(300)).text)
    }
    return kilobytes << 10
  #else
    let said = try answer(["memory_pressure", "-Q"])
    guard let free = said.firstMatch(of: /free percentage: ([0-9]+)%/).flatMap({ Int($0.1) })
    else {
      throw Refused(
        "memory_pressure -Q told no line \"free percentage: <number>%\", by which a run waits for the memory it begins with: run "
          + "it by hand; where this macOS words that line otherwise, OneGate has to read the new words, as no other fix is "
          + "known. It told: \(cutWithoutKeys(said, to: .firstCharacters(300)).text)")
    }
    return Int(ProcessInfo.processInfo.physicalMemory) / 100 * free
  #endif
}

func gigabytes(_ bytes: Int) -> String {
  let tenths = (bytes * 10) >> 30
  return "\(tenths / 10).\(tenths % 10) GB"
}

/// Holds a run until the machine has the memory for it, before it takes the gate's lock or starts a program of its own. It waits
/// here, not its caller, who would ask again and again; after `longest` seconds it is refused, as what holds the memory
/// may never end.
func waitForMemory(
  free: () throws -> Int = freeMemory, pause: Double = 5, longest: Int = 3600, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  var told = ContinuousClock.now
  var waited = false
  while true {
    let now = try free()
    if now >= memoryForARun {
      if waited {
        say(
          .passed(
            "gate: begins, as \(gigabytes(now)) of memory is free, after \(seconds(since: began))s")
        )
      }
      return
    }
    if began.duration(to: .now) >= .seconds(longest) {
      throw Refused(
        "\(gigabytes(now)) of the machine's memory is free, and it was under the \(gigabytes(memoryForARun)) a run begins "
          + "with for \(longest / 60) min, so nothing ran: end what holds it (ps aux, by its RSS) that is yours, or tell the "
          + "user who holds it, and run one-gate test again")
    }
    if !waited || told.duration(to: .now) >= .seconds(300) {
      say(
        .passed(
          "gate: waits, as \(gigabytes(now)) of the machine's memory is free and a run begins with "
            + "\(gigabytes(memoryForARun)): it begins by itself, so leave it running and start no other"
        ))
      told = .now
      waited = true
    }
    usleep(useconds_t(pause * 1_000_000))
    try refuseIfInterrupted()
  }
}
