// What screenshots can't settle on their own: whether hidden markers really take
// no room in the layout, whether TextKit 2 stays on, and what a keystroke costs.

import UIKit

enum Checks {
    static func run(on editor: HostTextView) -> String {
        var lines: [String] = []
        func check(_ name: String, _ passed: Bool, _ detail: String = "") {
            lines.append("check \(passed ? "PASS" : "FAIL") \(name) \(detail)")
        }

        editor.layoutIfNeeded()
        let text = editor.string as NSString

        func width(of needle: String, offset: Int = 0, length: Int) -> CGFloat {
            let found = text.range(of: needle)
            guard found.location != NSNotFound,
                  let start = editor.position(from: editor.beginningOfDocument, offset: found.location + offset),
                  let end = editor.position(from: start, offset: length),
                  let range = editor.textRange(from: start, to: end) else { return -1 }
            return editor.selectionRects(for: range).reduce(0) { $0 + $1.rect.width }
        }

        check("textkit2", editor.textLayoutManager != nil)

        let bold = width(of: "**bold**", length: 2)
        check("bold_markers_hidden", bold >= 0 && bold < 2, String(format: "width=%.2f", bold))
        let heading = width(of: "# Heading one", length: 2)
        check("heading_marker_hidden", heading >= 0 && heading < 2, String(format: "width=%.2f", heading))
        let word = width(of: "**bold**", offset: 2, length: 4)
        check("bold_word_visible", word > 10, String(format: "width=%.2f", word))

        var fragments = 0
        var custom = 0
        if let manager = editor.textLayoutManager {
            manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
                fragments += 1
                if fragment is MarkdownTextLayoutFragment { custom += 1 }
                return true
            }
        }
        check("custom_fragments", fragments > 0 && fragments == custom, "\(custom)/\(fragments)")

        editor.becomeFirstResponder()
        editor.selectedRange = NSRange(location: text.range(of: "bold**").location + 2, length: 0)
        editor.restyleAroundCaret()
        editor.layoutIfNeeded()
        let revealed = width(of: "**bold**", length: 2)
        check("markers_revealed_at_caret", revealed > 4, String(format: "width=%.2f", revealed))
        editor.resignFirstResponder()
        editor.restyleAll()

        check("textkit2_after_editing", editor.textLayoutManager != nil)
        return lines.joined(separator: "\n") + "\ndone"
    }

    /// Types 40 characters into the middle of the document, timing each one
    /// through to the committed layout.
    static func typingCost(in view: UITextView, insert: (NSRange, String) -> Void) -> (median: Double, worst: Double) {
        let text = view.text as NSString
        var location = NSMaxRange(text.paragraphRange(for: NSRange(location: text.length / 2, length: 0))) - 1
        view.selectedRange = NSRange(location: location, length: 0)
        view.scrollRangeToVisible(view.selectedRange)
        view.layoutIfNeeded()
        var samples: [Double] = []
        for character in "the quick brown fox jumps over the dogs " {
            let start = CACurrentMediaTime()
            insert(NSRange(location: location, length: 0), String(character))
            view.layoutIfNeeded()
            CATransaction.flush()
            samples.append((CACurrentMediaTime() - start) * 1000)
            location += 1
        }
        let sorted = samples.sorted()
        return (sorted[sorted.count / 2], sorted[sorted.count - 1])
    }
}
