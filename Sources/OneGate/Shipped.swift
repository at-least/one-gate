import Foundation

/// How many trees' shipped files a clone keeps on each system: the newest, by when they were kept. Older ones come back
/// by a run of `one-gate test --all` of their tree, once its record is deleted.
let shippedTreesKept = 3

/// The folder of the files the runs of all of the tree shipped on this system.
func shippedPlace(in folder: String, tree: String) -> String {
  "\(folder)/\(tree)-\(GateSystem.current.rawValue)"
}

private let manifestName = "manifest"
private let filesName = "files"

/// What a run's files were: a commit's, by its hash, or `noCommit`, files no commit held.
let noCommit = "none"

/// `gate-shipped/<tree>-<system>/manifest`: the worktree whose run kept them last, the commit whose files that run built
/// them from (`noCommit` where none held them), the entry of each run of all whose files are kept there, as its record
/// has it, then a line for each file, its sha256, two spaces and its path, as `sha256sum` prints them.
struct ShippedManifest: Equatable {
  var worktree: String
  var builtFrom: String
  var entries: [String]
  var files: [ShippedFile]

  init(worktree: String, builtFrom: String, entries: [String], files: [ShippedFile]) {
    self.worktree = worktree
    self.builtFrom = builtFrom
    self.entries = entries
    self.files = files
  }

  init(parsing text: String, of file: String) throws(Refused) {
    (worktree, builtFrom) = ("", "")
    entries = []
    files = []
    let fix =
      "delete \(folderHolding(file)) and the record of its tree, then run one-gate test --all"
    for line in text.split(separator: "\n").map(String.init) {
      if line.hasPrefix("entry ") {
        entries.append(String(line.dropFirst("entry ".count)))
        continue
      }
      if line.hasPrefix("worktree ") {
        worktree = String(line.dropFirst("worktree ".count))
        continue
      }
      if line.hasPrefix("commit ") {
        builtFrom = String(line.dropFirst("commit ".count))
        continue
      }
      let hash = line.prefix(64)
      let rest = line.dropFirst(64)
      guard hash.count == 64, hash.allSatisfy(\.isHexDigit), rest.hasPrefix("  "), rest.count > 2
      else {
        throw Refused(
          "\(file) has the line \(line), which is none of worktree <folder>, commit <commit>, entry <entry> and "
            + "<sha256>  <path>: \(fix)"
        )
      }
      files.append(ShippedFile(path: String(rest.dropFirst(2)), sha256: String(hash)))
    }
    let lacking = [
      ("worktree", worktree.isEmpty), ("commit", builtFrom.isEmpty), ("entry", entries.isEmpty),
      ("file", files.isEmpty),
    ].filter(\.1).map(\.0)
    guard lacking.isEmpty else {
      throw Refused("\(file) names no \(lacking.joined(separator: " and no ")): \(fix)")
    }
  }

  var text: String {
    (["worktree \(worktree)", "commit \(builtFrom)"] + entries.map { "entry \($0)" }
      + files.map { "\($0.sha256)  \($0.path)" }).joined(separator: "\n") + "\n"
  }
}

/// Does `work` with the kept files of the clone of `worktree` for one run at a time, as the clone's worktrees share them:
/// what is read, moved there or deleted in one turn is what was looked at in it.
private func inATurnOfTheShipped<Made>(
  of worktree: String, say: (Line) -> Void, _ work: () throws -> Made
) throws -> Made {
  let shared = try answer(
    git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: worktree)
  return try whileHolding(
    "\(shared)/one-gate-shipped.lock", what: "the shipped files kept in \(shared)", say: say, work)
}

/// `keptInATurn`, in a turn: a move after another's would fail, or replace the other's files with a manifest made before
/// those came.
private func store(
  _ files: [(file: ShippedFile, from: String)], entry: String, at place: String,
  of worktree: String,
  builtFrom commit: String, say: (Line) -> Void
) throws -> ShippedManifest {
  try inATurnOfTheShipped(of: worktree, say: say) {
    try keptInATurn(files, entry: entry, at: place, of: worktree, builtFrom: commit)
  }
}

