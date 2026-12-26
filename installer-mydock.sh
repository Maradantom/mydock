#!/bin/bash
# MyDock : compile et installe un second Dock avec widgets.
# Installe uniquement dans ~/Applications/MyDock.app (remplace l'ancien MonDock.app)
# L'identifiant interne reste local.mondock.app pour garder les reglages.
# Desinstaller : quitter MyDock (le Dock d'Apple revient) puis mettre ce fichier .app a la corbeille.
set -euo pipefail
BUILD=10

if [ "$(uname)" != "Darwin" ]; then
  echo "Ce script fonctionne uniquement sur un Mac."; exit 1
fi
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]; then
  echo "Il faut macOS 14 (Sonoma) ou plus recent."; exit 1
fi
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Il manque les outils de developpement Apple (gratuits)."
  echo "Clique sur Installer dans la fenetre qui s'ouvre, attends la fin, puis relance ce script."
  xcode-select --install || true
  exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
NEW="$TMP/MyDock.app"
APP="$HOME/Applications/MyDock.app"
mkdir -p "$NEW/Contents/MacOS" "$HOME/Applications"

cat > "$TMP/MyDock.swift" <<'SWIFT'
import AppKit
import SwiftUI
import IOKit.ps
import ServiceManagement
import UniformTypeIdentifiers

// MARK: - Reglages faciles a changer
let latitude = 45.76   // Lyon
let longitude = 4.84

// MARK: - Fonctionnalites activables
enum DockWidget: String, CaseIterable, Identifiable {
    case clock, weather, music, pomodoro, battery, trash, downloads, screenshot, badges

    var id: String { rawValue }
    var itemID: String { "widget:" + rawValue }

    var title: String {
        switch self {
        case .clock: return "Heure et date"
        case .weather: return "Météo"
        case .music: return "Musique"
        case .pomodoro: return "Pomodoro"
        case .battery: return "Batterie"
        case .trash: return "Corbeille"
        case .downloads: return "Téléchargements"
        case .screenshot: return "Capture d'écran"
        case .badges: return "Pastilles de notification"
        }
    }

    var width: CGFloat {
        switch self {
        case .clock: return 92
        case .weather: return 76
        case .music: return 230
        case .pomodoro: return 86
        case .battery: return 80
        case .trash, .badges: return 0
        case .downloads, .screenshot: return 50
        }
    }
}

// MARK: - Dossiers d'apps
struct AppFolder: Codable, Equatable {
    var name: String
    var apps: [String]
}

@MainActor
enum Prompt {
    static func name(_ title: String, current: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = current
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Annuler")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}

// MARK: - Donnees
final class DockModel: ObservableObject {
    // Tout le dock, dans l'ordre : apps (chemin), "folder:", "widget:" et "separator:"
    @Published var items: [String] = []
    @Published var temperature = "--"
    @Published var weatherSymbol = "cloud"
    @Published var battery: Int? = nil
    @Published var charging = false
    @Published var player: String? = nil
    @Published var track = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var pomodoroEnd: Date? = nil
    let motion = DockMotion()
    var onResize: () -> Void = {}
    var onSettings: () -> Void = {}
    var onFolder: (String?) -> Void = { _ in }
    @Published var trusted = false
    @Published var launching: String? = nil
    @Published var hiddenWidgets: Set<String> = ["downloads", "screenshot"]
    @Published var size: Double = 46 { didSet { UserDefaults.standard.set(size, forKey: "size") } }
    @Published var zoom: Double = 1.6 { didSet { UserDefaults.standard.set(zoom, forKey: "zoom") } }
    @Published var autoHide = false { didSet { UserDefaults.standard.set(autoHide, forKey: "autoHide") } }
    @Published var autoUpdate = true { didSet { UserDefaults.standard.set(autoUpdate, forKey: "autoUpdate") } }
    @Published var pomodoroMinutes = 25 { didSet { UserDefaults.standard.set(pomodoroMinutes, forKey: "pomodoro") } }
    @Published var badges: [String: String] = [:]
    @Published var folders: [String: AppFolder] = [:]
    private var icons: [String: NSImage] = [:]
    private var bundleIDs: [String: String] = [:]
    private let badgeQueue = DispatchQueue(label: "mondock.badges")
    @Published var runningPinned: Set<String> = []
    @Published var extraApps: [String] = []
    @Published var screenWidth: CGFloat = 1440

    private var timers: [Timer] = []
    private let scriptQueue = DispatchQueue(label: "mondock.music")

    init() {
        let store = UserDefaults.standard
        if let value = store.object(forKey: "size") as? Double { size = value }
        if let value = store.object(forKey: "zoom") as? Double { zoom = value }
        if let value = store.object(forKey: "pomodoro") as? Int { pomodoroMinutes = value }
        if let value = store.stringArray(forKey: "hiddenWidgets") { hiddenWidgets = Set(value) }
        autoHide = store.bool(forKey: "autoHide")
        if let data = store.data(forKey: "folders"),
           let value = try? JSONDecoder().decode([String: AppFolder].self, from: data) { folders = value }
        if let value = store.object(forKey: "autoUpdate") as? Bool { autoUpdate = value }
        if let saved = store.stringArray(forKey: "items") {
            items = saved
        } else {
            // Premiere ouverture, ou reprise de la liste d'une ancienne version
            let apps = store.stringArray(forKey: "apps") ?? [
                "/System/Library/CoreServices/Finder.app",
                "/Applications/Safari.app",
                "/System/Applications/Mail.app",
                "/System/Applications/Notes.app"
            ]
            items = ["widget:clock", "widget:weather"] + apps
        }
        // Chaque widget a toujours une place, meme quand il est masque
        for widget in DockWidget.allCases where widget != .badges && !items.contains(widget.itemID) {
            items.append(widget.itemID)
        }
    }

    // Affichage
    func shows(_ widget: DockWidget) -> Bool { !hiddenWidgets.contains(widget.rawValue) }
    var musicVisible: Bool { shows(.music) && player != nil }
    var batteryVisible: Bool { shows(.battery) && battery != nil }

    func setWidget(_ widget: DockWidget, visible: Bool) {
        if visible { hiddenWidgets.remove(widget.rawValue) } else { hiddenWidgets.insert(widget.rawValue) }
        UserDefaults.standard.set(Array(hiddenWidgets), forKey: "hiddenWidgets")
        if widget == .badges && visible { askAccess() }
    }

    // Nature des elements
    static let extrasSeparator = "separator:extras"
    func isFolder(_ id: String) -> Bool { id.hasPrefix("folder:") }
    func isSeparator(_ id: String) -> Bool { id.hasPrefix("separator:") }
    func isApp(_ id: String) -> Bool { id.hasPrefix("/") }
    func widgetKind(_ id: String) -> DockWidget? {
        id.hasPrefix("widget:") ? DockWidget(rawValue: String(id.dropFirst(7))) : nil
    }
    func isIcon(_ id: String) -> Bool {
        if isSeparator(id) { return false }
        guard let widget = widgetKind(id) else { return true }
        return widget == .trash || widget == .downloads || widget == .screenshot
    }
    func isRunning(_ id: String) -> Bool { runningPinned.contains(id) || extraApps.contains(id) }

    var apps: [String] { items.filter { isApp($0) || isFolder($0) } }

    private func isVisible(_ id: String) -> Bool {
        guard let widget = widgetKind(id) else { return true }
        if widget == .music { return musicVisible }
        if widget == .battery { return batteryVisible }
        return shows(widget)
    }

    // Ce qui s'affiche : les apps ouvertes non rangees viennent apres la derniere app
    var display: [String] {
        var ids = items.filter { isVisible($0) }
        if !extraApps.isEmpty {
            let last = ids.lastIndex { isApp($0) || isFolder($0) } ?? -1
            ids.insert(contentsOf: [DockModel.extrasSeparator] + extraApps, at: last + 1)
        }
        return ids
    }

    // Les icones retrecissent s'il y en a trop pour l'ecran.
    // Mode compact : espaces reduits et musique sans titre, pour garder des icones lisibles.
    var compact: Bool { fittedSize(display, gap: 10, music: DockWidget.music.width) < min(CGFloat(size), 36) }

    private func fixedWidth(_ id: String, music: CGFloat) -> CGFloat {
        guard let widget = widgetKind(id) else { return 9 }
        return widget == .music ? music : widget.width
    }

    private func fittedSize(_ ids: [String], gap: CGFloat, music: CGFloat) -> CGFloat {
        var used: CGFloat = 90
        var count: CGFloat = 0
        for id in ids {
            if isIcon(id) { count += 1 } else { used += fixedWidth(id, music: music) + gap }
        }
        return min(CGFloat(size), max(20, (screenWidth - used) / max(1, count) - gap))
    }

    var layout: DockLayout {
        let ids = display
        let tight = compact
        let music: CGFloat = tight ? 94 : DockWidget.music.width
        var result = DockLayout()
        result.gap = tight ? 6 : 10
        result.size = fittedSize(ids, gap: result.gap, music: music)
        result.ids = ids
        var x: CGFloat = 0
        for id in ids {
            let icon = isIcon(id)
            let width = icon ? result.size : fixedWidth(id, music: music)
            result.widths.append(width)
            result.magnifies.append(icon)
            result.folders.append(isFolder(id))
            result.centers.append(x + width / 2)
            x += width + result.gap
        }
        return result
    }

    // Change des que la largeur ou la hauteur du dock doit changer
    var layoutKey: String {
        let current = layout
        let end = (current.centers.last ?? 0) + (current.widths.last ?? 0) / 2
        return "\(end)|\(current.size)|\(zoom)"
    }

    func icon(_ path: String) -> NSImage {
        if let image = icons[path] { return image }
        let image: NSImage
        if let folder = folders[path] {
            image = DockModel.bitmap(folderIcon(folder))
        } else if let widget = widgetKind(path) {
            image = DockModel.bitmap(widgetIcon(widget))
        } else {
            image = DockModel.bitmap(NSWorkspace.shared.icon(forFile: path))
        }
        icons[path] = image
        return image
    }

    private func widgetIcon(_ widget: DockWidget) -> NSImage {
        switch widget {
        case .trash:
            return NSImage(named: NSImage.trashEmptyName) ?? NSImage()
        case .downloads:
            let file = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/DownloadsFolder.icns"
            return NSImage(contentsOfFile: file) ?? NSWorkspace.shared.icon(for: .folder)
        default:
            return NSWorkspace.shared.icon(forFile: "/System/Applications/Utilities/Screenshot.app")
        }
    }

    // Image deja calculee une fois pour toutes : les deplacements restent fluides
    private static func bitmap(_ image: NSImage) -> NSImage {
        let side = 256
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return image }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: NSSize(width: side, height: side))
        result.addRepresentation(rep)
        return result
    }

