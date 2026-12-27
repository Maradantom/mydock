#!/bin/bash
# MyDock : compile et installe un second Dock avec widgets.
# Installe uniquement dans ~/Applications/MyDock.app
# Desinstaller : quitter MyDock (le Dock d'Apple revient) puis mettre ce fichier .app a la corbeille.
set -euo pipefail
BUILD=22
VERSION=1.8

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
import CoreImage
import ImageIO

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
    "Masquer automatiquement": "Hide automatically",
    "Dernière étape : active MyDock dans la fenêtre Accessibilité de macOS. L'interrupteur s'allumera tout seul.": "Last step: turn on MyDock in the macOS Accessibility window. This switch will then turn on by itself.",
    "Remettre l'ordre du Dock d'Apple": "Restore the Apple Dock order",
    "Impossible de vérifier les mises à jour pour le moment.": "Can't check for updates right now.",
    "Afficher ou masquer": "Show or hide",
    "Réglages…": "Settings…",
    "Ajouter une app…": "Add an app…",
    "Rechercher une mise à jour…": "Check for updates…",
    "Ouvrir au démarrage": "Open at login",
    "Quitter MyDock": "Quit MyDock",
    "Réglages de MyDock": "MyDock settings",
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
    "Icône": "Icon",
    "Anneau": "Ring",
    "Pourcentage": "Percentage",
    "Temps restant": "Time remaining",
    "Lieu": "Location",
    "Chercher une ville": "Search for a city",
    "Replier les fenêtres vers leur icône": "Minimize windows to their icon",
    "Nuances de gris": "Grayscale",
    "Noir et blanc": "Black and white",
    "Transparent": "Clear",
    "Teinté": "Tinted",
    "Couleur": "Color",
    "Choisir une couleur": "Pick a color",
    "Transparence": "Transparency",
    "Style des apps": "App style",
    "Couleur des apps": "App color",
    "Chrono": "Stopwatch",
    "Chrono : cliquer pour lancer ou mettre en pause": "Stopwatch: click to start or pause",
    "Remettre à zéro": "Reset",
    "Un clic lance le chrono, un autre le met en pause.": "Click to start the stopwatch, click again to pause it.",
    "Position": "Position",
    "Gauche": "Left",
    "Bas": "Bottom",
    "Droite": "Right",
    "Agrandissement au survol": "Magnification on hover",
    "Comportement": "Behavior",
    "Effet de réduction": "Minimize effect",
    "Génie": "Genie",
    "Échelle": "Scale",
    "Animer l'ouverture des apps": "Animate opening apps",
    "Point sous les apps ouvertes": "Dot under open apps",
    "Afficher les autres apps ouvertes": "Show other open apps",
    "Afficher les apps récentes": "Show recent apps",
    "Autres réglages de macOS…": "Other macOS settings…",
    "Revenir aux couleurs d'origine": "Back to original colors",
    "Taille": "Size",
    "Général": "General",
    "Apparence": "Appearance",
    "Mises à jour": "Updates",
    "Non": "Off",
    "Max": "Max",
    "Couleur du dock": "Dock color",
    "Régler": "Edit",
    "Clic droit sur un widget du dock pour le régler.": "Right-click a widget in the dock to edit it.",
    "Fenêtres réduites": "Minimized windows",
    "Apps": "Apps",
    "La version %@ est disponible.": "Version %@ is available.",
    "Aucune mise à jour en attente.": "No update waiting.",
    "Installer": "Install",
    "Rechercher": "Check",
    "Installer automatiquement": "Install automatically",
    "MyDock cherche à l'ouverture puis chaque nuit à minuit, installe la nouvelle version et te prévient.": "MyDock checks when it opens and every night at midnight, installs the new version and lets you know.",
    "MyDock cherche à l'ouverture puis chaque nuit à minuit, et te prévient sans rien installer.": "MyDock checks when it opens and every night at midnight, and lets you know without installing anything.",
    "Plus tard": "Later",
    "Recherche impossible": "Can't check",
    "MyDock est à jour": "MyDock is up to date",
    "MyDock %@ est disponible": "MyDock %@ is available",
    "MyDock redémarre tout seul après l'installation.": "MyDock restarts by itself after installing.",
    "Installation de MyDock %@": "Installing MyDock %@",
    "Installation impossible": "Can't install",
    "La mise à jour n'a pas pu s'installer": "The update couldn't be installed",
    "Ta version actuelle continue de marcher.": "Your current version keeps working.",
    "MyDock %@ est installé": "MyDock %@ is installed",
    "La mise à jour s'est bien passée.": "The update went well.",
    "Installer MyDock %@…": "Install MyDock %@…",
    "Édition": "Edit",
    "Couper": "Cut",
    "Copier": "Copy",
    "Coller": "Paste",
    "Tout sélectionner": "Select All",
    "Fenêtre": "Window",
    "Fermer": "Close",
    "Masquer sans musique": "Hide when nothing plays",
    "Jamais": "Never",
    "Après 1 h": "After 1 h",
    "Après %d min": "After %d min",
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
    var musicHide = 0       // minutes sans musique avant de masquer ; 0 : jamais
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

struct WeatherNow: Codable, Equatable {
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

    var weatherDetail: String { weatherNow.map { weatherText(for: $0) } ?? "" }

    private func weatherText(for now: WeatherNow) -> String {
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

    // Largeur de la deuxieme ligne pour le temps le plus long a ecrire : le widget garde ainsi sa taille
    private var weatherSample: CGFloat {
        guard var now = weatherNow else { return 0 }
        let imperial = settings.weatherUnits == "imperial"
        now.high = now.high.map { _ in imperial ? 38 : -10 }
        now.low = now.low.map { _ in imperial ? 38 : -10 }
        now.feels = now.feels.map { _ in imperial ? 38 : -10 }
        now.wind = now.wind.map { _ in 100 }
        return [0, 1, 45, 51, 61, 80, 71, 95, 3].map { code -> CGFloat in
            now.code = code
            return DockModel.textWidth(weatherText(for: now), 10)
        }.max() ?? 0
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
        guard settings.batteryTime else { return "" }
        guard let minutes = batteryMinutes, minutes > 0 else { return "– h –" }
        return String(format: "%d h %02d", minutes / 60, minutes % 60)
    }

    // Hauteur d'un widget quand le dock est sur le cote
    func tileLength(_ widget: DockWidget) -> CGFloat {
        switch widget {
        case .clock:
            let detail: CGFloat = dateText(Date()).isEmpty ? 0 : 12
            return (settings.clockStyle == "analog" ? 48 : 30) + detail
        case .weather: return weatherDetail.isEmpty ? 32 : 44
        case .music: return 34
        case .battery: return (settings.batteryStyle == "ring" ? 44 : 30) + (batteryTimeText.isEmpty ? 0 : 14)
        case .pomodoro: return 50
        default: return 0
        }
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
            let first = DockModel.textWidth(settings.weatherUnits == "imperial" ? "100°" : "-10°", 15, .medium) + 30
                return max(68, max(first, weatherSample) + 22)
        case .music:
            return 38 + (settings.musicSkip ? 56 : 0) + (settings.musicTitle && !compact ? 136 : 0)
        case .battery:
            let time = batteryTimeText.isEmpty ? 0 : DockModel.textWidth("00 h 00", 11) + 6
            if settings.batteryStyle == "ring" { return 56 + time }
            let percent = settings.batteryPercent ? DockModel.textWidth("100%", 13, .medium) + 5 : 0
            return 44 + percent + time
        case .pomodoro:
            return 108
        default:
            return 0
        }
    }

    // Element a cette place de la rangee, pour le clic droit
    func item(at position: CGFloat) -> (id: String, center: CGFloat)? {
        let current = layout
        let wave = Wave(current, zoom: CGFloat(zoom), mouse: motion.mouseX == nil ? nil : position)
        for index in current.ids.indices {
            let center = current.centers[index] + wave.offsets[index]
            if abs(position - center) <= current.widths[index] * wave.scales[index] / 2 + 1 {
                return (id: current.ids[index], center: current.centers[index])
            }
        }
        return nil
    }

    // Vrai menu du Dock d'Apple, avec toutes les fenetres de l'app
    func showNativeMenu(_ path: String, center: CGFloat, missing: @escaping () -> Void) {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            missing()
            return
        }
        let pid = dock.processIdentifier
        let id = bundleID(path)
        // Le dock se fige avec la vague en place, centree sur l'icone cliquee :
        // a cet endroit precis, l'icone est juste devant sa case, sous la fleche du menu
        motion.focus = Wave.focus(layout, zoom: CGFloat(zoom), center: center)
        motion.locked = true
        motion.mouseX = center
        onReveal(true)
        menuTicket += 1
        let ticket = menuTicket
        let before = DockModel.dockWindows(pid)
        badgeQueue.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            let tiles = DockModel.readTiles(pid)
            DispatchQueue.main.async {
                guard let self = self, self.menuTicket == ticket else { return }
                guard let tile = tiles.first(where: { self.bundleID($0.path) == id }) else {
                    self.motion.locked = false
                    self.onReveal(false)
                    self.onUnlock()
                    missing()
                    return
                }
                let element = tile.element
                // L'appel peut attendre la fermeture du menu : une file a part, jamais le fil principal
                DispatchQueue.global(qos: .userInitiated).async {
                    _ = AXUIElementPerformAction(element, "AXShowMenu" as CFString)
                }
                self.waitForMenu(pid, before: before, ticket: ticket, seen: false, tries: 0)
            }
        }
    }

    // Fenetres du Dock d'Apple a l'ecran : un menu ouvert en ajoute une
    private static func dockWindows(_ pid: pid_t) -> Set<Int> {
        let windows = (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]) ?? []
        let mine = windows.filter { ($0[kCGWindowOwnerPID as String] as? Int) == Int(pid) && (($0[kCGWindowLayer as String] as? Int) ?? 0) > 20 }
        return Set(mine.compactMap { $0[kCGWindowNumber as String] as? Int })
    }

    // Libere le dock quand le menu d'Apple se ferme
    private func waitForMenu(_ pid: pid_t, before: Set<Int>, ticket: Int, seen: Bool, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self = self, self.menuTicket == ticket else { return }
            let open = !DockModel.dockWindows(pid).subtracting(before).isEmpty
            if open || (!seen && tries < 40) {
                self.waitForMenu(pid, before: before, ticket: ticket, seen: seen || open, tries: tries + 1)
            } else {
                self.motion.locked = false
                self.onReveal(false)
                self.onUnlock()
                // "Garder dans le Dock" ou "Supprimer du Dock" choisi dans ce menu : MyDock fait pareil
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.followNativeMenu() }
            }
        }
    }

    private func followNativeMenu() {
        guard let planned = AppleDock.planned else { return }
        let now = Set(AppleDock.currentPaths().map { bundleID($0) })
        let wanted = Set(planned.map { bundleID($0) })
        guard !now.isEmpty else { return }
        let gone = wanted.subtracting(now)
        if gone.count == 1, let id = gone.first, let path = items.first(where: { isApp($0) && bundleID($0) == id }) {
            remove(path)
        }
        for path in AppleDock.currentPaths() where !wanted.contains(bundleID(path)) { addApp(URL(fileURLWithPath: path)) }
        AppleDock.planned = AppleDock.currentPaths()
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

    var symbol: String {
        switch self {
        case .clock: return "clock.fill"
        case .weather: return "cloud.sun.fill"
        case .music: return "music.note"
        case .pomodoro: return "stopwatch.fill"
        case .battery: return "battery.75percent"
        case .trash: return "trash.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .screenshot: return "camera.viewfinder"
        case .badges: return "app.badge.fill"
        }
    }

    var color: Color {
        switch self {
        case .clock: return .gray
        case .weather: return .blue
        case .music: return .pink
        case .pomodoro: return .orange
        case .battery: return .green
        case .trash: return .brown
        case .downloads: return .teal
        case .screenshot: return .indigo
        case .badges: return .red
        }
    }

    var title: String {
        switch self {
        case .clock: return tr("Heure et date")
        case .weather: return tr("Météo")
        case .music: return tr("Musique")
        case .pomodoro: return tr("Chrono")
        case .battery: return tr("Batterie")
        case .trash: return tr("Corbeille")
        case .downloads: return tr("Téléchargements")
        case .screenshot: return tr("Capture d'écran")
        case .badges: return tr("Pastilles de notification")
        }
    }

}

// MARK: - Couleurs du dock et style des icones
extension NSColor {
    convenience init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
                  blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    var hex: String {
        guard let color = usingColorSpace(.sRGB) else { return "#808080" }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent]
        return "#" + parts.map { String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded())) }.joined()
    }

    var luminance: Double {
        guard let color = usingColorSpace(.sRGB) else { return 0.5 }
        return 0.2126 * Double(color.redComponent) + 0.7152 * Double(color.greenComponent) + 0.0722 * Double(color.blueComponent)
    }
}

enum IconStyler {
    static let styles = ["color", "gray", "mono", "clear", "tint"]

    static func title(_ style: String) -> String {
        switch style {
        case "gray": return tr("Nuances de gris")
        case "mono": return tr("Noir et blanc")
        case "clear": return tr("Transparent")
        case "tint": return tr("Teinté")
        default: return tr("Couleur")
        }
    }

