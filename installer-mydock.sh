#!/bin/bash
# MyDock : compile et installe un second Dock avec widgets.
# Installe uniquement dans ~/Applications/MyDock.app
# Desinstaller : quitter MyDock (le Dock d'Apple revient) puis mettre ce fichier .app a la corbeille.
set -euo pipefail
BUILD=12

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

// MARK: - Langue
var appLanguage = "fr"

func tr(_ text: String) -> String {
    appLanguage == "en" ? (english[text] ?? text) : text
}

private let english: [String: String] = [
    "Heure et date": "Clock and date",
    "Météo": "Weather",
    "Musique": "Music",
    "Batterie": "Battery",
    "Corbeille": "Trash",
    "Téléchargements": "Downloads",
    "Capture d'écran": "Screenshot",
    "Pastilles de notification": "Notification badges",
    "Annuler": "Cancel",
    "Dossier": "Folder",
    "Rien en lecture": "Nothing playing",
    "Cliquer pour renommer": "Click to rename",
    "Nom du dossier": "Folder name",
    "Sortir du dossier": "Remove from folder",
    "Quitter l'app": "Quit app",
    "Ajouter un séparateur": "Add separator",
    "Réglages de MyDock…": "MyDock settings…",
    "Masquer": "Hide",
    "Retirer le séparateur": "Remove separator",
    "Renommer…": "Rename…",
    "Défaire le dossier": "Ungroup folder",
    "Mettre dans un dossier": "Move to folder",
    "Nouveau dossier…": "New folder…",
    "Nom du nouveau dossier": "New folder name",
    "Retirer du dock": "Remove from dock",
    "Garder dans le dock": "Keep in dock",
    "Afficher dans le Finder": "Show in Finder",
    "Précédent": "Previous",
    "Suivant": "Next",
    "Pomodoro : cliquer pour lancer ou arrêter": "Pomodoro: click to start or stop",
    "Taille": "Size",
    "Agrandissement": "Magnification",
    "Masquer automatiquement": "Hide automatically",
    "Dernière étape : active MyDock dans la fenêtre Accessibilité de macOS. L'interrupteur s'allumera tout seul.": "Last step: turn on MyDock in the macOS Accessibility window. This switch will then turn on by itself.",
    "Plus d'options": "More options",
    "Mises à jour automatiques": "Automatic updates",
    "Remettre l'ordre du Dock d'Apple": "Restore the Apple Dock order",
    "Impossible de vérifier les mises à jour pour le moment.": "Can't check for updates right now.",
    "Afficher ou masquer": "Show or hide",
    "Réglages…": "Settings…",
    "Ajouter une app…": "Add an app…",
    "Rechercher une mise à jour…": "Check for updates…",
    "Remplacer le Dock d'Apple": "Replace the Apple Dock",
    "Ouvrir au démarrage": "Open at login",
    "Quitter MyDock": "Quit MyDock",
    "Réglages de MyDock": "MyDock settings",
    "MyDock est à jour (version %d).": "MyDock is up to date (version %d).",
    "La version %d s'installe. MyDock va redémarrer tout seul.": "Installing version %d. MyDock will restart by itself.",
    "Ensoleillé": "Sunny",
    "Éclaircies": "Partly cloudy",
    "Brouillard": "Fog",
    "Bruine": "Drizzle",
    "Pluie": "Rain",
    "Averses": "Showers",
    "Neige": "Snow",
    "Orage": "Storm",
    "Couvert": "Cloudy",
    "Ressenti": "Feels",
    "Terminé": "Done",
    "Heure du Mac": "Mac time",
    "Revenir à l'heure du Mac": "Back to Mac time",
    "Style": "Style",
    "Numérique": "Digital",
    "Aiguilles": "Analog",
    "Format": "Format",
    "Afficher la date": "Show date",
    "Afficher les secondes": "Show seconds",
    "Unités": "Units",
    "Temps qu'il fait": "Conditions",
    "Minimum et maximum": "High and low",
    "Température ressentie": "Feels-like temperature",
    "Vent": "Wind",
    "App": "App",
    "Titre et artiste": "Title and artist",
    "Boutons précédent et suivant": "Previous and next buttons",
    "Le titre s'affiche quand il y a assez de place dans le dock.": "The title shows when the dock has enough room.",
    "Travail": "Work",
    "Enchaîner avec une pause": "Follow with a break",
    "Pause": "Break",
    "Son à la fin": "Sound at the end",
    "Icône": "Icon",
    "Anneau": "Ring",
    "Pourcentage": "Percentage",
    "Temps restant": "Time remaining",
    "Lieu": "Location",
    "Chercher une ville": "Search for a city",
    "Langue": "Language",
    "Automatique": "Automatic",
    "Modifier le widget…": "Edit widget…"
]

