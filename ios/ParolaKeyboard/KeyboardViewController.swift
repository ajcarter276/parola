import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {
    private var hosting: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?
    private let model = KeyboardModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.controller = self
        view.backgroundColor = .clear

        let root = KeyboardRootView(model: model)
        let hosting = UIHostingController(rootView: root)
        hosting.view.backgroundColor = .clear
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(hosting)
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hosting.didMove(toParent: self)
        self.hosting = hosting

        let height = view.heightAnchor.constraint(equalToConstant: preferredKeyboardHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        heightConstraint = height
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.refreshFromDocument()
        model.needsGlobe = needsInputModeSwitchKey
        model.hasFullAccess = hasFullAccess
        heightConstraint?.constant = preferredKeyboardHeight
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        model.needsGlobe = needsInputModeSwitchKey
        heightConstraint?.constant = preferredKeyboardHeight
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.refreshFromDocument()
        model.hasFullAccess = hasFullAccess
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        model.refreshFromDocument()
    }

    func insert(_ text: String) {
        textDocumentProxy.insertText(text)
        model.refreshFromDocument()
    }

    func deleteBackward() {
        textDocumentProxy.deleteBackward()
        model.refreshFromDocument()
    }

    func replaceSuffix(_ suffix: String, with replacement: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let trimmedSuffix = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSuffix.isEmpty else {
            textDocumentProxy.insertText(replacement)
            model.refreshFromDocument()
            return
        }

        if let range = before.range(of: trimmedSuffix, options: [.caseInsensitive, .backwards]) {
            let afterMatch = before[range.upperBound...]
            let deleteCount = before.distance(from: range.lowerBound, to: before.endIndex)
            for _ in 0..<deleteCount {
                textDocumentProxy.deleteBackward()
            }
            var inserted = replacement
            if afterMatch.first?.isWhitespace == true || before.last?.isWhitespace == true {
                if !inserted.hasSuffix(" ") { inserted += " " }
            }
            textDocumentProxy.insertText(inserted)
        } else {
            if let last = before.last, !last.isWhitespace, !replacement.hasPrefix(" ") {
                textDocumentProxy.insertText(" ")
            }
            textDocumentProxy.insertText(replacement)
        }
        model.refreshFromDocument()
    }

    func advanceKeyboard() {
        advanceToNextInputMode()
    }

    func handleGlobe(from button: UIView, event: UIEvent) {
        handleInputModeList(from: button, with: event)
    }

    var documentBefore: String {
        textDocumentProxy.documentContextBeforeInput ?? ""
    }

    var documentAfter: String {
        textDocumentProxy.documentContextAfterInput ?? ""
    }

    var autocapitalization: UITextAutocapitalizationType {
        textDocumentProxy.autocapitalizationType ?? .sentences
    }

    private var preferredKeyboardHeight: CGFloat {
        let compact = traitCollection.verticalSizeClass == .compact
        return compact ? 248 : 336
    }
}
