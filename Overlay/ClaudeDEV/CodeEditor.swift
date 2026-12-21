import SwiftUI
import UIKit

// MARK: - Textfeld mit Zeilennummern

/// UITextView mit Zeilennummern am linken Rand (TextKit 1, damit die Zeilen gezählt werden können).
final class CodeTextView: UITextView {
    let gutter = LineNumberGutter()
    /// Der Textspeicher muss festgehalten werden, wenn der Text-Stapel selbst gebaut wird
    var ownedStorage: NSTextStorage?

    /// Klassischer TextKit-1-Aufbau (nötig für die Zeilennummern)
    static func make() -> CodeTextView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        let textView = CodeTextView(frame: .zero, textContainer: container)
        textView.ownedStorage = storage
        return textView
    }
    /// Anfang jeder Zeile (UTF-16-Position)
    private(set) var lineStarts: [Int] = [0]

    var gutterWidth: CGFloat = 40 {
        didSet { textContainerInset.left = gutterWidth + 6 }
    }

    func setupGutter() {
        guard gutter.superview == nil else { return }
        gutter.textView = self
        gutter.isUserInteractionEnabled = false
        gutter.backgroundColor = .clear
        gutter.contentMode = .redraw
        addSubview(gutter)
    }

    func recomputeLineStarts() {
        let utf16 = Array(text.utf16)
        var starts = [0]
        starts.reserveCapacity(utf16.count / 30 + 1)
        for (index, unit) in utf16.enumerated() where unit == 10 {
            starts.append(index + 1)
        }
        lineStarts = starts
        let digits = max(2, String(starts.count).count)
        let width = CGFloat(digits) * 7.5 + 14
        if abs(width - gutterWidth) > 0.5 { gutterWidth = width }
        gutter.setNeedsDisplay()
    }

    /// Zeilennummer (ab 1) für eine Zeichenposition
    func lineNumber(at location: Int) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= location { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }

    /// Bereich einer Zeile (ohne Zeilenumbruch)
    func rangeOfLine(_ line: Int) -> NSRange? {
        guard line >= 1, line <= lineStarts.count else { return nil }
        let start = lineStarts[line - 1]
        let end = line < lineStarts.count ? lineStarts[line] - 1 : (text as NSString).length
        return NSRange(location: start, length: max(0, end - start))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gutter.frame = CGRect(x: contentOffset.x, y: contentOffset.y, width: gutterWidth, height: bounds.height)
        gutter.setNeedsDisplay()
    }
}

final class LineNumberGutter: UIView {
    weak var textView: CodeTextView?

    override func draw(_ rect: CGRect) {
        guard let textView else { return }
        let context = UIGraphicsGetCurrentContext()
        UIColor.secondarySystemBackground.withAlphaComponent(0.6).setFill()
        context?.fill(bounds)
        UIColor.separator.setFill()
        context?.fill(CGRect(x: bounds.width - 0.5, y: 0, width: 0.5, height: bounds.height))

        let layoutManager = textView.layoutManager
        let container = textView.textContainer
        let inset = textView.textContainerInset
        let offset = textView.contentOffset
        let visible = CGRect(x: 0, y: offset.y - inset.top, width: textView.bounds.width, height: textView.bounds.height)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visible, in: container)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular),
            .foregroundColor: UIColor.tertiaryLabel
        ]
        let selectedLine = textView.lineNumber(at: textView.selectedRange.location)
        let selectedAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: UIColor.label
        ]

        var lastLine = -1
        func drawNumber(_ line: Int, y: CGFloat) {
            let string = "\(line)" as NSString
            let attrs = line == selectedLine ? selectedAttributes : attributes
            let size = string.size(withAttributes: attrs)
            string.draw(at: CGPoint(x: bounds.width - size.width - 6, y: y - offset.y + 1.5), withAttributes: attrs)
        }

        if layoutManager.numberOfGlyphs == 0 {
            drawNumber(1, y: inset.top)
            return
        }
        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { fragment, _, _, fragmentGlyphs, _ in
            let characterIndex = layoutManager.characterIndexForGlyph(at: fragmentGlyphs.location)
            let line = textView.lineNumber(at: characterIndex)
            guard line != lastLine else { return }
            lastLine = line
            drawNumber(line, y: fragment.minY + inset.top)
        }
        // Leere letzte Zeile nach einem Zeilenumbruch
        let extra = layoutManager.extraLineFragmentRect
        if extra.height > 0, extra.minY + inset.top <= offset.y + textView.bounds.height {
            drawNumber(textView.lineStarts.count, y: extra.minY + inset.top)
        }
    }
}

