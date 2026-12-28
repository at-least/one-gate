#if os(Linux)
  import Foundation
  import Testing

  /// The machine's file gives a second reviewer, `other`, before `fake`, which is given the variable `OTHER_KEY`
  /// from the command's `KEY_OF_OTHER` and runs `script`; one that a call before gave is replaced.
  /// `copied`, where given, is what its home gets in place of what `fake`'s gets.
  func withASecondReviewer(_ script: String, copied: [String]? = nil, in home: String) throws {
    let file = URL(fileURLWithPath: "\(home)/.config/one-gate/review.json")
    let read = try JSONSerialization.jsonObject(with: try Data(contentsOf: file))
    var object = try #require(read as? [String: Any])
    let reviewers = try #require(object["reviewers"] as? [[String: Any]])
    let fake = try #require(reviewers.last)
    var other = fake
    other["name"] = "other"
    other["program"] = "\(home)/other.sh"
    other["environment"] = ["OTHER_KEY": "KEY_OF_OTHER"]
    if let copied { other["copied"] = copied }
    object["reviewers"] = [other, fake]
    try JSONSerialization.data(withJSONObject: object).write(to: file)
    try write(["other.sh": "#!/bin/sh\n\(script)\n"], in: home)
    try makeExecutable("\(home)/other.sh")
  }
#endif
