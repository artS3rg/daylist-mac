import AppKit

@MainActor
func checkNotes() throws {
    _ = NSApplication.shared
    let json = #"{"id":"43369468-C134-4795-AD55-A79CC7BBEE21","title":"Задача","notes":"Один\nДва 🐷","done":false}"#
    var entry = try JSONDecoder().decode(Entry.self, from: Data(json.utf8))
    let doc = NoteDocument(entry)
    precondition(doc.view.string == "Один\nДва 🐷")
    precondition(!doc.hasChanges)
    doc.view.setSelectedRange(NSRange(location: 0, length: 4))
    let shortcuts: [(String, NSEvent.ModifierFlags, NoteShortcut)] = [
        ("b", .command, .bold), ("ш", .command, .italic), ("u", .command, .underline),
        ("X", [.command, .shift], .strike)
    ]
    for (key, flags, expected) in shortcuts {
        let shortcut = NoteShortcut.match(key: key, modifiers: flags)
        precondition(shortcut == expected)
        doc.apply(expected)
    }
    precondition(doc.hasChanges)
    precondition(NoteShortcut.match(key: "x", modifiers: .command) == nil)
    let before = doc.view.attributedString().attribute(.font, at: 0, effectiveRange: nil) as! NSFont
    let expectedSize = before.pointSize + 2
    let larger = NoteShortcut.match(key: "\u{F700}", modifiers: [.command, .option])
    precondition(larger == .larger)
    doc.apply(.larger)
    let bigger = doc.view.attributedString().attribute(.font, at: 0, effectiveRange: nil) as! NSFont
    precondition(abs(bigger.pointSize - expectedSize) < 0.1, "Size after shortcut: \(bigger.pointSize), expected \(expectedSize)")
    doc.view.setSelectedRange(NSRange(location: 0, length: (doc.view.string as NSString).length))
    doc.apply(.numbered)
    precondition(doc.view.string == "1. Один\n2. Два 🐷")
    try entry.setNotes(doc.view.attributedString())
    let copy = try JSONDecoder().decode(Entry.self, from: JSONEncoder().encode(entry))
    let text = copy.formattedNotes
    precondition(text.string == entry.notes)
    let attrs = text.attributes(at: 4, effectiveRange: nil)
    let traits = NSFontManager.shared.traits(of: attrs[.font] as! NSFont)
    precondition(traits.contains(.boldFontMask) && traits.contains(.italicFontMask))
    precondition((attrs[.underlineStyle] as? NSNumber)?.intValue == 1)
    precondition((attrs[.strikethroughStyle] as? NSNumber)?.intValue == 1)
    let persistedSize = (attrs[.font] as! NSFont).pointSize
    precondition(abs(persistedSize - expectedSize) < 0.1, "Saved size: \(persistedSize), expected \(expectedSize)")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let location = folder.appendingPathComponent("tasks.json")
    let notebook = Notebook(url: location)
    let other = Entry(title: "Другая задача")
    precondition(notebook.save(copy) && notebook.save(other))
    precondition(notebook.remove(copy.id))
    precondition(Notebook(url: location).entries == [other])
}