/// Puts the files into `place`, after the files kept there before from the same commit's files whose paths they do not
/// have, which stay with the entries of their runs: a run of some parts adds to what a run of others kept for the same
/// commit, and replaces what any run kept for another commit of the tree. Each file is copied
/// and its copy's sha256 checked against the one it had when its step passed, before the folder is put in place whole.
private func keptInATurn(
  _ files: [(file: ShippedFile, from: String)], entry: String, at place: String,
  of worktree: String,
  builtFrom commit: String
) throws -> ShippedManifest {
  let manifestFile = "\(place)/\(manifestName)"
  let before =
    FileManager.default.fileExists(atPath: manifestFile)
    ? try ShippedManifest(
      parsing: try textOfAll(ofFile: manifestFile), of: manifestFile)
    : nil
  let new = Set(files.map(\.file.path))
  let staying = (before?.builtFrom == commit ? before?.files ?? [] : []).filter {
    !new.contains($0.path)
  }
  .map { (file: $0, from: "\(place)/\(filesName)/\($0.path)") }
  // named for its maker, so that the folder a killed run left is known and deleted
  let making = "\(place)\(makingInfix)\(try MakerOfAThing.thisProcess().text)"
  if FileManager.default.fileExists(atPath: making) {
    try FileManager.default.removeItem(atPath: making)
  }
  do {
    return try fill(making, moveTo: place)
  } catch {
    // a copy refused or ended by a signal leaves no half-made folder, which no later run would delete
    try? FileManager.default.removeItem(atPath: making)
    throw error
  }
  func fill(_ making: String, moveTo place: String) throws -> ShippedManifest {
    for (file, from) in staying + files {
      let into = "\(making)/\(filesName)/\(file.path)"
      try FileManager.default.createDirectory(
        atPath: folderHolding(into), withIntermediateDirectories: true)
      // with its mode, and a link's file rather than the link
      try passing(["cp", "-pL", from, into], fix: "\(from) cannot be copied into \(into)")
      guard try sha256(of: into) == file.sha256 else {
        throw Refused(
          "\(from) is not the file that passed, as its sha256 differs from the one it had when the step that ships it "
            + "passed: a later step wrote it, so let no step after that one write it")
      }
    }
    let entries =
      (staying.isEmpty ? [] : (before?.entries ?? []).filter { $0 != entry }) + [entry]
    let manifest = ShippedManifest(
      worktree: worktree, builtFrom: commit, entries: entries,
      files: staying.map(\.file) + files.map(\.file))
    try manifest.text.write(
      toFile: "\(making)/\(manifestName)", atomically: true, encoding: .utf8)
    if FileManager.default.fileExists(atPath: place) {
      try FileManager.default.removeItem(atPath: place)
    }
    try FileManager.default.moveItem(atPath: making, toPath: place)
    return manifest
  }
}

/// What a tree's folder is named with, then the making process's id, while its files are copied.
private let makingInfix = ".making-"

/// Keeps the files a run of all shipped, before its pass is recorded: a keep that fails leaves no record, so the run
/// runs again. They are the tree's, whichever commit has it.
func keepShipped(
  _ shipped: [ShippedFiles], of repository: Repository, tree: String, entry: String,
  say: (Line) -> Void
) throws {
  let folder = try repository.shippedFolder()
  let place = shippedPlace(in: folder, tree: tree)
  let manifest = try store(
    shipped.flatMap(\.files).map { ($0, from: "\(repository.root)/\($0.path)") }, entry: entry,
    at: place, of: repository.root, builtFrom: try repository.commitOfTheFiles() ?? noCommit,
    say: say)
  say(
    .passed(
      "gate: kept \(shipped.flatMap(\.files).map(\.path).joined(separator: " ")) for the tree \(tree) in \(place)"
        + (manifest.entries.count > 1 ? ", beside what the runs of other parts kept for it" : "")
        + ": one-gate shipped <folder> gives them to a deploy of a commit of that tree"))
  try forgetOlderShipped(in: folder, of: repository, say: say)
}

