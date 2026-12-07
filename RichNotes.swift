import AppKit
import SwiftUI

extension Entry {
    var formattedNotes: NSAttributedString {
        if let notesRTF, let text = NSAttributedString(rtf: notesRTF, documentAttributes: nil),
           text.string == notes { return text }
        return NSAttributedString(string: notes, attributes: [.font: NSFont.systemFont(ofSize: 14)])
    }

    mutating func setNotes(_ value: NSAttributedString) throws {
        let data = try value.data(from: NSRange(location: 0, length: value.length),
                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        notes = value.string
        notesRTF = notes.isEmpty ? nil : data
    }
}

private func marker(in line: String) -> NSRange? {
    let range = (line as NSString).range(of: #"^(?:• |[0-9]+\. )"#, options: .regularExpression)
    return range.location == NSNotFound ? nil : range
}

enum NoteShortcut: CaseIterable {
    case bold, italic, underline, strike, bullet, numbered, link, clear, larger, smaller, left, center, right

    private var key: String {
        switch self {
        case .bold: return "b"
        case .italic: return "i"
        case .underline: return "u"
        case .strike: return "x"
        case .bullet: return "8"
        case .numbered: return "7"
        case .link: return "k"
        case .clear: return "0"
        case .larger: return "\u{F700}"
        case .smaller: return "\u{F701}"
        case .left: return "1"
        case .center: return "2"
        case .right: return "3"
        }
    }

    private var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .bold, .italic, .underline, .link: return .command
        case .strike: return [.command, .shift]
        default: return [.command, .option]
        }
    }

    var label: String {
        let modifier = modifiers.contains(.shift) ? "⇧" : modifiers.contains(.option) ? "⌥" : ""
        let symbol = self == .larger ? "↑" : self == .smaller ? "↓" : key.uppercased()
        return modifier + "⌘" + symbol
    }

    static func match(key: String, modifiers: NSEvent.ModifierFlags) -> Self? {
        let lower = key.lowercased()
        let russianKeys = ["и": "b", "ш": "i", "г": "u", "ч": "x", "л": "k"]
        let normalized = russianKeys[lower] ?? lower
        let flags = modifiers.intersection([.command, .shift, .option, .control])
        return allCases.first { $0.key == normalized && $0.modifiers == flags }
    }
}

final class NotesTextView: NSTextView {
    weak var owner: NoteDocument?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, applyShortcut(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !applyShortcut(event) { super.keyDown(with: event) }
    }

    private func applyShortcut(_ event: NSEvent) -> Bool {
        guard let owner, let key = event.charactersIgnoringModifiers,
              let shortcut = NoteShortcut.match(key: key, modifiers: event.modifierFlags) else { return false }
        owner.apply(shortcut)
        return true
    }

    override func insertNewline(_ sender: Any?) {
        let selection = selectedRange()
        let text = string as NSString
        let paragraph = text.paragraphRange(for: selection)
        let beforeCursor = text.substring(with: NSRange(location: paragraph.location, length: selection.location - paragraph.location))
        guard selection.length == 0, let prefix = marker(in: beforeCursor) else {
            super.insertNewline(sender)
            return
        }
        if (beforeCursor as NSString).length == prefix.length && NSMaxRange(paragraph) <= selection.location + 1 {
            insertText("", replacementRange: NSRange(location: paragraph.location, length: prefix.length))
            return
        }
        let number = Int(beforeCursor.prefix(while: { $0.isNumber }))
        let next = number.flatMap { $0 < Int.max ? "\($0 + 1). " : nil } ?? "• "
        insertText("\n" + next, replacementRange: selection)
    }
}

@MainActor
final class NoteDocument: ObservableObject {
    let view = NotesTextView(frame: .zero)
    @Published var addingLink = false
    private let original: NSAttributedString
    var hasChanges: Bool { !original.isEqual(to: view.attributedString()) }

    init(_ entry: Entry) {
        original = entry.formattedNotes
        view.isRichText = true
        view.owner = self
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.usesAdaptiveColorMappingForDarkAppearance = true
        view.textContainerInset = NSSize(width: 8, height: 8)
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textStorage?.setAttributedString(original)
        if view.string.isEmpty { view.typingAttributes = [.font: NSFont.systemFont(ofSize: 14)] }
    }