    private func folderIcon(_ folder: AppFolder) -> NSImage {
        let images = folder.apps.prefix(4).map { NSWorkspace.shared.icon(forFile: $0) }
        return NSImage(size: NSSize(width: 256, height: 256), flipped: false) { _ in
            let plate = NSRect(x: 24, y: 24, width: 208, height: 208)
            NSColor(white: 0.55, alpha: 0.55).setFill()
            NSBezierPath(roundedRect: plate, xRadius: 48, yRadius: 48).fill()
            for (index, image) in images.enumerated() {
                let x: CGFloat = index % 2 == 0 ? 38 : 130
                let y: CGFloat = index < 2 ? 130 : 38
                image.draw(in: NSRect(x: x, y: y, width: 88, height: 88))
            }
            return true
        }
    }

    // Dossiers : ranges dans la liste des apps sous un identifiant "folder:..."
    func name(_ path: String) -> String {
        if let folder = folders[path] { return folder.name }
        if let widget = widgetKind(path) { return widget.title }
        return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    var folderIDs: [String] { apps.filter { isFolder($0) } }

    private func saveFolders() {
        for id in folders.keys { icons[id] = nil }
        if let data = try? JSONEncoder().encode(folders) { UserDefaults.standard.set(data, forKey: "folders") }
        saveApps()
        refreshRunning()
    }

    func createFolder(_ name: String, with paths: [String]) {
        guard let first = paths.first else { return }
        let id = "folder:" + UUID().uuidString
        folders[id] = AppFolder(name: name, apps: [])
        if let position = items.firstIndex(of: first) { items.insert(id, at: position) } else { append(id) }
        paths.forEach { move($0, into: id) }
    }

    func move(_ path: String, into id: String) {
        guard isApp(path), folders[id] != nil else { return }
        items.removeAll { $0 == path }
        for key in Array(folders.keys) { folders[key]?.apps.removeAll { $0 == path } }
        folders[id]?.apps.append(path)
        removeEmptyFolders()
        saveFolders()
    }

    func takeOut(_ path: String, of id: String) {
        folders[id]?.apps.removeAll { $0 == path }
        if let position = items.firstIndex(of: id) { items.insert(path, at: position + 1) } else { append(path) }
        removeEmptyFolders()
        saveFolders()
    }

    func dissolve(_ id: String) {
        guard let folder = folders[id], let position = items.firstIndex(of: id) else { return }
        items.remove(at: position)
        items.insert(contentsOf: folder.apps, at: position)
        folders[id] = nil
        saveFolders()
    }

    func rename(_ id: String, _ name: String) {
        folders[id]?.name = name
        saveFolders()
    }

    private func removeEmptyFolders() {
        for (id, folder) in folders where folder.apps.isEmpty {
            folders[id] = nil
            items.removeAll { $0 == id }
        }
    }

    // Range les apps connues par theme (au moins deux apps par dossier)
    func arrange() {
        let themes: [(String, [String])] = [
            ("Musique", ["spotify", "soundcloud", "music", "musique", "deezer"]),
            ("Archi", ["sketchup", "layout", "style builder", "archicad", "autocad", "revit", "enscape", "twinmotion", "rhino"]),
            ("Adobe", ["adobe", "photoshop", "illustrator", "indesign", "lightroom"])
        ]
        for (title, words) in themes {
            let found = apps.filter { path in
                guard !isFolder(path) else { return false }
                let label = name(path).lowercased()
                return words.contains { label.contains($0) }
            }
            if let id = folderIDs.first(where: { folders[$0]?.name == title }) {
                found.forEach { move($0, into: id) }
            } else if found.count > 1 {
                createFolder(title, with: found)
            }
        }
        UserDefaults.standard.set(true, forKey: "arranged")
    }

    // Ouvrir
    func open(_ path: String, running: Bool) {
        if !running {
            launching = path
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                if self?.launching == path { self?.launching = nil }
            }
        }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path),
                                           configuration: NSWorkspace.OpenConfiguration(),
                                           completionHandler: nil)
    }

    func openFolder(_ name: String) {
        NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(name))
    }

    func drop(_ urls: [URL], on path: String) {
        if let widget = widgetKind(path) {
            if widget == .trash { NSWorkspace.shared.recycle(urls, completionHandler: nil) }
            return
        }
        let newApps = urls.filter { $0.pathExtension == "app" }
        let files = urls.filter { $0.pathExtension != "app" }
        if isFolder(path) {
            newApps.forEach { move($0.path, into: path) }
            return
        }
        newApps.forEach { addApp($0) }
        if !files.isEmpty {
            NSWorkspace.shared.open(files, withApplicationAt: URL(fileURLWithPath: path),
                                    configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }

    // Reprend les apps du Dock d'Apple, dans le meme ordre (lecture seule)
    private func appleDockApps() -> [String] {
        let value = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString)
        guard let tiles = value as? [[String: Any]] else { return [] }
        // Le Finder est toujours premier mais n'est pas dans la liste d'Apple
        var paths = ["/System/Library/CoreServices/Finder.app"]
        for tile in tiles {
            guard let data = tile["tile-data"] as? [String: Any],
                  let file = data["file-data"] as? [String: Any],
                  let address = file["_CFURLString"] as? String else { continue }
            let path = address.hasPrefix("file:") ? (URL(string: address)?.path ?? "") : address
            if path.hasSuffix(".app"), !paths.contains(path), FileManager.default.fileExists(atPath: path) {
                paths.append(path)
            }
        }
        return paths
    }

    func importAppleDock() {
        let paths = appleDockApps()
        guard paths.count > 1 else { return }
        folders = [:]
        replaceApps(paths)
        saveFolders()
        UserDefaults.standard.set(true, forKey: "importedDock")
    }

    // Remet l'ordre du Dock d'Apple sans toucher aux dossiers :
    // un dossier prend la place de sa premiere app, les autres apps vont a la fin
    func restoreOrder() {
        var rank: [String: Int] = [:]
        for (index, path) in appleDockApps().enumerated() { rank[bundleID(path)] = index }
        guard rank.count > 1 else { return }
        func position(_ path: String) -> Int {
            let members = folders[path]?.apps ?? [path]
            return members.compactMap { rank[bundleID($0)] }.min() ?? Int.max
        }
        for id in Array(folders.keys) {
            let sorted = (folders[id]?.apps ?? []).enumerated().sorted { a, b in
                (position(a.element), a.offset) < (position(b.element), b.offset)
            }
            folders[id]?.apps = sorted.map { $0.element }
        }
        let sorted = apps.enumerated().sorted { a, b in
            (position(a.element), a.offset) < (position(b.element), b.offset)
        }
        replaceApps(sorted.map { $0.element })
        saveFolders()
        UserDefaults.standard.set(true, forKey: "orderRestored")
    }

    // Reorganiser
    private func saveApps() { UserDefaults.standard.set(items, forKey: "items") }

    // Ajoute apres la derniere app
    private func append(_ id: String) {
        let last = items.lastIndex { isApp($0) || isFolder($0) } ?? -1
        items.insert(id, at: last + 1)
    }

    // Change la liste des apps sans bouger les widgets ni les separateurs
    private func replaceApps(_ list: [String]) {
        var rest = list[...]
        var result: [String] = []
        var end = 0
        for id in items {
            if isApp(id) || isFolder(id) {
                if let next = rest.popFirst() { result.append(next) }
                end = result.count
            } else {
                result.append(id)
            }
        }
        result.insert(contentsOf: rest, at: end)
        items = result
    }

    func endDrag() {
        guard let id = motion.dragged else { return }
        let outside = motion.outside
        let folder = motion.over
        let others = motion.frozen.ids.filter { $0 != id }
        let target = min(motion.target, others.count)
        withAnimation(.easeOut(duration: 0.15)) {
            motion.reset()
            if outside {
                remove(id)
            } else if let folder = folder {
                move(id, into: folder)
            } else {
                // Se place juste apres son voisin de gauche (les apps ouvertes non rangees ne comptent pas)
                items.removeAll { $0 == id }
                let anchor = others[..<target].last { items.contains($0) }
                let position = anchor.flatMap { items.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                items.insert(id, at: position)
                saveApps()
                refreshRunning()
            }
        }
    }

    func addSeparator(after id: String? = nil) {
        let separator = "separator:" + UUID().uuidString
        if let id = id, let position = items.firstIndex(of: id) {
            items.insert(separator, at: position + 1)
        } else {
            append(separator)
        }
        saveApps()
    }

    func shift(_ path: String, by step: Int) {
        let list = apps
        guard let index = list.firstIndex(of: path), list.indices.contains(index + step),
              let from = items.firstIndex(of: path), let to = items.firstIndex(of: list[index + step]) else { return }
        items.swapAt(from, to)
        saveApps()
    }

    // Clic sur une icone
    func activate(_ id: String) {
        if isFolder(id) { onFolder(id); return }
        onFolder(nil)
        switch widgetKind(id) {
        case .trash: openFolder(".Trash")
        case .downloads: openFolder("Downloads")
        case .screenshot: open("/System/Applications/Utilities/Screenshot.app", running: true)
        default: if isApp(id) { open(id, running: isRunning(id)) }
        }
    }

    private func bundleID(_ path: String) -> String {
        if let id = bundleIDs[path] { return id }
        let id = Bundle(path: path)?.bundleIdentifier ?? path
        bundleIDs[path] = id
        return id
    }

    func refreshRunning() {
        guard motion.dragged == nil else { return }
        var openApps: [(id: String, path: String)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let path = app.bundleURL?.path else { continue }
            let id = app.bundleIdentifier ?? path
            if !openApps.contains(where: { $0.id == id }) { openApps.append((id: id, path: path)) }
        }
        let openIDs = Set(openApps.map { $0.id })
        let inFolders = folders.values.flatMap { $0.apps }
        let pinnedIDs = Set((apps + inFolders).map { bundleID($0) })
        var newPinned = Set((apps + inFolders).filter { openIDs.contains(bundleID($0)) })
        for (id, folder) in folders where folder.apps.contains(where: { newPinned.contains($0) }) {
            newPinned.insert(id)
        }
        let newExtra = openApps.filter { !pinnedIDs.contains($0.id) }.map { $0.path }
        if newPinned != runningPinned { runningPinned = newPinned }
        if newExtra != extraApps { extraApps = newExtra }
    }

    // Pastilles : lues sur le Dock d'Apple, meme cache (autorisation Accessibilite)
    func badge(_ path: String) -> String? {
        guard shows(.badges) else { return nil }
        guard let folder = folders[path] else { return badges[bundleID(path)] }
        let labels = folder.apps.compactMap { badges[bundleID($0)] }
        let total = labels.compactMap { Int($0) }.reduce(0, +)
        return total > 0 ? String(total) : labels.first
    }

    func askAccess() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    // Efface l'ancienne autorisation de MyDock (et de lui seul) puis la redemande :
    // une autorisation donnee a une version precedente peut rester cochee sans marcher
    func repairAccess() {
        badgeQueue.async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "Accessibility", "local.mondock.app"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                NSLog("MyDock : \(error)")
            }
            DispatchQueue.main.async { self?.askAccess() }
        }
    }

    func updateBadges() {
        let allowed = AXIsProcessTrusted()
        if allowed != trusted { trusted = allowed }
        guard shows(.badges), allowed,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            if !badges.isEmpty { badges = [:] }
            return
        }
        let pid = dock.processIdentifier
        badgeQueue.async { [weak self] in
            let found = DockModel.readBadges(pid)
            DispatchQueue.main.async {
                guard let self = self else { return }
                var result: [String: String] = [:]
                for (path, label) in found { result[self.bundleID(path)] = label }
                if result != self.badges { self.badges = result }
            }
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func readBadges(_ pid: pid_t) -> [String: String] {
        let dock = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(dock, 1)
        var result: [String: String] = [:]
        for list in (attribute(dock, "AXChildren") as? [AXUIElement]) ?? [] {
            for item in (attribute(list, "AXChildren") as? [AXUIElement]) ?? [] {
                guard let label = attribute(item, "AXStatusLabel") as? String, !label.isEmpty,
                      let url = attribute(item, "AXURL") as? URL else { continue }
                result[url.path] = label
            }
        }
        return result
    }

    func quitApp(_ path: String) {
        let id = bundleID(path)
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == id {
            app.terminate()
        }
    }

    func start() {
        if !UserDefaults.standard.bool(forKey: "importedDock") { importAppleDock() }
        if !UserDefaults.standard.bool(forKey: "arranged") { arrange() }
        if !UserDefaults.standard.bool(forKey: "orderRestored") { restoreOrder() }
        refreshRunning()
        if autoUpdate { Updater.check(manual: false) }
        every(3600) { [weak self] in
            if self?.autoUpdate == true { Updater.check(manual: false) }
        }
        // Redemandee au plus une fois par version tant qu'elle manque
        if shows(.badges), !AXIsProcessTrusted(),
           UserDefaults.standard.integer(forKey: "askedAccessBuild") != Updater.build {
            UserDefaults.standard.set(Updater.build, forKey: "askedAccessBuild")
            repairAccess()
        }
        updateBadges()
        every(3) { [weak self] in self?.updateBadges() }
        every(2) { [weak self] in self?.refreshRunning() }
        updateWeather()
        updateBattery()
        updateMusic()
        every(900) { [weak self] in self?.updateWeather() }
        every(60) { [weak self] in self?.updateBattery() }
        every(4) { [weak self] in self?.updateMusic() }
        every(1) { [weak self] in self?.checkPomodoro() }
    }

    private func every(_ seconds: TimeInterval, _ action: @escaping () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { _ in action() }
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    // Apps
    func addApp(_ url: URL) {
        let known = apps + folders.values.flatMap { $0.apps }
        guard url.pathExtension == "app", !known.contains(url.path) else { return }
        append(url.path)
        saveApps()
        refreshRunning()
    }

    func remove(_ id: String) {
        // Un dossier retire rend ses apps au dock ; un widget retire est juste masque
        if isFolder(id) { dissolve(id); return }
        if let widget = widgetKind(id) { setWidget(widget, visible: false); return }
        items.removeAll { $0 == id }
        saveApps()
        refreshRunning()
    }

    // Meteo (Open-Meteo, sans compte)
    func updateWeather() {
        let address = "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,weather_code"
        guard let url = URL(string: address) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let degrees = current["temperature_2m"] as? Double else { return }
            let code = current["weather_code"] as? Int ?? 3
            DispatchQueue.main.async {
                self?.temperature = "\(Int(degrees.rounded()))°"
                self?.weatherSymbol = DockModel.symbol(for: code)
            }
        }.resume()
    }

    static func symbol(for code: Int) -> String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    // Batterie
    func updateBattery() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let level = details["Current Capacity"] as? Int else { continue }
            battery = level
            charging = (details["Power Source State"] as? String) == "AC Power"
            return
        }
    }

    // Musique (Spotify ou Musique, seulement si l'app est deja ouverte)
    private func runningPlayer() -> String? {
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        if ids.contains("com.spotify.client") { return "Spotify" }
        if ids.contains("com.apple.Music") { return "Music" }
        return nil
    }

    private static func runScript(_ source: String) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .newlines)
    }

    func updateMusic() {
        guard shows(.music), let name = runningPlayer() else {
            if player != nil { player = nil }
            return
        }
        let script = "tell application \"\(name)\" to return (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track)"
        scriptQueue.async { [weak self] in
            let result = DockModel.runScript(script)
            DispatchQueue.main.async {
                guard let self = self else { return }
                let parts = (result ?? "").components(separatedBy: "\n")
                self.player = name
                if parts.count >= 3 {
                    self.playing = parts[0] == "playing"
                    self.track = parts[1]
                    self.artist = parts[2]
                } else {
                    self.playing = false
                    self.track = name
                    self.artist = "Rien en lecture"
                }
            }
        }
    }

    func music(_ command: String) {
        guard let name = player else { return }
        scriptQueue.async { [weak self] in
            _ = DockModel.runScript("tell application \"\(name)\" to \(command)")
            DispatchQueue.main.async { self?.updateMusic() }
        }
    }

    // Pomodoro
    func togglePomodoro() {
        pomodoroEnd = pomodoroEnd == nil ? Date().addingTimeInterval(Double(pomodoroMinutes) * 60) : nil
    }

    private func checkPomodoro() {
        if let end = pomodoroEnd, end <= Date() {
            pomodoroEnd = nil
            NSSound(named: "Glass")?.play()
        }
    }
}

