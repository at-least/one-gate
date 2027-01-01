/// Origin's address as the repository's config has it, nil where it has none: what names the repository. git remote
/// get-url gives the address git connects to, which a config's url.<base>.insteadOf changes, to a mirror's folder on
/// this machine for one: a repository on GitHub would then be taken for one that is on no GitHub, and its workflow not be
/// judged (Workflow.swift).
func configuredOrigin(of repository: String) throws -> String? {
  // each address of a remote that has several, the first being the one fetched from
  try answerWhereItPasses(git(["config", "--get-all", "remote.origin.url"]), in: repository)?
    .split(separator: "\n").first.map(String.init)
}

/// The `owner/name` of origin where it is on GitHub, nil where it is not or there is none: by its address as configured,
/// or by the one git connects to, as a config may also shorten GitHub's address to a word of its own (gh:owner/name).
func originOnGitHub(of repository: String) throws -> String? {
  try configuredOrigin(of: repository).flatMap { try gitHubName(ofAddress: $0, in: repository) }
}

/// The `owner/name` of an address on GitHub, nil for one elsewhere: by the address as it stands, or by the one git makes
/// of it in `repository`, whose config or the user's may shorten it.
private func gitHubName(ofAddress address: String, in repository: String) throws -> String? {
  if let name = gitHubName(ofOrigin: address) { return name }
  // it connects to nothing
  return try answerWhereItPasses(git(["ls-remote", "--get-url", address]), in: repository)
    .flatMap(gitHubName(ofOrigin:))
}

/// Whether a clone's origin is the repository at `address`: on GitHub by its owner and name, whose letters' case GitHub
/// does not tell apart, in whichever form each address is written; elsewhere by the address as it stands.
func isClone(_ clone: String, ofRepositoryAt address: String) throws -> Bool {
  guard let origin = try configuredOrigin(of: clone) else { return false }
  let names = (
    try gitHubName(ofAddress: origin, in: clone), try gitHubName(ofAddress: address, in: clone)
  )
  switch names {
  case (let one?, let other?): return one.lowercased() == other.lowercased()
  case (nil, nil): return origin == address
  case (_?, nil), (nil, _?): return false
  }
}

/// The name by which the findings of the repository at `address` are filed: the last part of it, with no .git; nil where that is no
/// name.
func nameOfARepository(at address: String) -> String? {
  var address = Substring(address)
  while address.hasSuffix("/") { address = address.dropLast() }
  var last = String(address.split(whereSeparator: { "/:".contains($0) }).last ?? "")
  if last.hasSuffix(".git") { last = String(last.dropLast(4)) }
  return isAName(last) ? last : nil
}

/// The name a repository's reviews and findings are filed by: the last part of its origin's address, with no .git, so
/// that a worktree or a clone in any folder is filed with the repository.
func reviewedName(of root: String) throws -> String {
  guard let origin = try configuredOrigin(of: root) else {
    throw Refused(
      "\(root) has no origin, whose name its reviews and findings are filed by: git remote add origin <address>"
    )
  }
  guard let name = nameOfARepository(at: origin) else {
    throw Refused(
      "\(root)'s origin \(origin) ends in no repository's name, which is letters, digits, ., _ and -, not first a dot, "
        + "as its reviews and findings are filed by it: set the origin's address with git remote set-url origin "
        + "<address>")
  }
  return name
}