    // Separe le motif de l'icone de son fond, puis recolore les deux
    static func apply(_ style: String, to rep: NSBitmapImageRep, dark: Bool, tint: NSColor) {
        guard style != "color", let data = rep.bitmapData, rep.samplesPerPixel == 4 else { return }
        let width = rep.pixelsWide, height = rep.pixelsHigh, row = rep.bytesPerRow
        let count = width * height
        var red = [Float](repeating: 0, count: count)
        var green = red, blue = red, alpha = red
        for y in 0..<height {
            for x in 0..<width {
                let p = data + y * row + x * 4
                let a = Float(p[3]) / 255
                let i = y * width + x
                alpha[i] = a
                if a > 0 {
                    red[i] = min(1, Float(p[0]) / 255 / a)
                    green[i] = min(1, Float(p[1]) / 255 / a)
                    blue[i] = min(1, Float(p[2]) / 255 / a)
                }
            }
        }
        // Couleur du fond : mediane de quelques points du bord
        let spots: [(Float, Float)] = [(0.5, 0.06), (0.06, 0.5), (0.94, 0.5), (0.5, 0.94), (0.14, 0.14), (0.14, 0.86),
                                       (0.86, 0.86), (0.86, 0.14), (0.25, 0.06), (0.06, 0.3), (0.06, 0.7), (0.94, 0.7)]
        var samples: [Int] = []
        for (fx, fy) in spots {
            let x = Int((0.098 + fx * 0.804) * Float(width)), y = Int((0.098 + fy * 0.804) * Float(height))
            let i = min(height - 1, y) * width + min(width - 1, x)
            if alpha[i] > 0.8 { samples.append(i) }
        }
        let plain = samples.count >= 6
        func median(_ values: [Float]) -> Float { values.sorted()[values.count / 2] }
        var shape = [Float](repeating: 0, count: count)
        if plain && style != "gray" {
            let r = median(samples.map { red[$0] }), g = median(samples.map { green[$0] }), b = median(samples.map { blue[$0] })
            var histogram = [Int](repeating: 0, count: 256)
            var opaque = 0
            for i in 0..<count {
                let d = max(abs(red[i] - r), max(abs(green[i] - g), abs(blue[i] - b)))
                shape[i] = d
                if alpha[i] > 0.9 { histogram[Int(d * 255)] += 1; opaque += 1 }
            }
            var seen = 0, bin = 255
            while bin > 0 && seen < opaque * 3 / 100 { seen += histogram[bin]; bin -= 1 }
            let top = max(0.25, Float(bin) / 255)
            let rim = width / 36
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * width + x
                    guard alpha[i] > 0 else { continue }
                    // Le liseret clair du bord n'appartient pas au motif
                    let edge = x < rim || y < rim || x >= width - rim || y >= height - rim
                        || alpha[i - rim] < 0.8 || alpha[i + rim] < 0.8
                        || alpha[i - rim * width] < 0.8 || alpha[i + rim * width] < 0.8
                    let t = edge ? 0 : min(1, max(0, (shape[i] / top - 0.12) / 0.6))
                    shape[i] = t * t * (3 - 2 * t)
                }
            }
        } else {
            for i in 0..<count { shape[i] = 0.2126 * red[i] + 0.7152 * green[i] + 0.0722 * blue[i] }
        }
        let color = tint.usingColorSpace(.sRGB) ?? .gray
        let tr = Float(color.redComponent), tg = Float(color.greenComponent), tb = Float(color.blueComponent)
        let ink: Float = dark ? 1 : 0
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                let p = data + y * row + x * 4
                let s = shape[i]
                var out = (s, s, s)
                var a = alpha[i]
                switch style {
                case "mono":
                    let v = 0.07 + 0.93 * s
                    out = (v, v, v)
                case "clear":
                    out = (ink, ink, ink)
                    a *= 0.16 + 0.8 * s
                case "tint":
                    func mix(_ c: Float) -> Float { c * 0.22 * (1 - s) + (c * 0.75 + 0.25) * s }
                    out = (mix(tr), mix(tg), mix(tb))
                default:
                    break
                }
                p[0] = UInt8(min(1, out.0) * a * 255)
                p[1] = UInt8(min(1, out.1) * a * 255)
                p[2] = UInt8(min(1, out.2) * a * 255)
                p[3] = UInt8(a * 255)
            }
        }
    }

    // L'icone du fichier Calendrier est fixe : le jour est dessine ici, comme le fait le Dock d'Apple
    static func calendar(_ date: Date) -> NSImage {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: appLanguage == "en" ? "en_GB" : "fr_FR")
        formatter.dateFormat = "EEE"
        let name = formatter.string(from: date)
        let week = name.prefix(1).uppercased() + name.dropFirst()
        let day = String(Calendar.current.component(.day, from: date))
        return NSImage(size: NSSize(width: 256, height: 256), flipped: false) { _ in
            let plate = NSRect(x: 25, y: 25, width: 206, height: 206)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: plate, xRadius: 47, yRadius: 47).fill()
            func write(_ text: String, _ font: NSFont, _ color: NSColor, middle: CGFloat) {
                let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
                let size = line.size()
                // Centre sur la hauteur des majuscules
                let base = middle - font.capHeight / 2 + font.descender
                line.draw(at: NSPoint(x: 128 - size.width / 2, y: base))
            }
            write(week, NSFont.systemFont(ofSize: 47, weight: .medium), NSColor(srgbRed: 1, green: 0.231, blue: 0.188, alpha: 1), middle: 183)
            write(day, NSFont.systemFont(ofSize: 122, weight: .regular), NSColor(white: 0.12, alpha: 1), middle: 98)
            return true
        }
    }
}

// Le bas du fond d'ecran, flou : sert de fond quand le dock est transparent devant celui d'Apple
struct Wallpaper {
    var image: NSImage
    var luminance: Double
}