// MARK: - Interface
// Mesures de la rangee au repos
struct DockLayout {
    var ids: [String] = []
    var widths: [CGFloat] = []
    var magnifies: [Bool] = []
    var folders: [Bool] = []
    var centers: [CGFloat] = []
    var size: CGFloat = 46
    var gap: CGFloat = 10
}

// Agrandissement des icones autour de la souris
struct Wave {
    var scales: [CGFloat] = []
    var offsets: [CGFloat] = []
    var left: CGFloat = 0
    var right: CGFloat = 0

    init(_ layout: DockLayout, zoom: CGFloat, mouse: CGFloat?) {
        let count = layout.ids.count
        guard let mouse = mouse else {
            scales = Array(repeating: 1, count: count)
            offsets = Array(repeating: 0, count: count)
            return
        }
        let radius = layout.size * 2.5
        var extras: [CGFloat] = []
        for index in 0..<count {
            let distance = abs(mouse - layout.centers[index])
            var scale: CGFloat = 1
            if layout.magnifies[index], distance < radius {
                let wave = cos(Double(distance / radius) * Double.pi / 2)
                scale = 1 + (zoom - 1) * CGFloat(wave * wave)
            }
            let width = layout.widths[index]
            let start = layout.centers[index] - width / 2
            scales.append(scale)
            extras.append(width * (scale - 1))
            left += extras[index] * min(1, max(0, (mouse - start) / width))
        }
        var before: CGFloat = 0
        for index in 0..<count {
            offsets.append(before + extras[index] / 2 - left)
            before += extras[index]
        }
        right = before - left
    }
}

