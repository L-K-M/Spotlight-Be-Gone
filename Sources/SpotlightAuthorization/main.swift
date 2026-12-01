import AppKit
import Darwin
import SystemConfiguration

private func isConsoleUser() -> Bool {
    var consoleUID: uid_t = 0
    guard let user = SCDynamicStoreCopyConsoleUser(nil, &consoleUID, nil),
          user as String != "loginwindow" else { return false }
    return consoleUID != 0 && getuid() == consoleUID && geteuid() == consoleUID
}

// Volume labels and PAM prompts may contain control characters. Keep each inside its own label.
private func displayLine(_ raw: String, maximumLength: Int) -> String {
    let separators = CharacterSet.controlCharacters.union(.whitespacesAndNewlines)
    let parts = String(raw.unicodeScalars.prefix(maximumLength)).components(separatedBy: separators)
    return parts.filter { !$0.isEmpty }.joined(separator: " ")
}

private func sendResponse(_ response: NSString) -> Bool {
    let encoding = String.Encoding.utf8.rawValue
    let byteCount = response.lengthOfBytes(using: encoding)
    let invalid = CharacterSet.newlines.union(CharacterSet(charactersIn: "\0"))
    guard byteCount > 0, response.rangeOfCharacter(from: invalid).location == NSNotFound else { return false }

    // Convert directly into one mutable UTF-8 buffer, including space for sudo's final newline.
    let capacity = byteCount + 1
    let buffer = UnsafeMutablePointer<CChar>.allocate(capacity: capacity)
    defer {
        _ = memset_s(buffer, capacity, 0, capacity)
        buffer.deallocate()
    }
    guard response.getCString(buffer, maxLength: capacity, encoding: encoding) else { return false }
    buffer[byteCount] = 10
    var offset = 0
    while offset < capacity {
        let written = Darwin.write(STDOUT_FILENO, buffer.advanced(by: offset), capacity - offset)
        if written < 0 && errno == EINTR { continue }
        guard written > 0 else { return false }
        offset += written
    }
    return true
}

@MainActor
private final class InputDelegate: NSObject, NSTextFieldDelegate {
    let submit: NSButton

    init(submit: NSButton) { self.submit = submit }

    func controlTextDidChange(_ notification: Notification) {
        guard let input = notification.object as? NSSecureTextField,
              let editor = input.currentEditor() as? NSTextView else { return }
        submit.isEnabled = (editor.textStorage?.length ?? 0) > 0
    }
}

@MainActor
private func ask(reason: String, prompt: String) -> Bool {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.disableRelaunchOnLogin()
    app.finishLaunching()

    let dialog = NSAlert()
    dialog.messageText = "Spotlight Be Gone"
    dialog.informativeText = reason + "\n\nSpotlight Be Gone will send your response directly to sudo to authorize this action."
    let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap { NSImage(contentsOf: $0) }
    dialog.icon = icon ?? NSImage(systemSymbolName: "lock.shield", accessibilityDescription: "Administrator authorization")
    let submit = dialog.addButton(withTitle: "Authorize")
    submit.isEnabled = false
    let cancel = dialog.addButton(withTitle: "Cancel")
    cancel.keyEquivalent = "\u{1b}"

    let label = NSTextField(wrappingLabelWithString: prompt)
    label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    let input = NSSecureTextField()
    input.usesSingleLineMode = true
    input.setAccessibilityLabel(prompt)
    let delegate = InputDelegate(submit: submit)
    input.delegate = delegate
    let fields = NSStackView(views: [label, input])
    fields.orientation = .vertical
    fields.alignment = .leading
    fields.spacing = 6
    fields.widthAnchor.constraint(equalToConstant: 340).isActive = true
    input.widthAnchor.constraint(equalTo: fields.widthAnchor).isActive = true
    label.preferredMaxLayoutWidth = 340
    fields.frame.size = fields.fittingSize
    dialog.accessoryView = fields

    let window = dialog.window
    window.title = "Spotlight Be Gone"
    window.isRestorable = false
    window.level = .floating
    window.collectionBehavior.insert(.moveToActiveSpace)
    window.initialFirstResponder = input
    app.activate()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(input)
    defer {
        input.currentEditor()?.string = ""
        input.stringValue = ""
        window.orderOut(nil)
    }
    // Closing the requesting app also dismisses the credential prompt.
    let requesterMonitor = Timer(timeInterval: 1, repeats: true) { _ in
        if !trustedSudoRequest() { MainActor.assumeIsolated { NSApp.abortModal() } }
    }
    RunLoop.main.add(requesterMonitor, forMode: .modalPanel)
    defer { requesterMonitor.invalidate() }
    let choice = withExtendedLifetime(delegate) { dialog.runModal() }
    guard choice == .alertFirstButtonReturn else { return false }
    input.validateEditing()
    guard trustedSudoRequest(), let response = input.objectValue as? NSString else { return false }
    return sendResponse(response)
}

guard trustedSudoRequest(), isConsoleUser(), CommandLine.arguments.count == 2,
      let rawReason = ProcessInfo.processInfo.environment["SB_AUTH_REASON"] else { exit(EXIT_FAILURE) }
let reason = displayLine(rawReason, maximumLength: 300)
let prompt = displayLine(CommandLine.arguments[1], maximumLength: 300)
guard !reason.isEmpty else { exit(EXIT_FAILURE) }
// If sudo exits during the prompt, ensure a failed write still releases the field and wipes its buffer.
signal(SIGPIPE, SIG_IGN)
let accepted = MainActor.assumeIsolated {
    autoreleasepool { ask(reason: reason, prompt: prompt.isEmpty ? "sudo authentication" : prompt) }
}
exit(accepted ? EXIT_SUCCESS : EXIT_FAILURE)