/// A run in a container kept its files in the container's copy of the clone: they are this clone's before its pass is.
func takeShipped(
  from copy: Repository, into repository: Repository, tree: String, entry: String,
  say: (Line) -> Void
) throws {
  let from = shippedPlace(in: try copy.shippedFolder(), tree: tree)
  let manifestFile = "\(from)/\(manifestName)"
  guard FileManager.default.fileExists(atPath: manifestFile) else { return }
  let kept = try ShippedManifest(
    parsing: try textOfAll(ofFile: manifestFile), of: manifestFile)
  let folder = try repository.shippedFolder()
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  let place = shippedPlace(in: folder, tree: tree)
  _ = try store(
    kept.files.map { ($0, from: "\(from)/\(filesName)/\($0.path)") }, entry: entry, at: place,
    of: repository.root, builtFrom: kept.builtFrom, say: say)
  say(
    .passed(
      "gate: \(kept.files.map(\.path).joined(separator: " ")), shipped by the run in the container, are kept in "
        + "\(place)"))
  try forgetOlderShipped(in: folder, of: repository, say: say)
}

/// The commit a manifest names, as a line says it.
private func builtFrom(_ commit: String) -> String {
  commit == noCommit ? "files no commit held" : "commit \(commit.prefix(12))"
}

/// Why a tree whose pass is recorded runs again: its run kept what it shipped from another commit's files than the
/// files' now (a reword, a rebase to the same tree, a commit of files no commit held), and what ships may name the commit
/// it was built from. nil where nothing is kept for the tree, or it is from these files' commit. The answer is of the turn
/// it was read in: another run may keep the tree anew right after it, and `one-gate shipped` refuses another commit's files.
func shippedFromAnotherCommit(
  in repository: Repository, tree: String, say: (Line) -> Void
) throws -> String? {
  let folder = try repository.shippedFolder()
  // most repositories ship nothing, and a turn makes a file in git's folder: the first keep of a clone makes the folder
  guard FileManager.default.fileExists(atPath: folder) else { return nil }
  let manifestFile = "\(shippedPlace(in: folder, tree: tree))/\(manifestName)"
  // a run that keeps the tree anew removes the place before it moves its own there
  let read = try inATurnOfTheShipped(of: repository.root, say: say) {
    FileManager.default.fileExists(atPath: manifestFile)
      ? try ShippedManifest(parsing: try textOfAll(ofFile: manifestFile), of: manifestFile) : nil
  }
  guard let kept = read else { return nil }
  let now = try repository.commitOfTheFiles() ?? noCommit
  guard kept.builtFrom != now else { return nil }
  let files =
    now == noCommit ? "no commit holds the files" : "the files are commit \(now.prefix(12))'s"
  return
    "what its run shipped was built from \(builtFrom(kept.builtFrom)), and \(files), so it runs again to build "
    + "them from \(now == noCommit ? "them" : "it")"
}

/// Deletes all but the newest `shippedTreesKept` trees' kept files of this system that each worktree kept, saying each,
/// so that the runs of one worktree do not delete what another's deploy is to take; and every tree a worktree that is
/// gone kept. A folder another worktree is still making is left, as it is not yet a tree's.
private func forgetOlderShipped(
  in folder: String, of repository: Repository, say: (Line) -> Void
) throws {
  // one turn for the look and the deletions: a tree that another worktree keeps anew between them would be deleted
  try inATurnOfTheShipped(of: repository.root, say: say) {
    try forgetInATurn(in: folder, of: repository, say: say)
  }
}