// Souris et glisser, a part du reste : seule la rangee se redessine pendant un mouvement
final class DockMotion: ObservableObject {
    @Published var mouseX: CGFloat? = nil
    @Published var dragged: String? = nil
    @Published var dragX: CGFloat = 0
    @Published var outside = false
    @Published var target = 0
    @Published var over: String? = nil
    var origin = 0
    var frozen = DockLayout()

    func begin(_ id: String, _ layout: DockLayout) -> Bool {
        guard let index = layout.ids.firstIndex(of: id) else { return false }
        frozen = layout
        origin = index
        target = index
        mouseX = nil
        dragged = id
        return true
    }

    private var shift: CGFloat { frozen.widths[origin] + frozen.gap }

    // Les autres elements, comme si celui qu'on deplace n'etait plus la
    private func compactCenter(_ slot: Int) -> CGFloat {
        slot < origin ? frozen.centers[slot] : frozen.centers[slot + 1] - shift
    }

    func update(x: CGFloat, outside isOutside: Bool, canEnterFolders: Bool) {
        dragX = x
        if outside != isOutside { outside = isOutside }
        let others = frozen.ids.count - 1
        let zone = frozen.size * 0.32
        func isFolder(_ slot: Int) -> Bool {
            canEnterFolders && frozen.folders[slot < origin ? slot : slot + 1]
        }
        func margin(_ slot: Int) -> CGFloat {
            min(frozen.widths[slot < origin ? slot : slot + 1] * 0.25, shift * 0.4)
        }
        var slot = target
        while slot < others {
            let center = compactCenter(slot) + shift
            if x > center + (isFolder(slot) ? zone : -margin(slot)) { slot += 1 } else { break }
        }
        while slot > 0 {
            let center = compactCenter(slot - 1)
            if x < center + (isFolder(slot - 1) ? -zone : margin(slot - 1)) { slot -= 1 } else { break }
        }
        var folder: String? = nil
        if slot < others, isFolder(slot), abs(x - compactCenter(slot) - shift) < zone {
            folder = frozen.ids[slot < origin ? slot : slot + 1]
        } else if slot > 0, isFolder(slot - 1), abs(x - compactCenter(slot - 1)) < zone {
            folder = frozen.ids[slot - 1 < origin ? slot - 1 : slot]
        }
        if slot != target { target = slot }
        if over != folder { over = folder }
    }