extension DockModel {
    static func systemIsDark() -> Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    var baseColor: NSColor {
        NSColor(hex: dockColor) ?? (systemDark ? NSColor(srgbRed: 0.176, green: 0.18, blue: 0.18, alpha: 1)
                                               : NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1))
    }

    // Texte clair ou fonce selon ce qu'il y a vraiment derriere
    var darkContent: Bool {
        let behind = wallpaper?.luminance ?? (systemDark ? 0.2 : 0.75)
        return baseColor.luminance * (1 - transparency) + behind * transparency < 0.55
    }

    func refreshIcons() {
        iconTicket += 1
        let current = iconTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.iconTicket == current else { return }
            self.dropIcons()
        }
    }

    func updateWallpaper() {
        guard transparency > 0, let screen = NSScreen.screens.first,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            wallpaperKey = ""
            if wallpaper != nil { wallpaper = nil }
            return
        }
        let size = screen.frame.size
        let place = side
        let key = "\(url.path)|\(size)|\(place)"
        guard key != wallpaperKey else { return }
        wallpaperKey = key
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = DockModel.strip(of: url, screen: size, side: place)
            DispatchQueue.main.async {
                guard let self = self, self.wallpaperKey == key else { return }
                self.wallpaper = result
                self.refreshIcons()
            }
        }
    }

    static let stripHeight: CGFloat = 120

    private static func strip(of url: URL, screen: CGSize, side: DockSide) -> Wallpaper? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2000]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // Remplit l'ecran sans deformer, comme le reglage par defaut de macOS
        let scale = max(screen.width / CGFloat(picture.width), screen.height / CGFloat(picture.height))
        let extra = CGSize(width: CGFloat(picture.width) * scale - screen.width, height: CGFloat(picture.height) * scale - screen.height)
        let placed = CIImage(cgImage: picture)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: -extra.width / 2, y: -extra.height / 2))
        let area = side.vertical
            ? CGRect(x: side == .left ? 0 : screen.width - stripHeight, y: 0, width: stripHeight, height: screen.height)
            : CGRect(x: 0, y: 0, width: screen.width, height: stripHeight)
        let blurred = placed.clampedToExtent().applyingGaussianBlur(sigma: 12).cropped(to: area)
        let context = CIContext()
        guard let result = context.createCGImage(blurred, from: area),
              let average = context.createCGImage(placed.cropped(to: area)
                .transformed(by: CGAffineTransform(translationX: -area.minX, y: 0))
                .transformed(by: CGAffineTransform(scaleX: 8 / area.width, y: 8 / area.height)),
                                                  from: CGRect(x: 0, y: 0, width: 8, height: 8)) else { return nil }
        let rep = NSBitmapImageRep(cgImage: average)
        var sum = 0.0
        for x in 0..<8 { for y in 0..<8 { sum += rep.colorAt(x: x, y: y)?.luminance ?? 0.5 } }
        return Wallpaper(image: NSImage(cgImage: result, size: area.size), luminance: sum / 64)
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
            if settings.musicHide != oldValue.musicHide { lastMusic = Date(); checkMusicIdle() }
        }
    }
    @Published var language = "auto" {
        didSet {
            UserDefaults.standard.set(language, forKey: "language")
            applyLanguage()
        }
    }
    @Published var batteryMinutes: Int? = nil
    @Published var musicIdle = false
    private var lastMusic = Date()
    var onLanguage: () -> Void = {}
    var onEditWidget: (DockWidget) -> Void = { _ in }
    private var names: [String: String] = [:]
    @Published var battery: Int? = nil
    @Published var charging = false
    @Published var player: String? = nil
    @Published var track = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var chronoStart: Date? = nil
    @Published var chronoTotal = 0.0
    let motion = DockMotion()
    var onResize: () -> Void = {}
    var onSide: () -> Void = {}
    var onSettings: () -> Void = {}
    var onFolder: (String?) -> Void = { _ in }
    @Published var trusted = false
    @Published var side = DockSide.bottom { didSet { UserDefaults.standard.set(side.rawValue, forKey: "side"); wallpaperKey = ""; updateWallpaper(); onSide() } }
    @Published var minimizeEffect = "genie" { didSet { UserDefaults.standard.set(minimizeEffect, forKey: "minimizeEffect") } }
    @Published var bounces = true { didSet { UserDefaults.standard.set(bounces, forKey: "bounces") } }
    @Published var dots = true { didSet { UserDefaults.standard.set(dots, forKey: "dots") } }
    @Published var showsOpenApps = true { didSet { UserDefaults.standard.set(showsOpenApps, forKey: "showsOpenApps") } }
    @Published var showsRecents = false { didSet { UserDefaults.standard.set(showsRecents, forKey: "showsRecents") } }
    @Published var recents: [String] = []
    // Apparence. Couleur vide : suit le mode clair ou sombre du Mac
    @Published var dockColor = "" { didSet { UserDefaults.standard.set(dockColor, forKey: "dockColor"); refreshIcons() } }
    @Published var transparency = 0.0 {
        didSet {
            UserDefaults.standard.set(transparency, forKey: "transparency")
            updateWallpaper()
            if iconStyle == "clear" { refreshIcons() }
        }
    }
    @Published var iconStyle = "color" { didSet { UserDefaults.standard.set(iconStyle, forKey: "iconStyle"); refreshIcons() } }
    @Published var iconTint = "#4C9BFF" { didSet { UserDefaults.standard.set(iconTint, forKey: "iconTint"); refreshIcons() } }
    @Published var systemDark = DockModel.systemIsDark()
    @Published var wallpaper: Wallpaper? = nil
    @Published var panelX: CGFloat = 0
    var wallpaperKey = ""
    var iconTicket = 0
    var menuTicket = 0
    var onUnlock: () -> Void = {}
    private var weatherRetry = false
    private var iconDay = 0
    // Le Dock d'Apple est affiche derriere MyDock, qui le recouvre
    @Published var covered = false
    // Un instant, pendant une reduction ou un menu : le Dock d'Apple est derriere, MyDock le cache
    @Published var masking = false
    var onReveal: (Bool) -> Void = { _ in }
    var onLogin: () -> Void = {}
    @Published var update: PendingUpdate? = nil

    // Dock opaque : celui d'Apple reste affiche derriere. Dock transparent : il est vraiment cache et ne sort qu'un instant.
    var coversDock: Bool { !autoHide && (transparency == 0 || !AppleDock.canReveal) }
    @Published var coverMargin: CGFloat? = nil   // mesuree sur le Dock d'Apple
    @Published var waitingAccess = false
    @Published var launching: String? = nil
    @Published var hiddenWidgets: Set<String> = ["downloads", "screenshot"]
    @Published var size: Double = 46 { didSet { UserDefaults.standard.set(size, forKey: "size") } }
    @Published var zoom: Double = 1.6 { didSet { UserDefaults.standard.set(zoom, forKey: "zoom") } }
    @Published var autoHide = false { didSet { UserDefaults.standard.set(autoHide, forKey: "autoHide") } }
    @Published var alignDock = true { didSet { UserDefaults.standard.set(alignDock, forKey: "alignDock") } }
    @Published var autoUpdate = true { didSet { UserDefaults.standard.set(autoUpdate, forKey: "autoUpdate") } }
    @Published var badges: [String: String] = [:]
    @Published var folders: [String: AppFolder] = [:]
    private var icons: [String: NSImage] = [:]
    private var previews: [String: NSImage] = [:]
    private var bundleIDs: [String: String] = [:]
    private let badgeQueue = DispatchQueue(label: "mydock.badges")
    private let menuQueue = DispatchQueue(label: "mydock.menu")
    @Published var runningPinned: Set<String> = []
    @Published var extraApps: [String] = []
    @Published var screenWidth: CGFloat = 1440
    private var extraSlots = 1

    private var timers: [Timer] = []
    private let scriptQueue = DispatchQueue(label: "mydock.music")

    init() {
        let store = UserDefaults.standard
        // Reprend les reglages de l'ancien identifiant de l'app
        if store.object(forKey: "items") == nil, let old = store.persistentDomain(forName: "local.mondock.app") {
            for (key, value) in old { store.set(value, forKey: key) }
        }
        if let value = store.object(forKey: "size") as? Double { size = value }
        // Une fois : reprend la taille reglee dans le Dock d'Apple
        if !store.bool(forKey: "appleSize") {
            let apple = store.double(forKey: "savedTileSize")
            size = apple > 0 ? min(128, max(16, apple)) : 128
            store.set(true, forKey: "appleSize")
        }
        if let value = store.object(forKey: "zoom") as? Double { zoom = value }
        if let value = store.stringArray(forKey: "hiddenWidgets") { hiddenWidgets = Set(value) }
        autoHide = store.bool(forKey: "autoHide")
        if let value = store.object(forKey: "alignDock") as? Bool { alignDock = value }
        settings = WidgetSettings.load()
        // Derniere meteo connue, en attendant la nouvelle
        if let data = store.data(forKey: "weather") { weatherNow = try? JSONDecoder().decode(WeatherNow.self, from: data) }
        // Une fois : retour aux couleurs d'origine, et le chrono apparait a la place du Pomodoro
        if !store.bool(forKey: "reset13") {
            for key in ["dockColor", "transparency", "iconStyle"] { store.removeObject(forKey: key) }
            hiddenWidgets.remove("pomodoro")
            store.set(Array(hiddenWidgets), forKey: "hiddenWidgets")
            store.set(true, forKey: "reset13")
        }
        side = DockSide(rawValue: store.string(forKey: "side") ?? "") ?? .bottom
        minimizeEffect = store.string(forKey: "minimizeEffect") ?? "genie"
        bounces = store.object(forKey: "bounces") as? Bool ?? true
        dots = store.object(forKey: "dots") as? Bool ?? true
        showsOpenApps = store.object(forKey: "showsOpenApps") as? Bool ?? true
        showsRecents = store.bool(forKey: "showsRecents")
        chronoTotal = store.double(forKey: "chronoTotal")
        chronoStart = store.object(forKey: "chronoStart") as? Date
        dockColor = store.string(forKey: "dockColor") ?? ""
        iconStyle = store.string(forKey: "iconStyle") ?? "color"
        iconTint = store.string(forKey: "iconTint") ?? "#4C9BFF"
        transparency = store.double(forKey: "transparency")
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
        refreshIcons()
        onLanguage()
    }

    // Affichage
    func shows(_ widget: DockWidget) -> Bool { !hiddenWidgets.contains(widget.rawValue) }
    var musicVisible: Bool { shows(.music) && !musicIdle }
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
        let others = (showsOpenApps ? extraApps : []) + (showsRecents ? recents.filter { !items.contains($0) && !extraApps.contains($0) } : [])
        if !others.isEmpty {
            let last = ids.lastIndex { isApp($0) || isFolder($0) } ?? -1
            ids.insert(contentsOf: [DockModel.extrasSeparator] + others, at: last + 1)
        }
        return ids
    }

    // Tout le dock est dessine a l'echelle 1 (une case de 54 points) puis agrandi d'un bloc.
    // Proportions relevees sur le Dock d'Apple : les icones occupent presque toute leur case.
    static let baseIcon: CGFloat = 51.5
    static let baseGap: CGFloat = 2.5
    // Espace autour du fond d'un widget (les icones d'apps ont deja le leur dans leur image)
    static let widgetInset: CGFloat = 4

    // Le dock peut aller d'un bord a l'autre, avec 8 points de marge comme en bas
    private var roomLength: CGFloat { screenWidth - 16 }

    // Longueur a l'echelle 1, avec une place gardee pour les autres apps ouvertes
    private func baseLength(compact: Bool) -> CGFloat {
        // Inutile quand la taille change en direct : le dock remplit alors toujours l'ecran
        let reserved = AppleDock.canResizeLive ? 0 : max(0, extraSlots - (showsOpenApps ? extraApps.count : 0))
        var total: CGFloat = 20 + CGFloat(reserved) * (DockModel.baseIcon + DockModel.baseGap)
        for id in display { total += (isIcon(id) ? DockModel.baseIcon : baseWidth(id, compact: compact)) + DockModel.baseGap }
        return total
    }

    fileprivate func baseWidth(_ id: String, compact: Bool) -> CGFloat {
        guard let widget = widgetKind(id) else { return 13 }
        return (side.vertical ? tileLength(widget) : tileWidth(widget, compact: compact)) + 2 * DockModel.widgetInset
    }

    // Echelle choisie, limitee par la place a l'ecran. Le titre de la musique ne disparait qu'en dernier recours.
    private var fitting: (unit: CGFloat, compact: Bool, rest: CGFloat) {
        let wanted = CGFloat(size) / DockModel.baseIcon
        var room = roomLength / baseLength(compact: false)
        var compact = false
        if settings.musicTitle && musicVisible && !side.vertical && room < min(wanted, 0.55) {
            compact = true
            room = roomLength / baseLength(compact: true)
        }
        // Pas entier, comme les cases du Dock d'Apple
        let step = DockModel.baseIcon + DockModel.baseGap
        let unit = max(24, (step * min(wanted, room)).rounded(.down)) / step
        // Au maximum, le reste de l'arrondi va aux widgets : aucun vide sur les cotes
        let length = (baseLength(compact: compact) - DockModel.baseGap) * unit
        let rest = wanted >= room ? min(60, max(0, roomLength - length)) : 0
        return (unit: unit, compact: compact, rest: rest)
    }

    var compact: Bool { fitting.compact }

    // Au-dela, le dock ne tiendrait plus sur l'ecran
    var maxSize: Double {
        let room = Double(roomLength / baseLength(compact: false) * DockModel.baseIcon)
        return max(20, min(128, room))
    }

    // Comme chez Apple : tout a droite, le dock remplit l'ecran et le reste quand on retire des apps
    func resize(to value: Double) {
        let next = value >= maxSize - 0.3 ? 128 : max(16, value)
        if next != size { size = next }
    }

    var layout: DockLayout {
        let ids = display
        let choice = fitting
        let tight = choice.compact
        let unit = choice.unit
        var result = DockLayout()
        result.unit = unit
        result.gap = DockModel.baseGap * unit
        result.size = DockModel.baseIcon * unit
        result.ids = ids
        result.side = side
        let tiles = ids.contains { !isIcon($0) && !isSeparator($0) }
        // Epaisseur : une colonne plus large quand il y a des widgets sur le cote
        result.cross = tiles && side.vertical ? 64 * unit : result.size
        let tileCount = ids.filter { !isIcon($0) && !isSeparator($0) }.count
        let bonus = tileCount > 0 ? choice.rest / CGFloat(tileCount) : 0
        var x: CGFloat = 0
        for id in ids {
            let icon = isIcon(id)
            let width = icon ? result.size : baseWidth(id, compact: tight) * unit + (isSeparator(id) ? 0 : bonus)
            result.widths.append(width)
            result.magnifies.append(icon)
            result.zones.append(isFolder(id) ? result.size * 0.32 : (isApp(id) ? result.size * 0.25 : 0))
            result.centers.append(x + width / 2)
            x += width + result.gap
        }
        // Place restante de chaque cote pour la vague, jusqu'au bord de l'ecran
        result.room = max(0, (screenWidth - (x - result.gap) - 20 * unit) / 2 - 2)
        return result
    }

    // Change des que la largeur ou la hauteur du dock doit changer
    // Epaisseur du Dock d'Apple pour la meme taille de case, a recouvrir : la case plus une marge presque fixe
    var crossPad: CGFloat {
        let current = layout
        let pitch = current.size + current.gap
        let margin = coverMargin ?? (pitch >= 50 ? 19 : 15)
        return max(pitch + margin - current.cross, 12 * current.unit) / 2
    }

    var layoutKey: String {
        let current = layout
        let end = (current.centers.last ?? 0) + (current.widths.last ?? 0) / 2
        return "\(end)|\(current.size)|\(zoom)|\(coverMargin ?? 0)|\(side)"
    }

    func icon(_ path: String) -> NSImage {
        if let image = icons[path] { return image }
        let image: NSImage
        if let folder = folders[path] {
            image = DockModel.bitmap(folderIcon(folder))
        } else if let widget = widgetKind(path) {
            image = widget == .trash ? DockModel.bitmap(widgetIcon(widget)) : styled(widgetIcon(widget))
        } else if bundleID(path) == "com.apple.iCal" {
            image = styled(IconStyler.calendar(Date()))
        } else {
            image = styled(NSWorkspace.shared.icon(forFile: path))
        }
        icons[path] = image
        return image
    }

    private func styled(_ image: NSImage) -> NSImage {
        let style = iconStyle, dark = darkContent
        let tint = NSColor(hex: iconTint) ?? .systemBlue
        return DockModel.bitmap(image) { IconStyler.apply(style, to: $0, dark: dark, tint: tint) }
    }

    // Une app dans chaque style, pour choisir a l'oeil dans les reglages
    func preview(_ style: String) -> NSImage {
        if let image = previews[style] { return image }
        let path = apps.first { isApp($0) && bundleID($0) != "com.apple.finder" } ?? "/System/Applications/Notes.app"
        let dark = baseColor.luminance < 0.55
        let tint = NSColor(hex: iconTint) ?? .systemBlue
        let image = DockModel.bitmap(NSWorkspace.shared.icon(forFile: path)) { IconStyler.apply(style, to: $0, dark: dark, tint: tint) }
        previews[style] = image
        return image
    }

    func dropIcons() {
        objectWillChange.send()
        icons = [:]
        previews = [:]
    }

    // Le jour affiche sur Calendrier change a minuit
    private func checkDay() {
        let day = Calendar.current.component(.day, from: Date())
        if iconDay != 0 && day != iconDay {
            dropIcons()
            // Minuit (ou le reveil du Mac, s'il dormait) : recherche d'une mise a jour
            Updater.check(manual: false)
        }
        iconDay = day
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
    private static func bitmap(_ image: NSImage, change: (NSBitmapImageRep) -> Void = { _ in }) -> NSImage {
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
        change(rep)
        let result = NSImage(size: NSSize(width: side, height: side))
        result.addRepresentation(rep)
        return result
    }

    private func folderIcon(_ folder: AppFolder) -> NSImage {
        let images = folder.apps.prefix(4).map { icon($0) }
        let strength: CGFloat = iconStyle == "clear" ? 0.25 : 0.55
        return NSImage(size: NSSize(width: 256, height: 256), flipped: false) { _ in
            let plate = NSRect(x: 24, y: 24, width: 208, height: 208)
            NSColor(white: 0.55, alpha: strength).setFill()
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
        guard running else {
            if bounces { launching = path }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                if self?.launching == path { self?.launching = nil }
            }
            openDirectly(path)
            return
        }
        pressTile(path)
    }

    private func openDirectly(_ path: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path),
                                           configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error != nil else { return }
            // Deuxieme essai par la commande du systeme
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-a", path]
            do { try process.run() } catch { NSLog("MyDock : ouverture impossible : \(error)") }
        }
    }

    // App deja ouverte : on clique sur sa case dans le Dock d'Apple, meme cache.
    // Lui seul sait changer de bureau, ressortir une fenetre reduite ou rouvrir une fenetre.
    private func pressTile(_ path: String) {
        guard trusted,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            openDirectly(path)
            return
        }
        let pid = dock.processIdentifier
        let id = bundleID(path)
        badgeQueue.async { [weak self] in
            let tiles = DockModel.readTiles(pid)
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard let tile = tiles.first(where: { self.bundleID($0.path) == id }) else {
                    self.unminimize(path)
                    self.openDirectly(path)
                    return
                }
                let element = tile.element
                self.menuQueue.async {
                    let result = AXUIElementPerformAction(element, "AXPress" as CFString)
                    // cannotComplete : le Dock a recu le clic mais repond lentement. Ne pas ouvrir une deuxieme fois.
                    guard result != .success, result != .cannotComplete else { return }
                    DispatchQueue.main.async { [weak self] in self?.openDirectly(path) }
                }
            }
        }
    }

    private static func readTiles(_ pid: pid_t) -> [(path: String, element: AXUIElement)] {
        let dock = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(dock, 1)
        var result: [(path: String, element: AXUIElement)] = []
        for list in (attribute(dock, "AXChildren") as? [AXUIElement]) ?? [] {
            for item in (attribute(list, "AXChildren") as? [AXUIElement]) ?? [] {
                if let url = attribute(item, "AXURL") as? URL { result.append((path: url.path, element: item)) }
            }
        }
        return result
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
        // Le Finder est toujours premier mais n'est pas dans la liste d'Apple
        var paths = ["/System/Library/CoreServices/Finder.app"]
        for tile in AppleDock.originalTiles() {
            guard let path = AppleDock.path(of: tile) else { continue }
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
        if newExtra != extraApps {
            // Les apps qu'on vient de fermer deviennent les apps recentes (trois au plus)
            let closed = extraApps.filter { !newExtra.contains($0) }
            let kept = (closed + recents).filter { !newExtra.contains($0) && !pinnedIDs.contains(bundleID($0)) }
            var list: [String] = []
            for path in kept where !list.contains(path) { list.append(path) }
            recents = Array(list.prefix(3))
            extraApps = newExtra
            if showsOpenApps { extraSlots = min(5, max(extraSlots, newExtra.count)) }
        }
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
        Updater.check(manual: false)
        updateBadges()
        every(3) { [weak self] in self?.updateBadges() }
        every(2) { [weak self] in self?.refreshRunning() }
        updateWeather()
        updateBattery()
        updateMusic()
        every(900) { [weak self] in self?.updateWeather() }
        every(60) { [weak self] in self?.updateBattery() }
        every(4) { [weak self] in self?.updateMusic() }
        every(5) { [weak self] in self?.checkDay() }
        every(30) { [weak self] in self?.updateWallpaper() }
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
        URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let degrees = current["temperature_2m"] as? Double else {
                // Nouvel essai rapide : une coupure ne doit pas laisser le widget vide
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let text = "\(Date()) statut \(status) \(error?.localizedDescription ?? "")"
                DispatchQueue.main.async {
                    UserDefaults.standard.set(text, forKey: "weatherReport")
                    guard let self = self, !self.weatherRetry else { return }
                    self.weatherRetry = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                        self.weatherRetry = false
                        self.updateWeather()
                    }
                }
                return
            }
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
                if let saved = try? JSONEncoder().encode(now) { UserDefaults.standard.set(saved, forKey: "weather") }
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

    private func checkMusicIdle() {
        if playing && player != nil { lastMusic = Date() }
        let idle = settings.musicHide > 0 && Date().timeIntervalSince(lastMusic) > Double(settings.musicHide) * 60
        if idle != musicIdle { musicIdle = idle }
    }

    func updateMusic() {
        checkMusicIdle()
        guard shows(.music), let name = runningPlayer() else {
            if player != nil { player = nil }
            if !track.isEmpty { track = ""; artist = ""; playing = false }
            return
        }
        // "is running" : sans ce test, macOS rouvrirait une app qu'on vient de quitter
        let script = "if application \"\(name)\" is running then tell application \"\(name)\" to return (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track)"
        scriptQueue.async { [weak self] in
            let result = DockModel.runScript(script)
            DispatchQueue.main.async {
                guard let self = self else { return }
                let parts = (result ?? "").components(separatedBy: "\n")
                self.player = name
                if parts.count >= 3 {
                    self.playing = parts[0] == "playing"
                    // Une musique repart : le widget revient aussitot
                    if self.playing { self.lastMusic = Date(); if self.musicIdle { self.musicIdle = false } }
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
        guard let name = player else {
            // Rien d'ouvert : le bouton lecture ouvre le lecteur
            let spotify = "/Applications/Spotify.app"
            let useMusic = settings.musicPlayer == "Music" || !FileManager.default.fileExists(atPath: spotify)
            if command == "playpause" { openDirectly(useMusic ? "/System/Applications/Music.app" : spotify) }
            return
        }
        scriptQueue.async { [weak self] in
            _ = DockModel.runScript("if application \"\(name)\" is running then tell application \"\(name)\" to \(command)")
            DispatchQueue.main.async { self?.updateMusic() }
        }
    }

    // Chrono : un clic lance ou met en pause
    var chronoPaused: Bool { chronoStart == nil && chronoTotal > 0 }

    func chronoSeconds(at date: Date) -> Double {
        chronoTotal + (chronoStart.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    func toggleChrono() {
        if chronoStart != nil {
            chronoTotal = chronoSeconds(at: Date())
            chronoStart = nil
        } else {
            chronoStart = Date()
        }
        saveChrono()
    }

    func resetChrono() {
        chronoStart = nil
        chronoTotal = 0
        saveChrono()
    }

    private func saveChrono() {
        UserDefaults.standard.set(chronoTotal, forKey: "chronoTotal")
        UserDefaults.standard.set(chronoStart, forKey: "chronoStart")
    }
}

// MARK: - Interface
// Mesures de la rangee au repos
enum DockSide: String, CaseIterable {
    case bottom, left, right

    var vertical: Bool { self != .bottom }
    // Vers le centre de l'ecran, vers le bord, et dans le sens de la rangee
    var inner: Edge.Set { self == .bottom ? .top : (self == .left ? .trailing : .leading) }
    var outer: Edge.Set { self == .bottom ? .bottom : (self == .left ? .leading : .trailing) }
    var start: Edge.Set { vertical ? .top : .leading }
    var end: Edge.Set { vertical ? .bottom : .trailing }
    var along: Edge.Set { vertical ? .vertical : .horizontal }
    var across: Edge.Set { vertical ? .horizontal : .vertical }
    var anchor: UnitPoint { self == .bottom ? .bottom : (self == .left ? .leading : .trailing) }
    var alignment: Alignment { self == .bottom ? .bottom : (self == .left ? .leading : .trailing) }

    // Decalage dans le sens de la rangee, et vers le centre de l'ecran
    func shift(along value: CGFloat) -> CGSize { vertical ? CGSize(width: 0, height: value) : CGSize(width: value, height: 0) }
    func shift(inward value: CGFloat) -> CGSize {
        switch self {
        case .bottom: return CGSize(width: 0, height: -value)
        case .left: return CGSize(width: value, height: 0)
        case .right: return CGSize(width: -value, height: 0)
        }
    }
}

struct DockLayout {
    var side = DockSide.bottom
    var cross: CGFloat = 46     // epaisseur du contenu
    var unit: CGFloat = 1       // echelle de tout le dock
    var room: CGFloat = 0       // place libre de chaque cote
    var ids: [String] = []
    var widths: [CGFloat] = []
    var magnifies: [Bool] = []
    var zones: [CGFloat] = []   // partie centrale ou l'on peut deposer une app (0 : aucune)
    var centers: [CGFloat] = []
    var size: CGFloat = 46
    var gap: CGFloat = 10

    // Marges transparentes autour du dock : place pour les icones agrandies et leur nom
    // (sur le cote, le nom de l'app s'ecrit a cote de l'icone et demande plus de place)
    func headroom(_ zoom: CGFloat) -> CGFloat { size * (zoom - 1) + (side.vertical ? 200 : 36) }
    func sideMargin(_ zoom: CGFloat) -> CGFloat { size * (zoom - 1) * 1.6 + 12 }
}

// Agrandissement des icones autour de la souris
struct Wave {
    var scales: [CGFloat] = []
    var offsets: [CGFloat] = []
    var left: CGFloat = 0
    var right: CGFloat = 0

    // focus : point agrandi impose (dock fige pendant un menu). Sinon, celui qui s'affiche sous la souris.
    init(_ layout: DockLayout, zoom: CGFloat, mouse: CGFloat?, focus: CGFloat? = nil) {
        let count = layout.ids.count
        guard let mouse = mouse, count > 0 else {
            scales = Array(repeating: 1, count: count)
            offsets = Array(repeating: 0, count: count)
            return
        }
        let curve = Curve(layout, zoom)
        let point = focus ?? curve.solve(-20, curve.end + 20) { curve.place($0, around: $0, curve.fit($0)) - mouse }
        let fit = curve.fit(point)
        for index in 0..<count {
            let distance = abs(point - layout.centers[index])
            var scale = fit.scale
            if layout.magnifies[index], distance < curve.radius {
                let wave = cos(Double(distance / curve.radius) * Double.pi / 2)
                scale *= 1 + (zoom - 1) * CGFloat(wave * wave)
            }
            scales.append(scale)
            offsets.append(curve.place(layout.centers[index], around: point, fit) - layout.centers[index])
        }
        left = -fit.start
        right = fit.right
    }

    // Point a agrandir pour que l'icone reste exactement a sa place de repos
    static func focus(_ layout: DockLayout, zoom: CGFloat, center: CGFloat) -> CGFloat {
        let curve = Curve(layout, zoom)
        func gap(_ point: CGFloat) -> CGFloat { center - curve.place(center, around: point, curve.fit(point)) }
        let low = center - curve.radius, high = center + curve.radius
        guard gap(low) < 0, gap(high) > 0 else { return center }
        return curve.solve(low, high, gap)
    }

    // Etirement de la rangee autour d'un point. Chaque icone et la moitie des espaces voisins s'etirent, les widgets non.
    // Quand la place manque, toute la rangee retrecit un peu : rien ne se chevauche, rien ne sort de l'ecran.
    private struct Curve {
        let layout: DockLayout
        let zoom: CGFloat
        let half: CGFloat
        let radius: CGFloat
        let end: CGFloat

        init(_ layout: DockLayout, _ zoom: CGFloat) {
            self.layout = layout
            self.zoom = zoom
            half = (layout.size + layout.gap) / 2
            radius = half * 5
            end = (layout.centers.last ?? 0) + (layout.widths.last ?? 0) / 2
        }

        private func stretch(_ distance: CGFloat) -> CGFloat {
            let t = max(-radius, min(radius, distance))
            return (zoom - 1) / 2 * (t + radius / .pi * CGFloat(sin(Double(t / radius) * Double.pi)))
        }

        private func extra(_ x: CGFloat, around point: CGFloat) -> CGFloat {
            var sum: CGFloat = 0
            for index in layout.centers.indices where layout.magnifies[index] {
                let start = layout.centers[index] - half
                if x > start { sum += stretch(min(x, start + 2 * half) - point) - stretch(start - point) }
            }
            return sum
        }

        func fit(_ point: CGFloat) -> (start: CGFloat, scale: CGFloat, right: CGFloat) {
            let left = extra(point, around: point)
            let right = extra(.greatestFiniteMagnitude, around: point) - left
            let a = min(left, layout.room), b = min(right, layout.room)
            return (start: -a, scale: (end + a + b) / max(1, end + left + right), right: b)
        }

        func place(_ x: CGFloat, around point: CGFloat, _ fit: (start: CGFloat, scale: CGFloat, right: CGFloat)) -> CGFloat {
            fit.start + fit.scale * (x + extra(x, around: point))
        }

        func solve(_ from: CGFloat, _ to: CGFloat, _ value: (CGFloat) -> CGFloat) -> CGFloat {
            var low = from, high = to
            for _ in 0..<18 {
                let middle = (low + high) / 2
                if value(middle) < 0 { low = middle } else { high = middle }
            }
            return (low + high) / 2
        }
    }
}

// Souris et glisser, a part du reste : seule la rangee se redessine pendant un mouvement
final class DockMotion: ObservableObject {
    @Published var mouseX: CGFloat? = nil
    @Published var locked = false
    var focus: CGFloat?
    // Taille au debut, quand on tire un separateur pour redimensionner
    var resizeStart: (size: Double, mouse: NSPoint)?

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
    var padding: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, padding)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: min(width, height) * 0.27, style: .continuous).fill(Color.primary.opacity(0.08)))
    }
}

// Proportions relevees sur le Dock d'Apple : 39 % de l'icone, posee dans son coin
struct BadgeView: View {
    let label: String?
    let icon: CGFloat

    var body: some View {
        if let label = label {
            let side = max(13, icon * 0.39)
            Text(label)
                .font(.system(size: side * 0.56, weight: .regular))
                .foregroundColor(Color(.sRGB, red: 1, green: 1, blue: 1, opacity: 1))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, side * 0.27)
                .frame(minWidth: side)
                .frame(height: side)
                .background(Capsule().fill(Color(.sRGB, red: 1, green: 0.231, blue: 0.188, opacity: 1)))
                .compositingGroup()
                .shadow(color: Color.black.opacity(0.3), radius: side * 0.09, y: side * 0.05)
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
        .environment(\.colorScheme, model.darkContent ? .dark : .light)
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
                .overlay(alignment: .topTrailing) { BadgeView(label: model.badge(path), icon: 54) }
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
        DockRow(model: model, motion: model.motion, layout: model.layout, zoom: CGFloat(model.zoom),
                covered: model.covered || model.masking, pad: model.crossPad,
                look: DockLook(base: model.baseColor, transparency: model.transparency,
                               picture: model.wallpaper?.image, panelX: model.panelX))
            .fixedSize()
            .environment(\.colorScheme, model.darkContent ? .dark : .light)
            .onChange(of: model.layoutKey) { model.onResize() }
    }
}

struct DockLook {
    var base: NSColor
    var transparency: Double
    var picture: NSImage?
    var panelX: CGFloat
}

struct DockRow: View {
    let model: DockModel
    @ObservedObject var motion: DockMotion
    let layout: DockLayout
    let zoom: CGFloat

    let covered: Bool
    let pad: CGFloat
    let look: DockLook

    private var headroom: CGFloat { layout.headroom(zoom) }
    private var sideMargin: CGFloat { layout.sideMargin(zoom) }

    var body: some View {
        let dragging = motion.dragged != nil
        let current = dragging ? motion.frozen : layout
        let wave = Wave(current, zoom: zoom, mouse: dragging ? nil : motion.mouseX, focus: motion.locked ? motion.focus : nil)
        let side = current.side
        let stack = side.vertical ? AnyLayout(VStackLayout(alignment: .center, spacing: current.gap))
                                  : AnyLayout(HStackLayout(alignment: .center, spacing: current.gap))
        return stack {
            ForEach(Array(current.ids.enumerated()), id: \.element) { index, id in
                cell(id, index: index, layout: current, wave: wave)
            }
        }
        .padding(side.inner, headroom)
        .contentShape(Rectangle())
        .coordinateSpace(name: "row")
        .padding(side.inner, -headroom)
        .padding(side.along, 10 * current.unit)
        .padding(side.across, pad)
        .background { plate(wave) }
        .animation(.interactiveSpring(response: 0.12, dampingFraction: 0.9), value: motion.mouseX)
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach { model.addApp($0) }
            return true
        }
        .padding(side.inner, headroom)
        .padding(side.along, sideMargin)
        .padding(side.outer, 4)
    }

    // Du fond vers l'avant : verre (ou fond d'ecran devant le Dock d'Apple), puis couleur choisie
    private func backdrop(_ wave: Wave) -> some View {
        let side = layout.side
        // Coin du fond d'ecran pose contre le bord de l'ecran, 8 points derriere le bord du dock
        let corner: Alignment = side == .bottom ? .bottomLeading : (side == .left ? .topLeading : .topTrailing)
        let along = wave.left - look.panelX - sideMargin
        let edge = side.shift(inward: -8)
        return ZStack {
            if covered {
                Rectangle().fill(Color(nsColor: look.base))
                if look.transparency > 0, let picture = look.picture {
                    Color.clear.overlay(alignment: corner) {
                        Image(nsImage: picture)
                            .resizable()
                            .frame(width: picture.size.width, height: picture.size.height)
                            .offset(x: edge.width + (side.vertical ? 0 : along), y: edge.height + (side.vertical ? along : 0))
                    }
                }
            } else if look.transparency > 0 {
                // Vrai verre : on voit ce qu'il y a derriere, de moins en moins flou jusqu'a 100 %
                Rectangle().fill(.ultraThinMaterial).opacity(min(1, 2 * (1 - look.transparency)))
                // Presque invisible, mais garde les clics entre deux icones
                Rectangle().fill(Color.black.opacity(0.02))
            }
            Rectangle().fill(Color(nsColor: look.base).opacity(1 - look.transparency))
        }
    }

    private func plate(_ wave: Wave) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26 * layout.unit, style: .continuous)
        return shape
            .fill(.clear)
            .background { backdrop(wave).clipShape(shape) }
            .overlay(shape.strokeBorder(Color.white.opacity(0.2)))
            .contentShape(Rectangle())
            .contextMenu {
                Button(tr("Ajouter un séparateur")) { model.addSeparator() }
                Button(tr("Réglages de MyDock…")) { model.onSettings() }
            }
            .padding(layout.side.start, -wave.left)
            .padding(layout.side.end, -wave.right)
    }

    private func isUnderMouse(_ index: Int, _ layout: DockLayout, _ wave: Wave) -> Bool {
        guard motion.dragged == nil, !motion.locked, let mouse = motion.mouseX else { return false }
        return abs(mouse - layout.centers[index] - wave.offsets[index]) <= (layout.widths[index] * wave.scales[index] + layout.gap) / 2
    }

    private func cell(_ id: String, index: Int, layout: DockLayout, wave: Wave) -> some View {
        let moving = motion.dragged == id
        let hovered = isUnderMouse(index, layout, wave)
        let shift: CGFloat = motion.dragged == nil ? wave.offsets[index] : motion.offset(index)
        let slide: Animation? = moving ? nil : Animation.easeOut(duration: 0.15)
        return CellView(model: model, id: id, side: layout.side, size: layout.size, unit: layout.unit, width: layout.widths[index], cross: layout.cross,
                        scale: wave.scales[index], hovered: hovered, highlighted: motion.over == id)
            .opacity(moving && motion.outside ? 0.35 : 1)
            .offset(layout.side.shift(along: shift))
            .animation(slide, value: motion.target)
            .zIndex(moving ? 2 : (hovered ? 1 : 0))
            .highPriorityGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("row"))
                    .onChanged { value in
                        if resize(id, value.translation) { return }
                        drag(id, value.location)
                    }
                    .onEnded { _ in
                        if motion.resizeStart != nil { motion.resizeStart = nil } else { model.endDrag() }
                    }
            )
    }

    // Comme le Dock d'Apple : tirer un separateur vers le centre de l'ecran agrandit le dock
    private func resize(_ id: String, _ move: CGSize) -> Bool {
        let mouse = NSEvent.mouseLocation
        if motion.resizeStart == nil {
            guard motion.dragged == nil, model.isSeparator(id) else { return false }
            let across = layout.side.vertical ? abs(move.width) : abs(move.height)
            let along = layout.side.vertical ? abs(move.height) : abs(move.width)
            guard id == DockModel.extrasSeparator || across > along else { return false }
            motion.mouseX = nil
            motion.resizeStart = (size: Double(layout.size), mouse: mouse)
        }
        guard let start = motion.resizeStart else { return false }
        let pull: CGFloat
        switch layout.side {
        case .bottom: pull = mouse.y - start.mouse.y
        case .left: pull = mouse.x - start.mouse.x
        case .right: pull = start.mouse.x - mouse.x
        }
        model.resize(to: start.size + Double(pull))
        return true
    }

    private func drag(_ id: String, _ point: CGPoint) {
        // Le trait devant les apps ouvertes est automatique, il ne se deplace pas
        guard id != DockModel.extrasSeparator else { return }
        if motion.dragged != id {
            guard motion.begin(id, layout) else { return }
            model.onFolder(nil)
        }
        // Sorti du dock : assez loin vers le centre de l'ecran
        let outside: Bool
        switch layout.side {
        case .bottom: outside = point.y < headroom - 86
        case .left: outside = point.x > layout.cross + 86
        case .right: outside = point.x < headroom - 86
        }
        motion.update(x: layout.side.vertical ? point.y : point.x, outside: outside, canEnterFolders: model.isApp(id))
    }
}

