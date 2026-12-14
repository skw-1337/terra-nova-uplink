# Coop en ligne (prototype)

Deux joueurs, une mission, via Steam. L'hôte joue au vrai jeu, l'invité pilote un de ses équipiers depuis son propre PC.

C'est un prototype : attends-toi à des bugs. Aide, bugs, ou quelqu'un avec qui jouer : [Discord](https://discord.gg/UqtEpuUZh3).

*English version: [COOP.md](COOP.md)*

## Ce qu'il faut

- Windows, et Steam lancé et connecté sur les deux PC.
- Être amis sur Steam, et aucun des deux en mode **Invisible** dans Steam : un ami invisible n'apparaît pas dans les listes d'Uplink.
- Ta propre copie de Terra Nova (GOG ou Steam). Sur GOG, prendre sa branche Beta : [voir le README](README.fr.md#démarrage-rapide).
- L'hôte doit avoir le jeu en anglais. Ceux de Steam et de GOG le sont. Une copie dans une autre langue peut rejoindre, mais pas héberger (si tu as aussi la version anglaise, le lanceur la prend tout seul pour **HOST A GAME**).
- **[Terra Nova Uplink.exe](https://github.com/skw-1337/terra-nova-uplink/releases/latest)** sur les deux PC : le mettre dans un dossier vide et le lancer. Il télécharge le reste et le garde à jour. Windows peut prévenir d'une application inconnue (non signée) : Informations complémentaires, puis Exécuter quand même.
- La même version d'Uplink des deux côtés : la version normale chez les deux, ou **Beta updates** activé chez les deux (Settings).
- Pour l'hôte, un débit montant d'environ 0,5 Mbit/s, jusqu'à 1 Mbit/s pendant une seconde quand l'invité arrive ou dans un gros combat : son PC envoie toute la mission à l'invité. Entre 0,5 et 1 Mbit/s ça marche, avec moins de vues par seconde chez l'invité quand la ligne est pleine. En dessous, c'est celui qui a le meilleur débit montant qui doit héberger. Un test de débit te donne le tien ; mettre en pause ce qui envoie en fond (sauvegardes en ligne, streaming).
- De quoi se parler : Uplink n'a pas de chat vocal, et son chat écrit n'existe que dans le salon. Utiliser Discord ou un chat vocal Steam.

Steam vous montre tous les deux en train de jouer à **Spacewar**. C'est normal : c'est l'appli de test de Valve (App ID 480), qu'Uplink utilise pour vous connecter. Rien à installer, et aucun port à ouvrir sur ta box.

## Hôte

1. Cliquer sur **HOST A GAME**. Le jeu démarre, puis Uplink s'ouvre.
2. Dans le jeu, aller à **Mission Outfitting** (l'écran des pilotes). Ou choisir d'abord une mission dans **START AT** (page Play), puis dans le jeu : Load Game, `COOP Mission NN`.
3. Inviter ton ami depuis la liste en haut à droite d'Uplink.
4. Quand il a cliqué sur **READY**, cliquer sur **Outfit Complete** dans le jeu, et jouer (avant, Outfit Complete l'attend ; s'il est absent, recliquer dans les 3 secondes pour partir sans lui).

## Invité

1. Cliquer sur **JOIN A FRIEND**.
2. Cliquer sur **JOIN** à côté de ton ami (il doit avoir cliqué sur HOST A GAME). S'il t'a invité, tu peux aussi accepter son invitation dans Steam, cette fenêtre ouverte.
3. Cliquer sur **TAKE THIS COLUMN** sur un équipier, choisir ton pilote, ton armure et tes armes, puis **READY**.
4. Quand la mission commence, cliquer dans la fenêtre pour prendre la souris.

Les touches ci-dessous sont celles du jeu sur un clavier QWERTY. Elles vont par place sur le clavier : en AZERTY ou en QWERTZ, elles sont au même endroit. Chacune se change dans **Controls** (lanceur).

| Touche | Action |
|---|---|
| W / X | avancer / reculer |
| S | avancer à mi-vitesse (le Stop du jeu) |
| A / D | tourner à gauche / à droite |
| Z / C | pas de côté, gauche / droite |
| Maj + une touche de déplacement | bond (un saut dans ce sens, encore tant qu'on tient) |
| ` (sous Échap) | s'accroupir / se relever (marcher relève) |
| Espace (tenu) | jets |
| Souris | regarder |
| R / V | regarder en haut / en bas |
| Q / E (tenu) | regarder à gauche / à droite sans tourner l'armure |
| Pavé numérique 5 | recentrer la vue |
| Alt ou bouton du milieu (tenu) | regarder autour sans tourner l'armure |
| Bouton gauche / droit | tirer / verrouiller une cible |
| T / Y | cible suivante / précédente |
| 1 - 4 | arme |
| Tab | page WEAPON / STATUS |
| [ / ] | page suivante du panneau de gauche / de droite |
| M | grande carte |
| , / . | zoom de la carte, avant / arrière (ou la molette sur une carte) |
| F8 | objectifs (4 secondes, ou F8 à nouveau) |
| F9 / F10 / F11 / F12 | options de la carte : noms de l'escouade, portées des capteurs, portées des armes, notes de la mission (ou un clic sur leur ligne dans le cadre de la grande carte) |
| + / - | zoom du casque (pavé numérique aussi) |
| I / G / B | infrarouge / vue plein écran / vue à 360° (les tiennes, quoi qu'utilise l'hôte) |
| F6 | équipier suivant |
| Entrée | appeler la navette |
| F ou Pause | libérer la souris (ou ta touche **Free look** ; Y sur une installation plus ancienne) |
| Échap | menu d'Uplink : réglages, Leave the game |

Souris libérée, tu peux cliquer sur les boutons du cockpit, faire un clic droit sur un nom du panneau COMM pour prendre cet équipier, ou cliquer sur ta carte pour y poser un repère que l'hôte voit aussi (un clic droit l'enlève).

Les touches comptent par leur place sur le clavier, et sont nommées ici comme sur un QWERTY : sur un AZERTY, W est Z, A est Q, Q est A, et M est la touche de la virgule. La page **Controls** du lanceur montre chaque touche avec les lettres de ton clavier. Les touches que tu y changes valent aussi pour l'invité, sauf Tab, F6 et F8.

Une manette marche aussi : activer **Gamepad** sur la page Co-op du lanceur. Ses boutons se règlent sur la page **Controls**.

**Le son** : l'invité entend la mission depuis sa place : les sons du jeu, ses propres armes et ses jets, les voix radio avec leurs sous-titres, les alertes de sa propre armure (carburant, systèmes et armes touchés), et la musique. Les vidéos de briefing et les cinématiques de départ passent sur les deux écrans ; pour en passer une, les deux joueurs appuient sur ESPACE (l'invité peut aussi utiliser le bouton A de la manette). L'hôte peut la passer seul en rappuyant sur ESPACE un instant après, dans les 2 secondes (un double appui rapide ne compte pas), ou en tenant Échap, et au bout de 20 secondes sa touche la passe comme avant. Son volume, sa musique, ses sous-titres, son zoom, son réticule et les couleurs de son HUD sont ses propres réglages.

## Bon à savoir

- La campagne et ses sauvegardes sont celles de l'hôte, et lui seul donne les ordres à l'escouade.
- Si l'armure de l'invité est détruite, il prend l'équipier suivant quelques secondes plus tard. S'il n'en reste aucun, il regarde par les yeux de l'hôte.
- Dans une mission où l'hôte n'a aucun équipier (les entraînements et la première mission de la campagne, par exemple), l'invité regarde par les yeux de l'hôte. Pour jouer à deux dès le début, l'hôte choisit une mission plus loin dans **START AT** (page Play).
- Si l'hôte meurt, la mission est finie pour les deux, comme dans le jeu.
- La pause et le mode photo de l'hôte figent le jeu pour les deux.
- Après la mission, l'invité a son propre débriefing : statut, durée, objectifs, et pour chaque équipier ses ennemis abattus, ses soutiens et sa précision.
- **Run instead of Bound** (lanceur, **In game**) marche pour les deux, chacun avec son propre réglage. L'armure de l'invité avance à son propre rythme, comme dans le jeu.

**Pas encore là pour l'invité** :

- le drone et les A.S.F. ;
- les missiles guidés.

## En cas de problème

- **Ton ami n'est pas dans la liste** : il faut être amis sur Steam, aucun des deux en Invisible, et il doit avoir cliqué sur HOST A GAME.
- **« Your friend is on Uplink 2.8 beta, you on Uplink 2.7 »** (ou l'inverse) : il faut la même version des deux côtés. Fermer Uplink chez les deux et le rouvrir pour qu'il se mette à jour ; pour une bêta, activer **Beta updates** (Settings) chez les deux, ou le couper chez les deux.
- **L'invité tire sans arrêt** : une gâchette de manette qui ne revient pas à zéro. Couper **Gamepad**.
- **La vue de l'invité saccade** : une liaison lointaine, ou qui perd des paquets (Wi-Fi), se voit sur son écran. C'est celui qui a la liaison la plus proche et la plus rapide qui doit héberger.
- **Autre chose** : les deux joueurs cliquent sur **Report a bug** (Settings) et envoient sur [Discord](https://discord.gg/UqtEpuUZh3) le zip qu'il pose sur leur bureau, avec la mission et quelques mots sur ce qui s'est passé. Chaque zip contient les journaux et les réglages d'Uplink et de Terra Nova Plus ; le nom d'utilisateur Windows, les dossiers et les noms Steam en sont retirés (c'est écrit dedans).

<details>
<summary>Sans le lanceur (développeurs)</summary>

Les deux : Godot 4.7 (version Windows standard) à côté des fichiers `.bat` de ce dépôt (`main`). L'hôte : aussi Python 3 64 bits avec `pip install numpy psutil`, et Terra Nova Plus compilé depuis sa [branche `coop-2.8-beta`](https://github.com/skw-1337/terra-nova-plus/tree/coop-2.8-beta) (`src\build.bat`), lancé en Display HD 848x480.

- Hôte : dans Mission Outfitting, lancer `Coop online - host (prototype).bat`, attendre ONLINE · CONNECTABLE, puis inviter depuis la liste en haut à droite.
- Invité : lancer `Coop online - join (prototype).bat`.

Journaux : `%APPDATA%\Godot\app_userdata\Terra Nova Uplink\coop_logs`, et chez l'hôte `live\logs\coop_host_*.log`.
</details>