    func offset(_ index: Int) -> CGFloat {
        if index == origin { return dragX - frozen.centers[index] }
        if index < origin { return index >= target ? shift : 0 }
        return index - 1 >= target ? 0 : -shift
    }

    func reset() {
        dragged = nil
        outside = false
        over = nil
        mouseX = nil
        origin = 0
        target = 0
    }
}

struct Tile<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 10)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.08)))
    }
}

struct BadgeView: View {
    let label: String?
    let side: CGFloat

    var body: some View {
        if let label = label {
            Text(label)
                .font(.system(size: side * 0.68, weight: .medium))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, side * 0.25)
                .frame(minWidth: side, minHeight: side)
                .background(Color.red, in: Capsule())
                .offset(x: side * 0.25, y: -side * 0.2)
                .allowsHitTesting(false)
        }
    }
}

// Contenu d'un dossier, affiche au-dessus du dock
struct FolderView: View {
    @ObservedObject var model: DockModel
    let id: String
    let onClose: () -> Void

    var body: some View {
        let apps = model.folders[id]?.apps ?? []
        let columns = max(1, min(4, apps.count))
        let starts = Array(stride(from: 0, to: apps.count, by: columns))
        return VStack(spacing: 14) {
            Text(model.name(id)).font(.system(size: 14, weight: .semibold))
            VStack(alignment: .leading, spacing: 12) {
                ForEach(starts, id: \.self) { start in
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(Array(apps[start..<min(start + columns, apps.count)]), id: \.self) { path in
                            item(path)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.2)))
        .fixedSize()
    }

    private func item(_ path: String) -> some View {
        let running = model.runningPinned.contains(path)
        return Button {
            model.open(path, running: running)
            onClose()
        } label: {
            VStack(spacing: 5) {
                Image(nsImage: model.icon(path))
                    .resizable()
                    .frame(width: 56, height: 56)
                    .overlay(alignment: .topTrailing) { BadgeView(label: model.badge(path), side: 20) }
                Text(model.name(path)).font(.system(size: 11)).lineLimit(1)
                Circle().fill(Color.primary.opacity(running ? 0.7 : 0)).frame(width: 4, height: 4)
            }
            .frame(width: 88)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Sortir du dossier") { model.takeOut(path, of: id); onClose() }
            if running { Button("Quitter l'app") { model.quitApp(path) } }
        }
    }
}

struct DockView: View {
    @ObservedObject var model: DockModel

    var body: some View {
        DockRow(model: model, motion: model.motion, layout: model.layout, zoom: CGFloat(model.zoom))
            .fixedSize()
            .onChange(of: model.layoutKey) { model.onResize() }
    }
}

struct DockRow: View {
    let model: DockModel
    @ObservedObject var motion: DockMotion
    let layout: DockLayout
    let zoom: CGFloat

    private var headroom: CGFloat { layout.size * (zoom - 1) + 36 }
    private var sideMargin: CGFloat { layout.size * (zoom - 1) * 1.6 + 12 }

