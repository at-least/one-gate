import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What `one-owner` says of a file, each as `line: what is there`.
private func owners(_ text: String, of file: String = "Sources/Kite/Kite.swift") throws -> [String]
{
  try findings(text, of: file).map(\.said)
}

private func findings(
  _ text: String, of file: String = "Sources/Kite/Kite.swift"
) throws -> [(said: String, fix: String)] {
  try swiftFindings(in: text, of: file, builtOnMacOS: true, by: [.oneOwner]).map { finding in
    let parts = finding.components(separatedBy: " [one-owner]\n  fix: ")
    try #require(parts.count == 2, "\(finding)")
    try #require(parts[0].hasPrefix("\(file):"), "\(finding)")
    return (String(parts[0].dropFirst(file.count + 1)), parts[1])
  }
}

private func named(_ line: Int, _ what: String, _ locks: String = "Mutex") -> String {
  "\(line): \(what) names \(locks), by which threads share what then has no one owner"
}

// MARK: The places

@Test(arguments: [
  "Mutex", "Atomic", "AtomicLazyReference", "NSLock", "NSRecursiveLock", "NSCondition",
  "NSConditionLock", "OSAllocatedUnfairLock", "os_unfair_lock", "os_unfair_lock_s",
  "os_unfair_lock_t", "DispatchSemaphore", "pthread_mutex_t", "pthread_rwlock_t", "ManagedAtomic",
  "NIOLock", "NIOLockedValueBox",
])
func eachLockIsFoundByItsNameAModuleBeforeItOrNot(name: String) throws {
  for written in [name, "Bags.\(name)", "`\(name)`"] {
    let made = [named(1, "the declaration of state", name)]
    #expect(try owners("private let state = \(written)()\n") == made)
    #expect(try owners("private let state: \(written)\n") == made)
    #expect(try owners("private let state = \(written)<Int>(0)\n") == made)
    #expect(try owners("private let state: \(written)<Int>?\n") == made)
  }
}

@Test(
  arguments: [
    ("let state = Mutex(0)", [named(1, "the declaration of state")]),
    ("var state: [String: Mutex<Int>] = [:]", [named(1, "the declaration of state")]),
    ("@safe\nprivate let state = Mutex(0)", [named(2, "the declaration of state")]),
    ("@Atomic var count = 0", [named(1, "the declaration of count", "Atomic")]),
    ("let state = Mutex(Atomic(0))", [named(1, "the declaration of state", "Mutex and Atomic")]),
    (
      "let a = NSLock(); let b = NSLock()",
      [
        named(1, "the declaration of a", "NSLock"), named(1, "the declaration of b", "NSLock"),
      ]
    ),
    ("func fill(in slot: borrowing Mutex<Int?>) {}", [named(1, "the parameter slot")]),
    (
      "func fill(_ a: NSLock, b: NSLock = NSLock()) {}",
      [named(1, "the parameter a", "NSLock"), named(1, "the parameter b", "NSLock")]
    ),
    ("let fill = { (slot: borrowing Mutex<Int?>) in }", [named(1, "the parameter slot")]),
    ("func make() -> NSLock { made }", [named(1, "the declaration of make", "NSLock")]),
    ("typealias Slot = Mutex<Int?>", [named(1, "the declaration of Slot")]),
    ("final class Kite: NSLock {}", [named(1, "the declaration of Kite", "NSLock")]),
    ("enum Kite { case held(NSLock) }", [named(1, "the declaration of held", "NSLock")]),
    ("extension Mutex {}", [named(1, "the declaration of an extension of Mutex")]),
    (
      "func f() {\n  fly(NSLock(), Mutex<Atomic<Int>>(0))\n}",
      [named(2, "a call", "NSLock"), named(2, "a call", "Mutex and Atomic")]
    ),
    ("let made = items.map { Mutex($0) }", [named(1, "a call")]),
    ("#if os(macOS)\n  let state = Mutex(0)\n#endif", [named(2, "the declaration of state")]),
  ] as [(String, [String])])
func eachPlaceThatNamesALockIsOneFinding(text: String, found: [String]) throws {
  #expect(try owners("\(text)\n") == found)
}

@Test(arguments: [
  "import Synchronization", "import struct Synchronization.Mutex", "// a Mutex(0) in a comment",
  "/// Holds a `Mutex`.\nlet a = 1", "/* NSLock() */", "let a = \"Mutex(0)\"",
  "let kind = Kind.atomic", "let a: Mutexes = .init()", "let a = mutex(0)",
  "let a = kite.wing().Atomic", "struct Mutex {}",
])
func whatOnlyLooksLikeALockIsNoFinding(text: String) throws {
  #expect(try owners("\(text)\n") == [])
}

/// Each is one lock, however its declaration comes by it.
@Test(
  arguments: [
    (
      "let lock: UnsafeMutablePointer<os_unfair_lock>",
      "init() {\n    lock = .allocate(capacity: 1)\n    lock.initialize(to: os_unfair_lock())\n  }"
    ),
    (
      "let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)",
      "init() { lock.initialize(to: os_unfair_lock()) }"
    ),
    (
      "let lock: os_unfair_lock_t = {\n    let made = os_unfair_lock_t.allocate(capacity: 1)\n    made.initialize(to: os_unfair_lock())\n    return made\n  }()",
      ""
    ),
    (
      "let lock: NSLock = {\n    let made = NSLock()\n    made.name = \"a\"\n    return made\n  }()",
      ""
    ),
    ("let lock: NSLock", "init() { (lock, count) = (NSLock(), 1) }"),
    ("let lock: NSLock", "init() { lock = if a { NSLock() } else { NSLock() } }"),
    ("let lock = if a { NSLock() } else { NSLock() }", ""),
    ("let lock: NSLock", "static func make() -> Kite { Kite(lock: NSLock()) }"),
    ("let lock: NSLock", "init(a: Int) { self.init(lock: NSLock()) }"),
  ] as [(String, String)])
