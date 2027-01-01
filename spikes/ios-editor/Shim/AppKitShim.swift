// Just enough AppKit vocabulary for the engine's parser, styler and drawing code
// to compile against UIKit. Test scaffolding: the real port replaces this with
// platform aliases inside the engine itself.

import ObjectiveC
import UIKit

typealias NSColor = UIColor
typealias NSFont = UIFont
typealias NSFontDescriptor = UIFontDescriptor
typealias NSImage = UIImage
typealias NSBezierPath = UIBezierPath
typealias NSTextView = HostTextView
typealias NativeTextView = HostTextView
typealias NSPoint = CGPoint
typealias NSSize = CGSize
typealias NSRect = CGRect

// MARK: - Colors

extension UIColor {
    static var labelColor: UIColor { .label }
    static var secondaryLabelColor: UIColor { .secondaryLabel }
    static var tertiaryLabelColor: UIColor { .tertiaryLabel }
    static var linkColor: UIColor { .link }
    static var textColor: UIColor { .label }
    static var textBackgroundColor: UIColor { .systemBackground }

    enum ShimColorSpace { case sRGB, deviceRGB }

    func usingColorSpace(_ space: ShimColorSpace) -> UIColor? {
        UIColor(red: redComponent, green: greenComponent, blue: blueComponent, alpha: alphaComponent)
    }

    private var components: (CGFloat, CGFloat, CGFloat, CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
    }

    var redComponent: CGFloat { components.0 }
    var greenComponent: CGFloat { components.1 }
    var blueComponent: CGFloat { components.2 }
    var alphaComponent: CGFloat { components.3 }
}

// MARK: - Fonts

extension UIFontDescriptor.SymbolicTraits {
    static var bold: UIFontDescriptor.SymbolicTraits { .traitBold }
    static var italic: UIFontDescriptor.SymbolicTraits { .traitItalic }
}

extension UIFont {
    /// `withSymbolicTraits` is optional in UIKit and not in AppKit.
    convenience init?(descriptor: UIFontDescriptor?, size: CGFloat) {
        guard let descriptor else { return nil }
        let present: UIFontDescriptor = descriptor
        self.init(descriptor: present, size: size)
    }
}

// MARK: - Paths

enum ShimWindingRule { case nonZero, evenOdd }

extension UIBezierPath {
    func line(to point: CGPoint) { addLine(to: point) }
    func appendRect(_ rect: CGRect) { append(UIBezierPath(rect: rect)) }
    var windingRule: ShimWindingRule {
        get { usesEvenOddFillRule ? .evenOdd : .nonZero }
        set { usesEvenOddFillRule = newValue == .evenOdd }
    }
}

// MARK: - Drawing context

/// AppKit's "current graphics context" stack, mapped onto UIKit's.
final class NSGraphicsContext {
    private let cgContext: CGContext

    init(cgContext: CGContext, flipped: Bool) {
        self.cgContext = cgContext
    }

    private static var stack: [Bool] = []

    static var current: NSGraphicsContext? {
        didSet {
            guard let current, let last = stack.indices.last, !stack[last] else { return }
            UIGraphicsPushContext(current.cgContext)
            stack[last] = true
        }
    }

    static func saveGraphicsState() {
        stack.append(false)
        UIGraphicsGetCurrentContext()?.saveGState()
    }

    static func restoreGraphicsState() {
        if stack.popLast() == true { UIGraphicsPopContext() }
        UIGraphicsGetCurrentContext()?.restoreGState()
    }
}

// MARK: - Images

extension UIImage {
    /// UIKit's image context is already top-left based, which is what the
    /// engine asks for with `flipped: true`.
    convenience init(size: CGSize, flipped: Bool, drawingHandler: (CGRect) -> Bool) {
        let bounds = CGRect(origin: .zero, size: CGSize(width: max(1, size.width), height: max(1, size.height)))
        let rendered = UIGraphicsImageRenderer(size: bounds.size).image { _ in
            _ = drawingHandler(bounds)
        }
        self.init(cgImage: rendered.cgImage!, scale: rendered.scale, orientation: .up)
    }

    convenience init?(systemSymbolName: String, accessibilityDescription: String?) {
        guard let symbol = UIImage(systemName: systemSymbolName), let cgImage = symbol.cgImage else { return nil }
        self.init(cgImage: cgImage, scale: symbol.scale, orientation: .up)
    }

    func withSymbolConfiguration(_ configuration: UIImage.SymbolConfiguration) -> UIImage? {
        applyingSymbolConfiguration(configuration)
    }
}

extension NSValue {
    convenience init(rect: CGRect) { self.init(cgRect: rect) }
    var rectValue: CGRect { cgRectValue }
}

// MARK: - Appearance and screen

final class NSAppearance {
    let traits: UITraitCollection
    init(traits: UITraitCollection) { self.traits = traits }

    func performAsCurrentDrawingAppearance(_ block: () -> Void) {
        traits.performAsCurrent(block)
    }
}

enum NSApp {
    static var effectiveAppearance: NSAppearance { NSAppearance(traits: .current) }
}

enum NSScreen {
    static var main: UIScreen? { UIScreen.main }
}

extension UIScreen {
    var backingScaleFactor: CGFloat { scale }
}

extension UIWindow {
    var backingScaleFactor: CGFloat { screen.scale }
}

extension NSAttributedString.Key {
    static let spellingState = NSAttributedString.Key("NSSpellingState")
}

extension UIEdgeInsets {
    /// AppKit's `textContainerInset` is a size.
    var width: CGFloat { left }
    var height: CGFloat { top }
}

// MARK: - NSTextContainer.textView

private final class WeakTextView {
    weak var view: HostTextView?
    init(_ view: HostTextView?) { self.view = view }
}

private var textViewKey: UInt8 = 0

extension NSTextContainer {
    var textView: HostTextView? {
        get { (objc_getAssociatedObject(self, &textViewKey) as? WeakTextView)?.view }
        set { objc_setAssociatedObject(self, &textViewKey, WeakTextView(newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }
}