// MARK: - Reglages des widgets
struct WidgetSettings: Codable, Equatable {
    var clockStyle = "digital"
    var clockFormat = "auto"
    var clockZone = ""
    var clockCity = ""
    var clockDate = true
    var clockSeconds = false
    var weatherCity = "Lyon"
    var weatherLatitude = 45.76
    var weatherLongitude = 4.84
    var weatherUnits = "metric"
    var weatherCondition = false
    var weatherRange = false
    var weatherFeels = false
    var weatherWind = false
    var musicPlayer = "auto"
    var musicTitle = true
    var musicSkip = true
    var pomodoroSound = true
    var pomodoroBreak = false
    var pomodoroBreakMinutes = 5
    var batteryStyle = "icon"
    var batteryPercent = true
    var batteryTime = false

    // Les options ajoutees par une version future prennent leur valeur par defaut
    static func load() -> WidgetSettings {
        let base = WidgetSettings()
        guard let saved = UserDefaults.standard.data(forKey: "widgetSettings"),
              let savedValues = try? JSONSerialization.jsonObject(with: saved) as? [String: Any],
              let defaults = try? JSONEncoder().encode(base),
              var values = try? JSONSerialization.jsonObject(with: defaults) as? [String: Any] else { return base }
        for (key, value) in savedValues { values[key] = value }
        guard let merged = try? JSONSerialization.data(withJSONObject: values),
              let result = try? JSONDecoder().decode(WidgetSettings.self, from: merged) else { return base }
        return result
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: "widgetSettings") }
    }
}

struct WeatherNow: Equatable {
    var degrees: Double
    var code: Int
    var feels: Double?
    var wind: Double?
    var high: Double?
    var low: Double?
}

struct City: Identifiable, Equatable {
    let id: Int
    let name: String
    let detail: String
    let latitude: Double
    let longitude: Double
    let zone: String
}

// Recherche de ville (Open-Meteo, sans compte)
final class EditorState: ObservableObject {
    @Published var opened = false
    @Published var query = ""
    @Published var results: [City] = []
    private var ticket = 0

    func search() {
        ticket += 1
        let current = ticket
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count > 1 else { results = []; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.ticket == current else { return }
            self.fetch(text, current)
        }
    }

    private func fetch(_ text: String, _ current: Int) {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [
            URLQueryItem(name: "name", value: text),
            URLQueryItem(name: "count", value: "4"),
            URLQueryItem(name: "language", value: appLanguage)
        ]
        guard let url = parts?.url else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let list = (json["results"] as? [[String: Any]]) ?? []
            let cities: [City] = list.compactMap { entry in
                guard let id = entry["id"] as? Int, let name = entry["name"] as? String,
                      let latitude = entry["latitude"] as? Double,
                      let longitude = entry["longitude"] as? Double else { return nil }
                let detail = [entry["admin1"] as? String, entry["country"] as? String]
                    .compactMap { $0 }.joined(separator: ", ")
                return City(id: id, name: name, detail: detail, latitude: latitude, longitude: longitude,
                            zone: entry["timezone"] as? String ?? "")
            }
            DispatchQueue.main.async {
                guard let self = self, self.ticket == current else { return }
                self.results = cities
            }
        }.resume()
    }

    func clear() {
        ticket += 1
        query = ""
        results = []
    }
}

