import Foundation

/// The lines of what comes in blocks, of which no more than `most` bytes and a block are held: a line longer than `most` is
/// given in pieces, each as a line of its own, and none is cut within a character.
package struct LinesOfBlocks {
  private var held: [UInt8] = []
  private let most: Int

  package init(ofAtMost most: Int = bytesReadAtOnce) { self.most = most }

  package mutating func take(_ block: ArraySlice<UInt8>, _ give: (_ line: String) -> Void) {
    var rest = block
    while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
      hold(rest[..<end], give)
      give(String(decoding: held, as: UTF8.self))
      held.removeAll(keepingCapacity: true)
      rest = rest[(end + 1)...]
    }
    hold(rest, give)
  }

  /// Gives what no line's end came after.
  package mutating func end(_ give: (_ line: String) -> Void) {
    if !held.isEmpty { give(String(decoding: held, as: UTF8.self)) }
    held = []
  }

  private mutating func hold(_ part: ArraySlice<UInt8>, _ give: (_ line: String) -> Void) {
    held += part
    var given = 0
    while held.count - given > most {
      var end = given + most
      // a character is of four bytes at the most, and each after its first begins with the bits 10
      while end > given + most - 4, held[end] & 0b1100_0000 == 0b1000_0000 { end -= 1 }
      give(String(decoding: held[given..<end], as: UTF8.self))
      given = end
    }
    held.removeFirst(given)
  }
}

/// The most bytes a pipe holds: what the system gives one that asks for more than it has at first, where no root asks.
private let mostBytesOfAPipe = 1 << 20

/// Runs the program `words` and gives `take` each line it prints as it comes, those of its output and of its errors in the
/// order it writes them, however long it runs and prints (`LinesOfBlocks`): its end, with any status. Past `bound` it is
/// asked to end, and that is `.stoppedByThisProcess`; at a signal to this process it is asked too, and this throws. Either way what it
/// prints until it has ended is given too. Where it has not after `grace` it is killed, and what it started has as long
/// again. What a program that ended left running is not waited for, though that may hold its output open and write there
/// on. `begun` is called once it has started, also where its start is refused then: what is thrown before that is why it has
/// not. The file `input` is its standard input.
package func passingOn(
  whatIsPrintedBy words: [String], in folder: String, input: String = "/dev/null",
  stoppingAfter bound: Duration, endingWithin grace: Duration, begun: () -> Void,
  take: (_ line: String) -> Void
) throws -> End {
  try inFolder { scratch in
    let (pipe, descriptor) = try pipeToRead(in: scratch, whatIsPrintedBy: words)
    defer { close(descriptor) }
    var program = try Running(
      words, in: folder, input: input, output: .file(pipe), errors: .file(pipe),
      endingWithin: grace, begun: begun)
    var lines = LinesOfBlocks()
    var block = [UInt8](repeating: 0, count: bytesReadAtOnce)
    /// Takes what is there to be read, at most a block of it: how many bytes that was, 0 at the end, where each that could write
    /// there has closed it, and nil where nothing is there yet.
    func takeABlock() throws -> Int? {
      let count = unsafe read(descriptor, &block, block.count)
      if count >= 0 {
        lines.take(block[..<count], take)
        return count
      }
      guard errno == EAGAIN || errno == EINTR else {
        throw Refused(
          "cannot read what \(named(words)) prints: \(systemsWords())")
      }
      return nil
    }
    /// Takes what a program that has ended wrote, which is all there by then: what is read past that is another's.
    func takeTheRest() throws {
      var left = mostBytesOfAPipe
      while left > 0, let count = try takeABlock(), count > 0 { left -= count }
      lines.end(take)
    }
    var limit = ContinuousClock.now + bound
    var isAskedToEnd = false
    var isPastItsBound = false
    var isToBeKilled = false
    while !isToBeKilled, !program.hasEnded() {
      if interruptingSignal != nil, !isAskedToEnd {
        // by the signal, which each program of the work's is sent on
        isAskedToEnd = true
        limit = .now + grace
      } else if ContinuousClock.now > limit {
        if isAskedToEnd {
          isToBeKilled = true
        } else {
          program.askToEnd()
          (isAskedToEnd, isPastItsBound) = (true, true)
          limit = .now + grace
        }
      }
      switch try takeABlock() {
      case nil:
        var ready = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        _ = unsafe poll(&ready, 1, 100)
      // it may have closed what it prints to and run on
      case 0: usleep(20_000)
      default: break
      }
    }
    if isToBeKilled {
      let stop = try program.stopByAKill()
      try takeTheRest()
      try refuseIfInterrupted()
      return stop.past(bound)
    }
    try takeTheRest()
    if isPastItsBound { return try program.stop().past(bound) }
    switch try program.wait(upTo: .zero) {
    case .ended(let end): return end
    case .running(let still): return .stoppedByThisProcess(try still.stop())
    }
  }
}
