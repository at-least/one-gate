import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  /// An error of the system that no refusal was made for is told as one, with where the run was, and not raw: by the review that
  /// is made by hand, by the one that another machine asks for, and by the timer's.
  @Test func anErrorOfTheSystemInAReviewIsToldWithWhereTheRunWas() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let tip = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      // a file where the folder of the answers is to be made
      let reviews = "\(reviewed.home)/.cache/one-gate/reviews"
      try? FileManager.default.removeItem(atPath: reviews)
      try write([".cache/one-gate/reviews": ""], in: reviewed.home)
      for ran in [
        try reviewed.review("range"),
        try reviewed.review("one", "--reviewer", "fake", "range", "\(start)..\(tip)"),
        try reviewed.waiting(),
      ] {
        #expect(
          ran.text.contains(
            "the system gave an error OneGate has no refusal for, so it knows no fix"),
          "\(ran.text)")
      }
    }
  }
#endif