// Textes et largeurs des widgets, d'apres leurs reglages
extension DockModel {
    static func textWidth(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width * 1.06)
    }

    var zone: TimeZone { TimeZone(identifier: settings.clockZone) ?? TimeZone.current }

    func timeText(_ date: Date) -> String {
        var hours24 = settings.clockFormat == "24"
        if settings.clockFormat == "auto" {
            let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: Locale.current) ?? ""
            hours24 = !pattern.contains("a")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        let seconds = settings.clockSeconds ? ":ss" : ""
        formatter.dateFormat = hours24 ? "HH:mm" + seconds : "h:mm" + seconds + " a"
        return formatter.string(from: date)
    }

    func dateText(_ date: Date) -> String {
        var parts: [String] = []
        if !settings.clockCity.isEmpty { parts.append(settings.clockCity) }
        if settings.clockDate {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: appLanguage == "en" ? "en_GB" : "fr_FR")
            formatter.timeZone = zone
            formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
            parts.append(formatter.string(from: date))
        }
        return parts.joined(separator: " · ")
    }

    func degreesText(_ celsius: Double) -> String {
        let value = settings.weatherUnits == "imperial" ? celsius * 9 / 5 + 32 : celsius
        return "\(Int(value.rounded()))°"
    }

    var temperature: String { weatherNow.map { degreesText($0.degrees) } ?? "--" }
    var weatherSymbol: String { DockModel.symbol(for: weatherNow?.code ?? 3) }

    var weatherDetail: String {
        guard let now = weatherNow else { return "" }
        var parts: [String] = []
        if settings.weatherCondition { parts.append(tr(DockModel.condition(for: now.code))) }
        if settings.weatherRange, let low = now.low, let high = now.high {
            parts.append(degreesText(low) + " / " + degreesText(high))
        }
        if settings.weatherFeels, let feels = now.feels { parts.append(tr("Ressenti") + " " + degreesText(feels)) }
        if settings.weatherWind, let wind = now.wind {
            let imperial = settings.weatherUnits == "imperial"
            parts.append("\(Int((imperial ? wind / 1.609 : wind).rounded())) " + (imperial ? "mph" : "km/h"))
        }
        return parts.joined(separator: " · ")
    }

    static func condition(for code: Int) -> String {
        switch code {
        case 0: return "Ensoleillé"
        case 1, 2: return "Éclaircies"
        case 45, 48: return "Brouillard"
        case 51...57: return "Bruine"
        case 61...67: return "Pluie"
        case 80...82: return "Averses"
        case 71...77, 85, 86: return "Neige"
        case 95...99: return "Orage"
        default: return "Couvert"
        }
    }

    var batteryTimeText: String {
        guard settings.batteryTime, let minutes = batteryMinutes, minutes > 0 else { return "" }
        return String(format: "%d h %02d", minutes / 60, minutes % 60)
    }

    func tileWidth(_ widget: DockWidget, compact: Bool) -> CGFloat {
        switch widget {
        case .clock:
            // Largeur calculee sur une date longue : le dock ne bouge pas chaque jour
            let sample = Date(timeIntervalSince1970: 1_790_689_560)
            let detail = DockModel.textWidth(dateText(sample), 10) + 6
            if settings.clockStyle == "analog" { return 58 + (dateText(sample).isEmpty ? 0 : detail + 6) }
            let time = timeText(sample)
            // En 12 h, garde la place d'une heure a deux chiffres
            let spare: CGFloat = time.hasSuffix("M") ? 12 : 4
            return max(64, max(DockModel.textWidth(time, 17, .semibold) + spare, detail) + 20)
        case .weather:
            let first = DockModel.textWidth(temperature, 15, .medium) + 30
            return max(68, max(first, DockModel.textWidth(weatherDetail, 10)) + 22)
        case .music:
            return 38 + (settings.musicSkip ? 56 : 0) + (settings.musicTitle && !compact ? 136 : 0)
        case .battery:
            let time = batteryTimeText.isEmpty ? 0 : DockModel.textWidth(batteryTimeText, 11) + 6
            if settings.batteryStyle == "ring" { return 56 + time }
            let percent = settings.batteryPercent ? DockModel.textWidth("100%", 13, .medium) + 5 : 0
            return 44 + percent + time
        case .pomodoro:
            return 86
        default:
            return 0
        }
    }

    // Widget sous la souris, pour le clic droit
    func widgetUnderMouse() -> DockWidget? {
        guard let mouse = motion.mouseX else { return nil }
        let current = layout
        for index in current.ids.indices where abs(mouse - current.centers[index]) <= current.widths[index] / 2 {
            guard let widget = widgetKind(current.ids[index]), !isIcon(current.ids[index]) else { return nil }
            return widget
        }
        return nil
    }

    // Nom de l'app dans la langue choisie (le nom du fichier est souvent en anglais)
    static func localizedName(_ path: String) -> String {
        let resources = path + "/Contents/Resources/"
        let codes = appLanguage == "en" ? ["en", "en_GB", "English"] : ["fr", "fr_FR", "French"]
        let table = NSDictionary(contentsOfFile: resources + "InfoPlist.loctable") as? [String: Any]
        for code in codes {
            let strings = NSDictionary(contentsOfFile: resources + code + ".lproj/InfoPlist.strings") as? [String: Any]
            for values in [strings, table?[code] as? [String: Any]] {
                if let name = (values?["CFBundleDisplayName"] ?? values?["CFBundleName"]) as? String, !name.isEmpty {
                    return name
                }
            }
        }
        return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }
}

// MARK: - Fonctionnalites activables
enum DockWidget: String, CaseIterable, Identifiable {
    case clock, weather, music, pomodoro, battery, trash, downloads, screenshot, badges

    var id: String { rawValue }
    var itemID: String { "widget:" + rawValue }