func aLockUnderAnExceptionIsNotFoundAgainWhereItIsMade(declared: String, made: String) throws {
  let exception = "// one-owner: outside-the-process: the database's writer"
  func type(_ exception: String) -> String {
    "final class Kite {\n  \(exception)\n  private \(declared)\n  \(made)\n}\n"
  }
  #expect(try owners(type(exception)) == [])
  #expect(try owners(type("")).count == 1)
}

@Test(arguments: [
  "func make() -> NSLock { NSLock() }", "var lock: NSLock { NSLock() }",
  "func make() -> NSLock {\n  let made = NSLock()\n  return made\n}",
  "var locks: [String: NSLock] = [:]\nfunc of(name: String) { use(locks[name, default: NSLock()]) }",
  "var locks: [NSLock] = []\nfunc more() {\n  locks.append(NSLock())\n  locks[0] = NSLock()\n}",
  "extension Kite { init(_ state: consuming Mutex<Int>) {} }\nfunc f() { use(Kite(Mutex(0))) }",
])
func aLockMadeForItsDeclarationIsFoundOnce(text: String) throws {
  #expect(try owners("\(text)\n").count == 1)
}

/// A name alone does not make it the same lock.
@Test func aLockGivenToAnotherTypesNameIsFound() throws {
  let text = """
    struct Wing { private let state: Mutex<Int> }
    func one() { Sender.send(state: Mutex(0)) }
    extension Kite { init() { state = Mutex(0) } }
    func two() -> Int { use(Mutex(0)) }
    """
  #expect(
    try owners(text) == [
      named(1, "the declaration of state"), named(2, "a call"), named(3, "a call"),
      named(4, "a call"),
    ])
}

/// A name that no value stands before is a member's in a type or its extension alone: in a function outside every type it
/// is that of another variable, which may stand in another file.
@Test(arguments: ["state = NSLock()", "state.append(NSLock())", "state[0] = NSLock()"])
func aLockGivenToANameOutsideEveryTypeIsNoMembers(given: String) throws {
  let member = "struct Wing {\n  var state: NSLock\n}"
  let declared = named(2, "the declaration of state", "NSLock")
  #expect(
    try owners("\(member)\nfunc f() { \(given) }\n") == [declared, named(4, "a call", "NSLock")])
  for one in [
    "\(member)\nextension Wing { mutating func f() { \(given) } }\n",
    "\(member)\nfunc f(wing: inout Wing) { wing.\(given) }\n",
  ] { #expect(try owners(one) == [declared], "\(one)") }
  // one that is no member's is the file's own
  #expect(
    try owners("\nvar state: NSLock?\nfunc f() { \(given) }\n") == [declared])
}

/// The lock is one, however many inits make it; an init alone is all there is to see where the type is in another file.
@Test func aLockThatAnInitMakesIsOneFindingAtItsDeclaration() throws {
  let declared = """
    final class Kite: Sendable {
      private let state: Mutex<State>
      init() { state = Mutex(State()) }
      init(wind: Int) { self.state = Mutex(State(wind)) }
    }
    """
  #expect(try owners(declared) == [named(2, "the declaration of state")])
  let handed = """
    struct Kite: ~Copyable { let state: Mutex<Int> }
    func make() -> Kite { Kite(state: Mutex(0)) }
    let kite = Kite(state: Mutex(1))
    """
  #expect(try owners(handed) == [named(1, "the declaration of state")])
  let elsewhere = """
    let wing = Mutex(0)
    extension Kite {
      init() {
        state = Mutex(State())
        wing = Mutex(1)
      }
    }
    """
  // a let that has its lock already is given no other
  #expect(
    try owners(elsewhere) == [
      named(1, "the declaration of wing"), named(4, "a call"), named(5, "a call"),
    ])
}

@Test(arguments: [
  ("import Testing\n", "Sources/Kite/A.swift"), ("import XCTest\n", "Sources/Kite/A.swift"),
  ("", "Tests/KiteTests/Support.swift"), ("", "KiteTests/Deep/Support.swift"),
])
func aTestMayHoldALock(imported: String, file: String) throws {
  #expect(try owners("\(imported)let state = Mutex(0)\n", of: file) == [])
  // the folder's name alone tells one, not the file's
  #expect(try owners("let state = Mutex(0)\n", of: "Sources/Kite/KiteTests.swift").count == 1)
}

@Test func theFixGivesTheWaysTheSimplestFirstAndThenTheExceptionsForm() throws {
  let fix = try #require(try findings("let state = Mutex(0)\n").first).fix
  var rest = fix[...]
  for said in [
    "(async let, a task group)", "an AsyncStream that one task reads",
    "made with bufferingPolicy: .bufferingOldest(100), as the default has no bound",
    "yield waits for nobody",
    "answers .dropped with the caller's own message",
    ".terminated where it has ended", "the caller fails or says what was lost",
    "where the latest value alone counts",
    "not a Task { await owner.add(x) } each time", "an actor", "with no await between",
    "which a lock did not let them", "where work must happen once for all who ask, keep its Task",
    "before the first await", "in the README of https://github.com/at-least/one-gate",
    "// one-owner: <kind>: <why>", "outside-the-process",
    "signal-handler", "synchronous-caller", "a synchronous function of your own is none",
    "threads that it starts and waits for", "no closure but theirs names it",
    "each use of it, there and in the function itself, calls one of its methods",
    "DispatchQueue.concurrentPerform", "each Thread { … } that a group of its own holds",
    "running.wait(), with no limit",
  ] {
    let place = try #require(rest.range(of: said), "\(said) is not in its order in: \(fix)")
    rest = rest[place.upperBound...]
  }
}

/// No exception may stand over a parameter, so its finding says how the lock comes to one that may have it; the others,
/// which have a declaration of their own to mend, do not.
@Test func theFixOfALockHandedOnAloneSaysToHandOnTheTypeThatHoldsIt() throws {
  let way = "hand on the type that holds the lock in its private let"
  let exception = "// one-owner: synchronous-caller: a render callback of the system's reads it"
  for (text, isHandedOn) in [
    ("func fill(in slot: borrowing Mutex<Int?>) {}", true),
    ("let fill = { (slot: borrowing Mutex<Int?>) in }", true),
    ("func fill(\n  \(exception)\n  slot: borrowing Mutex<Int?>\n) {}", true),
    ("let state = Mutex(0)", false), ("func make() -> NSLock { made }", false),
    ("\(exception)\nlet state = Mutex(0)", false),
  ] {
    let found = try findings("\(text)\n")
    #expect(found.count == 1, "\(text)")
    #expect(found.first?.fix.contains(way) == isHandedOn, "\(text): \(found)")
  }
}

