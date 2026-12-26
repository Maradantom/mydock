#!/bin/bash
# MyDock : compile et installe un second Dock avec widgets.
# Installe uniquement dans ~/Applications/MyDock.app (remplace l'ancien MonDock.app)
# L'identifiant interne reste local.mondock.app pour garder les reglages.
# Desinstaller : quitter MyDock (le Dock d'Apple revient) puis mettre ce fichier .app a la corbeille.
set -euo pipefail
BUILD=9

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

// MARK: - Reglages faciles a changer
let latitude = 45.76   // Lyon
let longitude = 4.84

// MARK: - Fonctionnalites activables
enum DockWidget: String, CaseIterable, Identifiable {
    case clock, weather, music, pomodoro, battery, trash, downloads, screenshot, badges

    var id: String { rawValue }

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
    @Published var apps: [String] = []
    @Published var temperature = "--"
    @Published var weatherSymbol = "cloud"
    @Published var battery: Int? = nil
    @Published var charging = false
    @Published var player: String? = nil
    @Published var track = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var pomodoroEnd: Date? = nil
    @Published var mouseX: CGFloat? = nil
    @Published var dragged: String? = nil
    @Published var dragX: CGFloat = 0
    @Published var dragOutside = false
    @Published var launching: String? = nil
    @Published var hiddenWidgets: Set<String> = ["downloads", "screenshot"]
    @Published var size: Double = 46 { didSet { UserDefaults.standard.set(size, forKey: "size") } }
    @Published var zoom: Double = 1.6 { didSet { UserDefaults.standard.set(zoom, forKey: "zoom") } }
    @Published var autoHide = false { didSet { UserDefaults.standard.set(autoHide, forKey: "autoHide") } }
    @Published var autoUpdate = true { didSet { UserDefaults.standard.set(autoUpdate, forKey: "autoUpdate") } }
    @Published var pomodoroMinutes = 25 { didSet { UserDefaults.standard.set(pomodoroMinutes, forKey: "pomodoro") } }
    @Published var badges: [String: String] = [:]
    @Published var folders: [String: AppFolder] = [:]
    @Published var dropFolder: String? = nil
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
        if let saved = UserDefaults.standard.stringArray(forKey: "apps") {
            apps = saved
        } else {
            apps = [
                "/System/Library/CoreServices/Finder.app",
                "/Applications/Safari.app",
                "/Applications/Google Chrome.app",
                "/Applications/Claude.app",
                "/Applications/Spotify.app",
                "/System/Applications/Mail.app",
                "/System/Applications/Notes.app"
            ].filter { FileManager.default.fileExists(atPath: $0) }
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

    var rowItems: [RowItem] {
        var items: [RowItem] = apps.map { RowItem.app($0, true) }
        if !extraApps.isEmpty {
            items.append(.separator)
            items += extraApps.map { RowItem.app($0, false) }
        }
        if shows(.trash) { items.append(.trash) }
        return items
    }

    // Taille reelle : les icones retrecissent s'il y en a trop pour l'ecran.
    // Mode compact : espaces reduits et musique sans titre, pour garder des icones lisibles.
    var compact: Bool { fittedSize(gap: 10, musicWidth: DockWidget.music.width) < min(CGFloat(size), 36) }
    var gap: CGFloat { compact ? 6 : 10 }
    var musicWidth: CGFloat { compact ? 94 : DockWidget.music.width }
    var appSize: CGFloat { fittedSize(gap: gap, musicWidth: musicWidth) }

    private func fittedSize(gap: CGFloat, musicWidth: CGFloat) -> CGFloat {
        var used: CGFloat = 90
        for widget in DockWidget.allCases where shows(widget) && widget != .trash && widget != .badges {
            if widget == .music {
                if musicVisible { used += musicWidth + gap }
            } else if widget != .battery || batteryVisible {
                used += widget.width + gap
            }
        }
        let count = CGFloat(max(1, apps.count + extraApps.count + 1))
        return min(CGFloat(size), max(20, (screenWidth - used) / count - gap))
    }

    // Change des que la largeur ou la hauteur du dock doit changer
    var layoutKey: String {
        "\(apps.count)|\(extraApps.count)|\(appSize)|\(compact)|\(zoom)|\(musicVisible)|\(batteryVisible)|\(hiddenWidgets.sorted())"
    }

    func icon(_ path: String) -> NSImage {
        if let image = icons[path] { return image }
        let image: NSImage
        if let folder = folders[path] {
            image = folderIcon(folder)
        } else {
            image = NSWorkspace.shared.icon(forFile: path)
            image.size = NSSize(width: 256, height: 256)
        }
        icons[path] = image
        return image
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
    func isFolder(_ path: String) -> Bool { path.hasPrefix("folder:") }

    func name(_ path: String) -> String {
        if let folder = folders[path] { return folder.name }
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
        let position = apps.firstIndex(of: first) ?? apps.count
        folders[id] = AppFolder(name: name, apps: [])
        apps.insert(id, at: position)
        paths.forEach { move($0, into: id) }
    }

    func move(_ path: String, into id: String) {
        guard !isFolder(path), folders[id] != nil else { return }
        apps.removeAll { $0 == path }
        for key in Array(folders.keys) { folders[key]?.apps.removeAll { $0 == path } }
        folders[id]?.apps.append(path)
        removeEmptyFolders()
        saveFolders()
    }

    func takeOut(_ path: String, of id: String) {
        folders[id]?.apps.removeAll { $0 == path }
        let position = (apps.firstIndex(of: id) ?? apps.count - 1) + 1
        apps.insert(path, at: min(max(0, position), apps.count))
        removeEmptyFolders()
        saveFolders()
    }

    func dissolve(_ id: String) {
        guard let folder = folders[id], let position = apps.firstIndex(of: id) else { return }
        apps.remove(at: position)
        apps.insert(contentsOf: folder.apps, at: position)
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
            apps.removeAll { $0 == id }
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
        apps = paths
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
        apps = sorted.map { $0.element }
        saveFolders()
        UserDefaults.standard.set(true, forKey: "orderRestored")
    }

    // Reorganiser
    private func saveApps() { UserDefaults.standard.set(apps, forKey: "apps") }

    func drag(_ path: String, to x: CGFloat, outside: Bool) {
        guard let index = apps.firstIndex(of: path) else { return }
        dragged = path
        dragX = x
        dragOutside = outside
        let position = x / (appSize + gap)
        let target = min(apps.count - 1, max(0, Int(position)))
        var over: String? = nil
        if target != index, isFolder(apps[target]), !isFolder(path) {
            // Au milieu d'un dossier : on range dedans. Au-dela : on passe a cote.
            let inside = position - CGFloat(target)
            let passed = index < target ? inside > 0.8 : inside < 0.2
            if !passed { over = apps[target] }
        }
        if dropFolder != over { dropFolder = over }
        if over == nil, target != index {
            apps.remove(at: index)
            apps.insert(path, at: target)
        }
    }

    func endDrag() {
        guard let path = dragged else { return }
        let remove = dragOutside
        let folder = dropFolder
        dropFolder = nil
        dragged = nil
        dragOutside = false
        mouseX = nil
        if remove {
            removeApp(path)
        } else if let folder = folder {
            move(path, into: folder)
        } else {
            saveApps()
        }
    }

    func shift(_ path: String, by step: Int) {
        guard let index = apps.firstIndex(of: path), apps.indices.contains(index + step) else { return }
        apps.swapAt(index, index + step)
        saveApps()
    }

    private func bundleID(_ path: String) -> String {
        if let id = bundleIDs[path] { return id }
        let id = Bundle(path: path)?.bundleIdentifier ?? path
        bundleIDs[path] = id
        return id
    }

    func refreshRunning() {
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

    func updateBadges() {
        guard shows(.badges), AXIsProcessTrusted(),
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
        if shows(.badges), !AXIsProcessTrusted(), !UserDefaults.standard.bool(forKey: "askedAccess") {
            UserDefaults.standard.set(true, forKey: "askedAccess")
            askAccess()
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
        apps.append(url.path)
        UserDefaults.standard.set(apps, forKey: "apps")
        refreshRunning()
    }

    func removeApp(_ path: String) {
        // Un dossier retire rend ses apps au dock
        if isFolder(path) { dissolve(path); return }
        apps.removeAll { $0 == path }
        UserDefaults.standard.set(apps, forKey: "apps")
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
enum RowItem: Hashable {
    case app(String, Bool)
    case separator
    case trash
}

// Position au repos et agrandissement de chaque icone (effet de vague)
struct Wave {
    var centers: [CGFloat] = []
    var scales: [CGFloat] = []
    var offsets: [CGFloat] = []
    var left: CGFloat = 0
    var right: CGFloat = 0

    init(items: [RowItem], size: CGFloat, zoom: CGFloat, gap: CGFloat, mouse: CGFloat?) {
        var x: CGFloat = 0
        var starts: [CGFloat] = []
        var extras: [CGFloat] = []
        let radius = size * 2.5
        for item in items {
            let width: CGFloat = item == .separator ? 1 : size
            let center = x + width / 2
            var scale: CGFloat = 1
            if let mouse = mouse, item != .separator, abs(mouse - center) < radius {
                let wave = cos(Double(abs(mouse - center) / radius) * Double.pi / 2)
                scale = 1 + (zoom - 1) * CGFloat(wave * wave)
            }
            starts.append(x)
            centers.append(center)
            scales.append(scale)
            extras.append(width * (scale - 1))
            x += width + gap
        }
        if let mouse = mouse {
            for index in items.indices {
                let width: CGFloat = items[index] == .separator ? 1 : size
                let part = min(1, max(0, (mouse - starts[index]) / width))
                left += extras[index] * part
            }
        }
        var before: CGFloat = 0
        for index in items.indices {
            offsets.append(before + extras[index] / 2 - left)
            before += extras[index]
        }
        right = before - left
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
    let onResize: () -> Void
    let onSettings: () -> Void
    let onFolder: (String?) -> Void

    private var gap: CGFloat { model.gap }
    private var zoom: CGFloat { CGFloat(model.zoom) }
    private var tileHeight: CGFloat { min(56, max(36, model.appSize)) }
    private var headroom: CGFloat { model.appSize * (zoom - 1) + 36 }
    private var sideMargin: CGFloat { model.appSize * (zoom - 1) * 1.6 + 12 }

    var body: some View {
        let items = model.rowItems
        let mouse = model.dragged == nil ? model.mouseX : nil
        let wave = Wave(items: items, size: model.appSize, zoom: zoom, gap: gap, mouse: mouse)
        return HStack(alignment: .bottom, spacing: gap) {
            leftWidgets.offset(x: -wave.left)
            row(items, wave).zIndex(1)
            rightWidgets.offset(x: wave.right)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.2)))
                .contentShape(Rectangle())
                .contextMenu { Button("Réglages de MyDock…", action: onSettings) }
                .padding(.leading, -wave.left)
                .padding(.trailing, -wave.right)
        }
        .animation(.easeOut(duration: 0.12), value: model.mouseX)
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach { model.addApp($0) }
            return true
        }
        .padding(.top, headroom)
        .padding(.horizontal, sideMargin)
        .padding(.bottom, 4)
        .fixedSize()
        .onChange(of: model.layoutKey) { onResize() }
    }

    // Rangee d'icones
    private func row(_ items: [RowItem], _ wave: Wave) -> some View {
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                cell(item, index: index, wave: wave)
            }
        }
        .padding(.top, headroom)
        .contentShape(Rectangle())
        .coordinateSpace(name: "row")
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let point):
                // On n'agrandit que si la souris est entree par le dock lui-meme
                if model.mouseX != nil || point.y >= headroom - 6 { model.mouseX = point.x }
            case .ended:
                model.mouseX = nil
            }
        }
        .padding(.top, -headroom)
    }

    @ViewBuilder
    private func cell(_ item: RowItem, index: Int, wave: Wave) -> some View {
        switch item {
        case .app(let path, let pinned):
            appIcon(path, pinned: pinned, index: index, wave: wave)
        case .separator:
            Rectangle().fill(Color.primary.opacity(0.25))
                .frame(width: 1, height: model.appSize)
                .offset(x: wave.offsets[index])
        case .trash:
            trash
                .scaleEffect(wave.scales[index], anchor: .bottom)
                .offset(x: wave.offsets[index])
        }
    }

    private func isUnderMouse(_ index: Int, _ wave: Wave) -> Bool {
        guard model.dragged == nil, let mouse = model.mouseX else { return false }
        return abs(mouse - wave.centers[index]) <= (model.appSize + gap) / 2
    }

    private func appIcon(_ path: String, pinned: Bool, index: Int, wave: Wave) -> some View {
        let running = !pinned || model.runningPinned.contains(path)
        let dragging = model.dragged == path
        let shift: CGFloat = dragging ? model.dragX - wave.centers[index] : wave.offsets[index]
        let onTop = dragging || isUnderMouse(index, wave)
        let name = model.name(path)
        return decorated(path, name: name, running: running, index: index, wave: wave)
            .background {
                if model.dropFolder == path {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.5))
                }
            }
            .opacity(dragging && model.dragOutside ? 0.35 : 1)
            .offset(x: shift)
            .zIndex(onTop ? 1 : 0)
            .onTapGesture { tap(path, running: running) }
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .named("row"))
                    .onChanged { value in
                        guard pinned else { return }
                        model.drag(path, to: value.location.x, outside: value.location.y < -30)
                    }
                    .onEnded { _ in model.endDrag() }
            )
            .dropDestination(for: URL.self) { urls, _ in
                model.drop(urls, on: path)
                return true
            }
            .contextMenu { menu(path, pinned: pinned, running: running) }
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tap(path, running: running) }
    }

    private func tap(_ path: String, running: Bool) {
        if model.isFolder(path) {
            onFolder(path)
        } else {
            onFolder(nil)
            model.open(path, running: running)
        }
    }

    @ViewBuilder
    private func menu(_ path: String, pinned: Bool, running: Bool) -> some View {
        if model.isFolder(path) {
            Button("Renommer…") {
                if let name = Prompt.name("Nom du dossier", current: model.name(path)) { model.rename(path, name) }
            }
            Button("Défaire le dossier") { onFolder(nil); model.dissolve(path) }
        } else {
            Menu("Mettre dans un dossier") {
                ForEach(model.folderIDs, id: \.self) { id in
                    Button(model.name(id)) { model.move(path, into: id) }
                }
                Button("Nouveau dossier…") {
                    if let name = Prompt.name("Nom du nouveau dossier") { model.createFolder(name, with: [path]) }
                }
            }
            if pinned {
                Button("Retirer du dock") { model.removeApp(path) }
            } else {
                Button("Garder dans le dock") { model.addApp(URL(fileURLWithPath: path)) }
            }
            Button("Afficher dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
            if running { Button("Quitter l'app") { model.quitApp(path) } }
        }
        Divider()
        Button("Réglages de MyDock…", action: onSettings)
    }

    private func bouncingImage(_ path: String, scale: CGFloat) -> some View {
        let bouncing = model.launching == path
        let lift: CGFloat = bouncing ? -14 : 0
        let motion: Animation = bouncing
            ? Animation.easeInOut(duration: 0.3).repeatForever(autoreverses: true)
            : Animation.easeOut(duration: 0.2)
        return Image(nsImage: model.icon(path))
            .resizable()
            .frame(width: model.appSize, height: model.appSize)
            .contentShape(Rectangle())
            .overlay(alignment: .topTrailing) { BadgeView(label: model.badge(path), side: max(12, model.appSize * 0.38)) }
            .scaleEffect(scale, anchor: .bottom)
            .offset(y: lift)
            .animation(motion, value: bouncing)
    }

    private func decorated(_ path: String, name: String, running: Bool, index: Int, wave: Wave) -> some View {
        let scale = wave.scales[index]
        let labelLift: CGFloat = -(model.appSize * (scale - 1)) - 28
        return bouncingImage(path, scale: scale)
            .overlay(alignment: .bottom) {
                Circle().fill(Color.primary.opacity(running ? 0.7 : 0))
                    .frame(width: 4, height: 4)
                    .offset(y: 7)
            }
            .overlay(alignment: .top) {
                if isUnderMouse(index, wave) {
                    Text(name)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .offset(y: labelLift)
                        .allowsHitTesting(false)
                }
            }
    }

    private var trash: some View {
        Image(nsImage: NSImage(named: NSImage.trashEmptyName) ?? NSImage())
            .resizable()
            .frame(width: model.appSize, height: model.appSize)
            .contentShape(Rectangle())
            .onTapGesture { model.openFolder(".Trash") }
            .dropDestination(for: URL.self) { urls, _ in
                NSWorkspace.shared.recycle(urls, completionHandler: nil)
                return true
            }
            .accessibilityLabel("Corbeille")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.openFolder(".Trash") }
    }

    // Widgets
    private var leftWidgets: some View {
        HStack(spacing: gap) {
            if model.shows(.clock) { clock }
            if model.shows(.weather) { weather }
        }
    }

    private var rightWidgets: some View {
        HStack(spacing: gap) {
            if model.musicVisible { music }
            if model.shows(.pomodoro) { pomodoro }
            if model.batteryVisible { battery }
            if model.shows(.downloads) {
                tool("arrow.down.circle.fill", "Téléchargements") { model.openFolder("Downloads") }
            }
            if model.shows(.screenshot) {
                tool("camera.viewfinder", "Capture d'écran") {
                    model.open("/System/Applications/Utilities/Screenshot.app", running: true)
                }
            }
        }
    }

    private func tool(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Tile(width: DockWidget.downloads.width, height: tileHeight) {
                Image(systemName: symbol).font(.system(size: 19))
            }
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var clock: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { context in
            Tile(width: DockWidget.clock.width, height: tileHeight) {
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
        Tile(width: DockWidget.weather.width, height: tileHeight) {
            HStack(spacing: 5) {
                Image(systemName: model.weatherSymbol).symbolRenderingMode(.multicolor)
                Text(model.temperature).font(.system(size: 15, weight: .medium, design: .rounded))
            }
            .lineLimit(1)
        }
    }

    private var music: some View {
        Tile(width: model.musicWidth, height: tileHeight) {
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
                Tile(width: DockWidget.pomodoro.width, height: tileHeight) {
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
        Tile(width: DockWidget.battery.width, height: tileHeight) {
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
            Section("Apps") {
                ForEach(model.apps, id: \.self) { path in appRow(path) }
                Button("Ajouter une app…", action: onAdd)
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
            Button { model.removeApp(path) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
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
        hosting = ClickThroughHostingView(rootView: DockView(
            model: model,
            onResize: { [weak self] in DispatchQueue.main.async { self?.layoutPanel() } },
            onSettings: { [weak self] in self?.openSettings() },
            onFolder: { [weak self] id in self?.showFolder(id) }
        ))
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
        if zone.contains(mouse) || model.dragged != nil || folderPanel != nil {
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
        let y = panel.frame.minY + max(56, model.appSize) + 36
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