    var title: String {
        switch self {
        case .clock: return tr("Heure et date")
        case .weather: return tr("Météo")
        case .music: return tr("Musique")
        case .pomodoro: return "Pomodoro"
        case .battery: return tr("Batterie")
        case .trash: return tr("Corbeille")
        case .downloads: return tr("Téléchargements")
        case .screenshot: return tr("Capture d'écran")
        case .badges: return tr("Pastilles de notification")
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
        alert.addButton(withTitle: tr("Annuler"))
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
    @Published var weatherNow: WeatherNow? = nil
    @Published var settings = WidgetSettings() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            if settings.weatherLatitude != oldValue.weatherLatitude || settings.weatherLongitude != oldValue.weatherLongitude {
                updateWeather()
            }
            if settings.musicPlayer != oldValue.musicPlayer { player = nil; updateMusic() }
        }
    }
    @Published var language = "auto" {
        didSet {
            UserDefaults.standard.set(language, forKey: "language")
            applyLanguage()
        }
    }
    @Published var batteryMinutes: Int? = nil
    @Published var onBreak = false
    var onLanguage: () -> Void = {}
    var onEditWidget: (DockWidget) -> Void = { _ in }
    private var names: [String: String] = [:]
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
        settings = WidgetSettings.load()
        language = store.string(forKey: "language") ?? "auto"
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
        applyLanguage()
        // Chaque widget a toujours une place, meme quand il est masque
        for widget in DockWidget.allCases where widget != .badges && !items.contains(widget.itemID) {
            items.append(widget.itemID)
        }
    }

    func applyLanguage() {
        let system = Locale.preferredLanguages.first ?? "fr"
        appLanguage = language == "auto" ? (system.hasPrefix("fr") ? "fr" : "en") : language
        names = [:]
        onLanguage()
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
    var compact: Bool { fittedSize(display, gap: 10, compact: false) < min(CGFloat(size), 36) }

    private func fixedWidth(_ id: String, compact: Bool) -> CGFloat {
        guard let widget = widgetKind(id) else { return 9 }
        return tileWidth(widget, compact: compact)
    }

    private func fittedSize(_ ids: [String], gap: CGFloat, compact: Bool) -> CGFloat {
        var used: CGFloat = 90
        var count: CGFloat = 0
        for id in ids {
            if isIcon(id) { count += 1 } else { used += fixedWidth(id, compact: compact) + gap }
        }
        return min(CGFloat(size), max(20, (screenWidth - used) / max(1, count) - gap))
    }

    var layout: DockLayout {
        let ids = display
        let tight = compact
        var result = DockLayout()
        result.gap = tight ? 6 : 10
        result.size = fittedSize(ids, gap: result.gap, compact: tight)
        result.ids = ids
        var x: CGFloat = 0
        for id in ids {
            let icon = isIcon(id)
            let width = icon ? result.size : fixedWidth(id, compact: tight)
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
        if let known = names[path] { return known }
        let result = DockModel.localizedName(path)
        names[path] = result
        return result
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
                let label = URL(fileURLWithPath: path).lastPathComponent.lowercased()
                return words.contains { label.contains($0) }
            }
            if matches.count == paths.count { return title }
        }
        return tr("Dossier")
    }

    // Range les apps connues par theme (au moins deux apps par dossier)
    func arrange() {
        let themes = DockModel.themes
        for (title, words) in themes {
            let found = apps.filter { path in
                guard !isFolder(path) else { return false }
                let label = URL(fileURLWithPath: path).lastPathComponent.lowercased()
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
        let address = "https://api.open-meteo.com/v1/forecast?latitude=\(settings.weatherLatitude)&longitude=\(settings.weatherLongitude)&current=temperature_2m,weather_code,apparent_temperature,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min&forecast_days=1&timezone=auto"
        let place = settings.weatherLatitude
        guard let url = URL(string: address) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let degrees = current["temperature_2m"] as? Double else { return }
            let daily = json["daily"] as? [String: Any]
            let now = WeatherNow(degrees: degrees,
                                 code: current["weather_code"] as? Int ?? 3,
                                 feels: current["apparent_temperature"] as? Double,
                                 wind: current["wind_speed_10m"] as? Double,
                                 high: (daily?["temperature_2m_max"] as? [Double])?.first,
                                 low: (daily?["temperature_2m_min"] as? [Double])?.first)
            DispatchQueue.main.async {
                // Ignore une reponse arrivee apres un changement de ville
                guard let self = self, self.settings.weatherLatitude == place else { return }
                self.weatherNow = now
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
            let minutes = details[charging ? "Time to Full Charge" : "Time to Empty"] as? Int ?? 0
            batteryMinutes = minutes > 0 ? minutes : nil
            return
        }
    }

    // Musique (Spotify ou Musique, seulement si l'app est deja ouverte)
    private func runningPlayer() -> String? {
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        let choice = settings.musicPlayer
        if choice != "Music", ids.contains("com.spotify.client") { return "Spotify" }
        if choice != "Spotify", ids.contains("com.apple.Music") { return "Music" }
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
                    self.artist = tr("Rien en lecture")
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
        onBreak = false
        pomodoroEnd = pomodoroEnd == nil ? Date().addingTimeInterval(Double(pomodoroMinutes) * 60) : nil
    }

    private func checkPomodoro() {
        guard let end = pomodoroEnd, end <= Date() else { return }
        if settings.pomodoroSound { NSSound(named: "Glass")?.play() }
        if settings.pomodoroBreak && !onBreak {
            onBreak = true
            pomodoroEnd = Date().addingTimeInterval(Double(settings.pomodoroBreakMinutes) * 60)
        } else {
            onBreak = false
            pomodoroEnd = nil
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
            .help(tr("Cliquer pour renommer"))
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
        if let name = Prompt.name(tr("Nom du dossier"), current: current) { model.rename(id, name) }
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
            Button(tr("Sortir du dossier")) { model.takeOut(path, of: id); onClose() }
            if running { Button(tr("Quitter l'app")) { model.quitApp(path) } }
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
                Button(tr("Ajouter un séparateur")) { model.addSeparator() }
                Button(tr("Réglages de MyDock…")) { model.onSettings() }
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
                    Button(tr("Modifier le widget…")) { model.onEditWidget(widget) }
                    Button(tr("Masquer")) { model.setWidget(widget, visible: false) }
                    Button(tr("Réglages de MyDock…")) { model.onSettings() }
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
                    Button(tr("Retirer le séparateur")) { model.remove(id) }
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
            Button(tr("Masquer")) { model.setWidget(widget, visible: false) }
        } else if model.isFolder(id) {
            Button(tr("Renommer…")) {
                if let name = Prompt.name(tr("Nom du dossier"), current: model.name(id)) { model.rename(id, name) }
            }
            Button(tr("Défaire le dossier")) { model.onFolder(nil); model.dissolve(id) }
        } else {
            appMenu
        }
        Divider()
        Button(tr("Ajouter un séparateur")) { model.addSeparator(after: id) }
        Button(tr("Réglages de MyDock…")) { model.onSettings() }
    }

    @ViewBuilder
    private var appMenu: some View {
        Menu(tr("Mettre dans un dossier")) {
            ForEach(model.folderIDs, id: \.self) { folder in
                Button(model.name(folder)) { model.move(id, into: folder) }
            }
            Button(tr("Nouveau dossier…")) {
                if let name = Prompt.name(tr("Nom du nouveau dossier")) { model.createFolder(name, with: [id]) }
            }
        }
        if model.items.contains(id) {
            Button(tr("Retirer du dock")) { model.remove(id) }
        } else {
            Button(tr("Garder dans le dock")) { model.addApp(URL(fileURLWithPath: id)) }
        }
        Button(tr("Afficher dans le Finder")) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: id)])
        }
        if running { Button(tr("Quitter l'app")) { model.quitApp(id) } }
    }
}

