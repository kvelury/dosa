import Foundation

/// The "Note type" guidance substituted into the notes prompt's
/// `{{template_context}}` placeholder (the name predates this type and is kept
/// because customized prompts reference it): the general meeting sections plus
/// the objectivity rule, so the notes stay a factual record.
enum NotePromptContext {
    static var context: String {
        defaultContext + "\n\n" + objectivityRule
    }

    static let defaultContext = """
    This is a general meeting note. Use these sections: "## Summary" (2-3 sentences max), \
    "## Key Points", "## Decisions", and "## Action Items" (as a checkbox list).
    """

    /// Appended by `context`. Kept in code rather than anywhere editable, so a
    /// customized prompt can't turn a record of what was said into a verdict on it.
    static let objectivityRule = """
    Whatever those sections are called, the notes are a factual record, not an evaluation. Do not \
    rate, score, grade, or conclude anything of your own, and do not comment on how the conversation \
    went or on how anyone performed. A section that asks for an assessment — strengths, concerns, \
    signals, a recommendation — may only carry assessments a participant actually made out loud or \
    that the user wrote in their manual notes, attributed to whoever made them. If there are none, \
    omit that section rather than supplying your own.
    """
}
