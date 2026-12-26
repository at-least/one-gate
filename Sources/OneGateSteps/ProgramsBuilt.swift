import Foundation

/// A build for tests, and what tells which Xcode made it.
struct BuildForTests {
  let derivedData: String
  /// Of the step, whose DEVELOPER_DIR may name an Xcode.
  let environment: ProgramEnvironment
  let secondsForAnAnswer: Int

  /// The UUIDs of what the Xcode in use holds for the tests of each platform, its XCTRunner, XCTest and Testing among them,
  /// and of the libraries of its toolchains, as the runtimes of the sanitizers and what older systems lack of Swift. It
  /// copies such into apps and test bundles, the first under the name of the target, so one UUID stands in each
  /// repository's build.
  func identifiersOfXcodesOwn() throws -> Set<String> {
    let words = ["xcode-select", "-p"]
    let xcode = try askingTheMachine {
      try answer(words, environment: environment, stoppingAfter: .seconds(secondsForAnAnswer))
    }
    .trimmingCharacters(in: .newlines)
    func foldersIn(_ folder: String, _ below: String) throws -> [String] {
      try names(inFolder: "\(xcode)/\(folder)")
        .map { "\(xcode)/\(folder)/\($0)/\(below)" }
    }
    let folders =
      try foldersIn("Platforms", "Developer/Library") + foldersIn("Platforms", "Developer/usr/lib")
      + foldersIn("Toolchains", "usr/lib")
    var ids: Set<String> = []
    for file in folders.flatMap(filesIn) {
      ids.formUnion(try identifiers(ofTheProgram: file)?.ids ?? [])
    }
    return ids
  }
}

/// The whole path of each file below `folder`, no folder and no link among them, and none where it is not there.
private func filesIn(_ folder: String) -> [String] {
  let files = FileManager.default.enumerator(atPath: folder)
  var paths: [String] = []
  while let path = files?.nextObject() as? String {
    if files?.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
      paths.append("\(folder)/\(path)")
    }
  }
  return paths
}

/// The programs, libraries and bundles that a build for tests left, but for Xcode's own, by which a report of a crash is
/// told to be of it: a process may crash in any of them, and one of this build may hold no test bundle, as a tool of its
/// own. Making one reads each file that Xcode holds for tests, so a step makes one, and only where a report is there to
/// be told.
struct ProgramsBuilt {
  /// The UUID of each, for each processor it was built for, in small letters, as a report names what a process had loaded.
  private var ids: Set<String> = []
  /// Those of the programs of the test bundles among them.
  private var idsOfTheTests: Set<String> = []
  /// The names of those of which not every processor's UUID is known: a crash in one is told by the name alone.
  private var namesOfThoseWithNone: Set<String> = []
  /// The names of all.
  private(set) var names: Set<String> = []
  /// The UUIDs of what the Xcode in use copies into a build.
  private let xcodesOwn: Set<String>

  /// Of `build`. It throws where a test bundle has no program or its program no UUID, as nothing tells then whether a crash
  /// was of it, and where one cannot be read or nothing tells which are Xcode's.
  init(of build: BuildForTests) throws {
    let products = "\(build.derivedData)/Build/Products"
    let files = FileManager.default
    let paths = files.enumerator(atPath: products)?.compactMap { $0 as? String } ?? []
    let bundles = paths.filter { $0.hasSuffix(".xctest") }
    if bundles.isEmpty { throw Refused("\(products) holds no test bundle, \(Self.isTold)") }
    do { xcodesOwn = try build.identifiersOfXcodesOwn() } catch {
      try refuseIfInterrupted()
      throw Refused(
        "which of the programs in \(products) Xcode copied there is not known: \(error)")
    }
    for file in filesIn(products) {
      guard let program = try identifiers(ofTheProgram: file),
        xcodesOwn.isDisjoint(with: program.ids)
      else { continue }
      let name = (file as NSString).lastPathComponent
      names.insert(name)
      ids.formUnion(program.ids)
      if program.lacksOne { namesOfThoseWithNone.insert(name) }
    }
    for bundle in bundles {
      guard let program = Bundle(path: "\(products)/\(bundle)")?.executablePath else {
        throw Refused("\(products)/\(bundle) holds no program, \(Self.isTold)")
      }
      guard let read = try identifiers(ofTheProgram: program), !read.lacksOne else {
        throw Refused(
          "\(program) names no UUID, or none for one of the processors it is for, \(Self.isTold)")
      }
      idsOfTheTests.formUnion(read.ids)
    }
  }

  private static let isTold = "by which a report is told to be of these tests or not"