/// One text for both rules, whatever turned the compiler's check of sharing off.
@Test(arguments: [
  "@preconcurrency import Bags", "final class A: @unchecked Sendable {}",
  "nonisolated(unsafe) var a = 0",
])
func sharingIsCheckedGivesTheFixOfOneOwner(line: String) throws {
  let found = swiftFindings(in: "\(line)\n", of: "A.swift", builtOnMacOS: true)
  #expect(found.count == 1)
  let fix = try #require(found.first?.components(separatedBy: "\n  fix: ").last)
  #expect(fix.contains(fixOfSharedState), "\(fix)")
  let own = fix.replacing(fixOfSharedState, with: "")
  #expect(!own.contains("Mutex"), "\(own)")
  #expect(!own.contains("Atomic"), "\(own)")
}

// MARK: The exceptions

@Test(arguments: KindOfException.allCases)
func anExceptionOfEachKindHolds(kind: KindOfException) throws {
  let exception = "// one-owner: \(kind.rawValue): the reason: it is so"
  for text in [
    "\(exception)\nprivate let state = Atomic<Int32>(0)",
    "/// The state.\n@safe\n\(exception)\nprivate let state = Atomic<Int32>(0)",
    "\(exception)\n@safe private let state = Atomic<Int32>(0)",
    "final class Kite {\n  let wing = 1\n  \(exception)\n  private static let state = Atomic(0)\n}",
    "final class Kite {\n  \(exception)\n  private let state: Atomic<Int>\n  init() { state = Atomic(0) }\n}",
    "#if os(macOS)\n  \(exception)\n  private let state = Atomic(0)\n#endif",
    "final class Box<Value> {\n  \(exception)\n  private let count = Atomic<Int>(0)\n}",
    // a job of any value may be the one owner of a real resource
    "final class Job<Value> {\n  struct State { var value: Value }\n  \(exception)\n  private let state: Atomic<State>\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic(MemoryLayout<Value>.size)\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic(Value.allCases.count)\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic(first is Value)\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state: Atomic<Kite.Value>\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state: Atomic<Int> = Atomic(Value.bitWidth)\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic<Int>(Value.bitWidth)\n}",
    // a size is no box for any value
    "final class Ring<let count: Int> {\n  \(exception)\n  private let state: Atomic<InlineArray<count, Int>>\n}",
    // what each of these gives the syntax does not tell
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic(Value.make())\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic(Value.shared?.count())\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic(Value.make()?.count)\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic(MemoryLayout<Value>.size(ofValue: a))\n}",
    "final class Box<Value> {\n  \(exception)\n  private let state = Atomic({ Value.bitWidth * 2 }())\n}",
  ] {
    #expect(try owners("\(text)\n") == [], "\(text)")
  }
}

@Test(arguments: [
  "Mutex(nil as Value?)", "Mutex(Value?.none)", "Mutex(Optional<Value>.none)", "Mutex(Value())",
  "Mutex<Swift.Optional<Value>>(nil)", "OSAllocatedUnfairLock(initialState: Value?.none)",
  "Mutex([Value]())", "Mutex([String: Value].init())", "Mutex((nil as Value?, 0))",
  "Mutex([Value()])", "Mutex([0: Value()])", "Mutex(Set<Value>())", "Mutex.init(nil as Value?)",
  "Mutex(try! Value())", "Mutex([Value(): 0])", "Mutex(Value?.some(first))",
  "Mutex([Value]?.some(all))", "Mutex([String: Value]?.none)", "Mutex(Value??.none)",
  "Mutex(Swift\n.Optional<Value>.none)", "Mutex(Optional<Value>.some(first))",
  "Mutex(Result<Value, any Error>.success(first))",
])
func anExceptionAboveABoxWhoseValueIsInferredIsRefused(made: String) throws {
  let found = try owners(ofABoxWith: "private let state = \(made)")
  #expect(found.count == 1)
  #expect(found.first?.hasPrefix(refusalOfABox) == true, "\(found)")
}

@Test(arguments: [
  "Value", "Value?", "Value!", "[Value]", "[String: Value]", "[Value: Int]",
  "(value: Value?, count: Int)", "Result<Value, any Error>?", "Result<[Value], any Error>",
  "Swift.Optional<Value>", "(Value) -> Void", "State<Value>", "Value.Element", "any Sink<Value>",
])
func anExceptionAboveABoxIsRefusedHoweverItsValueIsWritten(value: String) throws {
  for declared in ["state: Mutex<\(value)>", "state = Synchronization.Mutex<\(value)>(made)"] {
    let found = try owners(ofABoxWith: "private let \(declared)")
    #expect(found.count == 1, "\(declared)")
    #expect(found.first?.hasPrefix(refusalOfABox) == true, "\(declared): \(found)")
  }
}

private let refusalOfABox =
  "2: the exception stands above a lock whose value is written with Value, a generic parameter"

private func owners(ofABoxWith declaration: String) throws -> [String] {
  try owners(
    "final class Box<Value> {\n  // one-owner: outside-the-process: why\n  \(declaration)\n}\n")
}

/// It answers for the one lock under it.
@Test func aLockBesideOneUnderAnExceptionIsFound() throws {
  let text = """
    // one-owner: outside-the-process: the database's writer
    private let writer = Mutex(0)
    private let other = Mutex(0)
    """
  #expect(try owners(text) == [named(3, "the declaration of other")])
}

private let onALock = "private let state = Mutex(0)"