private func forgetInATurn(
  in folder: String, of repository: Repository, say: (Line) -> Void
) throws {
  let suffix = "-\(GateSystem.current.rawValue)"
  let all = try names(inFolder: folder)
  // one whose gate was killed (SIGKILL, the memory's bound) while it copied, as its process runs no more
  for name in all.sorted() {
    guard let at = name.range(of: "\(suffix)\(makingInfix)"),
      isLeft("\(folder)/\(name)", by: name[at.upperBound...], say: say)
    else { continue }
    do {
      try FileManager.default.removeItem(atPath: "\(folder)/\(name)")
      say(.passed("gate: deleted \(folder)/\(name), half made by a gate that was killed"))
    } catch {
      say(
        .failed(
          "gate: \(folder)/\(name) is not deleted: \(error): delete it, "
            + typedInAShell(["rm", "-r", "\(folder)/\(name)"])))
    }
  }
  let kept =
    all
    .filter { $0.hasSuffix(suffix) }
    .compactMap { name -> (name: String, at: Date, worktree: String)? in
      let manifest = "\(folder)/\(name)/\(manifestName)"
      do throws(NotRead) {
        let at = try attributesIfThere(at: manifest)?[.modificationDate] as? Date
        // whose files they are is not known where no manifest says it: those go together, one with no manifest as the oldest,
        // as it is no tree's kept files
        return (
          name, at ?? .distantPast,
          try textIfThere(ofFile: manifest).flatMap { worktree(in: $0, of: manifest) } ?? ""
        )
      } catch {
        say(
          .failed(
            "gate: \(folder)/\(name) stays, whatever its age, as whose files it holds is not known: \(error)"
          ))
        return nil
      }
    }
    .sorted { $0.at > $1.at }
  let older = Dictionary(grouping: kept, by: \.worktree).flatMap { worktree, trees in
    let gone = !worktree.isEmpty && !FileManager.default.fileExists(atPath: worktree)
    return trees.dropFirst(gone ? 0 : shippedTreesKept).map {
      (
        name: $0.name,
        why: gone
          ? "kept by the worktree \(worktree), which is gone"
          : "older than the newest "
            + "\(shippedTreesKept) trees' "
            + (worktree.isEmpty
              ? "whose manifests do not say who kept them" : "that \(worktree) kept")
      )
    }
  }
  // before the deletions: after a signal git is not started, which would be told as a deletion that failed
  let records = try repository.recordFolder()
  for (name, why) in older.sorted(by: { $0.name < $1.name }) {
    let tree = String(name.dropLast(suffix.count))
    do {
      try FileManager.default.removeItem(atPath: "\(folder)/\(name)")
      say(
        .passed(
          "gate: deleted \(folder)/\(name), the shipped files of the tree \(tree), \(why): to deploy that tree, delete "
            + "\(records)/\(tree) and run one-gate test --all on a commit of it")
      )
    } catch {
      say(
        .failed(
          "gate: \(folder)/\(name) is not deleted: \(error): delete it, "
            + typedInAShell(["rm", "-r", "\(folder)/\(name)"])))
    }
  }
}

/// Which worktree a manifest names, nil where it is of no form that a OneGate reads.
private func worktree(in text: String, of manifest: String) -> String? {
  do { return try ShippedManifest(parsing: text, of: manifest).worktree } catch { return nil }
}

/// `one-gate shipped <folder>`: the files the runs of all kept for the tree of HEAD's commit on this system, copied into
/// the folder, then the copies' hashes checked, for a deploy that builds nothing again. Refused where the checkout's
/// files are not HEAD's, where no run of all passed for its tree here, and where the ones that passed kept none. Each
/// file given is said on a line of its own, its whole path and nothing else, then what the runs left to the other
/// system; they are answered too.
@discardableResult
package func giveShipped(
  into target: String, repository folder: String, say: (Line) -> Void = say
) throws -> [String] {
  let repository = try Repository(holding: folder)
  let (tree, untrusted) = try repository.writeTree()
  if let untrusted {
    throw Refused(
      "the checkout's files are no tree git can be trusted with, as \(untrusted), and what ships is a commit's tree"
    )
  }
  guard let commit = try repository.commit("HEAD") else {
    throw Refused(
      "the clone has no commit at HEAD, and what ships is a commit's: commit the files, then run one-gate test --all"
    )
  }
  guard try tree == repository.tree(of: commit) else {
    throw Refused(
      "the checkout's files are not HEAD's commit's (git status --porcelain lists them), and what ships is a "
        + "commit's: commit them or put them away, then run one-gate test --all")
  }
  let place = shippedPlace(in: try repository.shippedFolder(), tree: tree)
  let record = try repository.recordFile(of: tree)
  // read and copied in one turn: a run that keeps the tree anew removes the place before it moves its own there
  let (manifest, passes) = try inATurnOfTheShipped(of: repository.root, say: say) {
    try copyShipped(from: place, into: target, tree: tree, of: commit, record: record)
  }
  let given = manifest.files.map { "\(target)/\($0.path)" }
  for file in given { say(.passed(file)) }
  let left = passes.compactMap { pass -> String? in
    let parts = leftToTheOther(in: pass)
    let system = pass.components(separatedBy: leftMark).dropFirst().first?.components(
      separatedBy: ": "
    ).first
    guard !parts.isEmpty, let system else { return nil }
    return "\(parts.joined(separator: " ")) to \(system)"
  }
  say(
    .passed(
      "gate: \(manifest.files.map(\.path).joined(separator: " ")) of the tree \(tree) of \(commit.prefix(12)), built "
        + "and tested by the run of one-gate test --all that passed here (\(manifest.entries.joined(separator: "; "))), "
        + "are in \(target)"
        + (left.isEmpty
          ? ""
          : "; the run left \(left.joined(separator: ", ")), which did not pass here: one-gate passed tells whether it "
            + "passed there")))
  return given
}