  /// Whether a process that had `image` loaded ran something of this build.
  func hold(_ image: CrashReport.Image) -> Bool {
    if let id = image.uuid?.lowercased(), ids.contains(id) { return true }
    return image.name.map(namesOfThoseWithNone.contains) ?? false
  }

  /// Whether `image` is Xcode's, whatever folder it stands in.
  func isXcodes(_ image: CrashReport.Image) -> Bool {
    image.uuid.map { xcodesOwn.contains($0.lowercased()) } ?? false
  }

  /// Whether `image` is the program of a test bundle, and so whether the process that had it loaded held tests.
  func isOfTheTests(_ image: CrashReport.Image) -> Bool {
    image.uuid.map { idsOfTheTests.contains($0.lowercased()) } ?? false
  }
}

/// How much of a program its load commands may take, by far more than any has: past it they are not read.
private let bytesOfLoadCommandsRead = 1 << 20

/// The UUIDs a linker gave a program, library or bundle.
struct IdentifiersOfAProgram: Equatable {
  /// One for each processor it is for, in small letters.
  var ids: [String] = []
  /// Whether it has none for some processor, or that cannot be read, as of a file cut short.
  var lacksOne = false
}

/// The UUIDs of the program, library or bundle in `file`; nil for any other file, an object file among them, which no
/// process loads.
///
/// They are read as <mach-o/loader.h> and <mach-o/fat.h> have them, and not asked of dwarfdump, so that no answer is
/// waited for, and each file is told apart from one that it says nothing of.
func identifiers(ofTheProgram file: String) throws -> IdentifiersOfAProgram? {
  let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: file))
  defer { try? handle.close() }
  func bytes(_ count: Int, at offset: UInt64) throws -> [UInt8]? {
    try handle.seek(toOffset: offset)
    let read = try handle.read(upToCount: count) ?? Data()
    return read.count == count ? [UInt8](read) : nil
  }
  func number(_ bytes: some Collection<UInt8>) -> UInt64 {
    bytes.reduce(0) { $0 << 8 | UInt64($1) }
  }
  /// The program for one processor that begins at `start`, its UUID nil where it has none or is cut short; nil of what is
  /// no program.
  func identifier(at start: UInt64) throws -> (isLoaded: Bool, id: String?)? {
    guard let magic = try bytes(4, at: start) else { return (true, nil) }
    guard [0xfeed_facf, 0xfeed_face].contains(number(magic.reversed())) else { return nil }
    guard let header = try bytes(28, at: start) else { return (true, nil) }
    func field(_ index: Int) -> UInt64 { number(header[index * 4..<index * 4 + 4].reversed()) }
    let sizeOfHeader: UInt64 = field(0) == 0xfeed_facf ? 32 : 28
    // a program, a dynamic library and a bundle
    guard [2, 6, 8].contains(field(3)) else { return (false, nil) }
    let size = Int(field(5))
    guard size <= bytesOfLoadCommandsRead, let commands = try bytes(size, at: start + sizeOfHeader)
    else { return (true, nil) }
    var at = 0
    while at + 8 <= commands.count {
      let kind = number(commands[at..<at + 4].reversed())
      let length = Int(number(commands[at + 4..<at + 8].reversed()))
      guard length >= 8, at + length <= commands.count else { break }
      if kind == 0x1b, length >= 24 {
        let hex = commands[at + 8..<at + 24].map { byte in
          String(byte >> 4, radix: 16) + String(byte & 15, radix: 16)
        }
        let parts = [0..<4, 4..<6, 6..<8, 8..<10, 10..<16]
        return (true, parts.map { hex[$0].joined() }.joined(separator: "-"))
      }
      at += length
    }
    return (true, nil)
  }
  // a file that holds less is no program, and what a table names is one, though it be cut short before it
  guard try bytes(4, at: 0) != nil else { return nil }
  var starts: [UInt64] = [0]
  if let head = try bytes(8, at: 0) {
    let magic = number(head[0..<4])
    if magic == 0xcafe_babe || magic == 0xcafe_babf {
      let count = Int(number(head[4..<8]))
      // a Java class begins alike, with its version there, which is 45 at the least
      guard count < 45 else { return nil }
      // of each, the bytes of its entry, and of the offset it has there after two numbers of the processor
      let (size, width) = magic == 0xcafe_babe ? (20, 4) : (32, 8)
      guard let table = try bytes(count * size, at: 8) else {
        return IdentifiersOfAProgram(lacksOne: true)
      }
      starts = (0..<count).map { number(table[($0 * size + 8)..<($0 * size + 8 + width)]) }
    }
  }
  let found = try starts.compactMap(identifier(at:)).filter(\.isLoaded)
  if found.isEmpty { return nil }
  return IdentifiersOfAProgram(
    ids: found.compactMap(\.id), lacksOne: found.contains { $0.id == nil })
}