@Test(
  arguments: [
    // the kind and the reason
    (
      "\n// one-owner: speed: it is fast\n\(onALock)", 2, "the exception's kind is speed, which",
      "signal-handler, for what a C signal handler"
    ),
    (
      "// one-owner:\n\(onALock)", 1, "the exception's kind is not given",
      "outside-the-process, for"
    ),
    (
      "// one-owner: outside-the-process\n\(onALock)", 1, "the exception gives no reason",
      "// one-owner: <kind>: <why>"
    ),
    ("// one-owner: outside-the-process:  \n\(onALock)", 1, "gives no reason", "<why>"),
    // the form
    (
      "//one-owner: outside-the-process: why\n\(onALock)", 1, "is not written as one is",
      "write // one-owner: outside-the-process: why"
    ),
    (
      "/// one-owner: outside-the-process: why\n\(onALock)", 1, "is not written as one is",
      "write // one-owner: outside-the-process: why"
    ),
    (
      "let a = 1  // one-owner: outside-the-process: why\n\(onALock)", 1, "stands behind code",
      "a line of its own"
    ),
    // what it stands above
    (
      "func fill(\n  // one-owner: outside-the-process: why\n  slot: borrowing Mutex<Int>\n) {}", 2,
      "stands above the parameter slot", "in a private let"
    ),
    (
      "// one-owner: outside-the-process: why\nprivate var state = Mutex(0)", 1,
      "stands above a var", "in a private let"
    ),
    (
      "// one-owner: outside-the-process: why\nlet state = Mutex(0)", 1,
      "stands above a let that is not private", "in a private let"
    ),
    (
      "struct A {\n  // one-owner: outside-the-process: why\n  fileprivate let state = Mutex(0)\n}",
      2,
      "stands above a let that is not private", "in a private let"
    ),
    (
      "func f() {\n  // one-owner: outside-the-process: why\n  let state = Mutex(0)\n}", 2,
      "stands above a let inside a function", "in a private let"
    ),
    (
      "// one-owner: outside-the-process: why\ntypealias Slot = Mutex<Int>", 1,
      "stands above the declaration of Slot", "in a private let"
    ),
    (
      "// one-owner: signal-handler: why\n\(onALock)", 1, "signal-handler stands above Mutex",
      "in an Atomic"
    ),
    (
      "final class First<Value: Sendable>: Sendable {\n  // one-owner: synchronous-caller: why\n  private let state = Mutex<(value: Value?, count: Int)>((nil, 0))\n}",
      2, "a lock whose value is written with Value, a generic parameter",
      "in the type that knows what the state is, in place of a box for any, and give the reason there; or, where this type is the one owner of a real resource, name its state in a struct of its own (Mutex<State>) and that resource in the reason; or, where the value is of another type, write that type (Mutex<Int>(…))"
    ),
    (
      "// one-owner: outside-the-process: why\nfileprivate let state = Mutex(0)", 1,
      "stands above a let that is not private", "in a private let"
    ),
    // a reason that runs on
    (
      "// one-owner: outside-the-process: the database\n// has one writer at a time\n\(onALock)", 1,
      "the line under the exception is a comment too, and an exception is one line, however long",
      "on the exception's own line, however long"
    ),
    (
      "// one-owner: outside-the-process: why\n/// The writer.\n\(onALock)", 1,
      "the line under the exception is a comment too", "below its doc comment"
    ),
    (
      "// one-owner: outside-the-process: why\n// What the reader answers.\nfunc answer() {}", 1,
      "the line under the exception is a comment too", "delete the exception where the lock is gone"
    ),
    // none under it
    (
      "// one-owner: outside-the-process: why\nprivate let state = 0", 1,
      "no declaration of a lock on the line under it", "delete it where the lock is gone"
    ),
    (
      "// one-owner: outside-the-process: why\n\n\(onALock)", 1,
      "no declaration of a lock on the line under it", "on the line right above"
    ),
    (
      "// one-owner: outside-the-process: why\n@safe\n\(onALock)", 1,
      "no declaration of a lock on the line under it", "each attribute that has a line of its own"
    ),
  ] as [(String, Int, String, String)])
func anExceptionThatDoesNotHoldIsRefusedAtItsLine(
  text: String, line: Int, what: String, fix: String
) throws {
  let found = try findings("\(text)\n")
  let refused = try #require(
    found.first { $0.said.contains("exception") || $0.said.contains(what) })
  #expect(refused.said.hasPrefix("\(line): "), "\(refused.said)")
  #expect(refused.said.contains(what), "\(refused.said)")
  #expect(refused.fix.contains(fix), "\(refused.fix)")
  // the lock it stands above is told of by it alone, and any other as with no exception
  let isAboveNoLock = what.hasPrefix("no declaration") || what.contains("a comment too")
  #expect(found.count == (isAboveNoLock && text.contains("Mutex") ? 2 : 1))
}

@Test func eachFaultOfAnExceptionIsSaidAtOnce() throws {
  let found = try owners("// one-owner: speed: why\nvar state = Mutex(0)\n")
  #expect(found.count == 1)
  #expect(found.first?.contains("kind is speed") == true, "\(found)")
  #expect(found.first?.contains("stands above a var") == true, "\(found)")
}

@Test func anExceptionWithNoLockUnderItIsRefusedInATestToo() throws {
  let gone = "import Testing\n\n// one-owner: signal-handler: why\nprivate let state = 0\n"
  let found = try owners(gone, of: "Tests/KiteTests/A.swift")
  #expect(found == ["3: the exception has no declaration of a lock on the line under it"])
}

/// What only speaks of the rule is no exception.
@Test func aCommentThatNamesTheRuleIsNoException() throws {
  #expect(try owners("// one-owner is a rule\nlet a = \"// one-owner: b\"\n") == [])
}

// MARK: The shape that needs no exception

private func shape(
  of function: String = "func fill(count: Int) -> [Int: Int]",
  lock: String = "let answers = Mutex<[Int: Int]>([:])",
  call: String =
    "DispatchQueue.concurrentPerform(iterations: count) { at in\n    answers.withLock { $0[at] = at }\n  }",
  end: String = "return answers.withLock { answers in answers.filter { answers[$0.key] != nil } }"
) -> String {
  "\(function) {\n  \(lock)\n  \(call)\n  \(end)\n}\n"
}

