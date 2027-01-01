// A minimal TextKit 2 UITextView driving the engine's parser, styler, list
// handling and fragment drawing. Restyle scoping is a trimmed copy of the Mac
// coordinator's, enough to measure typing and check behaviour.

import UIKit

final class HostTextView: UITextView, UITextViewDelegate {
    var configuration: MarkdownEditorConfiguration = .default
    var baseFont: UIFont = .systemFont(ofSize: 17)
    private(set) var layoutBridge: LayoutBridge?
    private(set) var isProgrammaticEdit = false
    private var fragmentDelegate: MarkdownLayoutManagerDelegate?
    private var activeTokens: Set<Int> = []
    private var previousCaretParagraph = NSRange(location: 0, length: 0)
    private var previousFenceCount = 0

    private let fontName = UIFont.systemFont(ofSize: 17).fontName
    private let fontSize: CGFloat = 17

    static func make() -> HostTextView {
        let view = HostTextView(usingTextLayoutManager: true)
        view.setUp()
        return view
    }

    private func setUp() {
        textContainer.textView = self
        if let textLayoutManager {
            layoutBridge = LayoutBridge(textLayoutManager)
            let delegate = MarkdownLayoutManagerDelegate()
            textLayoutManager.delegate = delegate
            fragmentDelegate = delegate
        }
        configuration.lists.helpersEnabled = true
        configuration.lists.autoClosePairsEnabled = false
        textContainerInset = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        accessibilityIdentifier = "editor"
        alwaysBounceVertical = true
        delegate = self
        baseFont = TextStylingService.makeBaseFontAndStyle(
            fontName: fontName, fontSize: fontSize, layoutBridge: layoutBridge, configuration: configuration
        ).font
    }

    // MARK: - What the engine expects of a text view

    var string: String {
        get { text ?? "" }
        set { text = newValue }
    }

    var optionalTextStorage: NSTextStorage? { textStorage }
    var visibleRect: CGRect { bounds }
    var effectiveAppearance: NSAppearance { NSAppearance(traits: traitCollection) }

    @nonobjc func setSelectedRange(_ range: NSRange) {
        selectedRange = range
    }

    func ensureVisibleLayout() {
        textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    /// Goes through `UITextInput`, so the system records it for undo.
    func performEdit(replace range: NSRange, with replacement: String) {
        let length = (string as NSString).length
        let location = min(range.location, length)
        let safeLength = min(range.length, length - location)
        guard let start = position(from: beginningOfDocument, offset: location),
              let end = position(from: start, offset: safeLength),
              let target = textRange(from: start, to: end) else { return }
        isProgrammaticEdit = true
        defer { isProgrammaticEdit = false }
        replace(target, withText: replacement)
    }

    // MARK: - Loading and styling

    func load(_ markdown: String) {
        string = markdown
        selectedRange = NSRange(location: 0, length: 0)
        previousFenceCount = markdown.components(separatedBy: "```").count - 1
        restyleAll()
    }

    func restyleAll() {
        let length = (string as NSString).length
        restyle(candidates: [NSRange(location: 0, length: length)], tokens: nil)
    }

    private func restyle(candidates: [NSRange], tokens precomputed: [MarkdownToken]?) {
        let text = string as NSString
        let tokens = precomputed ?? MarkdownTokenizer.parseTokensViaAST(in: string)
        activeTokens = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: selectedRange, tokens: tokens, in: text, suppressed: !isFirstResponder
        )
        let (font, paragraph) = TextStylingService.makeBaseFontAndStyle(
            fontName: fontName, fontSize: fontSize, layoutBridge: layoutBridge, configuration: configuration
        )
        let selection = selectedRange
        TextStylingService.restyle(
            textView: self,
            layoutBridge: layoutBridge,
            paragraphCandidates: candidates,
            baseFont: font,
            paragraphStyle: paragraph,
            caretLocation: isFirstResponder ? selection.location : -1,
            activeTokenIndices: activeTokens,
            wikiLinkIDProvider: { _ in nil },
            precomputedTokens: tokens,
            configuration: configuration
        )
        if selectedRange != selection { selectedRange = selection }
    }

    /// The paragraphs around the caret, plus any token that gained or lost the caret.
    func restyleAroundCaret() {
        guard markedTextRange == nil else { return }
        let text = string as NSString
        let tokens = MarkdownTokenizer.parseTokensViaAST(in: string)
        let caret = NSRange(location: min(selectedRange.location, text.length), length: 0)
        let current = text.paragraphRange(for: caret)
        var candidates = [current]
        if current.location > 0 {
            candidates.append(text.paragraphRange(for: NSRange(location: current.location - 1, length: 0)))
        }
        if NSMaxRange(current) < text.length {
            candidates.append(text.paragraphRange(for: NSRange(location: NSMaxRange(current), length: 0)))
        }
        if NSMaxRange(previousCaretParagraph) <= text.length {
            candidates.append(text.paragraphRange(for: previousCaretParagraph))
        }
        let nowActive = MarkdownDetection.computeActiveTokenIndices(
            selectionRange: selectedRange, tokens: tokens, in: text, suppressed: !isFirstResponder
        )
        for index in nowActive.symmetricDifference(activeTokens) where index < tokens.count {
            candidates.append(text.paragraphRange(for: tokens[index].range))
        }
        for token in tokens where token.kind == .table && NSIntersectionRange(token.range, current).length > 0 {
            candidates.append(text.paragraphRange(for: token.range))
        }
        let fences = string.components(separatedBy: "```").count - 1
        if fences != previousFenceCount {
            candidates = [NSRange(location: 0, length: text.length)]
            previousFenceCount = fences
        }
        previousCaretParagraph = current
        restyle(candidates: candidates, tokens: tokens)
    }

    // MARK: - UITextViewDelegate

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if isProgrammaticEdit || markedTextRange != nil { return true }
        return MarkdownInputHandler.handleListInsertion(
            textView: self, affectedCharRange: range, replacementString: text
        )
    }

    func textViewDidChange(_ textView: UITextView) {
        restyleAroundCaret()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !isProgrammaticEdit else { return }
        restyleAroundCaret()
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        restyleAroundCaret()
    }
}