// Un element du dock. Ne se redessine que si ses propres valeurs changent.
struct CellView: View {
    @ObservedObject var model: DockModel
    let id: String
    let side: DockSide
    let size: CGFloat
    let unit: CGFloat
    let width: CGFloat
    let cross: CGFloat
    let scale: CGFloat
    let hovered: Bool
    let highlighted: Bool

    var body: some View {
        if model.isSeparator(id) {
            separator
        } else if model.isIcon(id) {
            icon
        } else if let widget = model.widgetKind(id) {
            WidgetView(model: model, widget: widget,
                       width: side.vertical ? cross : width - 2 * DockModel.widgetInset * unit,
                       height: side.vertical ? width - 2 * DockModel.widgetInset * unit : size * 0.83,
                       vertical: side.vertical, unit: unit)
                .frame(width: side.vertical ? cross : width, height: side.vertical ? width : size)
                .scaleEffect(scale, anchor: side.anchor)
                .contextMenu {
                    Button(tr("Modifier le widget…")) { model.onEditWidget(widget) }
                    Button(tr("Masquer")) { model.setWidget(widget, visible: false) }
                    Button(tr("Réglages de MyDock…")) { model.onSettings() }
                }
        }
    }

    private var separator: some View {
        Rectangle().fill(Color.primary.opacity(0.25))
            .frame(width: side.vertical ? size : 1, height: side.vertical ? 1 : size)
            .frame(width: side.vertical ? size : width, height: side.vertical ? width : size)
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
            .overlay(alignment: side.alignment) {
                Circle().fill(Color.primary.opacity(running && model.dots ? 0.7 : 0))
                    .frame(width: 4, height: 4)
                    .offset(side.shift(inward: -5))
            }
            .overlay(alignment: side == .bottom ? .top : side.alignment) {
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
        let lift: CGFloat = bouncing ? 14 : 0
        let motion: Animation = bouncing
            ? Animation.easeInOut(duration: 0.3).repeatForever(autoreverses: true)
            : Animation.easeOut(duration: 0.2)
        return Image(nsImage: model.icon(id))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .overlay(alignment: .topTrailing) {
                BadgeView(label: model.badge(id), icon: size)
            }
            .scaleEffect(scale, anchor: side.anchor)
            .offset(side.shift(inward: lift))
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
            .offset(side.shift(inward: side == .bottom ? size * (scale - 1) + 28 : size * scale + 14))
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
    let vertical: Bool
    let unit: CGFloat     // echelle du dock : tout le widget suit

    var body: some View {
        switch widget {
        case .clock: clock
        case .weather: weather
        case .music: music
        case .pomodoro: chrono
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
        let analog = model.settings.clockStyle == "analog"
        let stack = analog && !vertical ? AnyLayout(HStackLayout(spacing: 6 * unit)) : AnyLayout(VStackLayout(spacing: 0))
        return Tile(width: width, height: height, padding: (vertical ? 3 : 10) * unit) {
            stack {
                if analog {
                    AnalogClock(date: date, zone: model.zone, seconds: model.settings.clockSeconds,
                                side: vertical ? 42 * unit : min(38 * unit, height - 6 * unit))
                } else {
                    Text(model.timeText(date))
                        .font(.system(size: 17 * unit, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                if !detail.isEmpty { Text(detail).font(.system(size: 10 * unit)).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(vertical ? 0.5 : 0.9)
        }
    }

    private var weather: some View {
        let detail = model.weatherDetail
        return Tile(width: width, height: height, padding: (vertical ? 3 : 10) * unit) {
            VStack(spacing: 0) {
                HStack(spacing: 5 * unit) {
                    Image(systemName: model.weatherSymbol).font(.system(size: 14 * unit)).symbolRenderingMode(.multicolor)
                    Text(model.temperature).font(.system(size: 15 * unit, weight: .medium, design: .rounded))
                }
                if !detail.isEmpty { Text(detail).font(.system(size: 10 * unit)).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(vertical ? 0.5 : 0.9)
        }
        .help(vertical && !detail.isEmpty ? model.settings.weatherCity + " : " + detail : model.settings.weatherCity)
    }

    private var music: some View {
        Tile(width: width, height: height, padding: (vertical ? 2 : 10) * unit) {
            HStack(spacing: (vertical ? 2 : 10) * unit) {
                if model.settings.musicTitle && !model.compact && !vertical {
                    VStack(alignment: .leading, spacing: 1 * unit) {
                        Text(model.track.isEmpty ? tr("Musique") : model.track).font(.system(size: 12 * unit, weight: .semibold))
                        Text(model.track.isEmpty ? tr("Rien en lecture") : model.artist).font(.system(size: 10 * unit)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                if model.settings.musicSkip {
                    control("backward.fill", tr("Précédent")) { model.music("previous track") }
                }
                control(model.playing ? "pause.fill" : "play.fill", model.track.isEmpty ? tr("Musique") : "\(model.track) – \(model.artist)") { model.music("playpause") }
                if model.settings.musicSkip {
                    control("forward.fill", tr("Suivant")) { model.music("next track") }
                }
            }
        }
    }

    private func control(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13 * unit))
                .frame(width: 18 * unit, height: 28 * unit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private var chrono: some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 2 * unit)) : AnyLayout(HStackLayout(spacing: 6 * unit))
        return Tile(width: width, height: height, padding: (vertical ? 3 : 10) * unit) {
            stack {
                Button { model.toggleChrono() } label: {
                    HStack(spacing: (vertical ? 2 : 5) * unit) {
                        Image(systemName: model.chronoStart == nil ? "stopwatch" : "pause.fill")
                            .font(.system(size: (vertical ? 10 : 13) * unit))
                            .foregroundStyle(Color.orange)
                        if model.chronoStart != nil {
                            TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
                                chronoText(model.chronoSeconds(at: context.date))
                            }
                        } else {
                            chronoText(model.chronoTotal)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("Chrono : cliquer pour lancer ou mettre en pause"))
                // Toujours la, pour que le widget garde sa largeur
                Group {
                    Button { model.resetChrono() } label: {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 11 * unit)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tr("Remettre à zéro"))
                    .accessibilityLabel(tr("Remettre à zéro"))
                    .disabled(!model.chronoPaused)
                    .opacity(model.chronoPaused ? 1 : 0)
                }
            }
        }
    }

    private func chronoText(_ value: Double) -> some View {
        let seconds = Int(value)
        let text = seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
        return Text(text)
            .font(.system(size: 14 * unit, weight: .medium, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var battery: some View {
        let level = model.battery ?? 0
        let color: Color = level <= 20 && !model.charging ? .red : .green
        let time = model.batteryTimeText
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 1 * unit)) : AnyLayout(HStackLayout(spacing: 5 * unit))
        return Tile(width: width, height: height, padding: (vertical ? 3 : 10) * unit) {
            stack {
                if model.settings.batteryStyle == "ring" {
                    ring(level, color)
                } else {
                    HStack(spacing: (vertical ? 2 : 5) * unit) {
                        Image(systemName: model.charging ? "bolt.fill" : "battery.75percent").foregroundStyle(color)
                            .font(.system(size: (vertical ? 10 : 13) * unit))
                        if model.settings.batteryPercent {
                            Text("\(level)%").font(.system(size: (vertical ? 11 : 13) * unit, weight: .medium, design: .rounded))
                        }
                    }
                }
                if !time.isEmpty { Text(time).font(.system(size: 11 * unit)).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .fixedSize()
        }
    }

    private func ring(_ level: Int, _ color: Color) -> some View {
        let side = vertical ? 34 * unit : min(34 * unit, height - 6 * unit)
        return ZStack {
            Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3.5 * unit)
            Circle().trim(from: 0, to: CGFloat(level) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: 3.5 * unit, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if model.settings.batteryPercent {
                Text("\(level)").font(.system(size: 11 * unit, weight: .semibold, design: .rounded))
            } else {
                Image(systemName: model.charging ? "bolt.fill" : "laptopcomputer").font(.system(size: 10 * unit))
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
        case .pomodoro: chronoOptions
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
            HStack {
                Text(tr("Masquer sans musique"))
                Spacer()
                Picker(tr("Masquer sans musique"), selection: $model.settings.musicHide) {
                    Text(tr("Jamais")).tag(0)
                    ForEach([1, 5, 15, 30, 60], id: \.self) { minutes in
                        Text(minutes == 60 ? tr("Après 1 h") : String(format: tr("Après %d min"), minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            if model.settings.musicTitle && model.compact {
                Text(tr("Le titre s'affiche quand il y a assez de place dans le dock."))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var chronoOptions: some View {
        Group {
            Text(tr("Un clic lance le chrono, un autre le met en pause.")).foregroundStyle(.secondary)
            Button(tr("Remettre à zéro")) { model.resetChrono() }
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
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, look, widgets, behavior, about

    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: return tr("Général")
        case .look: return tr("Apparence")
        case .widgets: return "Widgets"
        case .behavior: return tr("Comportement")
        case .about: return tr("Mises à jour")
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .look: return "paintpalette.fill"
        case .widgets: return "square.grid.2x2.fill"
        case .behavior: return "cursorarrow.motionlines"
        case .about: return "arrow.down.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .general: return .gray
        case .look: return .orange
        case .widgets: return .teal
        case .behavior: return .blue
        case .about: return .green
        }
    }
}

final class SettingsState: ObservableObject {
    @Published var page = SettingsPage.general
}

// Petit carre colore avec un symbole, comme dans les Reglages de macOS
struct SymbolTile: View {
    let symbol: String
    let color: Color
    var side: CGFloat = 24

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
            .fill(color.gradient)
            .frame(width: side, height: side)
            .overlay(Image(systemName: symbol).font(.system(size: side * 0.54, weight: .medium)).foregroundStyle(Color.white))
    }
}

struct SettingsView: View {
    @ObservedObject var model: DockModel
    @ObservedObject var state: SettingsState

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(state.page.title)
                    .font(.system(size: 20, weight: .bold))
                    .padding(.horizontal, 24)
                    .padding(.top, 20)
                Form { page }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 700, height: 540)
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text("MyDock").font(.system(size: 14, weight: .semibold))
                    Text("Version " + Updater.version).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 14)
            ForEach(SettingsPage.allCases) { page in
                let chosen = state.page == page
                Button { state.page = page } label: {
                    HStack(spacing: 9) {
                        SymbolTile(symbol: page.symbol, color: page.color)
                        Text(page.title).foregroundStyle(chosen ? Color.white : Color.primary)
                        Spacer(minLength: 0)
                        if page == .about, model.update != nil {
                            Circle().fill(Color.red).frame(width: 8, height: 8)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(chosen ? Color.accentColor : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(12)
        .padding(.top, 34)
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var page: some View {
        switch state.page {
        case .general: general
        case .look: look
        case .widgets: widgets
        case .behavior: behavior
        case .about: about
        }
    }

    // MARK: General
    @ViewBuilder
    private var general: some View {
        Section(tr("Position")) {
            HStack(spacing: 14) {
                positionCard(.left, tr("Gauche"))
                positionCard(.bottom, tr("Bas"))
                positionCard(.right, tr("Droite"))
            }
            .frame(maxWidth: .infinity)
        }
        Section(tr("Taille")) {
            Slider(value: Binding(get: { min(model.size, model.maxSize) }, set: { model.resize(to: $0) }),
                   in: 16...max(17, model.maxSize)) {
                Text(tr("Taille"))
            } minimumValueLabel: {
                Image(systemName: "app").font(.system(size: 9))
            } maximumValueLabel: {
                Image(systemName: "app").font(.system(size: 17))
            }
            Slider(value: $model.zoom, in: 1...2.2) {
                Text(tr("Agrandissement au survol"))
            } minimumValueLabel: {
                Text(tr("Non")).font(.caption)
            } maximumValueLabel: {
                Text(tr("Max")).font(.caption)
            }
        }
        Section {
            Toggle(tr("Masquer automatiquement"), isOn: $model.autoHide)
            Toggle(tr("Ouvrir au démarrage"), isOn: Binding(
                get: { SMAppService.mainApp.status == .enabled },
                set: { _ in model.onLogin() }
            ))
            Toggle(tr("Pastilles de notification"), isOn: Binding(
                get: { model.badgesOn },
                set: { model.setBadges($0) }
            ))
            if model.waitingAccess {
                Text(tr("Dernière étape : active MyDock dans la fenêtre Accessibilité de macOS. L'interrupteur s'allumera tout seul."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Picker(tr("Langue"), selection: $model.language) {
                Text(tr("Automatique")).tag("auto")
                Text("Français").tag("fr")
                Text("English").tag("en")
            }
        }
    }

    // Petit ecran avec le dock a sa place
    private func positionCard(_ side: DockSide, _ title: String) -> some View {
        let chosen = model.side == side
        return Button { if !chosen { model.side = side } } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.12)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 104, height: 66)
                    .overlay(alignment: side.alignment) {
                        Capsule().fill(Color.primary.opacity(0.75))
                            .frame(width: side.vertical ? 7 : 58, height: side.vertical ? 40 : 7)
                            .padding(5)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(chosen ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: chosen ? 2.5 : 1))
                Text(title).font(.system(size: 12, weight: chosen ? .semibold : .regular))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
    }

    // MARK: Apparence
    @ViewBuilder
    private var look: some View {
        Section(tr("Couleur du dock")) {
            HStack(spacing: 10) {
                ForEach(["", "#1C1C1E", "#F2F2F4", "#6E6E73", "#1F3A5F", "#274638", "#5E2B2B"], id: \.self) { hex in
                    swatch(hex)
                }
                Spacer()
                ColorPicker("", selection: colorBinding(\.dockColor, model.baseColor), supportsOpacity: false)
                    .labelsHidden()
                    .help(tr("Choisir une couleur"))
            }
            HStack {
                Slider(value: $model.transparency, in: 0...1, label: { Text(tr("Transparence")) })
                Text("\(Int((model.transparency * 100).rounded())) %")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 46, alignment: .trailing)
            }
        }
        Section(tr("Style des apps")) {
            HStack(spacing: 8) {
                ForEach(IconStyler.styles, id: \.self) { style in styleCard(style) }
            }
            .frame(maxWidth: .infinity)
            if model.iconStyle == "tint" {
                ColorPicker(tr("Couleur des apps"), selection: colorBinding(\.iconTint, .systemBlue), supportsOpacity: false)
            }
        }
        if !model.dockColor.isEmpty || model.transparency > 0 || model.iconStyle != "color" {
            Section {
                Button(tr("Revenir aux couleurs d'origine")) {
                    model.dockColor = ""
                    model.transparency = 0
                    model.iconStyle = "color"
                }
            }
        }
    }

    private func styleCard(_ style: String) -> some View {
        let chosen = model.iconStyle == style
        return Button { model.iconStyle = style } label: {
            VStack(spacing: 5) {
                Image(nsImage: model.preview(style))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 50, height: 50)
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: model.baseColor)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(chosen ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: chosen ? 2.5 : 1))
                Text(IconStyler.title(style))
                    .font(.system(size: 11, weight: chosen ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
    }

    // MARK: Widgets
    @ViewBuilder
    private var widgets: some View {
        Section {
            ForEach(DockWidget.allCases.filter { $0 != .badges }) { widget in
                HStack(spacing: 10) {
                    SymbolTile(symbol: widget.symbol, color: widget.color, side: 26)
                    Text(widget.title)
                    Spacer()
                    if model.shows(widget), !model.isIcon(widget.itemID) {
                        Button(tr("Régler")) { model.onEditWidget(widget) }.controlSize(.small)
                    }
                    Toggle(widget.title, isOn: Binding(
                        get: { model.shows(widget) },
                        set: { model.setWidget(widget, visible: $0) }
                    ))
                    .labelsHidden()
                }
            }
        } footer: {
            Text(tr("Clic droit sur un widget du dock pour le régler."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Comportement
    @ViewBuilder
    private var behavior: some View {
        Section(tr("Fenêtres réduites")) {
            Picker(tr("Effet de réduction"), selection: $model.minimizeEffect) {
                Text(tr("Génie")).tag("genie")
                Text(tr("Échelle")).tag("scale")
            }
            Toggle(tr("Replier les fenêtres vers leur icône"), isOn: $model.alignDock)
        }
        Section(tr("Apps")) {
            Toggle(tr("Animer l'ouverture des apps"), isOn: $model.bounces)
            Toggle(tr("Point sous les apps ouvertes"), isOn: $model.dots)
            Toggle(tr("Afficher les autres apps ouvertes"), isOn: $model.showsOpenApps)
            Toggle(tr("Afficher les apps récentes"), isOn: $model.showsRecents)
            Button(tr("Remettre l'ordre du Dock d'Apple")) { model.restoreOrder() }
        }
        Section {
            Button(tr("Autres réglages de macOS…")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    // MARK: Mises a jour
    @ViewBuilder
    private var about: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text("MyDock " + Updater.version).font(.system(size: 16, weight: .semibold))
                    Text(model.update.map { String(format: tr("La version %@ est disponible."), $0.version) } ?? tr("Aucune mise à jour en attente."))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let update = model.update {
                    Button(tr("Installer")) { Updater.install(update) }.buttonStyle(.borderedProminent)
                } else {
                    Button(tr("Rechercher")) { Updater.check(manual: true) }
                }
            }
            .padding(.vertical, 4)
        }
        Section {
            Toggle(tr("Installer automatiquement"), isOn: $model.autoUpdate)
        } footer: {
            Text(tr(model.autoUpdate
                    ? "MyDock cherche à l'ouverture puis chaque nuit à minuit, installe la nouvelle version et te prévient."
                    : "MyDock cherche à l'ouverture puis chaque nuit à minuit, et te prévient sans rien installer."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func colorBinding(_ key: ReferenceWritableKeyPath<DockModel, String>, _ fallback: NSColor) -> Binding<Color> {
        Binding(get: { Color(nsColor: NSColor(hex: model[keyPath: key]) ?? fallback) },
                set: { model[keyPath: key] = NSColor($0).hex })
    }

    // Premier rond, moitie claire moitie foncee : suit le mode du Mac
    private func swatch(_ hex: String) -> some View {
        let chosen = model.dockColor == hex
        return Button { model.dockColor = hex } label: {
            ZStack {
                if let color = NSColor(hex: hex) {
                    Circle().fill(Color(nsColor: color))
                } else {
                    Circle().fill(LinearGradient(stops: [.init(color: .white, location: 0.5), .init(color: .black, location: 0.5)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1)
            }
            .frame(width: 26, height: 26)
            .padding(3)
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: chosen ? 2.5 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hex.isEmpty ? tr("Automatique") : hex)
    }
}

// MARK: - Avis de MyDock, en haut a droite comme une notification
struct Notice {
    var title: String
    var text: String
    var button: String? = nil
    var action: () -> Void = {}
    var stays = false
}

struct NoticeView: View {
    let notice: Notice
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.system(size: 13, weight: .semibold))
                Text(notice.text).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            VStack(spacing: 5) {
                if let button = notice.button {
                    Button(button) { onClose(); notice.action() }.buttonStyle(.borderedProminent)
                }
                Button(notice.button == nil ? "OK" : tr("Plus tard"), action: onClose)
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 350)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
        .padding(18)
        .fixedSize()
    }
}

// MARK: - Mises a jour depuis le GitHub de Tom
struct PendingUpdate {
    var build: Int
    var version: String
    var script: String
}

enum Updater {
    static let source = "https://raw.githubusercontent.com/Maradantom/mydock/main/installer-mydock.sh"
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    static var build: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    // Branches par l'app au demarrage
    static var show: (Notice) -> Void = { _ in }
    static var found: (PendingUpdate?) -> Void = { _ in }
    static var automatic: () -> Bool = { true }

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
        let lines = script.components(separatedBy: "\n").prefix(40)
        let number = lines.first { $0.hasPrefix("BUILD=") }.map { String($0.dropFirst(6)) } ?? ""
        guard status == 200, script.hasPrefix("#!/bin/bash"),
              script.contains("\n# FIN-MYDOCK\n"),
              let latest = Int(number) else {
            if manual {
                show(Notice(title: tr("Recherche impossible"), text: tr("Impossible de vérifier les mises à jour pour le moment.")))
            }
            return
        }
        let title = lines.first { $0.hasPrefix("VERSION=") }.map { String($0.dropFirst(8)) } ?? "\(latest)"
        guard latest > build else {
            found(nil)
            if manual { show(Notice(title: tr("MyDock est à jour"), text: "Version " + version)) }
            return
        }
        let update = PendingUpdate(build: latest, version: title, script: script)
        found(update)
        // Une version qui n'a pas pu s'installer n'est pas retentee toute seule
        let failed = UserDefaults.standard.integer(forKey: "triedBuild") == latest
        if automatic() && !failed && !manual {
            install(update)
            return
        }
        show(Notice(title: String(format: tr("MyDock %@ est disponible"), title),
                    text: tr("MyDock redémarre tout seul après l'installation."),
                    button: tr("Installer"), action: { install(update) }, stays: true))
    }

    static func install(_ update: PendingUpdate) {
        UserDefaults.standard.set(update.build, forKey: "triedBuild")
        show(Notice(title: String(format: tr("Installation de MyDock %@"), update.version),
                    text: tr("MyDock redémarre tout seul après l'installation."), stays: true))
        let file = NSTemporaryDirectory() + "mydock-\(update.build).sh"
        let log = NSHomeDirectory() + "/Library/Logs/MyDock.log"
        do {
            try update.script.write(toFile: file, atomically: true, encoding: .utf8)
            // Groupe de processus a part : l'installation survit a la fermeture de MyDock
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-c", "set -m; nohup /bin/bash \"$1\" > \"$2\" 2>&1 < /dev/null &", "mydock", file, log]
            try process.run()
        } catch {
            show(Notice(title: tr("Installation impossible"), text: error.localizedDescription))
            return
        }
        // Toujours la au bout de trois minutes : la compilation a echoue
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) {
            show(Notice(title: tr("La mise à jour n'a pas pu s'installer"),
                        text: tr("Ta version actuelle continue de marcher."), stays: true))
        }
    }

    // Au premier lancement d'une nouvelle version
    static func welcome() {
        let store = UserDefaults.standard
        let seen = store.string(forKey: "seenVersion")
        let known = seen != nil || store.integer(forKey: "triedBuild") > 0
        store.set(version, forKey: "seenVersion")
        if known, seen != version {
            show(Notice(title: String(format: tr("MyDock %@ est installé"), version), text: tr("La mise à jour s'est bien passée.")))
        }
    }
}

// MARK: - Alignement du Dock d'Apple cache
// macOS replie une fenetre vers la place de son app dans le Dock d'Apple, meme cache.
// On range donc ce Dock cache comme MyDock, avec des espaces a la place des widgets.
struct DockPlan {
    var tiles: [[String: Any]]
    var tileSize: Double
    var targets: [(id: String, x: CGFloat)]   // centre voulu, depuis le milieu de l'ecran
    var pitch: CGFloat
}

enum DockAligner {
    // Rapports mesures sur le Mac puis gardes : taille d'une case, et place prise a droite
    static var tileRatio: Double {
        get { UserDefaults.standard.object(forKey: "dockTileRatio") as? Double ?? 0.95 }
        set { UserDefaults.standard.set(min(1.4, max(0.6, newValue)), forKey: "dockTileRatio") }
    }
    static var rightUnits: Double {
        get { UserDefaults.standard.object(forKey: "dockRightUnits") as? Double ?? 1.7 }
        set { UserDefaults.standard.set(min(6, max(-2, newValue)), forKey: "dockRightUnits") }
    }

    // Nombre de demi-cases vides avant chaque app, puis a la fin
    static func gaps(wanted: [CGFloat], finder: CGFloat?, pitch: CGFloat, right: CGFloat) -> (before: [Int], end: Int) {
        guard let first = wanted.first else { return ([], 0) }
        let half = pitch / 2
        // Du bord gauche de la premiere app jusqu'a la fin des apps
        var before = [0]
        var cursor = first + half
        for x in wanted.dropFirst() {
            let count = max(0, Int(((x - half - cursor) / half).rounded()))
            before.append(count)
            cursor += CGFloat(count) * half + pitch
        }
        // Le Dock est centre : son bord gauche est l'oppose de son bord droit
        let latest = first - half - pitch
        let left = min(latest, finder.map { $0 - half } ?? latest)
        let end = max(0, Int(((-left - cursor - right) / half).rounded()))
        let realLeft = -(cursor + CGFloat(end) * half + right)
        before[0] = max(0, Int(((first - half - pitch - realLeft) / half).rounded()))
        return (before, end)
    }

    static func spacers(_ halves: Int) -> [[String: Any]] {
        let full: [String: Any] = ["tile-type": "spacer-tile", "tile-data": [String: Any]()]
        let small: [String: Any] = ["tile-type": "small-spacer-tile", "tile-data": [String: Any]()]
        return Array(repeating: full, count: halves / 2) + Array(repeating: small, count: halves % 2)
    }
}

extension DockModel {
    // Change quand il faut refaire l'alignement (pas a chaque ouverture d'app)
    var alignKey: String {
        let shown = items.filter { id in
            guard let widget = widgetKind(id) else { return true }
            return shows(widget)
        }
        let inside = folderIDs.map { folders[$0]?.apps.joined(separator: ",") ?? "" }
        // Seuls tes changements dans MyDock comptent ici, jamais une app ou une chanson qui arrive
        let current = layout
        var fixed: CGFloat = 0
        for id in shown where !isIcon(id) { fixed += baseWidth(id, compact: false) }
        // La taille se change en direct ; elle ne compte que si ce n'est pas possible sur ce Mac
        let pitch = AppleDock.canResizeLive ? 0 : Int(current.size + current.gap)
        return "\(shown)|\(inside)|\(pitch)|\(Int(fixed / 12))|\(Int(screenWidth))|\(alignDock)|\(autoHide)|\(side)|\(minimizeEffect)|\(showsOpenApps)|\(coversDock)"
    }

    func dockPlan() -> DockPlan? {
        guard alignDock, trusted || AXIsProcessTrusted() else { return nil }
        let current = layout
        guard let last = current.centers.last, let lastWidth = current.widths.last else { return nil }
        let middle = (last + lastWidth / 2) / 2
        let pitch = current.size + current.gap
        var known: [String: [String: Any]] = [:]
        for tile in AppleDock.originalTiles() {
            if let path = AppleDock.path(of: tile) { known[bundleID(path)] = tile }
        }
        var finder: CGFloat?
        var chosen: [(path: String, x: CGFloat)] = []
        for (index, id) in current.ids.enumerated() where items.contains(id) {
            let x = current.centers[index] - middle
            var path = id
            if let folder = folders[id] {
                // Une seule case pour un dossier : son app ouverte, sinon la premiere
                guard let app = folder.apps.first(where: { runningPinned.contains($0) }) ?? folder.apps.first else { continue }
                path = app
            }
            guard isApp(path) else { continue }
            if bundleID(path) == "com.apple.finder" { finder = x; continue }
            chosen.append((path: path, x: x))
        }
        guard chosen.count > 1 else { return nil }
        let extras = CGFloat(extraApps.count + AppleDock.otherTilesCount())
        let right = (CGFloat(DockAligner.rightUnits) + extras) * pitch
        let gaps = DockAligner.gaps(wanted: chosen.map { $0.x }, finder: finder, pitch: pitch, right: right)
        var tiles: [[String: Any]] = []
        for (index, app) in chosen.enumerated() {
            tiles += DockAligner.spacers(gaps.before[index])
            tiles.append(known[bundleID(app.path)] ?? AppleDock.tile(for: app.path))
        }
        tiles += DockAligner.spacers(gaps.end)
        return DockPlan(tiles: tiles, tileSize: Double(pitch) * DockAligner.tileRatio,
                        targets: chosen.map { (id: bundleID($0.path), x: $0.x) }, pitch: pitch)
    }

    // Compare la place reelle des cases a la place voulue, et corrige les rapports.
    // Repond vrai s'il faut appliquer un nouveau plan.
    func measureDock(_ plan: DockPlan, screenMiddle: CGFloat, vertical: Bool, round: Int, mayAdjust: Bool,
                     done: @escaping (_ size: Bool, _ offset: Bool, _ rest: CGFloat, _ plate: CGRect) -> Void) {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            report("Dock introuvable", round)
            done(false, false, 0, .zero)
            return
        }
        let pid = dock.processIdentifier
        badgeQueue.async { [weak self] in
            let frames = DockModel.readFrames(pid, vertical: vertical)
            let plate = DockModel.readPlate(pid)
            DispatchQueue.main.async {
                guard let self = self else { return }
                var real: [String: (x: CGFloat, width: CGFloat)] = [:]
                for frame in frames { real[self.bundleID(frame.path)] = (x: frame.x, width: frame.width) }
                let pairs = plan.targets.compactMap { target in
                    real[target.id].map { (offset: $0.x - screenMiddle - target.x, width: $0.width) }
                }
                guard pairs.count > 1 else {
                    self.report("cases lues : \(frames.count), reconnues : \(pairs.count)", round)
                    done(false, false, 0, .zero)
                    return
                }
                let width = pairs.map { $0.width }.sorted()[pairs.count / 2]
                let offset = pairs.map { $0.offset }.sorted()[pairs.count / 2]
                let edges = [pairs.first, pairs.last].compactMap { $0 }.map { Int($0.offset) }
                let raw = frames.prefix(3).map { "\(Int($0.x))/\(Int($0.width))" }
                self.report(String(format: "case %.1f voulue %.1f, ecart %.1f", width, plan.pitch, offset)
                            + ", bords \(edges), brut \(raw), milieu \(Int(screenMiddle)), cases \(frames.count), plaque \(plate)", round)
                guard width > 5 else { done(false, false, 0, .zero); return }
                // Taille tres loin de celle demandee : le changement en direct ne marche pas ici
                if AppleDock.canResizeLive, round > 1, width / plan.pitch < 0.7 || width / plan.pitch > 1.4 {
                    AppleDock.giveUpLiveResize()
                    done(false, true, 0, plate)
                    return
                }
                let resize = abs(width - plan.pitch) > 0.6 && round < (AppleDock.canResizeLive ? 5 : 2)
                if resize { DockAligner.tileRatio *= Double(plan.pitch / width) }
                // Un decalage de plus d'une demi-case demande de deplacer les espaces, donc un redemarrage
                let move = !resize && mayAdjust && abs(offset) > plan.pitch * 0.5
                if move { DockAligner.rightUnits -= Double(2 * offset / plan.pitch) }
                done(resize, move, abs(offset) <= plan.pitch * 0.5 ? offset : 0, plate)
            }
        }
    }

    // Garde les dernieres mesures dans les reglages de l'app, pour pouvoir comprendre un decalage
    private func report(_ text: String, _ round: Int) {
        var list = UserDefaults.standard.stringArray(forKey: "alignReport") ?? []
        list.append("\(Date()) v\(Updater.build) essai \(round) : \(text)")
        UserDefaults.standard.set(Array(list.suffix(12)), forKey: "alignReport")
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = attribute(element, "AXPosition"), CFGetTypeID(position) == AXValueGetTypeID(),
              let extent = attribute(element, "AXSize"), CFGetTypeID(extent) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin)
        AXValueGetValue(extent as! AXValue, .cgSize, &rect.size)
        return rect
    }

    // Fond du Dock d'Apple, en coordonnees comptees depuis le haut de l'ecran
    private static func readPlate(_ pid: pid_t) -> CGRect {
        let dock = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(dock, 1)
        let lists = (attribute(dock, "AXChildren") as? [AXUIElement]) ?? []
        return lists.compactMap { frame(of: $0) }.max { $0.width * $0.height < $1.width * $1.height } ?? .zero
    }

    private static func readFrames(_ pid: pid_t, vertical: Bool) -> [(path: String, x: CGFloat, width: CGFloat)] {
        let dock = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(dock, 1)
        var result: [(path: String, x: CGFloat, width: CGFloat)] = []
        for list in (attribute(dock, "AXChildren") as? [AXUIElement]) ?? [] {
            for item in (attribute(list, "AXChildren") as? [AXUIElement]) ?? [] {
                guard let url = attribute(item, "AXURL") as? URL,
                      let position = attribute(item, "AXPosition"), CFGetTypeID(position) == AXValueGetTypeID(),
                      let extent = attribute(item, "AXSize"), CFGetTypeID(extent) == AXValueGetTypeID() else { continue }
                var point = CGPoint.zero
                var size = CGSize.zero
                AXValueGetValue(position as! AXValue, .cgPoint, &point)
                AXValueGetValue(extent as! AXValue, .cgSize, &size)
                result.append(vertical ? (path: url.path, x: point.y + size.height / 2, width: size.height)
                                       : (path: url.path, x: point.x + size.width / 2, width: size.width))
            }
        }
        return result
    }
}

// MARK: - Dock d'Apple (cache puis remis exactement comme avant)
enum AppleDock {
    private static let domain = "com.apple.dock" as CFString
    private static let store = UserDefaults.standard

    // MyDock remplace toujours le Dock d'Apple, qui revient quand on masque ou quitte MyDock
    static let wanted = true

    private static func read(_ key: String) -> Any? {
        CFPreferencesCopyAppValue(key as CFString, domain)
    }

    private static func write(_ key: String, _ value: NSNumber?) {
        CFPreferencesSetAppValue(key as CFString, value, domain)
    }

    // Liste d'origine des apps : la copie gardee si le Dock cache est aligne, sinon la vraie
    static func originalTiles() -> [[String: Any]] {
        if let saved = store.array(forKey: "savedTiles") as? [[String: Any]] { return saved }
        return (read("persistent-apps") as? [[String: Any]]) ?? []
    }

    static func otherTilesCount() -> Int { (read("persistent-others") as? [Any])?.count ?? 0 }

    static func path(of tile: [String: Any]) -> String? {
        guard let data = tile["tile-data"] as? [String: Any],
              let file = data["file-data"] as? [String: Any],
              let address = file["_CFURLString"] as? String else { return nil }
        return address.hasPrefix("file:") ? URL(string: address)?.path : address
    }

    static func tile(for path: String) -> [String: Any] {
        let file: [String: Any] = ["_CFURLString": URL(fileURLWithPath: path).absoluteString, "_CFURLStringType": 15]
        return ["tile-type": "file-tile", "tile-data": ["file-data": file]]
    }

    private static func align(_ plan: DockPlan) {
        if store.array(forKey: "savedTiles") == nil {
            let tiles = originalTiles()
            // Sans liste d'origine lisible, on ne touche a rien
            guard !tiles.isEmpty else { return }
            store.set((read("tilesize") as? NSNumber)?.doubleValue ?? 0, forKey: "savedTileSize")
            store.set((read("show-recents") as? NSNumber)?.boolValue ?? true, forKey: "savedRecents")
            store.set(tiles, forKey: "savedTiles")
            store.synchronize()
        }
        // L'agrandissement au survol deplacerait les cases du Dock cache
        if store.object(forKey: "savedMagnification") == nil {
            store.set((read("magnification") as? NSNumber)?.boolValue ?? false, forKey: "savedMagnification")
        }
        write("magnification", NSNumber(value: false))
        CFPreferencesSetAppValue("persistent-apps" as CFString, plan.tiles as CFArray, domain)
        write("tilesize", NSNumber(value: plan.tileSize))
        write("show-recents", NSNumber(value: false))
    }

    // Remet la liste, la taille et les apps recentes d'origine
    private static func unalign() {
        guard let tiles = store.array(forKey: "savedTiles") else { return }
        CFPreferencesSetAppValue("persistent-apps" as CFString, tiles as CFArray, domain)
        let size = store.double(forKey: "savedTileSize")
        write("tilesize", size > 0 ? NSNumber(value: size) : nil)
        write("show-recents", NSNumber(value: store.bool(forKey: "savedRecents")))
        if store.object(forKey: "savedMagnification") != nil {
            write("magnification", NSNumber(value: store.bool(forKey: "savedMagnification")))
            store.removeObject(forKey: "savedMagnification")
        }
        CFPreferencesAppSynchronize(domain)
        store.removeObject(forKey: "savedTiles")
    }

    static var covered: Bool { store.bool(forKey: "dockSaved") && store.bool(forKey: "dockCovered") }

    // Change un reglage en gardant l'ancien, a remettre plus tard
    private static func setForNow(_ key: String, _ value: Bool) {
        if store.object(forKey: "old." + key) == nil {
            store.set((read(key) as? NSNumber) ?? NSNumber(value: -1), forKey: "old." + key)
        }
        write(key, NSNumber(value: value))
    }

    private static func setText(_ key: String, _ value: String) {
        if store.object(forKey: "text." + key) == nil {
            store.set((read(key) as? String) ?? "", forKey: "text." + key)
        }
        CFPreferencesSetAppValue(key as CFString, value as CFString, domain)
    }

    private static func undoText(_ key: String) {
        guard let old = store.string(forKey: "text." + key) else { return }
        CFPreferencesSetAppValue(key as CFString, old.isEmpty ? nil : old as CFString, domain)
        store.removeObject(forKey: "text." + key)
    }

    private static func undo(_ key: String) {
        guard let old = store.object(forKey: "old." + key) as? NSNumber else { return }
        write(key, old.intValue == -1 ? nil : NSNumber(value: old.boolValue))
        store.removeObject(forKey: "old." + key)
    }

    // cover : le Dock reste affiche, juste derriere MyDock. Les fenetres s'y replient donc a la bonne hauteur.
    // Fonction du systeme qu'utilisent les Reglages de macOS : change la taille sans redemarrer le Dock
    private typealias TileSetter = @convention(c) (Float) -> Void
    private static let setTile: TileSetter? = {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices"
        guard let library = dlopen(path, RTLD_NOW), let symbol = dlsym(library, "CoreDockSetTileSize") else { return nil }
        return unsafeBitCast(symbol, to: TileSetter.self)
    }()

    static var canResizeLive: Bool { setTile != nil && !store.bool(forKey: "noLiveResize") }
    static func giveUpLiveResize() { store.set(true, forKey: "noLiveResize") }

    private typealias HideSetter = @convention(c) (UInt8) -> Void
    private static let setHidden: HideSetter? = {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices"
        guard let library = dlopen(path, RTLD_NOW), let symbol = dlsym(library, "CoreDockSetAutoHideEnabled") else { return nil }
        return unsafeBitCast(symbol, to: HideSetter.self)
    }()

    static var canReveal: Bool { setHidden != nil }
    static func setHiddenLive(_ hidden: Bool) { setHidden?(hidden ? 1 : 0) }
    static var replaced: Bool { store.bool(forKey: "dockSaved") }

    // De 0 a 1, pour des cases de 16 a 128 points
    static func resizeLive(_ points: Double) {
        guard canResizeLive else { return }
        setTile?(Float(min(1, max(0, (points - 16) / 112))))
    }

    // Apps que MyDock a mises dans le Dock cache, pour voir ce que son menu y change
    static var planned: [String]?

    static func currentPaths() -> [String] {
        CFPreferencesAppSynchronize(domain)
        return ((read("persistent-apps") as? [[String: Any]]) ?? []).compactMap { path(of: $0) }
    }

    private static func signature(_ tiles: [[String: Any]]) -> String {
        // Le nom suffit : le Dock peut reecrire le chemin complet a sa facon
        tiles.map { path(of: $0).map { ($0 as NSString).lastPathComponent } ?? ($0["tile-type"] as? String ?? "?") }.joined(separator: "|")
    }

    // Le Dock tourne deja exactement avec ces reglages
    private static func matches(_ plan: DockPlan?, cover: Bool, side: DockSide, effect: String) -> Bool {
        CFPreferencesAppSynchronize(domain)
        guard store.bool(forKey: "dockSaved"), store.bool(forKey: "dockCovered") == cover,
              (read("orientation") as? String) == side.rawValue,
              (read("mineffect") as? String) == effect,
              ((read("autohide") as? NSNumber)?.boolValue ?? false) == !cover else { return false }
        guard let plan = plan else { return store.array(forKey: "savedTiles") == nil }
        guard store.array(forKey: "savedTiles") != nil,
              signature((read("persistent-apps") as? [[String: Any]]) ?? []) == signature(plan.tiles) else { return false }
        let gap = abs(((read("tilesize") as? NSNumber)?.doubleValue ?? 0) - plan.tileSize)
        if gap > 0.01 {
            guard canResizeLive else { return false }
            resizeLive(plan.tileSize)
        }
        return true
    }

    // Repond vrai si le Dock a redemarre
    @discardableResult
    static func hide(_ plan: DockPlan?, cover: Bool, side: DockSide, effect: String) -> Bool {
        planned = plan?.tiles.compactMap { path(of: $0) }
        if matches(plan, cover: cover, side: side, effect: effect) { return false }
        setText("orientation", side.rawValue)
        setText("mineffect", effect)
        if let plan = plan { align(plan) } else { unalign() }
        store.set(cover, forKey: "dockCovered")
        if cover {
            // Pas d'icone qui saute par-dessus MyDock
            setForNow("launchanim", false)
            setForNow("no-bouncing", true)
        } else {
            undo("launchanim")
            undo("no-bouncing")
        }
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
        write("autohide", NSNumber(value: !cover))
        write("autohide-delay", cover ? nil : NSNumber(value: 1000.0))
        // Quand il doit sortir un instant, il apparait d'un coup
        if store.object(forKey: "oldTimeModifier") == nil {
            store.set((read("autohide-time-modifier") as? NSNumber)?.doubleValue ?? -1, forKey: "oldTimeModifier")
        }
        write("autohide-time-modifier", NSNumber(value: 0.0))
        restart()
        return true
    }

    // Quand le Dock redemarre, macOS rouvre les fenetres reduites : on les note avant, on les reduit de nouveau apres
    static func minimizedWindows() -> [AXUIElement] {
        guard AXIsProcessTrusted() else { return [] }
        var result: [AXUIElement] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, "AXWindows" as CFString, &value) == .success,
                  let windows = value as? [AXUIElement] else { continue }
            result += windows.filter { isMinimized($0) }
        }
        return result
    }

    private static func isMinimized(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, "AXMinimized" as CFString, &value) == .success else { return false }
        return (value as? Bool) == true
    }

    static func minimizeAgain(_ windows: [AXUIElement]) {
        for window in windows where !isMinimized(window) {
            _ = AXUIElementSetAttributeValue(window, "AXMinimized" as CFString, kCFBooleanTrue)
        }
    }

    static func restore() {
        planned = nil
        guard store.bool(forKey: "dockSaved") else { return }
        unalign()
        if store.object(forKey: "oldTimeModifier") != nil {
            let old = store.double(forKey: "oldTimeModifier")
            write("autohide-time-modifier", old < 0 ? nil : NSNumber(value: old))
            store.removeObject(forKey: "oldTimeModifier")
        }
        undoText("orientation")
        undoText("mineffect")
        undo("launchanim")
        undo("no-bouncing")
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

// Suit la souris sans trou entre deux icones
final class HoverTracker: NSResponder {
    var onMove: (NSPoint?) -> Void = { _ in }

    override func mouseEntered(with event: NSEvent) { onMove(event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { onMove(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { onMove(nil) }
}

// Le clic droit sur un widget ouvre directement ses reglages
final class DockPanel: NSPanel {
    var onRightClick: (NSEvent) -> Bool = { _ in false }

    override func sendEvent(_ event: NSEvent) {
        let controlClick = event.type == .leftMouseDown && event.modifierFlags.contains(.control)
        if event.type == .rightMouseDown || controlClick, onRightClick(event) { return }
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
    private var settingsWindow: NSWindow?
    private var tucked = false
    private var alignedKey = ""
    private var pendingKey = ""
    private var alignRounds = 0
    private var currentPlan: DockPlan?
    private var planLayout = ""
    private var planExtras: [String] = []
    private var applyTicket = 0
    private var hasMoved = false
    private var lastPitch: CGFloat = 0
    private var alignShift: CGFloat = 0
    private let tracker = HoverTracker()
    private var folderPanel: NSPanel?
    private var folderShown: String?
    private var clickMonitor: Any?
    private var awaySince: Date?
    private var openMenu: NSMenu?
    private var revealTicket = 0
    private var minimizeMonitor: Any?
    private var noticePanel: NSPanel?
    private let settingsState = SettingsState()
    private var alignedMusic = true
    private var waitTicks = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = DockPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 90),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        // Juste au-dessus du Dock d'Apple (niveau 20)
        panel.level = NSWindow.Level(rawValue: 21)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        if let screen = NSScreen.screens.first {
            model.screenWidth = model.side.vertical ? screen.visibleFrame.height : screen.visibleFrame.width
        }
        model.onResize = { [weak self] in DispatchQueue.main.async { self?.layoutPanel() } }
        // Changement de cote : le Dock d'Apple suit tout de suite
        model.onSide = { [weak self] in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.closeFolder()
                self.layoutPanel()
                if AppleDock.wanted, self.panel.isVisible { self.hideAppleDock() }
            }
        }
        model.onReveal = { [weak self] show in
            if show { self?.reveal() } else { self?.conceal(after: 0.1) }
        }
        model.onLogin = { [weak self] in
            self?.toggleLogin()
            self?.model.objectWillChange.send()
        }
        Updater.show = { [weak self] notice in self?.showNotice(notice) }
        Updater.found = { [weak self] update in
            guard let self = self else { return }
            self.model.update = update
            self.buildMenu()
        }
        Updater.automatic = { [weak self] in self?.model.autoUpdate ?? true }
        model.onSettings = { [weak self] in self?.openSettings() }
        model.onFolder = { [weak self] id in self?.showFolder(id) }
        model.onEditWidget = { [weak self] widget in self?.showEditor(widget) }
        model.onLanguage = { [weak self] in self?.languageChanged() }
        model.onUnlock = { [weak self] in self?.refreshMouse() }
        panel.onRightClick = { [weak self] event in
            // La place vient du clic lui-meme : juste, meme si la souris n'a pas bouge depuis le dernier menu
            guard let self = self, let position = self.rowPosition(event.locationInWindow),
                  let target = self.model.item(at: position) else { return false }
            let id = target.id
            if let widget = self.model.widgetKind(id), !self.model.isIcon(id) {
                self.showEditor(widget)
                return true
            }
            // Une app : le menu du Dock d'Apple. Avec Option, celui de MyDock.
            if !event.modifierFlags.contains(.option), self.model.trusted, self.model.isApp(id) {
                self.closeFolder()
                self.model.showNativeMenu(id, center: target.center) { [weak self] in self?.showSimpleMenu(id) }
                return true
            }
            return false
        }
        hosting = ClickThroughHostingView(rootView: DockView(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]
        panel.contentView = hosting
        // Pendant qu'un menu de MyDock est ouvert, le dock ne bouge pas non plus
        NotificationCenter.default.addObserver(self, selector: #selector(menuOpened(_:)), name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuClosed(_:)), name: NSMenu.didEndTrackingNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
                                                          name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(themeChanged),
                                                            name: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
        tracker.onMove = { [weak self] point in self?.mouseMoved(to: point) }
        hosting.addTrackingArea(NSTrackingArea(rect: .zero,
                                               options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                               owner: tracker, userInfo: nil))

        buildMainMenu()
        buildMenu()
        model.start()
        Updater.welcome()
        watchMinimize()
        layoutPanel()
        panel.orderFrontRegardless()
        // Laisse le temps a la musique et aux apps ouvertes d'apparaitre avant d'aligner
        if AppleDock.wanted { perform(#selector(startReplacing), with: nil, afterDelay: 2.5) }
        let watcher = Timer(timeInterval: 0.12, target: self, selector: #selector(checkAutoHide), userInfo: nil, repeats: true)
        RunLoop.main.add(watcher, forMode: .common)
        let follower = Timer(timeInterval: 1.5, target: self, selector: #selector(followChanges), userInfo: nil, repeats: true)
        RunLoop.main.add(follower, forMode: .common)

        NotificationCenter.default.addObserver(self, selector: #selector(layoutPanel),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        restoreAppleDock(quitting: true)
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
        if model.motion.resizeStart != nil, NSEvent.pressedMouseButtons == 0 { model.motion.resizeStart = nil }
        let mouse = NSEvent.mouseLocation
        if !model.autoHide {
            if tucked { setTucked(false) }
            return
        }
        // Rien a masquer tant que le Dock d'Apple est affiche derriere
        if AppleDock.covered { return }
        if tucked {
            let frame = screen.frame
            let atEdge: Bool
            switch model.side {
            case .bottom: atEdge = mouse.y <= frame.minY + 3 && mouse.x >= panel.frame.minX && mouse.x <= panel.frame.maxX
            case .left: atEdge = mouse.x <= frame.minX + 3 && mouse.y >= panel.frame.minY && mouse.y <= panel.frame.maxY
            case .right: atEdge = mouse.x >= frame.maxX - 3 && mouse.y >= panel.frame.minY && mouse.y <= panel.frame.maxY
            }
            if atEdge && NSPointInRect(mouse, frame.insetBy(dx: -1, dy: -1)) { setTucked(false) }
            return
        }
        let zone = hotZone(screen)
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
        let mouse = NSEvent.mouseLocation
        var x = min(max(area.minX + 8, mouse.x - size.width / 2), area.maxX - size.width - 8)
        var y = panel.frame.minY + max(56, plateDepth) + 12 - margin
        if model.side.vertical {
            // A cote du dock ; les reglages d'un widget sont calles sur le bas de leur fenetre
            y = min(max(area.minY, mouse.y - (keyboard ? 160 : size.height / 2)), area.maxY - size.height + (keyboard ? 120 : 0))
            x = model.side == .left ? panel.frame.minX + plateDepth + 12 - margin
                                    : panel.frame.maxX - plateDepth - 12 + margin - size.width
        }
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
        buildMainMenu()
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
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 540),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = tr("Réglages de MyDock")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model, state: settingsState))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // Un sous-menu qui se ferme n'est pas la fin du menu
    @objc private func menuOpened(_ note: Notification) {
        guard openMenu == nil else { return }
        openMenu = note.object as? NSMenu
        model.motion.locked = true
    }

    @objc private func menuClosed(_ note: Notification) {
        guard let menu = note.object as? NSMenu, menu === openMenu else { return }
        openMenu = nil
        model.motion.locked = false
        refreshMouse()
    }

    // Chaque bureau peut avoir son fond d'ecran
    @objc private func spaceChanged() { model.updateWallpaper() }

    @objc private func themeChanged() {
        model.systemDark = DockModel.systemIsDark()
        model.refreshIcons()
    }

    // Epaisseur visible du dock, sans la marge transparente
    private var plateDepth: CGFloat {
        let total = model.side.vertical ? panel.frame.width : panel.frame.height
        return total - model.layout.headroom(CGFloat(model.zoom))
    }

    // Zone du dock jusqu'au bord de l'ecran
    private func hotZone(_ screen: NSScreen) -> NSRect {
        let depth = plateDepth + model.layout.size * CGFloat(model.zoom - 1) + 8
        let frame = panel.frame
        switch model.side {
        case .bottom: return NSRect(x: frame.minX, y: screen.frame.minY - 1, width: frame.width, height: depth + 40)
        case .left: return NSRect(x: screen.frame.minX - 1, y: frame.minY, width: depth, height: frame.height)
        case .right: return NSRect(x: screen.frame.maxX - depth, y: frame.minY, width: depth + 1, height: frame.height)
        }
    }

    // Place dans la rangee d'un point de la fenetre, ou rien s'il est hors du dock
    private func rowPosition(_ point: NSPoint) -> CGFloat? {
        let layout = model.layout
        let zoom = CGFloat(model.zoom)
        // On entre par le dock lui-meme ; une fois dedans, les icones agrandies comptent aussi
        let limit = plateDepth + (model.motion.mouseX != nil ? layout.size * (zoom - 1) : 0)
        let depth: CGFloat
        switch layout.side {
        case .bottom: depth = point.y
        case .left: depth = point.x
        case .right: depth = panel.frame.width - point.x
        }
        let x = (layout.side.vertical ? panel.frame.height - point.y : point.x) - layout.sideMargin(zoom) - 10 * layout.unit
        let end = (layout.centers.last ?? 0) + (layout.widths.last ?? 0) / 2
        return depth <= limit && x > -14 && x < end + 14 ? x : nil
    }

    private func mouseMoved(to point: NSPoint?) {
        guard model.motion.dragged == nil, model.motion.resizeStart == nil, !model.motion.locked else { return }
        let next = point.flatMap { rowPosition($0) }
        if next != model.motion.mouseX { model.motion.mouseX = next }
    }

    // Apres un menu : reprend la vraie position de la souris
    private func refreshMouse() {
        let point = NSEvent.mouseLocation
        let inside = panel.isVisible && NSPointInRect(point, panel.frame)
        mouseMoved(to: inside ? panel.convertPoint(fromScreen: point) : nil)
    }

    // Menu de secours, quand l'app n'a pas de case dans le Dock d'Apple
    private func showSimpleMenu(_ id: String) {
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.representedObject = id
            menu.addItem(entry)
        }
        if model.items.contains(id) {
            item(tr("Retirer du dock"), #selector(menuRemove(_:)))
        } else {
            item(tr("Garder dans le dock"), #selector(menuKeep(_:)))
        }
        item(tr("Afficher dans le Finder"), #selector(menuReveal(_:)))
        if model.isRunning(id) { item(tr("Quitter l'app"), #selector(menuQuit(_:))) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func menuRemove(_ item: NSMenuItem) { if let id = item.representedObject as? String { model.remove(id) } }
    @objc private func menuKeep(_ item: NSMenuItem) { if let id = item.representedObject as? String { model.addApp(URL(fileURLWithPath: id)) } }
    @objc private func menuQuit(_ item: NSMenuItem) { if let id = item.representedObject as? String { model.quitApp(id) } }
    @objc private func menuReveal(_ item: NSMenuItem) {
        if let id = item.representedObject as? String { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: id)]) }
    }

    // Le Dock d'Apple sort un instant derriere MyDock, pour que la fenetre ou le menu vise la bonne hauteur
    private func reveal() {
        guard AppleDock.replaced, !AppleDock.covered, AppleDock.canReveal, currentPlan != nil, panel.isVisible, !tucked else { return }
        revealTicket += 1
        model.masking = true
        AppleDock.setHiddenLive(false)
    }

    private func conceal(after delay: TimeInterval) {
        guard model.masking else { return }
        revealTicket += 1
        let ticket = revealTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, self.revealTicket == ticket else { return }
            if !AppleDock.covered { AppleDock.setHiddenLive(true) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self = self, self.revealTicket == ticket else { return }
                self.model.masking = false
            }
        }
    }

    // Clic sur le bouton jaune d'une fenetre : on prepare le Dock avant que la fenetre ne se replie
    private func watchMinimize() {
        minimizeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            DispatchQueue.main.async { self?.prepareMinimize() }
        }
    }

    private func prepareMinimize() {
        guard AppleDock.replaced, !AppleDock.covered, model.trusted, let screen = NSScreen.screens.first else { return }
        let mouse = NSEvent.mouseLocation
        let x = Float(mouse.x), y = Float(screen.frame.maxY - mouse.y)
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, 0.2)
            var element: AXUIElement?
            guard AXUIElementCopyElementAtPosition(system, x, y, &element) == .success, let element = element else { return }
            var role: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, "AXSubrole" as CFString, &role) == .success,
                  (role as? String) == "AXMinimizeButton" else { return }
            DispatchQueue.main.async {
                self?.reveal()
                self?.conceal(after: 1.3)
            }
        }
    }

    // Avis en haut a droite, sous la barre des menus
    private func showNotice(_ notice: Notice) {
        noticePanel?.orderOut(nil)
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let view = NSHostingView(rootView: NoticeView(notice: notice, onClose: { [weak self] in
            self?.noticePanel?.orderOut(nil)
            self?.noticePanel = nil
        }))
        let size = view.fittingSize
        let area = screen.visibleFrame
        let window = PopupPanel(contentRect: NSRect(x: area.maxX - size.width, y: area.maxY - size.height, width: size.width, height: size.height),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .statusBar
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.contentView = view
        window.orderFrontRegardless()
        noticePanel = window
        guard !notice.stays else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self, weak window] in
            guard let self = self, let window = window, self.noticePanel === window else { return }
            window.orderOut(nil)
            self.noticePanel = nil
        }
    }

    // Menu de l'app : c'est lui qui donne les raccourcis habituels (Cmd + virgule, Cmd + Q, Cmd + W, copier-coller)
    private func buildMainMenu() {
        let bar = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title: title)
            item.submenu = menu
            bar.addItem(item)
            return menu
        }
        let app = submenu("MyDock")
        add(tr("Réglages…"), #selector(openSettings), key: ",", to: app)
        add(tr("Rechercher une mise à jour…"), #selector(checkUpdate), to: app)
        app.addItem(.separator())
        add(tr("Quitter MyDock"), #selector(quit), key: "q", to: app)
        let edit = submenu(tr("Édition"))
        edit.addItem(withTitle: tr("Couper"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Copier"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Coller"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Tout sélectionner"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = submenu(tr("Fenêtre"))
        window.addItem(withTitle: tr("Fermer"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    // Rouvrir MyDock (Spotlight, Finder) montre ses reglages
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    @objc private func startReplacing() {
        if AppleDock.wanted { hideAppleDock() }
    }

    private func restoreAppleDock(quitting: Bool = false) {
        let windows = AppleDock.covered || AppleDock.wanted ? AppleDock.minimizedWindows() : []
        AppleDock.restore()
        if !windows.isEmpty {
            if quitting {
                // L'app se ferme juste apres : on attend le Dock ici
                Thread.sleep(forTimeInterval: 1.8)
                AppleDock.minimizeAgain(windows)
            } else {
                keepMinimized(windows)
            }
        }
        model.covered = false
        model.coverMargin = nil
        alignShift = 0
    }

    private let windowQueue = DispatchQueue(label: "mydock.windows")

    // Deux passages : certaines apps ressortent leur fenetre un peu plus tard
    private func keepMinimized(_ windows: [AXUIElement]) {
        for delay in [1.5, 3.0] {
            windowQueue.asyncAfter(deadline: .now() + delay) { AppleDock.minimizeAgain(windows) }
        }
    }

    private func hideAppleDock() {
        alignShift = 0
        alignedKey = model.alignKey
        pendingKey = alignedKey
        alignedMusic = model.musicVisible
        alignRounds = 0
        hasMoved = false
        applyPlan()
    }

    private func applyPlan() {
        applyTicket += 1
        let ticket = applyTicket
        windowQueue.async { [weak self] in
            let windows = AppleDock.minimizedWindows()
            DispatchQueue.main.async {
                guard let self = self, self.applyTicket == ticket, AppleDock.wanted, self.panel.isVisible else { return }
                self.currentPlan = self.model.dockPlan()
                self.planLayout = self.model.layoutKey
                let cover = self.currentPlan != nil && self.model.coversDock
                self.model.covered = cover
                if !cover { self.model.coverMargin = nil }
                let restarted = AppleDock.hide(self.currentPlan, cover: cover, side: self.model.side, effect: self.model.minimizeEffect)
                if restarted && !windows.isEmpty { self.keepMinimized(windows) }
                self.layoutPanel()
                if restarted { self.layoutSoon() }
                self.planExtras = self.model.extraApps
                if self.currentPlan != nil { self.measureLater(restarted ? 4 : 1) }
            }
        }
    }

    private func measureLater(_ delay: TimeInterval) {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(checkAlignment), object: nil)
        perform(#selector(checkAlignment), with: nil, afterDelay: delay)
    }

    // Mesure le resultat. Une seule correction avec redemarrage par changement, le reste se rattrape en decalant MyDock.
    @objc private func checkAlignment() {
        guard AppleDock.wanted, panel.isVisible, let screen = NSScreen.screens.first else { return }
        // Une app ouverte ou fermee depuis : les places voulues ont bouge, on les recalcule sans rien appliquer
        let moved = model.layoutKey != planLayout
        guard let plan = moved ? model.dockPlan() : currentPlan else { return }
        alignRounds += 1
        let round = alignRounds
        let vertical = model.side.vertical
        // Les mesures verticales se comptent depuis le haut de l'ecran
        let middle = vertical ? screen.frame.maxY - screen.visibleFrame.midY : screen.visibleFrame.midX
        model.measureDock(plan, screenMiddle: middle, vertical: vertical, round: round,
                          mayAdjust: !moved && !hasMoved) { [weak self] resize, move, rest, plate in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if resize && AppleDock.canResizeLive {
                    AppleDock.resizeLive(Double(plan.pitch) * DockAligner.tileRatio)
                    self.measureLater(0.8)
                    return
                }
                if resize || move {
                    self.hasMoved = true
                    self.applyPlan()
                    return
                }
                self.alignShift = rest
                if self.model.covered || self.model.masking, plate.height > 0 {
                    // MyDock est au moins aussi epais que le Dock d'Apple
                    let reach: CGFloat
                    switch self.model.side {
                    case .bottom: reach = screen.frame.maxY - plate.minY
                    case .left: reach = plate.maxX - screen.frame.minX
                    case .right: reach = screen.frame.maxX - plate.minX
                    }
                    if reach < 20 {
                        // Le Dock n'a pas fini d'apparaitre
                        if round < 6 { self.measureLater(2) }
                    } else if reach < 200 {
                        // 8 points separent MyDock du bord de l'ecran
                        let pitch = self.model.layout.size + self.model.layout.gap
                        self.model.coverMargin = min(30, max(10, (reach - 7 - pitch).rounded()))
                    }
                }
                self.layoutPanel()
            }
        }
    }

    // Apres un changement dans MyDock, attend qu'il soit termine avant de realigner
    @objc private func followChanges() {
        guard AppleDock.wanted, !alignedKey.isEmpty, panel.isVisible, model.motion.dragged == nil, !model.motion.locked,
              folderPanel == nil, NSEvent.pressedMouseButtons == 0 else { return }
        let key = model.alignKey
        if key != alignedKey && key == pendingKey {
            hideAppleDock()
        } else if model.musicVisible != alignedMusic {
            // Le widget musique est parti ou revenu. On attend qu'aucune fenetre ne soit reduite, pour n'en rouvrir aucune.
            waitTicks += 1
            if waitTicks % 6 == 2 {
                windowQueue.async { [weak self] in
                    let free = AppleDock.minimizedWindows().isEmpty
                    DispatchQueue.main.async { if free { self?.hideAppleDock() } }
                }
            }
        } else if model.extraApps != planExtras {
            // Le Dock d'Apple suit tout seul les apps ouvertes : une mesure suffit, sans redemarrage
            planExtras = model.extraApps
            alignRounds = 1
            measureLater(1)
        }
        pendingKey = key
    }

    @objc private func layoutPanel() {
        guard let screen = NSScreen.screens.first else { return }
        let side = model.side
        let length = side.vertical ? screen.visibleFrame.height : screen.visibleFrame.width
        if model.screenWidth != length { model.screenWidth = length }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let area = screen.visibleFrame
        let limit = model.layout.room
        let shift = AppleDock.wanted && model.alignDock ? min(limit, max(-limit, alignShift)) : 0
        // Au meme endroit que le Dock d'Apple soit sorti ou non
        let base = AppleDock.replaced ? screen.frame : area
        var origin = NSPoint.zero
        switch side {
        case .bottom: origin = NSPoint(x: area.midX - size.width / 2 + shift, y: base.minY + 4)
        case .left: origin = NSPoint(x: base.minX + 4, y: area.midY - size.height / 2 - shift)
        case .right: origin = NSPoint(x: base.maxX - size.width - 4, y: area.midY - size.height / 2 - shift)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // Le Dock d'Apple, derriere, change de taille en meme temps
        let pitch = model.layout.size + model.layout.gap
        if AppleDock.replaced, AppleDock.canResizeLive, lastPitch != 0, abs(pitch - lastPitch) > 0.1 {
            AppleDock.resizeLive(Double(pitch) * DockAligner.tileRatio)
            alignRounds = 1
            measureLater(0.8)
        }
        lastPitch = pitch
        // Debut de la rangee, compte depuis la gauche ou le haut de l'ecran
        let start = side.vertical ? screen.frame.maxY - panel.frame.maxY : panel.frame.minX - screen.frame.minX
        if model.panelX != start { model.panelX = start }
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
        add(tr("Réglages…"), #selector(openSettings), key: ",", to: menu)
        add(tr("Ajouter une app…"), #selector(chooseApp), to: menu)
        if let update = model.update {
            add(String(format: tr("Installer MyDock %@…"), update.version), #selector(installUpdate), to: menu)
        } else {
            add(tr("Rechercher une mise à jour…"), #selector(checkUpdate), to: menu)
        }
        loginItem = add(tr("Ouvrir au démarrage"), #selector(toggleLogin), to: menu)
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(tr("Quitter MyDock"), #selector(quit), key: "q", to: menu)
        statusItem.menu = menu
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            closeFolder()
            panel.orderOut(nil)
            restoreAppleDock()
        } else {
            layoutPanel()
            panel.orderFrontRegardless()
            if AppleDock.wanted { hideAppleDock() }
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
    @objc private func installUpdate() { if let update = model.update { Updater.install(update) } }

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
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$NEW/Contents/Info.plist"

mkdir -p "$NEW/Contents/Resources"
base64 -D > "$NEW/Contents/Resources/MyDock.icns" <<'ICONE'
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
oaGhoaGhoaGhoaGhoaGhoaGhoaGhoaGhoaGhoaGhoaGhoaGhoaGhoTEt8f8DclNqmCu72owAAAAASUVORK5CYIJpYzA5AACk7YlQTkcNChoKAAAADUlIRFIA
AAIAAAACAAgGAAAA9HjU+gAApKxJREFUeNrsvXecZFd55/0759xQqfP05Kw0GuWAJJQjCJZojG2wyRjbvDYOYHDCcb1ee41NMmZ3scGACPbaGAuUEQgJoaxR
GuUweaZnOlV3hRvOed4/7r1Vt6qre3pmunu6qp+vPldd3ZO6b91znt95IsAwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMw
DMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMw
DMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMw
DMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMwDMMcZwTfAqbFsyBmeEb4mWGYxQvN8DnN8PsYFgDMEnrPRepq9XV+RhimswQBpT6nab7GwoAFANNh76+cxvBP
JwamEwwMw7SX4adpfq2V4W/+mmFvAQsApn0NfnLJaQy9nMEzkLwmfk4Ypm1FgJjhtJ9gphEGpsVr9hKwAGAW0fs3k9EXszzxTxcKAADk83nJt5ph2otSqWRm
8AhM5wFo5RGglEeg1dcYFgDMcTrly8MYfDGDEJD5fF4AQDablZlMRmYyGUFEolqtUqVSoZGRCgGV5s2BnxuGWbwn/nifyIr+/qzIZrMik8kIAPA8z1SrVVMu
l0kIQaVSiZpO+tN5AWYSA4bDBSwAmPl/r+RhPrY6/dfEQj6fF9lsVvb29ioiEnv3jppKZcSkFnAYXwBgA7AA2MuXL3dXrlxpFQoFYVmWzOUsYdt5fnYYZpEQ
BCUql0MKw9BMTk7S/v37w6GhIQ9AEK9pP94PVLyuFQCZzWbl6tWrpRCCxsbGdKVSMbEomI0HwLR4bZoEBcMCgDlGF3/a0Mumr8tpDL/M5XKiv79fua4rR0dH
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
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