@Test func theLetInWhichConcurrentPerformsThreadsLeaveTheirAnswersIsNoFinding() throws {
  for text in [
    shape(), shape(of: "init(count: Int)"), shape(of: "var all: [Int: Int]"),
    shape(lock: "let answers = OSAllocatedUnfairLock(initialState: [Int: Int]())"),
    shape(lock: "let answers = Synchronization.Mutex<[Int: Int]>.init([:])"),
    shape(lock: "let answers: Mutex<[Int: Int]> = .init([:])"),
    shape(lock: "let answers = try Mutex(read())"),
    shape(
      call:
        "Dispatch\n    .DispatchQueue\n    .concurrentPerform(iterations: 2) { at in answers.withLock { $0[at] = 1 } }"
    ),
    shape(lock: "let answers = try unsafe Mutex(pointer.pointee)"),
    shape(
      call:
        "DispatchQueue.concurrentPerform(iterations: 2) { [answers] at in answers.withLock { $0[at] = 1 } }"
    ),
    // a value read where a closure is made, which keeps it and not the lock
    shape(end: "later = { [count = answers.withLock { $0.count }] in count }"),
    shape(end: "later = { [answers = answers.withLock { $0 }] in answers }"),
    // a value read in the arguments of another call
    shape(end: "return sorted(answers.withLock { $0 })"),
    shape(end: "return names.map { name in\n    let answers = name.count\n    return answers\n  }"),
    // the closure's own once it is declared, by what a thread waited for read of the lock too
    shape(
      end:
        "return names.map { name in\n    let answers = name.count\n    return { [answers] in hold(answers) }\n  }"
    ),
    shape(
      call:
        "DispatchQueue.concurrentPerform(iterations: 2) { at in\n    let answers = answers.withLock { $0.count }\n    hold(answers)\n  }"
    ),
    shape(
      call:
        "if count > 1 {\n    DispatchQueue.concurrentPerform(iterations: 2, execute: { answers.withLock { $0[1] = $0 } })\n  }"
    ),
  ] {
    #expect(try owners(text) == [], "\(text)")
  }
}

@Test(arguments: [
  // a closure that may outlive the call
  shape(end: "Task { answers.withLock { print($0) } }"),
  shape(
    call:
      "Task { DispatchQueue.concurrentPerform(iterations: 2) { at in answers.withLock { $0[at] = 1 } } }"
  ),
  shape(
    call:
      "DispatchQueue.concurrentPerform(iterations: 2) { at in Task { answers.withLock { $0[at] = 1 } } }"
  ),
  "let work = {\n\(shape(of: "do").replacing("return ", with: "_ = "))}\n",
  // what it is handed to may outlive the call
  shape(end: "hold(answers)"), shape(end: "let later = answers"),
  shape(end: "var now: Int { answers.withLock { $0.count } }"),
  shape(end: "kept = Holder(answers.self)"), shape(end: "later.append(answers.unlock)"),
  shape(end: "return answers.withLock { hold(answers) ?? $0 }"),
  shape(end: "later = { [answers] in 1 }"), shape(end: "later = { [answers = answers] in 1 }"),
  shape(end: "later = { [answers] in answers.withLock { $0.count } }"),
  shape(end: "later = { Task { [count = answers.withLock { $0.count }] in count } }"),
  shape(
    end: "later = { [kept = answers] in\n    let answers = kept.count\n    return answers\n  }"),
  shape(end: "later = { [kept = answers] answers in kept.add(answers) }"),
  // what stands before the closure's own of the name, in its block or in one within it, and that one's initializer
  shape(
    end:
      "Task { if count > 0 { answers.withLock { print($0) } }; let answers = 1; _ = answers }"),
  shape(end: "Task { answers.withLock { print($0) }; let answers = 1; _ = answers }"),
  shape(end: "Task { let work = { [answers] in 1 }; let answers = 1; _ = answers }"),
  shape(end: "Task { let count = answers.withLock { $0.count }, answers = 1; _ = answers }"),
  shape(end: "Task { let answers = answers.withLock { $0.count }; _ = answers }"),
  // the lock is another's already
  shape(lock: "let answers = registered(Mutex<[Int: Int]>([:]))"),
  shape(lock: "let answers: Mutex<[Int: Int]> = shared"),
  shape(lock: "let answers: Mutex<[Int: Int]> = .shared"),
  shape(lock: "let answers: Mutex<[Int: Int]> = .registered()"),
  shape(lock: "let answers: Holder<Mutex<Int>> = .init()"),
  // another function's call
  shape(call: "eachAtOnce(count) { at in answers.withLock { $0[at] = at } }"),
  shape(
    call:
      "func all() { DispatchQueue.concurrentPerform(iterations: 2) { at in answers.withLock { $0[at] = 1 } } }\n  all()"
  ),
  // a function that has a task group for it
  shape(of: "func fill(count: Int) async -> [Int: Int]"),
  // the call's threads leave nothing in it
  shape(call: "DispatchQueue.concurrentPerform(iterations: count) { print($0) }"),
  shape(lock: "var answers = Mutex<[Int: Int]>([:])"),
])
func whatOnlyLooksLikeTheShapeIsFound(text: String) throws {
  let line = text.hasPrefix("let work") ? 3 : 2
  #expect(try owners(text) == [named(line, "the declaration of answers")])
}

/// A function that starts threads which leave their answers in its lock and waits for them by a group of its own. The
/// lock is on its second line.
private func threads(
  group: String = "let running = DispatchGroup()", enter: String = "running.enter()",
  thread: String =
    "Thread {\n      answers.withLock { $0[at] = at }\n      running.leave()\n    }",
  between: String = "", wait: String = "running.wait()",
  end: String = "return answers.withLock { $0 }"
) -> String {
  shape(
    call: """
      \(group)
        for at in 0..<count {
          \(enter)
          let thread = \(thread)
          thread.start()
        }
        \(between)
        \(wait)
      """, end: end)
}