    var body: some View {
        let dragging = motion.dragged != nil
        let current = dragging ? motion.frozen : layout
        let wave = Wave(current, zoom: zoom, mouse: dragging ? nil : motion.mouseX)
        return HStack(alignment: .center, spacing: current.gap) {
            ForEach(Array(current.ids.enumerated()), id: \.element) { index, id in
                cell(id, index: index, layout: current, wave: wave)
            }
        }
        .padding(.top, headroom)
        .contentShape(Rectangle())
        .coordinateSpace(name: "row")
        .onContinuousHover(coordinateSpace: .local) { phase in hover(phase) }
        .padding(.top, -headroom)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background { plate(wave) }
        .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.9), value: motion.mouseX)
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach { model.addApp($0) }
            return true
        }
        .padding(.top, headroom)
        .padding(.horizontal, sideMargin)
        .padding(.bottom, 4)
    }

    private func hover(_ phase: HoverPhase) {
        guard motion.dragged == nil else { return }
        switch phase {
        case .active(let point):
            // On n'agrandit que si la souris est entree par le dock lui-meme
            if motion.mouseX != nil || point.y >= headroom - 6 { motion.mouseX = point.x }
        case .ended:
            motion.mouseX = nil
        }
    }

    private func plate(_ wave: Wave) -> some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.2)))
            .contentShape(Rectangle())
            .contextMenu {
                Button("Ajouter un séparateur") { model.addSeparator() }
                Button("Réglages de MyDock…") { model.onSettings() }
            }
            .padding(.leading, -wave.left)
            .padding(.trailing, -wave.right)
    }

    private func isUnderMouse(_ index: Int, _ layout: DockLayout) -> Bool {
        guard motion.dragged == nil, let mouse = motion.mouseX else { return false }
        return abs(mouse - layout.centers[index]) <= (layout.widths[index] + layout.gap) / 2
    }

    private func cell(_ id: String, index: Int, layout: DockLayout, wave: Wave) -> some View {
        let moving = motion.dragged == id
        let hovered = isUnderMouse(index, layout)
        let shift: CGFloat = motion.dragged == nil ? wave.offsets[index] : motion.offset(index)
        let slide: Animation? = moving ? nil : Animation.easeOut(duration: 0.15)
        return CellView(model: model, id: id, size: layout.size, width: layout.widths[index],
                        scale: wave.scales[index], hovered: hovered, highlighted: motion.over == id)
            .opacity(moving && motion.outside ? 0.35 : 1)
            .offset(x: shift)
            .animation(slide, value: motion.target)
            .zIndex(moving ? 2 : (hovered ? 1 : 0))
            .highPriorityGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("row"))
                    .onChanged { value in drag(id, value.location) }
                    .onEnded { _ in model.endDrag() }
            )
    }

    private func drag(_ id: String, _ point: CGPoint) {
        // Le trait devant les apps ouvertes est automatique, il ne se deplace pas
        guard id != DockModel.extrasSeparator else { return }
        if motion.dragged != id {
            guard motion.begin(id, layout) else { return }
            model.onFolder(nil)
        }
        motion.update(x: point.x, outside: point.y < -30, canEnterFolders: model.isApp(id))
    }
}

// Un element du dock. Ne se redessine que si ses propres valeurs changent.
struct CellView: View {
    @ObservedObject var model: DockModel
    let id: String
    let size: CGFloat
    let width: CGFloat
    let scale: CGFloat
    let hovered: Bool
    let highlighted: Bool

    var body: some View {
        if model.isSeparator(id) {
            separator
        } else if model.isIcon(id) {
            icon
        } else if let widget = model.widgetKind(id) {
            WidgetView(model: model, widget: widget, width: width, height: min(56, max(36, size)))
                .contextMenu {
                    Button("Masquer") { model.setWidget(widget, visible: false) }
                    Button("Réglages de MyDock…") { model.onSettings() }
                }
        }
    }

    private var separator: some View {
        Rectangle().fill(Color.primary.opacity(0.25))
            .frame(width: 1, height: size)
            .frame(width: width)
            .contentShape(Rectangle())
            .contextMenu {
                if id != DockModel.extrasSeparator {
                    Button("Retirer le séparateur") { model.remove(id) }
                }
            }
    }

    private var running: Bool { model.isRunning(id) }

    private var icon: some View {
        let label = model.name(id)
        return bouncingImage
            .overlay(alignment: .bottom) {
                Circle().fill(Color.primary.opacity(running ? 0.7 : 0))
                    .frame(width: 4, height: 4)
                    .offset(y: 7)
            }
            .overlay(alignment: .top) {
                if hovered { bubble(label) }
            }
            .background {
                if highlighted {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.opacity(0.5))
                        .padding(-4)
                }
            }
            .onTapGesture { model.activate(id) }
            .dropDestination(for: URL.self) { urls, _ in
                model.drop(urls, on: id)
                return true
            }
            .contextMenu { menu }
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.activate(id) }
    }

    private var bouncingImage: some View {
        let bouncing = model.launching == id
        let lift: CGFloat = bouncing ? -14 : 0
        let motion: Animation = bouncing
            ? Animation.easeInOut(duration: 0.3).repeatForever(autoreverses: true)
            : Animation.easeOut(duration: 0.2)
        return Image(nsImage: model.icon(id))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .overlay(alignment: .topTrailing) {
                BadgeView(label: model.badge(id), side: max(12, size * 0.38))
            }
            .scaleEffect(scale, anchor: .bottom)
            .offset(y: lift)
            .animation(motion, value: bouncing)
    }

    private func bubble(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .offset(y: -(size * (scale - 1)) - 28)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var menu: some View {
        if let widget = model.widgetKind(id) {
            Button("Masquer") { model.setWidget(widget, visible: false) }
        } else if model.isFolder(id) {
            Button("Renommer…") {
                if let name = Prompt.name("Nom du dossier", current: model.name(id)) { model.rename(id, name) }
            }
            Button("Défaire le dossier") { model.onFolder(nil); model.dissolve(id) }
        } else {
            appMenu
        }
        Divider()
        Button("Ajouter un séparateur") { model.addSeparator(after: id) }
        Button("Réglages de MyDock…") { model.onSettings() }
    }

    @ViewBuilder
    private var appMenu: some View {
        Menu("Mettre dans un dossier") {
            ForEach(model.folderIDs, id: \.self) { folder in
                Button(model.name(folder)) { model.move(id, into: folder) }
            }
            Button("Nouveau dossier…") {
                if let name = Prompt.name("Nom du nouveau dossier") { model.createFolder(name, with: [id]) }
            }
        }
        if model.items.contains(id) {
            Button("Retirer du dock") { model.remove(id) }
        } else {
            Button("Garder dans le dock") { model.addApp(URL(fileURLWithPath: id)) }
        }
        Button("Afficher dans le Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: id)])
        }
        if running { Button("Quitter l'app") { model.quitApp(id) } }
    }
}