/// `giveShipped`'s reading and copying: what the manifest of `place` names is copied into `target` and the copies are
/// checked. It answers the manifest and the passes its entries' runs recorded.
private func copyShipped(
  from place: String, into target: String, tree: String, of commit: String, record: String
) throws -> (ShippedManifest, passes: [String]) {
  let manifestFile = "\(place)/\(manifestName)"
  guard FileManager.default.fileExists(atPath: manifestFile) else {
    throw Refused(
      try !runsOfAll(in: record, on: try toolchain()).isEmpty
        ? "the tree \(tree) of \(commit.prefix(12)) has a pass recorded here (\(record)), and no shipped file is "
          + "kept for it on \(GateSystem.current.rawValue) (\(place)): its run shipped none, or its files were "
          + "deleted as older; delete \(record), then run one-gate test --all"
        : "no run of one-gate test --all passed on this machine for the tree \(tree) of \(commit.prefix(12)), so "
          + "nothing it ships is kept: run one-gate test --all")
  }
  let manifest = try ShippedManifest(
    parsing: try textOfAll(ofFile: manifestFile), of: manifestFile)
  guard manifest.builtFrom == commit else {
    throw Refused(
      "the files kept for the tree \(tree) (\(place)) were built from \(builtFrom(manifest.builtFrom)), and HEAD is "
        + "\(commit.prefix(12)), of the same tree: what ships may name the commit it was built from, so run one-gate test "
        + "--all, which builds them again from \(commit.prefix(12))")
  }
  var passes: [String] = []
  for entry in manifest.entries {
    guard let pass = try passRecorded(in: record, for: entry) else {
      throw Refused(
        "\(place) holds files shipped by the run \(entry), and \(record) records no pass of it: delete \(place), "
          + "then run one-gate test --all")
    }
    passes.append(pass)
  }
  for file in manifest.files {
    let into = "\(target)/\(file.path)"
    if FileManager.default.fileExists(atPath: into) {
      if isFolder(into) {
        throw Refused(
          "\(into) is a folder, where one-gate shipped puts the file \(file.path): give it a folder that holds none"
        )
      }
      try FileManager.default.removeItem(atPath: into)
    }
    try FileManager.default.createDirectory(
      atPath: folderHolding(into), withIntermediateDirectories: true)
    try passing(
      ["cp", "-p", "\(place)/\(filesName)/\(file.path)", into], fix: "\(into) cannot be written")
  }
  // the copies, as what the deploy takes
  for file in manifest.files where try sha256(of: "\(target)/\(file.path)") != file.sha256 {
    throw Refused(
      "\(target)/\(file.path) is not the file its run kept, as its sha256 differs from \(manifestFile)'s: delete "
        + "\(place) and \(record), then run one-gate test --all")
  }
  return (manifest, passes)
}