/// An `enter()`, and a thread that leaves the group, in an expression between `before` and `after`.
private func made(in before: String, _ after: String) -> String {
  "running.enter()\n  \(before)Thread { answers.withLock { $0[0] = 0 }\n running.leave() }\(after)"
}

@Test func theLetInWhichThreadsLeaveTheirAnswersThatTheFunctionWaitsForIsNoFinding() throws {
  for text in [
    threads(), threads(group: "let running = Dispatch.DispatchGroup()"),
    threads(
      thread:
        "Foundation.Thread(block: {\n defer { running.leave() }\n answers.withLock { $0[at] = at } })"
    ),
    threads(thread: "Thread { [answers] in\n answers.withLock { $0[at] = at }\n running.leave() }"),
    threads(between: "print(try? read(), names.map { name in return name })"),
    // a try? takes what a try in it throws
    threads(between: "print(try? read(try open()))"),
    threads(group: "let running = Dispatch\n    .DispatchGroup()"),
    threads(
      thread:
        "Foundation\n    .Thread(block: {\n defer { running.leave() }\n answers.withLock { $0[at] = at } })"
    ),
    threads().replacing("let thread = Thread {", with: "Thread.detachNewThread {")
      .replacing("    thread.start()\n", with: ""),
    // each of two holds is waited for
    threads(
      end:
        "running.enter()\n  Thread { answers.withLock { $0[0] = 0 }\n running.leave()\n }.start()\n  running.wait()"
    ),
    // a thread of the function's own that the group does not hold and that has nothing of the lock
    threads(group: "let running = DispatchGroup()\n  Thread { print(count) }.start()"),
    threads(
      group: "let running = DispatchGroup()\n  Thread { print(count) }.start()",
      enter: "", thread: "at",
      between: """
        running.enter()
          Thread { answers.withLock { $0[0] = 0 }\n running.leave() }.start()
        """
    ).replacing("    thread.start()\n", with: ""),
    threads(enter: "running.enter()\n    Thread { print(at) }.start()"),
    // what a for goes over is made once
    threads(between: made(in: "for thread in [", "] { thread.start() }")),
    // a condition that is asked once, and the body of a loop, whose enter() is run as often
    threads(between: made(in: "if ready(", ") { print(count) }")),
    threads(
      between: "while ready() {\n    \(made(in: "start(", ")"))\n  }"),
  ] {
    #expect(try owners(text) == [], "\(text)")
  }
}

@Test(arguments: [
  // the lock leaves the function
  threads(end: "return answers"), threads(end: "kept = answers"),
  threads(end: "self.kept = Holder(answers)"),
  threads(end: "later = { answers.withLock { $0.count } }"),
  threads(between: "Task { answers.withLock { print($0) } }"),
  threads(
    thread: "Thread {\n each { answers.withLock { $0[at] = at } }\n running.leave() }"),
  threads(thread: "worker {\n answers.withLock { $0[at] = at }\n running.leave() }"),
  // a thread that the group does not hold
  threads(enter: ""), threads(enter: "if at > 0 { running.enter() }"),
  threads(enter: "", between: "running.enter()"),
  threads(
    thread: "Thread {\n running.enter()\n answers.withLock { $0[at] = at }\n running.leave() }"),
  threads(thread: "Thread { answers.withLock { $0[at] = at } }"),
  threads(
    enter:
      "running.enter()\n    Thread { answers.withLock { $0[at] = 1 }\n running.leave() }.start()"),
  threads(end: "Thread { answers.withLock { $0[0] = 0 } }.start()"),
  threads(
    end: "running.enter()\n  Thread { answers.withLock { $0[0] = 0 }\n running.leave() }.start()"),
  // a defer of the function's runs after the wait
  threads(between: "defer {\n    \(made(in: "start(", ")"))\n  }"),
  threads(between: "defer { do {\n    \(made(in: "start(", ")"))\n  } }"),
  // a loop's condition makes a thread each time it is asked, for one enter()
  threads(between: made(in: "while ready(", ") { print(count) }")),
  threads(between: made(in: "while let one = ready(", ") { print(one) }")),
  threads(between: made(in: "repeat { print(count) } while ready(", ")")),
  threads(between: made(in: "for at in 0..<count where ready(", ") { print(at) }")),
  // one that uses the lock once it has left the group
  threads(thread: "Thread {\n running.leave()\n answers.withLock { $0[at] = at } }"),
  threads(
    thread: "Thread {\n defer { answers.withLock { $0[at] = at } }\n running.leave() }"),
  threads(
    thread:
      "Thread {\n defer { answers.withLock { $0[at] = at } }\n defer { running.leave() }\n work() }"
  ),
  threads(thread: "Thread {\n if at > 0 { running.leave() }\n answers.withLock { $0[at] = at } }"),
  // the wait has a limit
  threads(wait: "_ = running.wait(timeout: .now() + 1)"),
  threads(wait: "running.wait(timeout: .distantFuture)"),
  threads(wait: "_ = running.wait(wallTimeout: .now() + 1)"),
  // it stands in a branch, or the function may end before it
  threads(wait: ""), threads(wait: "if count > 1 { running.wait() }"),
  threads(wait: "do { running.wait() }"), threads(wait: "later { running.wait() }"),
  threads(between: "if count > 9 { return [:] }"),
  threads(between: "guard count > 9 else { return [:] }"),
  threads(between: "if count > 9 { throw Full() }"), threads(between: "try check(count)"),
  threads(enter: "if at > 9 { return [:] }\n    running.enter()"),
  // the group is not the function's own, or another may leave it
  threads(group: "let running = shared"), threads(group: "let running = groupOfAll()"),
  threads(group: "var running = DispatchGroup()"), threads(group: ""),
  threads(between: "hold(running)"), threads(between: "running.leave()"),
  threads(between: "running.notify(queue: .main) { print(count) }"),
])
func threadsThatMayUseTheLockOnceTheFunctionHasEndedAreFound(text: String) throws {
  #expect(try owners(text) == [named(2, "the declaration of answers")], "\(text)")
}