// MARK: - SwiftUI-Hülle

struct CodeEditorView: UIViewRepresentable {
    @Binding var text: String
    let language: String
    @Binding var cursor: (line: Int, column: Int)
    @Binding var goToLine: Int?
    @Binding var showFind: Bool
    var searchTerm: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> CodeTextView {
        let textView = CodeTextView.make()
        textView.font = Coordinator.font
        textView.textColor = .label
        textView.backgroundColor = .clear
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.keyboardDismissMode = .interactive
        textView.alwaysBounceVertical = true
        textView.isFindInteractionEnabled = true
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 46, bottom: 40, right: 10)
        textView.delegate = context.coordinator
        textView.setupGutter()
        textView.text = text
        textView.recomputeLineStarts()
        textView.inputAccessoryView = context.coordinator.makeAccessory(for: textView)
        context.coordinator.textView = textView
        context.coordinator.highlight(now: true)
        return textView
    }

    func updateUIView(_ textView: CodeTextView, context: Context) {
        context.coordinator.parent = self
        if textView.text != text {
            // Von außen geändert (z. B. Wiederherstellen)
            let selection = textView.selectedRange
            textView.text = text
            textView.recomputeLineStarts()
            let length = (text as NSString).length
            textView.selectedRange = NSRange(location: min(selection.location, length), length: 0)
            context.coordinator.highlight(now: true)
        }
        if let line = goToLine {
            DispatchQueue.main.async {
                context.coordinator.jump(to: line, selecting: searchTerm)
                goToLine = nil
            }
        }
        if showFind {
            DispatchQueue.main.async {
                textView.becomeFirstResponder()
                textView.findInteraction?.presentFindNavigator(showingReplace: true)
                showFind = false
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        static let font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)

        var parent: CodeEditorView
        weak var textView: CodeTextView?
        private var highlightWork: DispatchWorkItem?
        private var isAutoIndenting = false

        init(_ parent: CodeEditorView) {
            self.parent = parent
        }

        // MARK: Farbe

        func highlight(now: Bool = false) {
            highlightWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.applyHighlight() }
            highlightWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (now ? 0 : 0.35), execute: work)
        }

        private func applyHighlight() {
            guard let textView else { return }
            let storage = textView.textStorage
            let full = NSRange(location: 0, length: storage.length)
            let runs = SyntaxHighlighter.colorRuns(textView.text, language: parent.language)
            storage.beginEditing()
            storage.setAttributes([.font: Self.font, .foregroundColor: UIColor.label], range: full)
            for (range, color) in runs where NSMaxRange(range) <= storage.length {
                storage.addAttribute(.foregroundColor, value: color, range: range)
            }
            storage.endEditing()
            textView.typingAttributes = [.font: Self.font, .foregroundColor: UIColor.label]
        }

        // MARK: Eingabe

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            (textView as? CodeTextView)?.recomputeLineStarts()
            highlight()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let codeView = textView as? CodeTextView else { return }
            let location = codeView.selectedRange.location
            let line = codeView.lineNumber(at: location)
            let start = codeView.lineStarts[line - 1]
            let value = (line: line, column: location - start + 1)
            if parent.cursor.line != value.line || parent.cursor.column != value.column {
                DispatchQueue.main.async { self.parent.cursor = value }
            }
            codeView.gutter.setNeedsDisplay()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            (scrollView as? CodeTextView)?.gutter.setNeedsDisplay()
        }

        /// Neue Zeile übernimmt die Einrückung der vorigen (nach „{“, „[“, „(“ eine Stufe mehr).
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n", !isAutoIndenting else { return true }
            let ns = textView.text as NSString
            let lineRange = ns.lineRange(for: NSRange(location: range.location, length: 0))
            let line = ns.substring(with: NSRange(location: lineRange.location, length: range.location - lineRange.location))
            var indent = String(line.prefix { $0 == " " || $0 == "\t" })
            if let last = line.trimmingCharacters(in: .whitespaces).last, "{[(".contains(last) {
                indent += "  "
            }
            guard !indent.isEmpty else { return true }
            isAutoIndenting = true
            textView.insertText("\n" + indent)
            isAutoIndenting = false
            return false
        }

        // MARK: Springen

        func jump(to line: Int, selecting term: String?) {
            guard let textView, let lineRange = textView.rangeOfLine(min(max(1, line), textView.lineStarts.count)) else { return }
            var target = NSRange(location: lineRange.location, length: lineRange.length)
            if let term, !term.isEmpty {
                let ns = textView.text as NSString
                let found = ns.range(of: term, options: .caseInsensitive, range: lineRange)
                if found.location != NSNotFound { target = found }
            }
            textView.becomeFirstResponder()
            textView.selectedRange = target
            textView.scrollRangeToVisible(target)
        }

        // MARK: Tastaturleiste

        func makeAccessory(for textView: CodeTextView) -> UIView {
            let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 320, height: 44), inputViewStyle: .keyboard)
            let scroll = UIScrollView()
            scroll.showsHorizontalScrollIndicator = false
            scroll.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(scroll)

            let stack = UIStackView()
            stack.axis = .horizontal
            stack.spacing = 6
            stack.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(stack)

            NSLayoutConstraint.activate([
                scroll.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
                scroll.topAnchor.constraint(equalTo: bar.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
                stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
                stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
                stack.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
                stack.heightAnchor.constraint(equalToConstant: 34)
            ])

            func key(_ title: String, symbol: String? = nil, action: @escaping () -> Void) -> UIButton {
                var config = UIButton.Configuration.gray()
                config.cornerStyle = .medium
                config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
                if let symbol {
                    config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
                } else {
                    var attributed = AttributeContainer()
                    attributed.uiKit.font = UIFont.monospacedSystemFont(ofSize: 16, weight: .medium)
                    config.attributedTitle = AttributedString(title, attributes: attributed)
                }
                config.baseForegroundColor = .label
                let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
                button.accessibilityLabel = title
                return button
            }

            stack.addArrangedSubview(key("Einrücken", symbol: "arrow.right.to.line") { [weak textView] in
                textView?.insertText("  ")
            })
            for symbol in ["{", "}", "(", ")", "[", "]", "<", ">", "/", "=", "\"", "'", ";", ":", ".", ",", "-", "+", "*", "_", "$", "#", "!", "&", "|", "`", "\\"] {
                stack.addArrangedSubview(key(symbol) { [weak textView] in
                    textView?.insertText(symbol)
                })
            }
            stack.addArrangedSubview(key("Rückgängig", symbol: "arrow.uturn.backward") { [weak textView] in
                textView?.undoManager?.undo()
            })
            stack.addArrangedSubview(key("Wiederholen", symbol: "arrow.uturn.forward") { [weak textView] in
                textView?.undoManager?.redo()
            })
            stack.addArrangedSubview(key("Suchen", symbol: "magnifyingglass") { [weak textView] in
                textView?.findInteraction?.presentFindNavigator(showingReplace: true)
            })
            stack.addArrangedSubview(key("Fertig", symbol: "keyboard.chevron.compact.down") { [weak textView] in
                textView?.resignFirstResponder()
            })
            return bar
        }
    }
}