struct WidgetView: View {
    @ObservedObject var model: DockModel
    let widget: DockWidget
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        switch widget {
        case .clock: clock
        case .weather: weather
        case .music: music
        case .pomodoro: pomodoro
        case .battery: battery
        default: EmptyView()
        }
    }

    private var clock: some View {
        TimelineView(.everyMinute) { context in
            Tile(width: width, height: height) {
                VStack(spacing: 0) {
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        }
    }

    private var weather: some View {
        Tile(width: width, height: height) {
            HStack(spacing: 5) {
                Image(systemName: model.weatherSymbol).symbolRenderingMode(.multicolor)
                Text(model.temperature).font(.system(size: 15, weight: .medium, design: .rounded))
            }
            .lineLimit(1)
        }
    }

    private var music: some View {
        Tile(width: width, height: height) {
            HStack(spacing: 10) {
                if !model.compact {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.track).font(.system(size: 12, weight: .semibold))
                        Text(model.artist).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                control("backward.fill", "Précédent") { model.music("previous track") }
                control(model.playing ? "pause.fill" : "play.fill", "\(model.track) – \(model.artist)") { model.music("playpause") }
                control("forward.fill", "Suivant") { model.music("next track") }
            }
        }
    }

    private func control(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 18, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var pomodoro: some View {
        Button { model.togglePomodoro() } label: {
            TimelineView(.periodic(from: Date(), by: 1)) { context in
                Tile(width: width, height: height) {
                    HStack(spacing: 5) {
                        Image(systemName: model.pomodoroEnd == nil ? "timer" : "stop.fill")
                            .foregroundStyle(.orange)
                        Text(remaining(at: context.date))
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Pomodoro : cliquer pour lancer ou arrêter")
    }

    private func remaining(at date: Date) -> String {
        guard let end = model.pomodoroEnd else { return "\(model.pomodoroMinutes):00" }
        let seconds = max(0, Int(end.timeIntervalSince(date).rounded(.up)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private var battery: some View {
        Tile(width: width, height: height) {
            HStack(spacing: 5) {
                Image(systemName: model.charging ? "bolt.fill" : "battery.75percent")
                    .foregroundStyle((model.battery ?? 100) <= 20 && !model.charging ? Color.red : Color.green)
                Text("\(model.battery ?? 0)%")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
            }
            .lineLimit(1)
        }
    }
}

// MARK: - Reglages
struct SettingsView: View {
    @ObservedObject var model: DockModel
    let onAdd: () -> Void

    var body: some View {
        Form {
            Section("Apparence") {
                Slider(value: $model.size, in: 28...80, label: { Text("Taille") })
                Slider(value: $model.zoom, in: 1...2.2, label: { Text("Agrandissement au survol") })
                Toggle("Masquer automatiquement", isOn: $model.autoHide)
            }
            Section("Mises à jour") {
                Toggle("Installer automatiquement", isOn: $model.autoUpdate)
                Button("Rechercher maintenant") { Updater.check(manual: true) }
            }
            Section("Fonctionnalités") {
                ForEach(DockWidget.allCases) { widget in
                    Toggle(widget.title, isOn: Binding(
                        get: { model.shows(widget) },
                        set: { model.setWidget(widget, visible: $0) }
                    ))
                }
                Stepper("Durée du Pomodoro : \(model.pomodoroMinutes) min",
                        value: $model.pomodoroMinutes, in: 5...90, step: 5)
            }
            Section("Pastilles de notification") {
                Text(model.trusted
                     ? "Autorisation accordée. \(model.badges.count) app(s) avec une pastille en ce moment."
                     : "Autorisation manquante : active MyDock dans Réglages Système > Confidentialité et sécurité > Accessibilité.")
                Button("Redemander l'autorisation") { model.repairAccess() }
            }
            Section("Apps") {
                ForEach(model.apps, id: \.self) { path in appRow(path) }
                Button("Ajouter une app…", action: onAdd)
                Button("Ajouter un séparateur") { model.addSeparator() }
                Button("Ranger par dossiers (Musique, Archi, Adobe)") { model.arrange() }
                Button("Remettre dans l'ordre du Dock d'Apple") { model.restoreOrder() }
                Button("Reprendre les apps du Dock d'Apple (efface les dossiers)") { model.importAppleDock() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 600)
    }

    private func appRow(_ path: String) -> some View {
        HStack {
            Image(nsImage: model.icon(path)).resizable().frame(width: 24, height: 24)
            Text(model.name(path))
            Spacer()
            Button { model.shift(path, by: -1) } label: { Image(systemName: "chevron.up") }
                .disabled(model.apps.first == path)
                .accessibilityLabel("Monter")
            Button { model.shift(path, by: 1) } label: { Image(systemName: "chevron.down") }
                .disabled(model.apps.last == path)
                .accessibilityLabel("Descendre")
            Button { model.remove(path) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                .accessibilityLabel("Retirer")
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - Mises a jour depuis le GitHub de Tom
enum Updater {
    static let source = "https://raw.githubusercontent.com/Maradantom/mydock/main/installer-mydock.sh"
    static var build: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    static func check(manual: Bool) {
        guard let url = URL(string: source) else { return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let script = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            DispatchQueue.main.async { handle(script, status: status, manual: manual) }
        }.resume()
    }

    private static func handle(_ script: String, status: Int, manual: Bool) {
        // Fichier complet uniquement : debut, numero de version et marque de fin
        let line = script.components(separatedBy: "\n").first { $0.hasPrefix("BUILD=") } ?? ""
        guard status == 200, script.hasPrefix("#!/bin/bash"),
              script.hasSuffix("# FIN-MONDOCK\n"),
              let latest = Int(line.dropFirst(6)) else {
            if manual { say("Impossible de vérifier les mises à jour pour le moment.") }
            return
        }
        guard latest > build else {
            if manual { say("MyDock est à jour (version \(build)).") }
            return
        }
        // Une version qui n'a pas pu s'installer n'est pas retentee en boucle
        let store = UserDefaults.standard
        if !manual && store.integer(forKey: "triedBuild") == latest { return }
        store.set(latest, forKey: "triedBuild")
        install(script, latest)
        if manual { say("La version \(latest) s'installe. MyDock va redémarrer tout seul.") }
    }

    private static func install(_ script: String, _ latest: Int) {
        let file = NSTemporaryDirectory() + "mondock-\(latest).sh"
        let log = NSHomeDirectory() + "/Library/Logs/MyDock.log"
        do {
            try script.write(toFile: file, atomically: true, encoding: .utf8)
            // Groupe de processus a part : l'installation survit a la fermeture de MyDock
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-c", "set -m; nohup /bin/bash \"$1\" > \"$2\" 2>&1 < /dev/null &", "mondock", file, log]
            try process.run()
        } catch {
            NSLog("MyDock : mise a jour impossible : \(error)")
        }
    }

    private static func say(_ text: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = text
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}

// MARK: - Dock d'Apple (cache puis remis exactement comme avant)
enum AppleDock {
    private static let domain = "com.apple.dock" as CFString
    private static let store = UserDefaults.standard

    static var wanted: Bool {
        get { store.bool(forKey: "replaceDock") }
        set { store.set(newValue, forKey: "replaceDock") }
    }

    private static func read(_ key: String) -> Any? {
        CFPreferencesCopyAppValue(key as CFString, domain)
    }

    private static func write(_ key: String, _ value: NSNumber?) {
        CFPreferencesSetAppValue(key as CFString, value, domain)
    }

    static func hide() {
        if !store.bool(forKey: "dockSaved") {
            store.set((read("autohide") as? NSNumber)?.boolValue ?? false, forKey: "oldAutohide")
            if let delay = read("autohide-delay") as? NSNumber {
                store.set(delay.doubleValue, forKey: "oldDelay")
            } else {
                store.removeObject(forKey: "oldDelay")
            }
            store.set(true, forKey: "dockSaved")
            store.synchronize()
        }
        write("autohide", NSNumber(value: true))
        write("autohide-delay", NSNumber(value: 1000.0))
        restart()
    }

    static func restore() {
        guard store.bool(forKey: "dockSaved") else { return }
        write("autohide", NSNumber(value: store.bool(forKey: "oldAutohide")))
        write("autohide-delay", store.object(forKey: "oldDelay") as? NSNumber)
        restart()
        store.set(false, forKey: "dockSaved")
        store.synchronize()
    }

    private static func restart() {
        CFPreferencesAppSynchronize(domain)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        do { try process.run() } catch { return }
        process.waitUntilExit()
    }
}

// MARK: - Fenetre
final class ClickThroughHostingView: NSHostingView<DockView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = DockModel()
    private var panel: NSPanel!
    private var hosting: ClickThroughHostingView!
    private var statusItem: NSStatusItem!
    private var loginItem: NSMenuItem!
    private var replaceItem: NSMenuItem!
    private var settingsWindow: NSWindow?
    private var tucked = false
    private var folderPanel: NSPanel?
    private var folderShown: String?
    private var clickMonitor: Any?
    private var awaySince: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 90),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        if let screen = NSScreen.screens.first { model.screenWidth = screen.visibleFrame.width }
        model.onResize = { [weak self] in DispatchQueue.main.async { self?.layoutPanel() } }
        model.onSettings = { [weak self] in self?.openSettings() }
        model.onFolder = { [weak self] id in self?.showFolder(id) }
        hosting = ClickThroughHostingView(rootView: DockView(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting

        buildMenu()
        model.start()
        layoutPanel()
        panel.orderFrontRegardless()
        if AppleDock.wanted { AppleDock.hide(); layoutSoon() }
        let watcher = Timer(timeInterval: 0.12, target: self, selector: #selector(checkAutoHide), userInfo: nil, repeats: true)
        RunLoop.main.add(watcher, forMode: .common)

        NotificationCenter.default.addObserver(self, selector: #selector(layoutPanel),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppleDock.restore()
    }

    // Le Dock d'Apple met un instant a se relancer : on se replace ensuite
    private func layoutSoon() {
        for delay in [1.0, 3.0] {
            perform(#selector(layoutPanel), with: nil, afterDelay: delay)
        }
    }

    // Masquage automatique : revient quand la souris touche le bas de l'ecran
    @objc private func checkAutoHide() {
        guard let screen = NSScreen.screens.first, panel.isVisible else { return }
        // Filet de securite : un glisser interrompu par le systeme se termine quand meme
        if model.motion.dragged != nil, NSEvent.pressedMouseButtons == 0 { model.endDrag() }
        let mouse = NSEvent.mouseLocation
        if !model.autoHide {
            if tucked { setTucked(false) }
            return
        }
        if tucked {
            let atBottom = mouse.y <= screen.frame.minY + 3 && mouse.y >= screen.frame.minY - 1
            if atBottom && mouse.x >= panel.frame.minX && mouse.x <= panel.frame.maxX { setTucked(false) }
            return
        }
        let zone = NSRect(x: panel.frame.minX, y: screen.frame.minY - 1,
                          width: panel.frame.width, height: panel.frame.maxY - screen.frame.minY + 1)
        if zone.contains(mouse) || model.motion.dragged != nil || folderPanel != nil {
            awaySince = nil
        } else if let since = awaySince {
            if Date().timeIntervalSince(since) > 0.6 { setTucked(true) }
        } else {
            awaySince = Date()
        }
    }

    private func setTucked(_ value: Bool) {
        tucked = value
        awaySince = nil
        panel.ignoresMouseEvents = value
        panel.animator().alphaValue = value ? 0 : 1
    }

    // Ouvre un dossier au-dessus du dock ; un second clic ou un clic ailleurs le ferme
    private func showFolder(_ id: String?) {
        let previous = folderShown
        closeFolder()
        guard let id = id, id != previous, let screen = NSScreen.screens.first else { return }
        let view = NSHostingView(rootView: FolderView(model: model, id: id, onClose: { [weak self] in
            DispatchQueue.main.async { self?.closeFolder() }
        }))
        let size = view.fittingSize
        let area = screen.visibleFrame
        let x = min(max(area.minX + 8, NSEvent.mouseLocation.x - size.width / 2), area.maxX - size.width - 8)
        let y = panel.frame.minY + max(56, model.layout.size) + 36
        let window = NSPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        folderPanel = window
        folderShown = id
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.closeFolder() }
        }
    }

    private func closeFolder() {
        if let monitor = clickMonitor { NSEvent.removeMonitor(monitor) }
        clickMonitor = nil
        folderPanel?.orderOut(nil)
        folderPanel = nil
        folderShown = nil
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 600),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Réglages de MyDock"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model, onAdd: { [weak self] in
                self?.chooseApp()
            }))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleReplace() {
        AppleDock.wanted.toggle()
        replaceItem.state = AppleDock.wanted ? .on : .off
        if AppleDock.wanted {
            panel.orderFrontRegardless()
            AppleDock.hide()
        } else {
            AppleDock.restore()
        }
        layoutSoon()
    }

    @objc private func layoutPanel() {
        guard let screen = NSScreen.screens.first else { return }
        if model.screenWidth != screen.visibleFrame.width { model.screenWidth = screen.visibleFrame.width }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let area = screen.visibleFrame
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.minY + 4,
                              width: size.width, height: size.height), display: true)
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "MyDock")
        let menu = NSMenu()
        add("Afficher ou masquer", #selector(togglePanel), to: menu)
        add("Réglages…", #selector(openSettings), to: menu)
        add("Ajouter une app…", #selector(chooseApp), to: menu)
        add("Rechercher une mise à jour…", #selector(checkUpdate), to: menu)
        replaceItem = add("Remplacer le Dock d'Apple", #selector(toggleReplace), to: menu)
        replaceItem.state = AppleDock.wanted ? .on : .off
        loginItem = add("Ouvrir au démarrage", #selector(toggleLogin), to: menu)
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add("Quitter MyDock", #selector(quit), to: menu)
        statusItem.menu = menu
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            closeFolder()
            panel.orderOut(nil)
            AppleDock.restore()
        } else {
            layoutPanel()
            panel.orderFrontRegardless()
            if AppleDock.wanted { AppleDock.hide(); layoutSoon() }
        }
    }

    @objc private func chooseApp() {
        let picker = NSOpenPanel()
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK { picker.urls.forEach { model.addApp($0) } }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func checkUpdate() { Updater.check(manual: true) }

    @objc private func quit() { NSApp.terminate(nil) }
}

@main
struct MyDockMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
SWIFT

cat > "$NEW/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>MyDock</string>
  <key>CFBundleExecutable</key><string>MyDock</string>
  <key>CFBundleIdentifier</key><string>local.mondock.app</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Pour afficher et piloter ta musique.</string>
</dict>
</plist>
PLIST

/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$NEW/Contents/Info.plist"

echo "Compilation en cours..."
if ! xcrun swiftc -O -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  "$TMP/MyDock.swift" -o "$NEW/Contents/MacOS/MyDock"; then
  echo "La compilation a echoue. Copie les lignes ci-dessus et envoie-les a Claude."
  exit 1
fi
# Identite stable d'une version a l'autre, pour que macOS garde les autorisations
codesign --force --sign - --identifier local.mondock.app \
  --requirements '=designated => identifier "local.mondock.app"' "$NEW"

pkill -x MonDock 2>/dev/null && sleep 1 || true
pkill -x MyDock 2>/dev/null && sleep 1 || true
rm -rf "$APP" "$HOME/Applications/MonDock.app"
mv "$NEW" "$APP"
open "$APP"
echo "C'est bon, MyDock est lance."
# FIN-MONDOCK