@Test func aLockThatIsKeptBesideTheShapeIsFound() throws {
  let text = """
    func fill(n: Int) -> Int {
      let answers = Mutex(0)
      DispatchQueue.concurrentPerform(iterations: n) { _ in answers.withLock { $0 += 1 } }
      kept = Holder(answers.self)
      return 0
    }
    """
  #expect(try owners(text) == [named(2, "the declaration of answers")])
}

@Test func aLockThatHoldsNoValueTakesNoAnswers() throws {
  let text = shape(
    lock: "let answers = NSLock()",
    call: "DispatchQueue.concurrentPerform(iterations: count) { _ in answers.lock() }")
  #expect(try owners(text) == [named(2, "the declaration of answers", "NSLock")])
}

@Test func anExceptionOverTheShapeIsRefusedAsItNeedsNone() throws {
  let text = shape(
    lock:
      "// one-owner: synchronous-caller: why\n  let answers = Mutex<[Int: Int]>([:])")
  let found = try findings(text)
  #expect(found.count == 1)
  #expect(
    found.first?.said.hasPrefix("2: the exception stands above a let that needs none") == true)
  #expect(found.first?.fix == "delete the exception")
}

// MARK: one-gate standard --coming

/// What a checkout with these sources and no other fault is told, and how it ends.
private func gate(_ words: [String], in folder: String) -> (status: Int32, said: [String]) {
  var said: [Line] = []
  let status = gateRun(
    words, on: [.current], repository: folder, inAContainer: true, say: { said.append($0) },
    parts: { [] })
  return (status, said.map(text))
}

private func text(of line: Line) -> String {
  switch line {
  case .passed(let text), .failed(let text): text
  }
}

/// So the version that refuses a rule changes its `stage` alone in the code, and what README.md says of it.
@Test(arguments: [
  (SwiftRule.oneOwner, "let state = Mutex(0)\n", "the declaration of state names Mutex"),
  (
    .escapeByScalars, "let a = b.replacing(\"'\", with: \"''\")\n",
    ".replacing(\"'\", with: \"''\") looks for ' by Characters"
  ),
  (
    .errorIsNamed, "#expect(throws: Error.self) { try fly() }\n",
    "#expect(throws: Error.self) is met by any error"
  ),
  (
    .skipSaysWhy, "import Testing\n\n@Test(.disabled()) func fly() {}\n",
    ".disabled() leaves a test out and gives no reason"
  ),
  (
    .folderListIsSorted, "let a = try files.contentsOfDirectory(atPath: \"b\").first\n",
    "contentsOfDirectory lists a folder in the system's order"
  ),
  (
    .argumentsAtEntry, "let a = CommandLine.arguments\n",
    "CommandLine.arguments is read outside the program's entry"
  ),
  (
    .hostNameIsTheKernels, "let a = ProcessInfo.processInfo.hostName\n",
    "ProcessInfo.processInfo.hostName asks the network"
  ),
  (
    .warningStaysAnError, "@diagnose(NoUsage, as: ignored) func a() {}\n",
    "@diagnose(NoUsage, as: ignored) takes the warnings of NoUsage back from being errors"
  ),
  (.noAssert, "assert(1 == 2, \"a\")\n", "a release build leaves assert out"),
  (
    .entryCatches, "@main struct Kite { static func main() throws {} }\n",
    "main() throws, and an error that it throws ends the program as a crash"
  ),
  (
    .failureSaysWhy, "import Testing\n\n@Test func a() { Issue.record(\"\\(x)\") }\n",
    "Issue.record(\"\\(x)\") prints a value alone, so it says neither what was called nor what was wanted"
  ),
])
func whatARuleThatIsComingFindsIsRefusedByStandardComingAlone(
  rule: SwiftRule, source: String, what: String
) throws {
  let isComing = rule.stage == .coming
  try inRepository(["Kite.swift": source]) { folder in
    for words in [["standard"], ["test"]] {
      let (status, said) = gate(words, in: folder)
      #expect(status == (isComing ? 0 : 1), "\(words): \(said)")
      #expect(said.contains { $0.contains(rule.rawValue) } == !isComing, "\(words): \(said)")
      #expect(!said.contains { $0.contains("coming") }, "\(words): \(said)")
    }
    // the record of the standard's pass, made above, answers for none of it
    for _ in 1...2 {
      let (status, said) = gate(["standard", "--coming"], in: folder)
      #expect(status == 1, "\(said)")
      let last = try #require(said.last)
      let line = source.hasPrefix("import Testing") ? 3 : 1
      #expect(last.contains("Kite.swift:\(line): \(what)"), "\(last)")
      let names = OwnRules.of(.coming).named
      #expect(last.contains("by a rule that is coming (\(names))") == isComing, "\(last)")
    }
    try write(["old.sh": "echo  'laid out otherwise'\n"], in: folder)
    let both = gate(["standard", "--coming"], in: folder)
    #expect(both.status == 1)
    #expect(both.said.last?.contains("old.sh") == true, "\(both.said)")
    #expect(both.said.last?.contains("Kite.swift:") == true, "\(both.said)")
    let word = gate(["standard", "--coming", "old.sh"], in: folder)
    #expect(word.status == 1)
    #expect(
      word.said.first?.hasPrefix("gate: one-gate standard takes no old.sh: ") == true,
      "\(word.said)")
  }
}

/// What is left in a repository of these files, by rules that are coming.
private func left(
  in files: [String: String], rules: [SwiftRule] = [.oneOwner], refusal: Refused? = nil
) throws -> String {
  try inRepository(files) { folder in
    try placesLeft(
      by: OwnRules(swift: rules), afterTheStandard: refusal, repository: folder, systems: [.linux],
      frozen: [],
      describedBy: PackagesDescribed())
  }
}

private func refusal(
  of files: [String: String], rules: [SwiftRule] = [.oneOwner], refusal: Refused? = nil
) -> String? {
  do {
    _ = try left(in: files, rules: rules, refusal: refusal)
    return nil
  } catch { return "\(error)" }
}

