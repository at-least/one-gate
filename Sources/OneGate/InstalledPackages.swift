import Foundation

/// Looks at a folder of packages of the checkout at `repository`, and installs it, by `lookAndInstall`, one run at a
/// time: `one-gate standard` holds no lock of the checkout, and a run that looks while another installs takes the folder
/// for absent, or for one that is not what the lock names. A folder that `isWhole` finds so is left with no lock, so that
/// the run writes nothing in git's folder; where it does not, or cannot say, `lookAndInstall` looks anew with the lock held.
/// Why it cannot say is told where that lock cannot be taken.
/// The file is the install's own, as a run of `one-gate test` holds the checkout's already.
func installingOneAtATime(
  in repository: String, say: (Line) -> Void, isWhole: () throws -> Bool,
  lookAndInstall: () throws -> Void
) throws {
  // an error is no refusal yet, as another run may be filling the folder: `lookAndInstall` asks the same once none is, and
  // tells one that lasts
  let whyNotKnown: (any Error)?
  do {
    if try isWhole() { return }
    whyNotKnown = nil
  } catch {
    if interruptingSignal != nil { throw error }
    whyNotKnown = error
  }
  var isInItsTurn = false
  do {
    let git = try answer(git(["rev-parse", "--absolute-git-dir"]), in: repository)
    try whileHolding(
      "\(git)/one-gate-install.lock", what: "the install of packages in \(repository)", say: say
    ) {
      isInItsTurn = true
      try lookAndInstall()
    }
  } catch {
    guard let whyNotKnown, !isInItsTurn, interruptingSignal == nil else { throw error }
    throw Refused(
      "\(error)\nbefore that, whether the packages are whole could not be told: \(whyNotKnown)")
  }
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
