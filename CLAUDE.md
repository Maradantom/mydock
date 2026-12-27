# MyDock

Dock personnalisé pour Mac (Swift, AppKit + SwiftUI, macOS 14 minimum) qui remplace visuellement le Dock d'Apple. Répondre en français, simplement.

## Fichiers

- `installer-mydock.sh` : tout est dedans. Le code Swift est entre `<<'SWIFT'` et `SWIFT`, l'icône (icns en base64) entre `<<'ICONE'` et `ICONE`. Le script compile puis installe dans `~/Applications/MyDock.app`.
- `verifier.sh` : vérifie que le Swift compile, sans installer.
- `icone.png` : aperçu de l'icône.

## Travailler

1. Modifier le Swift dans `installer-mydock.sh`.
2. `bash verifier.sh`
3. `bash installer-mydock.sh` : installe et relance la version locale. Essayer vraiment le changement.
4. Pour publier : augmenter `BUILD` (entier) et `VERSION` (1.8, 1.9, 1.10…) en haut du script, puis commit et push sur `main`.

**Un push sur `main` est une mise en ligne** : chaque MyDock installé télécharge ce fichier et s'installe tout seul. Ne jamais pousser une version qui n'a pas été compilée et essayée.

## Contraintes

- Compilation avec les outils en ligne de commande seuls, sans Xcode complet : **pas de `@State`** (c'est une macro introuvable dans ce cas), ni `#Preview`. Mettre l'état dans un `ObservableObject`.
- Garder la ligne `# FIN-MYDOCK` : l'app s'en sert pour vérifier que le téléchargement est complet. `# FIN-MONDOCK` ne sert qu'à la version 10 et peut partir.
- L'identifiant `local.mydock.app` et l'exigence de signature ne doivent pas changer, sinon macOS redemande toutes les autorisations.
- Textes : écrire en français dans `tr("…")` et ajouter la traduction dans le dictionnaire `english`.
- Aucun redémarrage du Dock d'Apple sans raison : il rouvre toutes les fenêtres réduites. `AppleDock.hide` ne redémarre que si la configuration change, et `minimizedWindows` / `minimizeAgain` réduisent de nouveau ces fenêtres.

## Comment ça marche

- **DockModel** : `items` contient l'ordre de tout le dock (chemins d'apps, `folder:`, `widget:`, `separator:`). Le widget `pomodoro` est en fait le chrono (ancien nom gardé pour les réglages).
- **DockLayout** : positions au repos. Tout est dessiné à l'échelle 1 (case de 54 points) puis multiplié par `unit`. Au maximum, le dock remplit l'écran.
- **Wave** : agrandissement au survol. Quand la place manque, toute la rangée rétrécit ; rien ne doit se chevaucher ni sortir de l'écran.
- **DockMotion** : souris et glisser, séparés du modèle pour rester fluides.
- **DockPlan / DockAligner** : macOS replie une fenêtre vers la case de l'app dans le Dock d'Apple. On range donc ce Dock comme MyDock, avec des espaces à la place des widgets, puis on mesure l'écart par l'accessibilité et on corrige.
- **AppleDock** : sauvegarde les réglages d'origine, les remet quand on masque ou quitte MyDock. Utilise deux fonctions privées de macOS (`CoreDockSetTileSize`, `CoreDockSetAutoHideEnabled`) avec repli si elles manquent.
- **Dock opaque** : celui d'Apple reste affiché derrière, recouvert. **Dock transparent** : il est caché et sort un instant (`reveal` / `conceal`) quand on clique sur le bouton jaune d'une fenêtre ou qu'on ouvre un menu.
- **Updater** : recherche à l'ouverture et à minuit.

## Diagnostic

- Mesures d'alignement : `defaults read local.mydock.app alignReport`
- Dernière erreur météo : `defaults read local.mydock.app weatherReport`
- Dernière installation automatique : `~/Library/Logs/MyDock.log`
- Secours si le Dock d'Apple ne revient pas après avoir quitté MyDock : `defaults delete com.apple.dock autohide-delay; defaults write com.apple.dock autohide -bool false; killall Dock`

## À essayer en priorité (1.8, écrite sans avoir pu être testée)

- Transparence au-dessus de 0 : réduire une fenêtre avec le bouton jaune. Arrive-t-elle à hauteur de l'icône ? Le fond clignote-t-il ? Les fenêtres agrandies bougent-elles ?
- Clic droit sur une app avec la transparence : flèche du menu bien placée.
- Vague à l'agrandissement maximal, surtout aux deux bouts du dock.
- Nouvelle fenêtre de réglages, ⌘, ⌘Q et ⌘W.
- « Masquer sans musique » et retour du widget.
- Dock à gauche et à droite, jamais vérifiés à l'écran.
- Avis de mise à jour, et message en cas d'échec d'installation.
- Connu : avec la transparence, ⌘M replie encore la fenêtre un peu trop bas.
