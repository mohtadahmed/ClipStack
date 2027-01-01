import AppKit
import SwiftUI

/// A borderless-looking floating panel that can take keyboard focus without
/// activating ClipStack, so the app you were typing in stays frontmost and
/// receives the paste.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class PanelModel: ObservableObject {
    @Published var query = "" { didSet { selection = 0 } }
    @Published var selection = 0
    let store: HistoryStore
    var onPick: (ClipItem) -> Void = { _ in }

    init(store: HistoryStore) { self.store = store }

    /// Pinned items first, then newest first, filtered by the search query.
    var filtered: [ClipItem] {
        let ordered = store.items.filter(\.pinned) + store.items.filter { !$0.pinned }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return ordered }
        return ordered.filter { $0.searchText.localizedCaseInsensitiveContains(q) }
    }

    var selectedItem: ClipItem? {
        let f = filtered
        return f.indices.contains(selection) ? f[selection] : nil
    }

    func reset() {
        query = ""
        selection = 0
    }

    func move(_ delta: Int) {
        let count = filtered.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
    }

    func pick(at index: Int) {
        let f = filtered
        guard f.indices.contains(index) else { return }
        onPick(f[index])
    }

    func togglePinSelected() {
        guard let item = selectedItem else { return }
        store.togglePin(item)
    }

    func deleteSelected() {
        guard let item = selectedItem else { return }
        store.delete(item)
        selection = min(selection, max(filtered.count - 1, 0))
    }
}

@MainActor
final class HistoryPanelController: NSObject, NSWindowDelegate {
    private let panel: KeyablePanel
    private let model: PanelModel
    private let store: HistoryStore
    private var keyMonitor: Any?

    init(store: HistoryStore, onPick: @escaping (ClipItem) -> Void) {
        self.store = store
        model = PanelModel(store: store)
        panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 500),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: true)
        super.init()

        model.onPick = onPick
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
    }

    func toggle() { panel.isVisible ? hide() : show() }

    func show() {
        model.reset()
        // Fresh hosting view each time so the search field gets focus again.
        panel.contentView = NSHostingView(rootView: HistoryView(model: model, store: store))
        panel.setContentSize(NSSize(width: 440, height: 500))
        positionNearMouse()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func hide() {
        removeKeyMonitor()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { hide() }

    private func positionNearMouse() {
        let size = panel.frame.size
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { panel.center(); return }
        var x = mouse.x - size.width / 2
        var y = mouse.y - size.height - 12
        if y < frame.minY { y = mouse.y + 12 }
        x = min(max(x, frame.minX + 8), frame.maxX - size.width - 8)
        y = min(max(y, frame.minY + 8), frame.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Returns true if the key was handled.
    private func handle(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 125: model.move(1); return true                    // ↓
        case 126: model.move(-1); return true                   // ↑
        case 36, 76: model.pick(at: model.selection); return true // return / enter
        case 53: hide(); return true                            // esc
        default: break
        }
        guard event.modifierFlags.contains(.command) else { return false }
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if let n = Int(chars), (1...9).contains(n) { model.pick(at: n - 1); return true }
        if chars == "p" { model.togglePinSelected(); return true }
        if event.keyCode == 51 { model.deleteSelected(); return true } // ⌘⌫
        return false
    }
}

// MARK: - SwiftUI

struct HistoryView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var store: HistoryStore
    @FocusState private var searchFocused: Bool

    var body: some View {
        let items = model.filtered
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clipboard history", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($searchFocused)
            }
            .padding(.horizontal, 14)
            .padding(.top, 30) // room for the transparent title bar
            .padding(.bottom, 10)

            Divider()

            if items.isEmpty {
                Spacer()
                Text(store.items.isEmpty ? "Copy something to get started" : "No matches")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                ClipRow(item: item, index: index, selected: index == model.selection, store: store)
                                    .id(item.id)
                                    .onTapGesture { model.pick(at: index) }
                                    .contextMenu {
                                        Button(item.pinned ? "Unpin" : "Pin") { store.togglePin(item) }
                                        Button("Delete") { store.delete(item) }
                                    }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selection) { _ in
                        if let id = model.selectedItem?.id { proxy.scrollTo(id) }
                    }
                }
            }

            Divider()
            Text("↩ paste   ↑↓ move   ⌘1–9 quick pick   ⌘P pin   ⌘⌫ delete   esc close")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        .frame(width: 440, height: 500)
        .onAppear { DispatchQueue.main.async { searchFocused = true } }
    }
}

struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let selected: Bool
    let store: HistoryStore

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                switch item.kind {
                case .text:
                    Text(preview)
                        .font(.system(size: 13))
                        .lineLimit(3)
                case .image:
                    if let image = store.image(for: item) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 80, alignment: .leading)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else {
                        Label("Image (file missing)", systemImage: "photo")
                    }
                }
                Text(meta).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                if index < 9 {
                    Text("⌘\(index + 1)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
                if item.pinned {
                    Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7)
            .fill(selected ? Color.accentColor.opacity(0.25) : Color.clear))
        .contentShape(Rectangle())
    }

    private var preview: String {
        String((item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
    }

    private var meta: String {
        let when = Self.relative.localizedString(for: item.date, relativeTo: Date())
        return [item.sourceApp, when].compactMap { $0 }.joined(separator: " · ")
    }
}
