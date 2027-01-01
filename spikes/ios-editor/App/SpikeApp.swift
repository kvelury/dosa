import SwiftUI
import UIKit

@main
struct EditorSpikeApp: App {
    var body: some Scene {
        WindowGroup {
            SpikeScreen().ignoresSafeArea(.container, edges: .bottom)
        }
    }
}

struct SpikeScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: SpikeViewController())
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}

final class SpikeViewController: UIViewController {
    private let editor = HostTextView.make()
    private let report = UILabel()

    private var mode: String {
        ProcessInfo.processInfo.environment["SPIKE_MODE"] ?? "sample"
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "Done", primaryAction: UIAction { [weak self] _ in self?.editor.resignFirstResponder() }),
            UIBarButtonItem(title: "Redo", primaryAction: UIAction { [weak self] _ in self?.editor.undoManager?.redo() }),
            UIBarButtonItem(title: "Undo", primaryAction: UIAction { [weak self] _ in self?.editor.undoManager?.undo() }),
        ]

        report.numberOfLines = 0
        report.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        report.accessibilityIdentifier = "report"
        report.text = ""

        let stack = UIStackView(arrangedSubviews: [editor, report])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
    }

    private var didLoadDocument = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didLoadDocument else { return }
        didLoadDocument = true
        switch mode {
        case "empty":
            editor.load("")
        case "bench":
            report.text = "running"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.runBenchmark() }
        case "checks":
            editor.load(Documents.sample)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.report.text = Checks.run(on: self.editor)
            }
        default:
            editor.load(Documents.sample)
        }
    }

    private func runBenchmark() {
        var lines: [String] = []
        for paragraphs in [50, 300, 1000] {
            let document = Documents.long(paragraphs: paragraphs)
            let plain = UITextView(usingTextLayoutManager: true)
            plain.frame = editor.frame
            view.addSubview(plain)
            plain.text = document
            plain.layoutIfNeeded()
            let baseline = Checks.typingCost(in: plain) { range, text in
                guard let start = plain.position(from: plain.beginningOfDocument, offset: range.location),
                      let target = plain.textRange(from: start, to: start) else { return }
                plain.replace(target, withText: text)
            }
            plain.removeFromSuperview()

            let loadStart = CACurrentMediaTime()
            editor.load(document)
            editor.layoutIfNeeded()
            let loadMs = (CACurrentMediaTime() - loadStart) * 1000
            editor.becomeFirstResponder()
            let styled = Checks.typingCost(in: editor) { range, text in
                editor.performEdit(replace: range, with: text)
                editor.restyleAroundCaret()
            }

            let characters = (document as NSString).length
            lines.append(String(
                format: "bench paragraphs=%d chars=%d load_ms=%.0f keystroke_median_ms=%.1f keystroke_worst_ms=%.1f plain_median_ms=%.1f",
                paragraphs, characters, loadMs, styled.median, styled.worst, baseline.median
            ))

            editor.resignFirstResponder()
            editor.layoutIfNeeded()
            let estimated = editor.contentSize.height
            editor.scrollRangeToVisible(NSRange(location: (editor.string as NSString).length - 1, length: 1))
            editor.layoutIfNeeded()
            let atBottom = editor.contentSize.height
            lines.append(String(
                format: "scroll paragraphs=%d height_before=%.0f height_at_bottom=%.0f textkit2=%@",
                paragraphs, estimated, atBottom, editor.textLayoutManager != nil ? "yes" : "NO"
            ))
        }
        report.text = lines.joined(separator: "\n") + "\ndone"
    }
}
