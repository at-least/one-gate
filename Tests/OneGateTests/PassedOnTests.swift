import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What a program prints is passed on as it comes though its reader is ahead of it, waited for by select: on macOS 27 poll on a
/// pipe with a name mostly sleeps its whole bound though bytes stand in it, so 2 MB came in 9 s where select took 0.01 s. The
/// program is slower than `passingOn`'s reader, which makes a String of each piece of what comes, so that the reader waits for
/// more again and again: awk prints a line of 16 MB two characters at a time, as fast as it can and half again as slow as
/// the reader on Linux (0.3 s against 0.2 s), in pieces of a few KB as its output buffer fills. The 16 MB are passed on in a
/// time the fault cannot meet, with room for a machine under load: 1200 waits come of them on Linux, and with the fault two
/// hundred of 100 ms each are past the bound. By poll too this passes on Linux.
@Test func whatAProgramPrintsIsPassedOnAsItComesThoughItsReaderIsAheadOfIt() throws {
  let bytes = 16_000_000
  let began = ContinuousClock.now
  var passedOn = 0
  let end = try passingOn(
    whatIsPrintedBy: [
      "sh", "-c",
      #"head -c \#(bytes) /dev/zero | tr '\0' a | awk '{ n = length($0); for (i = 1; i <= n; i += 2) printf "%s", substr($0, i, 2) }'"#,
    ], in: ".", stoppingAfter: .seconds(15), endingWithin: .seconds(10), begun: {},
    take: { passedOn += $0.utf8.count })
  #expect(end == .exited(0), "\(end.whatHappened)")
  #expect(passedOn == bytes)
  #expect(began.duration(to: .now) < .seconds(15), "it took \(began.duration(to: .now))")
}