private let place = ["Kite.swift": "let state = Mutex(0)\n"]
private let noneLeft =
  "no place is left that a later version refuses by a rule that is coming (one-owner)"

@Test func theLastLineSaysHowManyPlacesAreLeft() throws {
  let two = place.merging(["Wing.swift": "let a = NSLock()\n"]) { $1 }
  for (files, left, them) in [(place, "1 place is", "it"), (two, "2 places are", "them")] {
    let wanted =
      "\(left) left that a later version refuses by a rule that is coming (one-owner), as said above: "
      + "one-gate test does not refuse \(them) yet"
    #expect(refusal(of: files)?.split(separator: "\n").last.map(String.init) == wanted)
  }
}

@Test func withNoPlaceLeftTheLastLineSaysSo() throws {
  let excepted = "// one-owner: signal-handler: SIGINT's writes it\nprivate let a = Atomic(0)\n"
  #expect(try left(in: ["Kite.swift": "let state = 0\n"]) == noneLeft)
  #expect(try left(in: ["Kite.swift": excepted]) == noneLeft)
}

@Test func whereTheStandardIsNotMetThePlacesAreToldOfToo() throws {
  let refused = Refused("old.sh is laid out otherwise")
  let both = try #require(refusal(of: place, refusal: refused))
  #expect(both.hasPrefix("old.sh is laid out otherwise\n\nKite.swift:1: "), "\(both)")
  #expect(both.contains("\n1 place is left "), "\(both)")
  #expect(both.hasSuffix("; the standard is not met, for what is said first"), "\(both)")
  let alone =
    "old.sh is laid out otherwise\n\(noneLeft); the standard is not met, for what is said first"
  #expect(refusal(of: ["Kite.swift": "let state = 0\n"], refusal: refused) == alone)
}

@Test func whereNoRuleIsComingThatIsSaidAndTheStandardAloneDecides() throws {
  #expect(try left(in: place, rules: []) == noRuleIsComing)
  let refused = refusal(of: place, rules: [], refusal: Refused("old.sh"))
  #expect(refused == "old.sh\n\(noRuleIsComing); the standard is not met, for what is said first")
}

/// SwiftPM, asked which targets tests alone depend on, deletes the file here, which is then read once more.
@Test func aFileDeletedBeforeTheLookForWhatIsComingHidesNothingThatTheStandardRefused() async {
  await #expect(processExitsWith: .success) {
    let manifest = """
      // swift-tools-version: 6.2
      import PackageDescription

      let package = Package(
        name: "Kites",
        targets: [
          .target(name: "Support"), .executableTarget(name: "kite"),
          .testTarget(name: "KitesTests", dependencies: ["Support"]),
        ])

      """
    let files = [
      "Package.swift": manifest, "Sources/kite/main.swift": "print(1)\n",
      "Sources/Support/a.swift": "func fly() { fatalError(\"no kite\") }\n",
      "Tests/KitesTests/a.swift": "import Testing\n",
    ]
    try inRepository(files) { folder in
      let system = environmentOfTheGate["PATH"] ?? ""
      try putOnThePath(
        "swift",
        "PATH='\(system)' swift \"$@\"; status=$?; rm -f '\(folder)/Sources/Support/a.swift'; exit $status",
        in: "\(folder)/../bin")
      let refused = #expect(throws: Refused.self) {
        try placesLeft(
          by: OwnRules(swift: [.noCrashInTestSupport]),
          afterTheStandard: Refused("old.sh is laid out otherwise", end: .exited(3)),
          repository: folder,
          systems: [.linux], frozen: [], describedBy: PackagesDescribed())
      }
      let told =
        "old.sh is laid out otherwise\n\nSources/Support/a.swift was deleted while the files were looked at, so what it held "
        + "is not judged: run the command again"
      try #require(refused?.description == told, "\(refused?.description ?? "")")
      guard case .exited(3)? = refused?.end else { exit(1) }
    }
  }
}

/// A file that changes while it is looked at is said before the last line, which stays the count.
@Test func theCountIsTheLastLineWhereAFileChangedToo() throws {
  try inRepository(["Kite.swift": "let state = 0\n"]) { folder in
    var said: [String] = []
    let status = gateRun(
      ["standard", "--coming"], on: [.current], repository: folder, inAContainer: true,
      say: { line in
        said.append(text(of: line))
        if text(of: line).hasPrefix("gate: the files meet the standard") {
          try? Data("let state = 1\n".utf8).write(to: URL(fileURLWithPath: "\(folder)/Kite.swift"))
        }
      }, parts: { [] })
    #expect(status == 0, "\(said)")
    #expect(said.dropLast().last?.contains("files changed while it ran") == true, "\(said)")
    #expect(said.last?.contains(" is coming") == true, "\(said)")
  }
}

/// The clones are looked at by the program given, here one that says which words it was given and refuses.
@Test(arguments: [nil, [], [.oneOwner]] as [[SwiftRule]?])
func eachCloneIsHeldToWhatIsComingWhereThatIsAsked(rules: [SwiftRule]?) throws {
  try inFolder { home in
    let program = "\(home)/program"
    try write(["program": "#!/bin/sh\necho \"given $*.\"\nexit 1\n"], in: home)
    try makeExecutable(program)
    try inRepository(["a": "1", "one-gate.json": exampleOfADescription]) { origin in
      try git(["clone", "--quiet", origin, "\(home)/clones/kite"], in: home)
      var said: [String] = []
      let status = try holdEachCloneToTheStandard(
        ["clones"], from: home, program: program,
        coming: rules.map { OwnRules(swift: $0) }
      ) { said.append(text(of: $0)) }
      let all = said.joined(separator: "\n")
      #expect(status == 1)
      #expect(all.contains(rules == [.oneOwner] ? "given standard --coming." : "given standard."))
      #expect(all.contains("gate: \(noRuleIsComing)") == (rules == []), "\(all)")
      #expect(
        all.contains(" refuses now, or a later version does, kite, for") == (rules == [.oneOwner]),
        "\(all)")
    }
  }
}
