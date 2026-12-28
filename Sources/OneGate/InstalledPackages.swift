import Foundation

/// Looks at a folder of packages of the checkout at `repository`, and installs it, by `lookAndInstall`, one run at a
/// time: `one-gate standard` holds no lock of the checkout, and a run that looks while another installs takes the folder
/// for absent, or for one that is not what the lock names. A folder that `isWhole` finds so is left with no lock, so that
/// the run writes nothing in git's folder; where it does not, or cannot say, `lookAndInstall` looks anew with the lock held.
/// The file is the install's own, as a run of `one-gate test` holds the checkout's already.
func installingOneAtATime(
  in repository: String, say: (Line) -> Void, isWhole: () throws -> Bool,
  lookAndInstall: () throws -> Void
) throws {
  // why it cannot say is said by `lookAndInstall`, which asks the same of a folder that no run is filling then
  if (try? isWhole()) == true { return }
  let git = try answer(git(["rev-parse", "--absolute-git-dir"]), in: repository)
  try whileHolding(
    "\(git)/one-gate-install.lock", what: "the install of packages in \(repository)", say: say,
    lookAndInstall)
}

/// Runs `install`, which makes `folder`, where there was none. One that does not end whole leaves it half made, and the
/// next run would take that for the writer's own: it is deleted, and said as `named`.
func installingWhole(
  _ folder: String, named: String, say: (Line) -> Void, _ install: () throws -> Void
) throws {
  do { try install() } catch let failed {
    guard FileManager.default.fileExists(atPath: folder) else { throw failed }
    let unfinished = "\(named), whose install did not finish"
    do { try FileManager.default.removeItem(atPath: folder) } catch {
      tellOfTheEnd(left: "\(unfinished): \(error)")
      throw Refused("\(failed)\n\(unfinished), cannot be deleted: delete it: \(error)")
    }
    tellOfTheEnd(deleted: unfinished)
    if interruptingSignal == nil { say(.passed("gate: deleted \(unfinished)")) }
    throw failed
  }
}