    private func focus() { view.window?.makeFirstResponder(view) }

    // Use NSTextView's editing path so replacements participate in native undo.
    private func replace(_ range: NSRange, with content: NSAttributedString, select: Bool = true) {
        focus()
        view.insertText(content, replacementRange: range)
        if select { view.setSelectedRange(NSRange(location: range.location, length: content.length)) }
    }

    private var current: [NSAttributedString.Key: Any] {
        let range = view.selectedRange()
        if range.length > 0 { return view.attributedString().attributes(at: range.location, effectiveRange: nil) }
        return view.typingAttributes
    }

    private func transform(_ change: ([NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any]) {
        focus()
        let range = view.selectedRange()
        guard range.length > 0 else { view.typingAttributes = change(view.typingAttributes); return }
        guard let storage = view.textStorage, view.shouldChangeText(in: range, replacementString: nil) else { return }
        let source = storage.attributedSubstring(from: range)
        storage.beginEditing()
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length)) { attrs, run, _ in
            let destination = NSRange(location: range.location + run.location, length: run.length)
            storage.setAttributes(change(attrs), range: destination)
        }
        storage.endEditing()
        view.didChangeText()
    }

    private func font(_ attrs: [NSAttributedString.Key: Any]) -> NSFont {
        attrs[.font] as? NSFont ?? NSFont.systemFont(ofSize: 14)
    }

    func trait(_ trait: NSFontTraitMask) {
        let manager = NSFontManager.shared
        let remove = manager.traits(of: font(current)).contains(trait)
        transform { attrs in
            var next = attrs
            next[.font] = remove ? manager.convert(self.font(attrs), toNotHaveTrait: trait)
                                 : manager.convert(self.font(attrs), toHaveTrait: trait)
            return next
        }
    }

    func size(_ size: CGFloat) {
        transform { attrs in
            var next = attrs
            let original = self.font(attrs)
            let descriptor = original.fontDescriptor.addingAttributes([.size: size])
            if let resized = NSFont(descriptor: descriptor, size: size), resized.pointSize == size {
                next[.font] = resized
            } else {
                let fallback = NSFont.systemFont(ofSize: size)
                let manager = NSFontManager.shared
                let traits = manager.traits(of: original).intersection([.boldFontMask, .italicFontMask])
                next[.font] = traits.isEmpty ? fallback : manager.convert(fallback, toHaveTrait: traits)
            }
            return next
        }
    }

    func apply(_ shortcut: NoteShortcut) {
        switch shortcut {
        case .bold: trait(.boldFontMask)
        case .italic: trait(.italicFontMask)
        case .underline: line(.underlineStyle)
        case .strike: line(.strikethroughStyle)
        case .bullet: list(numbered: false)
        case .numbered: list(numbered: true)
        case .link: addingLink = true
        case .clear: clear()
        case .larger: size(min(font(current).pointSize + 2, 96))
        case .smaller: size(max(font(current).pointSize - 2, 8))
        case .left: focus(); view.alignLeft(nil)
        case .center: focus(); view.alignCenter(nil)
        case .right: focus(); view.alignRight(nil)
        }
    }

    func attribute(_ key: NSAttributedString.Key, value: Any?) {
        transform { attrs in var next = attrs; next[key] = value; return next }
    }

    func line(_ key: NSAttributedString.Key) {
        attribute(key, value: (current[key] as? NSNumber)?.intValue == 1 ? nil : NSUnderlineStyle.single.rawValue)
    }

    func clear() { transform { _ in [.font: NSFont.systemFont(ofSize: 14)] } }

    func list(numbered: Bool) {
        let text = view.string as NSString
        let range = text.paragraphRange(for: view.selectedRange())
        let result = NSMutableAttributedString(attributedString: view.attributedString().attributedSubstring(from: range))
        let original = result.string as NSString
        var starts = [0]
        var cursor = 0
        while cursor < original.length {
            cursor = NSMaxRange(original.paragraphRange(for: NSRange(location: cursor, length: 0)))
            if cursor < original.length { starts.append(cursor) }
        }
        let remove = starts.allSatisfy { start in
            let line = original.substring(from: start)
            return numbered ? (marker(in: line) != nil && !line.hasPrefix("• ")) : line.hasPrefix("• ")
        }
        for (index, start) in starts.enumerated().reversed() {
            let old = marker(in: original.substring(from: start))?.length ?? 0
            let prefix = remove ? "" : (numbered ? "\(index + 1). " : "• ")
            let attrs = start < result.length ? result.attributes(at: start, effectiveRange: nil) : view.typingAttributes
            result.replaceCharacters(in: NSRange(location: start, length: old), with: NSAttributedString(string: prefix, attributes: attrs))
        }
        replace(range, with: result, select: view.selectedRange().length > 0)
    }

    func link(_ url: URL) {
        if view.selectedRange().length > 0 { attribute(.link, value: url); return }
        var attributes = view.typingAttributes
        attributes[.link] = url
        replace(view.selectedRange(), with: NSAttributedString(string: url.absoluteString, attributes: attributes), select: false)
        view.typingAttributes.removeValue(forKey: .link)
    }
}

