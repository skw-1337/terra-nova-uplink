# Coop en ligne (prototype)

Deux joueurs, une mission, via Steam. L'hôte joue au vrai jeu, l'invité pilote un de ses équipiers depuis son propre PC.

C'est un prototype : attends-toi à des bugs. Aide, bugs, ou quelqu'un avec qui jouer : [Discord](https://discord.gg/UqtEpuUZh3).

*English version: [COOP.md](COOP.md)*

## Ce qu'il faut

- Windows, et Steam lancé et connecté sur les deux PC.
- Être amis sur Steam, et aucun des deux en mode **Invisible** dans Steam : un ami invisible n'apparaît pas dans les listes d'Uplink. Un compte Steam qui n'a jamais rien acheté ne peut pas envoyer de demande d'ami : c'est l'autre qui l'ajoute.
- Ta propre copie de Terra Nova (GOG ou Steam). Sur GOG, prendre sa branche Beta : [voir le README](README.fr.md#démarrage-rapide).
- Une copie préparée depuis ton propre CD joue aussi en coop, mais la coop demande quand même le client Steam et un compte Steam gratuit.
- L'hôte doit avoir le jeu en anglais ou en français (celui de Steam est en anglais, comme la branche Beta de GOG). Une copie dans une autre langue peut rejoindre, mais pas héberger (si tu as aussi la version anglaise, le lanceur la prend tout seul pour **HOST A GAME**).
- **[Terra Nova Uplink.exe](https://github.com/skw-1337/terra-nova-uplink/releases/latest)** sur les deux PC : le mettre dans un dossier vide et le lancer. Il télécharge le reste et le garde à jour. Windows peut prévenir d'une application inconnue (non signée) : Informations complémentaires, puis Exécuter quand même.
- La même version d'Uplink des deux côtés : la version normale chez les deux, ou **Beta updates** activé chez les deux (Settings).
- Pour l'hôte, un débit montant d'environ 0,5 Mbit/s, jusqu'à 1 Mbit/s pendant une seconde quand l'invité arrive ou dans un gros combat : son PC envoie toute la mission à l'invité. Entre 0,5 et 1 Mbit/s ça marche, avec moins de vues par seconde chez l'invité quand la ligne est pleine. En dessous, c'est celui qui a le meilleur débit montant qui doit héberger. Un test de débit te donne le tien ; mettre en pause ce qui envoie en fond (sauvegardes en ligne, streaming).
- De quoi se parler : Uplink n'a pas de chat vocal, et son chat écrit n'existe que dans le salon. Utiliser Discord ou un chat vocal Steam.

Steam vous montre tous les deux en train de jouer à **Spacewar**. C'est normal : c'est l'appli de test de Valve (App ID 480), qu'Uplink utilise pour vous connecter. Rien à installer, et aucun port à ouvrir sur ta box.

## Hôte

1. Cliquer sur **HOST A GAME**. Le jeu démarre, puis Uplink s'ouvre.
2. Dans le jeu, aller à **Mission Outfitting** (l'écran des pilotes). Ou choisir d'abord une mission dans **START AT** (page Play), puis dans le jeu : Load Game, `COOP Mission NN`.
3. Inviter ton ami depuis la liste en haut à droite d'Uplink.
4. Quand il a cliqué sur **READY**, cliquer sur **Outfit Complete** dans le jeu, et jouer. Avant, Outfit Complete et Entrée l'attendent, et Uplink dit qui on attend. S'il est absent, recliquer sur Outfit Complete (ou rappuyer sur Entrée) dans les 3 secondes (pas un double-clic rapide) pour partir sans lui. Une mission à un seul homme n'attend pas.

Sur l'hôte, Échap sur **Mission Outfitting** et les autres écrans du jeu (briefing, débriefing, ses menus, la pause) reste la touche du jeu : le menu d'Uplink s'y ouvre avec **F5** (sauf si sa touche a été changée sur la page **Controls**). Dans la vue 3D d'une mission, Échap ouvre aussi le menu d'Uplink (ses **Options** peuvent rendre Échap au jeu).

## Invité

1. Cliquer sur **JOIN A FRIEND**.
2. Cliquer sur **JOIN** à côté de ton ami (il doit avoir cliqué sur HOST A GAME). S'il t'a invité, tu peux aussi accepter son invitation dans Steam, cette fenêtre ouverte.
3. Cliquer sur **TAKE THIS COLUMN** sur un équipier, choisir ton pilote, ton armure et tes armes, puis **READY**. L'hôte attend ton READY (il peut quand même partir sans toi). Si la mission impose le pilote d'une colonne, cette colonne le garde.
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
| F1 | masquer / afficher le texte du briefing (pendant que l'hôte regarde le briefing) |
| F8 | objectifs (4 secondes, ou F8 à nouveau) |
| F9 / F10 / F11 / F12 | options de la carte : noms de l'escouade, portées des capteurs, portées des armes, notes de la mission (ou un clic sur leur ligne dans le cadre de la grande carte) |
| + / - | zoom du casque (pavé numérique aussi) |
| I / G / B | infrarouge / vue plein écran / vue à 360° (les tiennes, quoi qu'utilise l'hôte) |
| F6 | équipier suivant |
| K | ta tâche de spécialiste, quand l'hôte t'en donne une (COMM > SPECIAL) : aller près de la cible et appuyer sur K (pas dans Controls) |
| Entrée | appeler la navette |
| F ou Pause | libérer la souris (ou ta touche **Free look** ; Y sur une installation plus ancienne) |
| Échap | menu d'Uplink : réglages, Leave the game |

Souris libérée, tu peux cliquer sur les boutons du cockpit, faire un clic droit sur un nom du panneau COMM pour prendre cet équipier, ou cliquer sur ta carte pour y poser un repère que l'hôte voit aussi (un clic droit l'enlève).

Les touches comptent par leur place sur le clavier, et sont nommées ici comme sur un QWERTY : sur un AZERTY, W est Z, A est Q, Q est A, et M est la touche de la virgule. La page **Controls** du lanceur montre chaque touche avec les lettres de ton clavier. Les touches que tu y changes valent aussi pour l'invité, sauf Tab, F6 et F8.

Une manette marche aussi : activer **Gamepad** sur la page Co-op du lanceur. Ses boutons se règlent sur la page **Controls**.

**Le son** : l'invité entend la mission depuis sa place : les sons du jeu, ses propres armes et ses jets, les voix radio avec leurs sous-titres, les alertes de sa propre armure (carburant, systèmes et armes touchés), et la musique. Les vidéos de briefing et les cinématiques de départ passent sur les deux écrans. Pour en passer une, les deux joueurs appuient sur ESPACE ou Entrée (l'hôte peut aussi cliquer, l'invité peut utiliser le bouton A de la manette). Sans invité connecté, l'hôte passe la vidéo seul, comme avant. L'hôte peut aussi la passer seul : rappuyer sur ESPACE dans les 2 secondes (un double appui rapide ne compte pas), ou tenir Échap 1,5 seconde. Au bout de 20 secondes, les touches de l'hôte remarchent : il peut la passer seul. Son volume, sa musique, ses sous-titres, son zoom, son réticule et les couleurs de son HUD sont ses propres réglages.

## Bon à savoir

- La campagne et ses sauvegardes sont celles de l'hôte, et lui seul donne les ordres à l'escouade.
- **Strict orders** (lanceur, page **Squad**, activé sauf si tu le coupes) : l'escouade garde le dernier ordre de l'hôte jusqu'au suivant. Ça marche avec les ordres du panneau COMM du jeu et de ses touches ; la roue d'ordres n'est pas nécessaire.
- Seul un équipier spécialiste (démolition, électronique, réparation) reçoit les ordres SPECIAL, et l'armure de l'hôte ne peut pas faire de tâche. Quand l'hôte en donne une à l'équipier de l'invité, un cadre en haut de la vue de l'invité dit quoi faire : aller jusqu'à la cible, puis appuyer sur K. Il a l'allure du cadre F9 du jeu et il est en anglais sur tous les jeux.
- Si l'armure de l'invité est détruite, il prend l'équipier suivant quelques secondes plus tard. S'il n'en reste aucun, il regarde par les yeux de l'hôte.
- Dans une mission où l'hôte n'a aucun équipier (les entraînements et la première mission de la campagne, par exemple), l'invité regarde par les yeux de l'hôte. Pour jouer à deux dès le début, l'hôte choisit une mission plus loin dans **START AT** (page Play).
- Si l'hôte meurt, la mission est finie pour les deux, comme dans le jeu.
- La pause et le mode photo de l'hôte figent le jeu pour les deux.
- Pendant que l'hôte regarde le briefing, si sa vidéo ne passe pas sur l'écran de l'invité, l'invité lit le briefing en texte de la mission dans un petit cadre en haut à gauche. Un long texte défile tout seul, et le cadre s'atténue au bout de 30 secondes ; F1 le replie sur sa ligne de titre et le rouvre. Pour retrouver l'ancien grand cadre au milieu, mettre `TN_COOP_BRIEF_SMALL=0` avant de lancer Uplink.
- Après la mission, l'invité a son propre débriefing : statut, durée, objectifs, et pour chaque équipier ses ennemis abattus, ses soutiens et sa précision.
- **Run instead of Bound** (lanceur, **In game**) marche pour les deux, chacun avec son propre réglage. L'armure de l'invité avance à son propre rythme, comme dans le jeu.

**Pas encore là pour l'invité** :

- le drone et les A.S.F. ;
- les missiles guidés.

## En cas de problème

- **Ton ami n'est pas dans la liste** : il faut être amis sur Steam, aucun des deux en Invisible, et il doit avoir cliqué sur HOST A GAME.
- **« Your friend is on Uplink 2.8 beta, you on Uplink 2.7 »** (ou l'inverse) : il faut la même version des deux côtés. Fermer Uplink chez les deux et le rouvrir pour qu'il se mette à jour ; pour une bêta, activer **Beta updates** (Settings) chez les deux, ou le couper chez les deux.
- **L'invité tire sans arrêt** : une gâchette de manette qui ne revient pas à zéro. Couper **Gamepad**.
- **« This mission isn't in your game files »** (invité) : l'hôte joue une mission que ton jeu n'a pas (une qu'il a faite, par exemple). Tu vois la vue de l'hôte sur une autre carte. Jouer une mission que vous avez tous les deux.
- **« The game runs as administrator »** (lanceur) : le jeu a été lancé en administrateur, donc le lanceur ne peut pas le suivre. Lancer aussi le lanceur en administrateur, ou retirer le réglage « Exécuter en tant qu'administrateur » du jeu.
- **La vue de l'invité saccade** : une liaison lointaine, ou qui perd des paquets (Wi-Fi), se voit sur son écran. C'est celui qui a la liaison la plus proche et la plus rapide qui doit héberger.
- **Autre chose** : les deux joueurs cliquent sur **Report a bug** (Settings) et envoient sur [Discord](https://discord.gg/UqtEpuUZh3) le zip qu'il pose sur leur bureau, avec la mission et quelques mots sur ce qui s'est passé. Chaque zip contient les journaux et les réglages d'Uplink et de Terra Nova Plus ; le nom d'utilisateur Windows, les dossiers et les noms Steam en sont retirés (c'est écrit dedans).

<details>
<summary>Sans le lanceur (développeurs)</summary>

Les deux : Godot 4.7 (version Windows standard) à côté des fichiers `.bat` de ce dépôt (`main`). L'hôte : aussi Python 3 64 bits avec `pip install numpy psutil`, et Terra Nova Plus compilé depuis sa [branche `coop-2.8-beta`](https://github.com/skw-1337/terra-nova-plus/tree/coop-2.8-beta) (`src\build.bat`), lancé en Display HD 848x480.

- Hôte : dans Mission Outfitting, lancer `Coop online - host (prototype).bat`, attendre ONLINE · CONNECTABLE, puis inviter depuis la liste en haut à droite.
- Invité : lancer `Coop online - join (prototype).bat`.

Journaux : `%APPDATA%\Godot\app_userdata\Terra Nova Uplink\coop_logs`, et chez l'hôte `live\logs\coop_host_*.log`. Celui de l'hôte donne aussi le nom du programme (son exe, jamais le titre de la fenêtre) d'une fenêtre passée devant Uplink.
</details>
