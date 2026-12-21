<p align="center">
  <img src="../Assets/AppIcon.png" width="128" alt="Icône de l’app Leaf">
</p>

<h1 align="center">Leaf</h1>

<p align="center">
  Un utilitaire natif d’entretien pour Mac, sur le thème de la feuille.
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.zh-Hant.md">繁體中文</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  macOS 14+ · SwiftUI
</p>

<p align="center">
  <a href="https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg">
    <img src="https://img.shields.io/badge/Télécharger-Leaf%20v0.1.5%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="Télécharger Leaf DMG">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="Dernière version">
  </a>
</p>

---

Leaf est un utilitaire macOS natif pour nettoyer les caches, examiner les logiciels installés, lancer des tâches d’entretien, cartographier l’espace disque et suivre l’état du système en direct. L’interface suit la langue du système par défaut et peut être changée dans Réglages.

## Téléchargement

- **Téléchargement direct** : [Leaf.dmg](https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg) (macOS 14+)
- **Toutes les versions** : [GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)
- **Version actuelle** : v0.1.5 (build 1005.1).

Ouvrez le DMG et faites glisser Leaf.app dans Applications.

Les installations existantes peuvent être mises à jour via **Réglages → À propos de Leaf → Rechercher des mises à jour**.

### Installation depuis le terminal

Pour une première installation, exécutez cette commande :

```sh
curl -fsSL https://github.com/Hisn00w/Leaf/releases/latest/download/install-leaf.sh | bash
```

Le script s’arrête si Leaf est déjà installé ou en cours d’exécution. Les installations existantes peuvent être mises à jour dans l’app.

## Fonctions

| Domaine | Rôle |
| --- | --- |
| **Nettoyer** | Analyse les caches d’apps, de navigateurs, d’outils de développement et de journaux. Examinez les éléments, ignorez les fichiers occupés, excluez des chemins, puis placez les éléments acceptés dans la Corbeille. L’entretien IA se trouve ici, comme analyse dédiée aux sessions de fichiers Claude et aux résidus associés. |
| **Logiciels** | Liste les apps installées avec la taille du paquet et des données, permet la recherche et le tri, et lance des envois groupés vers la Corbeille après examen. Vérifie les mises à jour Homebrew Formula/Cask (avec ignorance de version) et les flux Sparkle. Un lien vers les mises à jour de l’App Store n’installe rien. |
| **Optimiser** | Quatre adaptateurs d’entretien : services et vignettes Coup d’œil, préférences non valides et liens de commandes utilisateur cassés. Les tâches sont désactivées par défaut, s’exécutent dans l’ordre et indiquent le résultat de chaque élément. |
| **Disque** | Analyse un dossier choisi ou une racine connue. Affiche des résultats progressifs, les plus gros fichiers, des feuilles proportionnelles à la capacité, la navigation en profondeur, les listes de fichiers voisins, les actions de chemin et une Corbeille après examen. |
| **État** | Relevés en direct du processeur, de la mémoire, du disque, du réseau, de la batterie et des processus. La barre des menus peut afficher la charge, l’état de santé et le nombre de cycles. La page Batterie dessine une répartition de puissance en direct (adaptateur → batterie/système → processeur/autre). |
| **Historique** | Chronologie locale des nettoyages et des entretiens. |
| **Réglages** | Langue, ouverture à la connexion, icône et mesures du menu, préférences des outils, autorisations, exclusions, export du diagnostic local et À propos. |

La barre des menus ajoute aussi le maintien de l’éveil temporaire ou permanent, un voile de nettoyage d’écran qui bloque la saisie, et l’éjection des volumes amovibles.

## Configuration requise

- macOS 14 ou ultérieur
- Outils de ligne de commande Xcode
- Mac Apple silicon ou Intel capable d’exécuter l’app empaquetée

## Compilation et empaquetage

```sh
./scripts/package-app.sh
```

Le script génère `Assets/AppIcon.icns`, compile Leaf, écrit `dist/Leaf.app` avec une signature ad hoc locale et crée `dist/Leaf.app.zip`.

Compilation de débogage :

```sh
swift build
swift test
```

### Signature et distribution

```sh
./scripts/package-dmg.sh              # compile + dist/Leaf-<version>.dmg
./scripts/package-dmg.sh --no-build   # reconditionne le dist/Leaf.app existant
./scripts/install-local.sh --launch   # compile et installe dans /Applications
```

Sans certificat Apple Developer, la compilation est signée ad hoc, ce qui suffit sur le Mac qui l’a produite. Dès que l’image DMG passe par un navigateur, une messagerie ou AirDrop, elle porte `com.apple.quarantine`. Les autres Mac affichent « Apple n’a pas pu vérifier que Leaf ne contient pas de logiciel malveillant » et refusent un double-clic normal.

L’image contient la note `如何打开 HOW-TO-OPEN.txt`. Toute copie se répare en une étape :

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

Pour supprimer entièrement l’avertissement, il faut une adhésion payante à l’Apple Developer Program, un certificat **Developer ID Application** et la notarisation :

```sh
# une seule fois ; enregistre les identifiants dans le trousseau de session
xcrun notarytool store-credentials leaf-notary \
  --apple-id you@example.com --team-id TEAMID --password <mot-de-passe-pour-app>

LEAF_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LEAF_NOTARY_PROFILE=leaf-notary \
./scripts/package-dmg.sh
```

Avec une identité définie, les deux scripts signent avec le runtime durci et un horodatage sécurisé. Avec un profil de notarisation, l’image est envoyée à Apple, agrafée et validée. Une compilation locale simple ne change pas.

## Langue

Leaf comprend le chinois simplifié, le chinois traditionnel, l’anglais, l’allemand, le français, le japonais et le coréen. Il suit par défaut la langue de macOS (`zh-Hans`, `zh-Hant`, `en`, `de`, `fr`, `ja`, `ko`) et peut être changé dans Réglages.

La navigation, les libellés d’activité et les messages d’état partagés se trouvent dans `Sources/Leaf/Localization.swift` et `Sources/Leaf/Localization+LanguageTables.swift`. Les phrases d’interface absentes de ce catalogue reviennent à l’anglais.

## Licence

Leaf est publié sous la [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0). Vous pouvez l’utiliser, le modifier et le partager à des fins non commerciales. L’usage commercial, par une personne ou une entreprise, n’est pas permis. Le texte complet est dans [LICENSE](../LICENSE).

## Limites actuelles

Une compilation empaquetée réussie ne signifie pas que chaque recette d’entretien est terminée.

- La pause de charge n’est qu’un affichage tant qu’un assistant privilégié signé n’existe pas.
- Les politiques adaptatives de ventilateur et de batterie, le contrôle complet des éléments d’arrière-plan et d’administration, et l’installation de mises à jour provenant de plusieurs sources sont incomplets.
- L’entretien des bases de données d’IA et des worktrees reste en lecture seule. Le filtrage des sessions de fichiers par âge demande un examen.
- Les raccourcis et alertes configurables ne sont pas implémentés. Les invites Gatekeeper restent tant qu’un certificat Developer ID et un profil de notarisation ne sont pas fournis aux scripts d’empaquetage.
