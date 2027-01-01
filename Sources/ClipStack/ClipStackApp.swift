import AppKit
import ServiceManagement
import SwiftUI

@main
struct ClipStackApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store = HistoryStore()
    private var monitor: ClipboardMonitor!
    private var panel: HistoryPanelController!
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private let defaults = UserDefaults.standard

    private var autoPaste: Bool {
        get { defaults.object(forKey: "autoPaste") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoPaste") }
    }

    private var shortcut: Shortcut {
        get { Shortcut(rawValue: defaults.string(forKey: "shortcut") ?? "") ?? .shiftCmdV }
        set { defaults.set(newValue.rawValue, forKey: "shortcut") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        monitor = ClipboardMonitor(store: store)
        monitor.start()

        panel = HistoryPanelController(store: store) { [weak self] item in self?.pick(item) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "ClipStack")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        registerHotKey()

        if autoPaste { _ = Paster.isTrusted(prompt: true) }
    }

    // MARK: Hotkey

    private func registerHotKey() {
        hotKey = nil
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            Task { @MainActor in self?.panel.toggle() }
        }
    }

    // MARK: Picking an item

    private func pick(_ item: ClipItem) {
        panel.hide()
        writeToPasteboard(item)
        guard autoPaste else { return }
        if Paster.isTrusted(prompt: false) {
            // Give focus a moment to settle back on the previous app.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { Paster.pasteCommandV() }
        } else {
            _ = Paster.isTrusted(prompt: true)
        }
    }

    private func writeToPasteboard(_ item: ClipItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item.kind {
        case .text:
            pb.setString(item.text ?? "", forType: .string)
        case .image:
            if let url = store.imageURL(for: item), let png = try? Data(contentsOf: url) {
                pb.declareTypes([.png, .tiff], owner: nil)
                pb.setData(png, forType: .png)
                if let tiff = NSImage(data: png)?.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
            }
        }
        monitor.skipCurrentChange()
        store.bump(item)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(makeItem("Show Clipboard History  (\(shortcut.title))", #selector(showHistory)))
        menu.addItem(.separator())

        let recent = Array(store.items.prefix(8))
        if recent.isEmpty {
            let empty = NSMenuItem(title: "No history yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for item in recent {
                let mi = makeItem(item.menuTitle, #selector(pickFromMenu(_:)))
                mi.representedObject = item.id
                menu.addItem(mi)
            }
        }
        menu.addItem(.separator())

        menu.addItem(makeItem("Pause Recording", #selector(togglePause), on: monitor.isPaused))
        menu.addItem(makeItem("Paste Automatically", #selector(toggleAutoPaste), on: autoPaste))

        let shortcutMenu = NSMenu()
        for s in Shortcut.allCases {
            let mi = makeItem(s.title, #selector(chooseShortcut(_:)), on: s == shortcut)
            mi.representedObject = s.rawValue
            shortcutMenu.addItem(mi)
        }
        let shortcutItem = NSMenuItem(title: "Shortcut", action: nil, keyEquivalent: "")
        shortcutItem.submenu = shortcutMenu
        menu.addItem(shortcutItem)

        let sizeMenu = NSMenu()
        for n in [50, 100, 200, 500, 1000] {
            let mi = makeItem("\(n) items", #selector(chooseSize(_:)), on: n == store.maxItems)
            mi.representedObject = n
            sizeMenu.addItem(mi)
        }
        let sizeItem = NSMenuItem(title: "History Size", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        menu.addItem(makeItem("Launch at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled))
        menu.addItem(.separator())
        menu.addItem(makeItem("Clear History (keeps pinned)…", #selector(clearHistory)))
        menu.addItem(makeItem("Open Data Folder", #selector(openDataFolder)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit ClipStack", #selector(quit), key: "q"))
    }

    private func makeItem(_ title: String, _ action: Selector, on: Bool? = nil, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if let on { item.state = on ? .on : .off }
        return item
    }

    @objc private func showHistory() { panel.show() }

    @objc private func pickFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let item = store.items.first(where: { $0.id == id }) else { return }
        pick(item)
    }

    @objc private func togglePause() { monitor.isPaused.toggle() }

    @objc private func toggleAutoPaste() {
        autoPaste.toggle()
        if autoPaste { _ = Paster.isTrusted(prompt: true) }
    }

    @objc private func chooseShortcut(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let s = Shortcut(rawValue: raw) else { return }
        shortcut = s
        registerHotKey()
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let n = sender.representedObject as? Int else { return }
        store.maxItems = n
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            showAlert("Couldn't change Launch at Login",
                      "Make sure ClipStack is running from the Applications folder (use ./build-app.sh --install).\n\n\(error.localizedDescription)")
        }
    }

    @objc private func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "All items except pinned ones will be deleted."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { store.clearUnpinned() }
    }

    @objc private func openDataFolder() { NSWorkspace.shared.open(store.folder) }

    @objc private func quit() { NSApp.terminate(nil) }

    private func showAlert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