struct NotesCanvas: NSViewRepresentable {
    let document: NoteDocument
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = document.view
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {}
}

struct NotesToolbar: View {
    @ObservedObject var document: NoteDocument
    @State private var address = ""
    private var url: URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
    private func tool(_ icon: String, _ title: String, _ shortcut: NoteShortcut) -> some View {
        Button { document.apply(shortcut) } label: { Image(systemName: icon).frame(width: 22, height: 22) }
            .help("\(title) (\(shortcut.label))").accessibilityLabel(title)
    }
    var body: some View {
        HStack(spacing: 3) {
            tool("bold", "Полужирный", .bold)
            tool("italic", "Курсив", .italic)
            tool("underline", "Подчёркивание", .underline)
            tool("strikethrough", "Зачёркивание", .strike)
            Divider()
            Menu {
                ForEach([11, 14, 16, 20, 24, 32], id: \.self) { size in
                    Button("\(size) пт") { document.size(CGFloat(size)) }
                }
            } label: { Image(systemName: "textformat.size") }
                .help("Размер текста (\(NoteShortcut.larger.label) / \(NoteShortcut.smaller.label))")
            Menu {
                Button("Основной") { document.attribute(.foregroundColor, value: nil) }
                Button("Красный") { document.attribute(.foregroundColor, value: NSColor.systemRed) }
                Button("Синий") { document.attribute(.foregroundColor, value: NSColor.systemBlue) }
                Button("Зелёный") { document.attribute(.foregroundColor, value: NSColor.systemGreen) }
                Button("Фиолетовый") { document.attribute(.foregroundColor, value: NSColor.systemPurple) }
            } label: { Image(systemName: "paintpalette") }.help("Цвет текста")
            Menu {
                Button("Жёлтый") { document.attribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.45)) }
                Button("Розовый") { document.attribute(.backgroundColor, value: NSColor.systemPink.withAlphaComponent(0.35)) }
                Button("Убрать выделение") { document.attribute(.backgroundColor, value: nil) }
            } label: { Image(systemName: "highlighter") }.help("Цвет маркера")
            Divider()
            tool("list.bullet", "Маркированный список", .bullet)
            tool("list.number", "Нумерованный список", .numbered)
            Menu {
                Button("По левому краю (\(NoteShortcut.left.label))") { document.apply(.left) }
                Button("По центру (\(NoteShortcut.center.label))") { document.apply(.center) }
                Button("По правому краю (\(NoteShortcut.right.label))") { document.apply(.right) }
            } label: { Image(systemName: "text.alignleft") }.help("Выравнивание")
            tool("link", "Добавить ссылку", .link)
                .popover(isPresented: $document.addingLink) {
                    VStack(alignment: .leading) {
                        TextField("https://…", text: $address)
                        Button("Вставить ссылку") {
                            if let url { document.addingLink = false; document.link(url) }
                        }.disabled(url == nil).keyboardShortcut(.defaultAction)
                    }.padding().frame(width: 260).onAppear { address = "" }
                }
            tool("eraser", "Очистить форматирование", .clear)
            Spacer(minLength: 0)
        }.buttonStyle(.borderless).fixedSize(horizontal: false, vertical: true)
    }
}
