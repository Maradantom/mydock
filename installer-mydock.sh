#!/bin/bash
# MyDock : compile et installe un second Dock avec widgets.
# Installe uniquement dans ~/Applications/MyDock.app
# Desinstaller : quitter MyDock (le Dock d'Apple revient) puis mettre ce fichier .app a la corbeille.
set -euo pipefail
BUILD=11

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
    @Published var waitingAccess = false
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
    private let badgeQueue = DispatchQueue(label: "mydock.badges")
    @Published var runningPinned: Set<String> = []
    @Published var extraApps: [String] = []
    @Published var screenWidth: CGFloat = 1440

    private var timers: [Timer] = []
    private let scriptQueue = DispatchQueue(label: "mydock.music")

    init() {
        let store = UserDefaults.standard
        // Reprend les reglages de l'ancien identifiant de l'app
        if store.object(forKey: "items") == nil, let old = store.persistentDomain(forName: "local.mondock.app") {
            for (key, value) in old { store.set(value, forKey: key) }
        }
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
            result.zones.append(isFolder(id) ? result.size * 0.32 : (isApp(id) ? result.size * 0.25 : 0))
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

    private static let themes: [(String, [String])] = [
        ("Musique", ["spotify", "soundcloud", "music", "musique", "deezer"]),
        ("Archi", ["sketchup", "layout", "style builder", "archicad", "autocad", "revit", "enscape", "twinmotion", "rhino"]),
        ("Adobe", ["adobe", "photoshop", "illustrator", "indesign", "lightroom"])
    ]

    // Nom propose pour un nouveau dossier, a changer en cliquant dessus
    private func folderName(_ paths: [String]) -> String {
        for (title, words) in DockModel.themes {
            let matches = paths.filter { path in
                let label = name(path).lowercased()
                return words.contains { label.contains($0) }
            }
            if matches.count == paths.count { return title }
        }
        return "Dossier"
    }

    // Range les apps connues par theme (au moins deux apps par dossier)
    func arrange() {
        let themes = DockModel.themes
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
        if running {
            unminimize(path)
        } else {
            launching = path
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                if self?.launching == path { self?.launching = nil }
            }
        }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path),
                                           configuration: NSWorkspace.OpenConfiguration(),
                                           completionHandler: nil)
    }

    // Si toutes les fenetres de l'app sont reduites, un clic en ressort une
    private func unminimize(_ path: String) {
        let id = bundleID(path)
        guard trusted, let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return }
        let pid = app.processIdentifier
        badgeQueue.async {
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 1)
            let windows = (DockModel.attribute(element, "AXWindows") as? [AXUIElement]) ?? []
            let reduced = windows.filter { (DockModel.attribute($0, "AXMinimized") as? Bool) == true }
            if let window = reduced.first, reduced.count == windows.count {
                _ = AXUIElementSetAttributeValue(window, "AXMinimized" as CFString, kCFBooleanFalse)
            }
        }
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
            } else if let folder = folder, isFolder(folder) {
                move(id, into: folder)
            } else if let other = folder {
                createFolder(folderName([other, id]), with: [other, id])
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

    var badgesOn: Bool { shows(.badges) && trusted }

    func setBadges(_ on: Bool) {
        setWidget(.badges, visible: on)
        waitingAccess = on && !trusted
        if waitingAccess { repairAccess() }
    }

    // Efface l'ancienne autorisation de MyDock (et de lui seul) puis la redemande :
    // une autorisation donnee a une version precedente peut rester cochee sans marcher
    func repairAccess() {
        badgeQueue.async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "Accessibility", "local.mydock.app"]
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
        if allowed && waitingAccess { waitingAccess = false }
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
    var zones: [CGFloat] = []   // partie centrale ou l'on peut deposer une app (0 : aucune)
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
    private var candidate: String?
    private var ticket = 0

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
        func zone(_ slot: Int) -> CGFloat {
            canEnterFolders ? frozen.zones[slot < origin ? slot : slot + 1] : 0
        }
        func margin(_ slot: Int) -> CGFloat {
            min(frozen.widths[slot < origin ? slot : slot + 1] * 0.25, shift * 0.4)
        }
        var slot = target
        while slot < others {
            let center = compactCenter(slot) + shift
            if x > center + (zone(slot) > 0 ? zone(slot) : -margin(slot)) { slot += 1 } else { break }
        }
        while slot > 0 {
            let center = compactCenter(slot - 1)
            if x < center + (zone(slot - 1) > 0 ? -zone(slot - 1) : margin(slot - 1)) { slot -= 1 } else { break }
        }
        var near: String? = nil
        if slot < others, abs(x - compactCenter(slot) - shift) < zone(slot) {
            near = frozen.ids[slot < origin ? slot : slot + 1]
        } else if slot > 0, abs(x - compactCenter(slot - 1)) < zone(slot - 1) {
            near = frozen.ids[slot - 1 < origin ? slot - 1 : slot]
        }
        if slot != target { target = slot }
        if near != candidate { hold(near) }
    }

    // Dossier : on y entre tout de suite. App : il faut rester dessus un instant, comme sur iPhone.
    private func hold(_ id: String?) {
        candidate = id
        ticket += 1
        let current = ticket
        if over != nil { over = nil }
        guard let id = id else { return }
        if id.hasPrefix("folder:") { over = id; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.ticket == current, self.dragged != nil else { return }
            self.over = id
        }
    }

    func offset(_ index: Int) -> CGFloat {
        if index == origin { return dragX - frozen.centers[index] }
        if index < origin { return index >= target ? shift : 0 }
        return index - 1 >= target ? 0 : -shift
    }

    func reset() {
        ticket += 1
        candidate = nil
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
final class FolderMotion: ObservableObject {
    @Published var opened = false
    @Published var mouse: CGPoint? = nil
    @Published var dragged: String? = nil
    @Published var shift: CGSize = .zero

    // Assez loin de sa place : l'app quitte le dossier
    var leaving: Bool { hypot(shift.width, shift.height) > 120 }
}

struct FolderView: View {
    @ObservedObject var model: DockModel
    @ObservedObject var motion: FolderMotion
    let id: String
    let onClose: () -> Void

    static let margin: CGFloat = 30
    private let cellWidth: CGFloat = 88
    private let cellHeight: CGFloat = 86
    private let spacing: CGFloat = 8

    var body: some View {
        let apps = model.folders[id]?.apps ?? []
        let columns = max(1, min(4, apps.count))
        let starts = Array(stride(from: 0, to: apps.count, by: columns))
        return VStack(spacing: 14) {
            Button(action: rename) {
                Text(model.name(id)).font(.system(size: 15, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help("Cliquer pour renommer")
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(starts, id: \.self) { start in
                    HStack(spacing: spacing) {
                        ForEach(Array(start..<min(start + columns, apps.count)), id: \.self) { index in
                            item(apps[index], center: center(index, columns))
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point): motion.mouse = point
                case .ended: motion.mouse = nil
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.2)))
        .shadow(color: Color.black.opacity(0.25), radius: 12, y: 5)
        .padding(FolderView.margin)
        .fixedSize()
        .scaleEffect(motion.opened ? 1 : 0.5, anchor: .bottom)
        .opacity(motion.opened ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { motion.opened = true }
        }
    }

    private func rename() {
        let current = model.name(id)
        onClose()
        if let name = Prompt.name("Nom du dossier", current: current) { model.rename(id, name) }
    }

    private func center(_ index: Int, _ columns: Int) -> CGPoint {
        CGPoint(x: CGFloat(index % columns) * (cellWidth + spacing) + cellWidth / 2,
                y: CGFloat(index / columns) * (cellHeight + spacing) + cellHeight / 2)
    }

    // Meme effet de vague que dans le dock
    private func scale(_ center: CGPoint) -> CGFloat {
        guard motion.dragged == nil, let mouse = motion.mouse else { return 1 }
        let distance = hypot(mouse.x - center.x, mouse.y - center.y)
        let radius: CGFloat = 130
        guard distance < radius else { return 1 }
        let wave = cos(Double(distance / radius) * Double.pi / 2)
        return 1 + 0.35 * CGFloat(wave * wave)
    }

    private func item(_ path: String, center: CGPoint) -> some View {
        let running = model.runningPinned.contains(path)
        let moving = motion.dragged == path
        let size = scale(center)
        return VStack(spacing: 4) {
            Image(nsImage: model.icon(path))
                .resizable()
                .interpolation(.high)
                .frame(width: 54, height: 54)
                .overlay(alignment: .topTrailing) { BadgeView(label: model.badge(path), side: 20) }
                .scaleEffect(size, anchor: .bottom)
                .animation(.interactiveSpring(response: 0.15, dampingFraction: 0.85), value: size)
            Text(model.name(path)).font(.system(size: 11)).lineLimit(1)
            Circle().fill(Color.primary.opacity(running ? 0.7 : 0)).frame(width: 4, height: 4)
        }
        .frame(width: cellWidth, height: cellHeight)
        .contentShape(Rectangle())
        .opacity(moving && motion.leaving ? 0.4 : 1)
        .offset(moving ? motion.shift : .zero)
        .zIndex(moving || size > 1.25 ? 1 : 0)
        .onTapGesture { launch(path, running) }
        .highPriorityGesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .global)
                .onChanged { value in
                    motion.dragged = path
                    motion.shift = value.translation
                }
                .onEnded { _ in
                    let leaving = motion.leaving
                    motion.dragged = nil
                    motion.shift = .zero
                    if leaving { model.takeOut(path, of: id); onClose() }
                }
        )
        .contextMenu {
            Button("Sortir du dossier") { model.takeOut(path, of: id); onClose() }
            if running { Button("Quitter l'app") { model.quitApp(path) } }
        }
        .accessibilityLabel(model.name(path))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { launch(path, running) }
    }

    private func launch(_ path: String, _ running: Bool) {
        model.open(path, running: running)
        onClose()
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
                    if widget == .pomodoro {
                        ForEach([15, 25, 45, 60], id: \.self) { minutes in
                            Button("\(minutes) minutes") { model.pomodoroMinutes = minutes }
                        }
                        Divider()
                    }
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

    var body: some View {
        Form {
            Section {
                Slider(value: $model.size, in: 28...80, label: { Text("Taille") })
                Slider(value: $model.zoom, in: 1...2.2, label: { Text("Agrandissement") })
                Toggle("Masquer automatiquement", isOn: $model.autoHide)
                Toggle("Pastilles de notification", isOn: Binding(
                    get: { model.badgesOn },
                    set: { model.setBadges($0) }
                ))
                if model.waitingAccess {
                    Text("Dernière étape : active MyDock dans la fenêtre Accessibilité de macOS. L'interrupteur s'allumera tout seul.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                DisclosureGroup("Widgets") {
                    ForEach(DockWidget.allCases.filter { $0 != .badges }) { widget in
                        Toggle(widget.title, isOn: Binding(
                            get: { model.shows(widget) },
                            set: { model.setWidget(widget, visible: $0) }
                        ))
                    }
                }
                DisclosureGroup("Plus d'options") {
                    Toggle("Mises à jour automatiques", isOn: $model.autoUpdate)
                    Button("Remettre l'ordre du Dock d'Apple") { model.restoreOrder() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 420)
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
              script.contains("\n# FIN-MYDOCK\n"),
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
        let file = NSTemporaryDirectory() + "mydock-\(latest).sh"
        let log = NSHomeDirectory() + "/Library/Logs/MyDock.log"
        do {
            try script.write(toFile: file, atomically: true, encoding: .utf8)
            // Groupe de processus a part : l'installation survit a la fermeture de MyDock
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-c", "set -m; nohup /bin/bash \"$1\" > \"$2\" 2>&1 < /dev/null &", "mydock", file, log]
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
        // Les fenetres reduites rejoignent l'icone de leur app, et non le bord droit du Dock cache
        if !store.bool(forKey: "minimizeSaved") {
            store.set((read("minimize-to-application") as? NSNumber)?.boolValue ?? false, forKey: "oldMinimize")
            store.set(true, forKey: "minimizeSaved")
        }
        write("minimize-to-application", NSNumber(value: true))
        write("autohide", NSNumber(value: true))
        write("autohide-delay", NSNumber(value: 1000.0))
        restart()
    }

    static func restore() {
        guard store.bool(forKey: "dockSaved") else { return }
        if store.bool(forKey: "minimizeSaved") {
            write("minimize-to-application", NSNumber(value: store.bool(forKey: "oldMinimize")))
            store.set(false, forKey: "minimizeSaved")
        }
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
        let view = NSHostingView(rootView: FolderView(model: model, motion: FolderMotion(), id: id, onClose: { [weak self] in
            DispatchQueue.main.async { self?.closeFolder() }
        }))
        let size = view.fittingSize
        let area = screen.visibleFrame
        let x = min(max(area.minX + 8, NSEvent.mouseLocation.x - size.width / 2), area.maxX - size.width - 8)
        let y = panel.frame.minY + max(56, model.layout.size) + 36 - FolderView.margin
        let window = NSPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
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
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 420),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Réglages de MyDock"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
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
        // Meme dessin que l'icone de l'app, en version barre des menus
        let symbol = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            for (x, side) in [(CGFloat(0.5), CGFloat(4)), (5.5, 7), (13.5, 4)] {
                NSBezierPath(roundedRect: NSRect(x: x, y: 6.5, width: side, height: side), xRadius: 1.3, yRadius: 1.3).fill()
            }
            NSBezierPath(roundedRect: NSRect(x: 0.5, y: 3, width: 17, height: 1.8), xRadius: 0.9, yRadius: 0.9).fill()
            return true
        }
        symbol.isTemplate = true
        symbol.accessibilityDescription = "MyDock"
        statusItem.button?.image = symbol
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
  <key>CFBundleIconFile</key><string>MyDock</string>
  <key>CFBundleIdentifier</key><string>local.mydock.app</string>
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

mkdir -p "$NEW/Contents/Resources"
base64 -D > "$NEW/Contents/Resources/MyDock.icns" <<'ICONE'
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
BgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBjWJ/x9mN6wFJmpYSgAAAABJRU5ErkJggmljMDkAAJXXiVBORw0KGgoAAAANSUhEUgAAAgAAAAIACAYAAAD0
eNT6AACVlklEQVR42uy9d5xkWV33/znhhgqdp3vCTt6c8y6wyxI2iRIkKfqoIKA+j4+KioIBMD5BxYQ+/lBQDOQlCQhL2rzLbM55dnbSTuzcXeHee875/v64
t6qrq6u6e2Z6Zjp83/O6dHVNYPvWuef7Od8IMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzD
MAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzD
MAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzDMAzD
MAzDMAzDMAzDMAzDMCcZwbeAabEWxCxrhNcMwyxeaJbvaZY/x7AAYFbQZy4arlbv8xphmOUlCKjhe2rzHgsDFgDMMvt8ZRvD304MtBMMDMMsLcNPbX6vleFv
fs+xt4AFALN0DX7tkm0MvZzFM1B7TbxOGGbJigAxy2m/hmsjDFyL1+wlYAHALKLPbzajL+Z54m8XCgAAFAoFybeaYZYWpVLJzeIRaOcBaOURoAaPQKv3GBYA
zEk65cs5DL6YRQjIQqEgACCXy8kwDGUYhoKIRLVapUqlQsOVCqFSad4ceN0wzOI98af7RC4nenM5kcvlRBiGAgCiKHLVatWVy2USQlCpVKKmk347L8BsYsBx
uIAFAHP8Pys5x9dWp/+6WCgUCiKXy8nu7m5FRGLfyIirDA+7hgfYZBcAeAA0AG9gYCBYs2aNLhZ9oXVe5rUWXsETgM+fCsOcdGIkpYTKxpAxZTc5GdOBA7vM
oUNjEYAke6bjbD9Q2XOtAMhcrleuW9cjhRA0OjpqK5WKy0TBfDwArsVr1yQoGBYAzDG6+BsNvWx6X7Yx/DKfz4ve3l4VBIEcGRlxw6mxNwCi7AEtnnPOOYVL
Ljmv8OpXvmr1ltPOWD+watW6YkfHmjAMu33f69RadWutVymliwB5UioFCA1ACyEE8XPOMCdxgxAgIkqfazLOWQuIxDk7kSTJkDF2NI7j8TiKRsvlytDIyOD+
3bv2vHTnPXe9dOutd40/9dRTJQClbM/wAehcLifXrVsnoyhyw8PDtlwutzrlu3kIAGIxwAKAOfrTvmxQ7a2M/rSvhUJBhGGouru71b59+6hSqdSUfwKgeN01
13T/7Lt+dsv5F11wdl9P35aOjo6tYS5/tufpfiFkoLSv+dYzzPLG2tiRc9U4SQ5FlcrTExOlHSMjgzsfeuTRp7746c/tvPmWW8YATGSeAj+Xy+l169aJmocg
EwS2jfFvJQbYK8ACgJnn56EajHzjiV618gjk83kZhqHq6emRL7zwgsuMfQQg97M/+7Nr3/nOn75w6+at53d295zTUSxerLVeJZWn0DJ86Mg5OIDSB5VIECAE
ACIS00N8vHQYBouu6i99LoUQlCUEEKZeC0BIKaVo9fxam1hrktFKufro8PDgoztf3Pnov3/m3x//13/9zIHMS+ABCLZu3ari0VE7XK3acrk8l/FvFgKWhQAL
AGY6co5rxsm/t7dXdXd3qx07dtjslG9OO+203g984DdPu+bqa165es3aywuF3JWen+tq3iiccw4gB5AAQRC5mnEXqe0n1L6mUoCfV4ZZkgECkW3zQjR+pVQk
SIIApd8LKaWUzSYhiavjlUrloUOHD967bdu99/yfP/yTp5564YWh7EASbN26VY2Ojtrh4WHbxui38gQ0XgwLADb88xEAuVxOre3u1vtGRqharVYBmI0DAz1/
+w//cMGll1/8owP9A6/RfrhZKd3gyrfkHGxq5EmCCCASgAPR1GF/ZgIvLw2GWZ4NAaeebSEEILJtRgiCEBBCOkCQlFCAElMeAuPiqPLi4ODhWx575Invve83
f/PhF1IxoAGEW7duFfv37zeVSqXxpO/meTEsAFac4VdNJ3zV6nVvb68OgkDu37/fAKgCyH3+8/9+ycuuePmPDKweeE0Q5s+SUoupE7612SleEjkBciCyDcae
+KNnGKZlBWEqChQgZOYlkA4ApJSq1juMyCGulrcfPHjwlnu23f2Nn/qpdz4KYBJAbu3atbqWQJgJgZonwGJmToBrep9hAbBiYvxqtpN/T0+PBiBGRkYiAObt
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
1wGgxzQBERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERER
ERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERHRUf8HI0LDAf0ssQoAAAAASUVORK5CYII=
ICONE

echo "Compilation en cours..."
if ! xcrun swiftc -O -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  "$TMP/MyDock.swift" -o "$NEW/Contents/MacOS/MyDock"; then
  echo "La compilation a echoue. Copie les lignes ci-dessus et envoie-les a Claude."
  exit 1
fi
# Identite stable d'une version a l'autre, pour que macOS garde les autorisations
codesign --force --sign - --identifier local.mydock.app \
  --requirements '=designated => identifier "local.mydock.app"' "$NEW"

pkill -x MyDock 2>/dev/null && sleep 1 || true
rm -rf "$APP" "$HOME/Applications/MonDock.app"
# Retire les autorisations laissees par l'ancien identifiant de l'app
tccutil reset All local.mondock.app >/dev/null 2>&1 || true
mv "$NEW" "$APP"
touch "$APP"
open "$APP"
echo "C'est bon, MyDock est lance."
# FIN-MYDOCK
# La ligne suivante est encore attendue par la version 10. A retirer ensuite.
# FIN-MONDOCK
