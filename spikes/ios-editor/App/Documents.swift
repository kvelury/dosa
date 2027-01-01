enum Documents {
    static let sample = """
    # Heading one
    Plain text with **bold**, *italic*, ~~struck~~, ==marked== and `code`.
    A [link](https://example.com) here.

    ## Lists
    - first bullet
    - second bullet
      - nested bullet
    1. numbered
    - [ ] open task
    - [x] done task

    > A quoted line
    > and another

    ---

    ```
    let answer = 42
    ```

    | Name | Owner | Due |
    |------|-------|-----|
    | Plan | Sam | Fri |

    | Workstream | What happened this week | Next step | Owner |
    |---|---|---|---|
    | Onboarding | Reduced the number of sign-up screens | Measure completion | Alex |
    """

    static func long(paragraphs: Int) -> String {
        (1...paragraphs).map { index in
            switch index % 5 {
            case 0: return "## Section \(index)"
            case 1: return "- [ ] follow up on **item \(index)** with the *team* before the review"
            case 2: return "- a bullet with `inline code` and a [link](https://example.com/\(index))"
            default: return "Paragraph \(index): we discussed the rollout, the open risks and who owns each of them, then agreed to revisit the numbers next week."
            }
        }.joined(separator: "\n") + "\n"
    }
}
