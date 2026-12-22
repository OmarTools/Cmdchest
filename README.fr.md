<p align="center">
  <img src="assets/cmdchest.png" alt="Cmdchest logo" width="160" height="160">
</p>

<h1 align="center">Cmdchest</h1>

<p align="center"><strong>Un clic. 297 outils Windows. 12 langues.</strong><br>
Une boîte à outils Windows native qui répare, nettoie, sécurise et ajuste votre PC — pas d'installation, pas de télémétrie, pas de devinettes.</p>

<p align="center">
  <a href="README.ar.md">العربية</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.zh.md">简体中文</a> ·
  <a href="README.hi.md">हिन्दी</a> ·
  <a href="README.pt.md">Português</a> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.ja.md">日本語</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6?style=flat-square">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-PowerShell%20%2B%20WPF-2B59E0?style=flat-square">
  <img alt="Tools" src="https://img.shields.io/badge/tools-297-16A394?style=flat-square">
  <img alt="Languages" src="https://img.shields.io/badge/languages-12-7B5CE0?style=flat-square">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-2A9D6B?style=flat-square">
</p>

<p align="center">
  <img src="assets/screenshot.png" alt="Fenêtre principale de Cmdchest : liste des catégories à gauche, cartes d’outils au centre et console de sortie en direct en bas" width="860">
</p>

---

## Qu'est-ce que Cmdchest ?

Cmdchest est une application de bureau Windows unique qui regroupe **297 outils de maintenance soigneusement choisis** dans une fenêtre propre et consultable. Au lieu de parcourir les pages du Panneau de configuration, les chemins de registre et les longues commandes trouvées sur des forums aléatoires, vous choisissez une carte, appuyez sur **Exécuter** et regardez le résultat en direct.

Chaque outil est écrit comme une commande réelle et transparente. Vous pouvez le lire sur la carte, le copier ou l'exporter sous forme de fichier `.bat`. Rien n'est caché.

## Pourquoi ça se démarque

- **297 outils répartis dans 18 catégories** : réparation, disques, réseau, nettoyage, sécurité, débloquement, réglages, applications, fichiers, sauvegardes, productivité, alimentation et bien plus encore.
- **Modèle de sécurité intégré** : chaque outil est étiqueté Sûr, Attention ou Risque. Les outils risqués demandent une confirmation, affichent des notes et fournissent souvent un outil d'annulation. Les points de restauration facultatifs protègent avant les modifications.
- **Gestion réelle de l'administrateur** — Cmdchest demande les droits d'administrateur au démarrage et revient à un mode clair en lecture seule avec un bouton de redémarrage en un clic si vous refusez.
- **Console de sortie en direct** : des outils de longue durée diffusent leur sortie en temps réel, avec un minuteur écoulé, une barre de progression, un bouton d'arrêt, une copie, une effacement et une exportation du journal.
- **Favoris et commandes personnalisées** : épinglez les outils que vous utilisez, ajoutez vos propres commandes et exportez vos favoris sous forme de menu `.bat` portable.
- **12 langues, prise en charge complète de droite à gauche** : anglais, arabe, espagnol, français, allemand, chinois, hindi, portugais, russe, japonais, indonésien et turc.
- **Zéro dépendance, zéro télémétrie** : un petit exécutable, hors ligne de par sa conception, rien ne vous téléphone.
- **Ajustements de la communauté, clairement indiqués** — les ajustements tiers facultatifs sont étiquetés avec leur source et peuvent être complètement masqués.

## Visite guidée des fonctionnalités