struct AnalogClock: View {
    let date: Date
    let zone: TimeZone
    let seconds: Bool
    let side: CGFloat

    var body: some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minute = Double(parts.minute ?? 0)
        let hour = Double((parts.hour ?? 0) % 12) + minute / 60
        return ZStack {
            Circle().fill(Color.primary.opacity(0.1))
            ForEach(0..<12, id: \.self) { mark in
                Capsule().fill(Color.primary.opacity(0.45))
                    .frame(width: 1, height: side * 0.07)
                    .offset(y: -side * 0.43)
                    .rotationEffect(.degrees(Double(mark) * 30))
            }
            hand(side * 0.25, 2.4, hour * 30, Color.primary)
            hand(side * 0.37, 1.8, minute * 6, Color.primary)
            if seconds { hand(side * 0.4, 1, Double(parts.second ?? 0) * 6, Color.orange) }
            Circle().fill(Color.primary).frame(width: 3.5, height: 3.5)
        }
        .frame(width: side, height: side)
    }

    private func hand(_ length: CGFloat, _ width: CGFloat, _ angle: Double, _ color: Color) -> some View {
        Capsule().fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(angle))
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

    @ViewBuilder
    private var clock: some View {
        if model.settings.clockSeconds {
            TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in clockTile(context.date) }
        } else {
            TimelineView(.everyMinute) { context in clockTile(context.date) }
        }
    }

    private func clockTile(_ date: Date) -> some View {
        let detail = model.dateText(date)
        return Tile(width: width, height: height) {
            if model.settings.clockStyle == "analog" {
                HStack(spacing: 6) {
                    AnalogClock(date: date, zone: model.zone, seconds: model.settings.clockSeconds,
                                side: min(38, height - 6))
                    if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                .fixedSize()
            } else {
                VStack(spacing: 0) {
                    Text(model.timeText(date))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
    }

    private var weather: some View {
        let detail = model.weatherDetail
        return Tile(width: width, height: height) {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: model.weatherSymbol).symbolRenderingMode(.multicolor)
                    Text(model.temperature).font(.system(size: 15, weight: .medium, design: .rounded))
                }
                if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .help(model.settings.weatherCity)
    }

    private var music: some View {
        Tile(width: width, height: height) {
            HStack(spacing: 10) {
                if model.settings.musicTitle && !model.compact {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.track).font(.system(size: 12, weight: .semibold))
                        Text(model.artist).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                if model.settings.musicSkip {
                    control("backward.fill", tr("Précédent")) { model.music("previous track") }
                }
                control(model.playing ? "pause.fill" : "play.fill", "\(model.track) – \(model.artist)") { model.music("playpause") }
                if model.settings.musicSkip {
                    control("forward.fill", tr("Suivant")) { model.music("next track") }
                }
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
            TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
                Tile(width: width, height: height) {
                    HStack(spacing: 5) {
                        Image(systemName: model.pomodoroEnd == nil ? "timer" : (model.onBreak ? "cup.and.saucer.fill" : "stop.fill"))
                            .foregroundStyle(model.onBreak ? Color.green : Color.orange)
                        Text(remaining(at: context.date))
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .help(tr("Pomodoro : cliquer pour lancer ou arrêter"))
    }

    private func remaining(at date: Date) -> String {
        guard let end = model.pomodoroEnd else { return "\(model.pomodoroMinutes):00" }
        let seconds = max(0, Int(end.timeIntervalSince(date).rounded(.up)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private var battery: some View {
        let level = model.battery ?? 0
        let color: Color = level <= 20 && !model.charging ? .red : .green
        let time = model.batteryTimeText
        return Tile(width: width, height: height) {
            HStack(spacing: 5) {
                if model.settings.batteryStyle == "ring" {
                    ring(level, color)
                } else {
                    Image(systemName: model.charging ? "bolt.fill" : "battery.75percent").foregroundStyle(color)
                    if model.settings.batteryPercent {
                        Text("\(level)%").font(.system(size: 13, weight: .medium, design: .rounded))
                    }
                }
                if !time.isEmpty { Text(time).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .fixedSize()
        }
    }

    private func ring(_ level: Int, _ color: Color) -> some View {
        let side = min(34, height - 6)
        return ZStack {
            Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3.5)
            Circle().trim(from: 0, to: CGFloat(level) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if model.settings.batteryPercent {
                Text("\(level)").font(.system(size: 11, weight: .semibold, design: .rounded))
            } else {
                Image(systemName: model.charging ? "bolt.fill" : "laptopcomputer").font(.system(size: 10))
            }
        }
        .frame(width: side, height: side)
    }
}

// MARK: - Fenetre de reglages d'un widget (clic droit)
struct WidgetEditor: View {
    @ObservedObject var model: DockModel
    @ObservedObject var state: EditorState
    let widget: DockWidget
    let onClose: () -> Void

    static let margin: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(widget.title).font(.system(size: 14, weight: .semibold))
            options
            Divider()
            HStack {
                Button(tr("Masquer")) { onClose(); model.setWidget(widget, visible: false) }
                Spacer()
                Button(tr("Terminé"), action: onClose).keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 12))
        .padding(16)
        .frame(width: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.2)))
        .shadow(color: Color.black.opacity(0.25), radius: 12, y: 5)
        .padding(WidgetEditor.margin)
        // Place reservee vers le haut pour les resultats de recherche
        .frame(height: 560, alignment: .bottom)
        .scaleEffect(state.opened ? 1 : 0.7, anchor: .bottom)
        .opacity(state.opened ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { state.opened = true }
        }
    }

    @ViewBuilder
    private var options: some View {
        switch widget {
        case .clock: clockOptions
        case .weather: weatherOptions
        case .music: musicOptions
        case .pomodoro: pomodoroOptions
        default: batteryOptions
        }
    }

    private var clockOptions: some View {
        Group {
            place(model.settings.clockCity.isEmpty ? tr("Heure du Mac") : model.settings.clockCity) { city in
                model.settings.clockCity = city.name
                model.settings.clockZone = city.zone
            }
            if !model.settings.clockCity.isEmpty {
                Button(tr("Revenir à l'heure du Mac")) {
                    model.settings.clockCity = ""
                    model.settings.clockZone = ""
                }
            }
            choice(tr("Style"), $model.settings.clockStyle, [("digital", tr("Numérique")), ("analog", tr("Aiguilles"))])
            if model.settings.clockStyle == "digital" {
                choice(tr("Format"), $model.settings.clockFormat, [("auto", "Auto"), ("12", "12 h"), ("24", "24 h")])
            }
            toggle(tr("Afficher la date"), $model.settings.clockDate)
            toggle(tr("Afficher les secondes"), $model.settings.clockSeconds)
        }
    }

    private var weatherOptions: some View {
        Group {
            place(model.settings.weatherCity) { city in
                var next = model.settings
                next.weatherCity = city.name
                next.weatherLatitude = city.latitude
                next.weatherLongitude = city.longitude
                model.settings = next
            }
            choice(tr("Unités"), $model.settings.weatherUnits, [("metric", "°C, km/h"), ("imperial", "°F, mph")])
            toggle(tr("Temps qu'il fait"), $model.settings.weatherCondition)
            toggle(tr("Minimum et maximum"), $model.settings.weatherRange)
            toggle(tr("Température ressentie"), $model.settings.weatherFeels)
            toggle(tr("Vent"), $model.settings.weatherWind)
        }
    }

    private var musicOptions: some View {
        Group {
            choice(tr("App"), $model.settings.musicPlayer,
                   [("auto", "Auto"), ("Spotify", "Spotify"), ("Music", tr("Musique"))])
            toggle(tr("Titre et artiste"), $model.settings.musicTitle)
            toggle(tr("Boutons précédent et suivant"), $model.settings.musicSkip)
            if model.settings.musicTitle && model.compact {
                Text(tr("Le titre s'affiche quand il y a assez de place dans le dock."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var pomodoroOptions: some View {
        Group {
            Stepper(value: $model.pomodoroMinutes, in: 5...90, step: 5) {
                Text(tr("Travail") + " : \(model.pomodoroMinutes) min")
            }
            toggle(tr("Enchaîner avec une pause"), $model.settings.pomodoroBreak)
            if model.settings.pomodoroBreak {
                Stepper(value: $model.settings.pomodoroBreakMinutes, in: 1...30) {
                    Text(tr("Pause") + " : \(model.settings.pomodoroBreakMinutes) min")
                }
            }
            toggle(tr("Son à la fin"), $model.settings.pomodoroSound)
        }
    }

    private var batteryOptions: some View {
        Group {
            choice(tr("Style"), $model.settings.batteryStyle, [("icon", tr("Icône")), ("ring", tr("Anneau"))])
            toggle(tr("Pourcentage"), $model.settings.batteryPercent)
            toggle(tr("Temps restant"), $model.settings.batteryTime)
        }
    }

    // Lieu actuel, recherche et resultats
    private func place(_ current: String, onPick: @escaping (City) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(tr("Lieu"))
                Spacer()
                Text(current).foregroundStyle(.secondary)
            }
            TextField(tr("Chercher une ville"), text: $state.query)
                .textFieldStyle(.roundedBorder)
                .onChange(of: state.query) { state.search() }
            ForEach(state.results) { city in
                Button {
                    onPick(city)
                    state.clear()
                } label: {
                    HStack(spacing: 6) {
                        Text(city.name)
                        Text(city.detail).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func choice(_ label: String, _ value: Binding<String>, _ values: [(String, String)]) -> some View {
        HStack {
            Text(label)
            Spacer()
            Picker(label, selection: value) {
                ForEach(values, id: \.0) { item in Text(item.1).tag(item.0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    private func toggle(_ label: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(label)
            Spacer()
            Toggle(label, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

// MARK: - Reglages
struct SettingsView: View {
    @ObservedObject var model: DockModel

    var body: some View {
        Form {
            Section {
                Slider(value: $model.size, in: 28...80, label: { Text(tr("Taille")) })
                Slider(value: $model.zoom, in: 1...2.2, label: { Text(tr("Agrandissement")) })
                Picker(tr("Langue"), selection: $model.language) {
                    Text(tr("Automatique")).tag("auto")
                    Text("Français").tag("fr")
                    Text("English").tag("en")
                }
                Toggle(tr("Masquer automatiquement"), isOn: $model.autoHide)
                Toggle(tr("Pastilles de notification"), isOn: Binding(
                    get: { model.badgesOn },
                    set: { model.setBadges($0) }
                ))
                if model.waitingAccess {
                    Text(tr("Dernière étape : active MyDock dans la fenêtre Accessibilité de macOS. L'interrupteur s'allumera tout seul."))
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
                DisclosureGroup(tr("Plus d'options")) {
                    Toggle(tr("Mises à jour automatiques"), isOn: $model.autoUpdate)
                    Button(tr("Remettre l'ordre du Dock d'Apple")) { model.restoreOrder() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 460)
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
            if manual { say(tr("Impossible de vérifier les mises à jour pour le moment.")) }
            return
        }
        guard latest > build else {
            if manual { say(String(format: tr("MyDock est à jour (version %d)."), build)) }
            return
        }
        // Une version qui n'a pas pu s'installer n'est pas retentee en boucle
        let store = UserDefaults.standard
        if !manual && store.integer(forKey: "triedBuild") == latest { return }
        store.set(latest, forKey: "triedBuild")
        install(script, latest)
        if manual { say(String(format: tr("La version %d s'installe. MyDock va redémarrer tout seul."), latest)) }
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

// Le clic droit sur un widget ouvre directement ses reglages
final class DockPanel: NSPanel {
    var onRightClick: () -> Bool = { false }

    override func sendEvent(_ event: NSEvent) {
        let controlClick = event.type == .leftMouseDown && event.modifierFlags.contains(.control)
        if event.type == .rightMouseDown || controlClick, onRightClick() { return }
        super.sendEvent(event)
    }
}

// Accepte la saisie au clavier (recherche de ville)
final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = DockModel()
    private var panel: DockPanel!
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
        panel = DockPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 90),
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
        model.onEditWidget = { [weak self] widget in self?.showEditor(widget) }
        model.onLanguage = { [weak self] in self?.languageChanged() }
        panel.onRightClick = { [weak self] in
            guard let self = self, let widget = self.model.widgetUnderMouse() else { return false }
            self.showEditor(widget)
            return true
        }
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
        guard let id = id, id != previous else { return }
        let view = NSHostingView(rootView: FolderView(model: model, motion: FolderMotion(), id: id, onClose: { [weak self] in
            DispatchQueue.main.async { self?.closeFolder() }
        }))
        showPopup(view, id: id, margin: FolderView.margin, keyboard: false)
    }

    private func showEditor(_ widget: DockWidget) {
        let previous = folderShown
        closeFolder()
        guard widget.itemID != previous else { return }
        let view = NSHostingView(rootView: WidgetEditor(model: model, state: EditorState(), widget: widget, onClose: { [weak self] in
            DispatchQueue.main.async { self?.closeFolder() }
        }))
        showPopup(view, id: widget.itemID, margin: WidgetEditor.margin, keyboard: true)
    }

    // Petite fenetre au-dessus du dock, au niveau de la souris
    private func showPopup(_ view: NSView, id: String, margin: CGFloat, keyboard: Bool) {
        guard let screen = NSScreen.screens.first else { return }
        let size = view.fittingSize
        let area = screen.visibleFrame
        let x = min(max(area.minX + 8, NSEvent.mouseLocation.x - size.width / 2), area.maxX - size.width - 8)
        let y = panel.frame.minY + max(56, model.layout.size) + 36 - margin
        let window = PopupPanel(contentRect: NSRect(x: x, y: y, width: size.width, height: size.height),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        if keyboard { window.makeKey() }
        folderPanel = window
        folderShown = id
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.closeFolder() }
        }
    }

    private func languageChanged() {
        buildMenu()
        settingsWindow?.title = tr("Réglages de MyDock")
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
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 460),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = tr("Réglages de MyDock")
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
        if statusItem == nil { statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength) }
        // Meme dessin que l'icone de l'app, en version barre des menus
        let symbol = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            for (x, side) in [(CGFloat(0.5), CGFloat(3.6)), (5, 8), (13.9, 3.6)] {
                NSBezierPath(roundedRect: NSRect(x: x, y: 6.5, width: side, height: min(side, 6)), xRadius: 1.3, yRadius: 1.3).fill()
            }
            NSBezierPath(roundedRect: NSRect(x: 0.5, y: 3, width: 17, height: 1.8), xRadius: 0.9, yRadius: 0.9).fill()
            return true
        }
        symbol.isTemplate = true
        symbol.accessibilityDescription = "MyDock"
        statusItem.button?.image = symbol
        let menu = NSMenu()
        add(tr("Afficher ou masquer"), #selector(togglePanel), to: menu)
        add(tr("Réglages…"), #selector(openSettings), to: menu)
        add(tr("Ajouter une app…"), #selector(chooseApp), to: menu)
        add(tr("Rechercher une mise à jour…"), #selector(checkUpdate), to: menu)
        replaceItem = add(tr("Remplacer le Dock d'Apple"), #selector(toggleReplace), to: menu)
        replaceItem.state = AppleDock.wanted ? .on : .off
        loginItem = add(tr("Ouvrir au démarrage"), #selector(toggleLogin), to: menu)
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(tr("Quitter MyDock"), #selector(quit), to: menu)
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
  <key>CFBundleLocalizations</key><array><string>fr</string><string>en</string></array>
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
Ao2pfdOPJPx+mfD7ZUKvpmR14zQI/tAy4efl7cljX7UlMD1ufhH7OpIC8MtK1adueTOmXzSYljUlpWXtybTwT10lUH77y1hKUE637I8+6MOfheYBT2U+8OBr
nebV0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NCoSPx/6pp5KeJos8wAAAAASUVORK5CYIJp
YzA5AACeRIlQTkcNChoKAAAADUlIRFIAAAIAAAACAAgGAAAA9HjU+gAAngNJREFUeNrsnXecXFd593/nnNumbF/1YjU32ZLcGy6yjQNvIIABQxJIIJSQCoRe
U0gvEEKHECAEAqaDAWPiXuVu2ZJcJMuyrC5t35m57Zzz/nHL3JmdWa2kXWl39vn6cz2jVd0795znd54KEARBEARBEARBEARBEARBEARBEARBEARBEARBEARB
EARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARB
EARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARB
EARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBEARBECcYRreAaPAssHGeEXpmCGL6osf5sR7n1xEkAIhZ9JmzzNXo6/SMEERrCQKd
+bFu8jUSBiQAiBb7fHkTw99MDDQTDARBzCzDr5v8XCPDX/81Rd4CEgDEzDX4ycWbGHo+jmcgea/pOSGIGSsC2Din/QTVRBioBu/JS0ACgJhGn994Rp9N8MTf
LBQAACgUCpxuNUHMLEqlkhrHI9DMA9DII6AzHoFGXyNIABAn6JTPD2Pw2ThCgBcKBQYAuVyOO47DHcdhWmvmuq6uVCrpVbc50HNDENP3xA8ALJfLpZfjOAwA
PM9TruuqcrmsGWO6VCrpupN+My/AeGJAUbiABAAx9Z8VP8xro9N/KhYKhQLL5XK8s7NTaK3ZwMCA6u/vV5kFHMYXAJgADADm3Llz7fnz5xvFYpEZhsENI89M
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
1sBRwV/w9UO06xIAt8kkwNUkAQz2TADoQ/5aqLtn/59ob88BoKZNQERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERE
RERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERERE9L7/A/cRNw//
9aWYAAAAAElFTkSuQmCC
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