| Catégorie | Ce que ça te donne |
| --- | --- |
| Corrections rapides | Les problèmes Windows les plus courants, à portée de clic |
| Réparation de fenêtres | DISM, SFC, points de restauration, imprimantes, audio, configuration de démarrage |
| Disques et stockage | État du disque, analyses d'erreurs, TRIM/défragmentation, analyse de l'espace |
| Réseau et Internet | DNS, Winsock, réinitialisation du proxy, ping, trace d'itinéraire, mots de passe Wi-Fi |
| Nettoyage et rapidité | Fichiers temporaires, applications de démarrage, consommation de mémoire/CPU, plans d'alimentation |
| Sécurité et confidentialité | Defender, pare-feu, BitLocker, ports, comptes, blocage d'hôtes |
| Débloquage et confidentialité | Supprimez les applications préinstallées, désactivez la télémétrie, les publicités, le rappel, Copilot |
| Modifications de Windows | Explorateur, barre des tâches, ajustements de performances – chacun avec annulation |
| Informations et santé du système | Résumé du matériel, rapports batterie/énergie, journaux de fiabilité |
| Applications (winget) | Mettez à jour, recherchez, installez et exportez votre liste d'applications |
| Fichiers et dossiers | Trier, archiver, dédoublonner, renommer en bloc, compresser, sauvegarder automatiquement |
| Outils et paramètres Windows | Raccourcis directs vers chaque console d'administration et page de paramètres |
| Productivité et puissance | Notes, minuteries, lanceur d'espace de travail, arrêt, veille, verrouillage |

## Commencer

1. Téléchargez **`Cmdchest.exe`** depuis ce référentiel.
2. Double-cliquez dessus et acceptez l'invite de l'administrateur.
3. Recherchez un outil, appuyez sur **Exécuter** et lisez le résultat en direct.

Windows SmartScreen peut avertir d'un nouvel exécutable non signé. Choisissez **Plus d'informations → Exécuter quand même**.

Vous préférez le scénario ? Exécutez `Launch_Cmdchest.bat` ou :

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\Cmdchest.ps1
```

## Comment il est construit

```
Cmdchest.exe (C# launcher, embedded icon + version info)
   └─ extracts payload once to %LOCALAPPDATA%\Cmdchest\app
        ├─ Cmdchest.ps1        PowerShell + WPF application (UI, catalog, runner)
        ├─ locales/*.json      Translation packs (10 machine-assisted locales)
        ├─ cmdchest.ico        Application icon
        └─ cmdchest-transparent.png
```

- **UI :** WPF avec une mise en page XAML personnalisée, un catalogue basé sur des cartes, une barre latérale sombre, un système de couleurs à risque, une commutation RTL.
- **Moteur :** PowerShell 5.1 — `System.Diagnostics.Process` avec files d'attente de sortie asynchrone, diffusion en direct, arrêt de l'arborescence des processus.
- **Localisation :** Anglais et arabe intégrés ; les autres langues sont des packs JSON basés sur les données et chargés au moment de l'exécution, avec un repli par chaîne vers l'anglais.
- **Catalogue :** un assistant `T` compact spécifique au domaine enregistre chaque outil avec son nom, sa description, sa commande, son mode d'exécution, son risque, son timing, ses notes, ses invites et son annulation.
- **Exportation :** les outils peuvent être émis sous forme de fichiers `.bat` autonomes (y compris l'encapsulation PowerShell `-EncodedCommand` pour les scripts longs).
- **Atouts :** logo transformé en une marque transparente dans l'application et un `.ico` multi-tailles.

### Construire à partir des sources

```powershell
# 1. Rebuild the executable (uses the .NET Framework C# compiler)
python build\build_exe.py

# 2. Optional: regenerate locale packs
$env:CMDOUT_STRINGS="$PWD\build\strings.json"
powershell -NoProfile -ExecutionPolicy Bypass -File Cmdchest.ps1 -NoElevate -DumpStrings
python build\translate.py
```

## Pour les recruteurs et les responsables du recrutement

Cmdchest est une vitrine compacte de l'ingénierie produit de bout en bout :

- **Pensée systémique** — orchestration des processus, élévation, repli UAC, terminaison sécurisée de l'arborescence des processus, gestion stdout/stderr.
- **État d'esprit de sécurité** : niveaux de risque explicites, portes de confirmation, points de restauration, chemins d'annulation, pas d'appels réseau ni de télémétrie, commandes transparentes.
- **Produit et UX craft** — 297 outils organisés en 18 catégories, console en direct, recherche, favoris, commandes personnalisées, légende des risques accessible.
- **Internationalisation** — 12 langues, dont la mise en page RTL, les packs de paramètres régionaux basés sur les données, une solution de secours gracieuse.
- **Emballage et livraison** : un lanceur natif qui intègre la charge utile et l'icône, les extrait à la demande et est livré sous la forme d'un seul exécutable.

## Licence

MIT — voir [LICENSE](LICENSE).
