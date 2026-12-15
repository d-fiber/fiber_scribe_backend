---
paths:
  - "**/lib/src/features/**/*.dart"
  - "**/lib/src/common/**/*.dart"
---

# Ranger une application Flutter

À lire après `../commun/code.md`, jamais à sa place : ce fichier dit où va chaque fichier
d'une application Flutter, `code.md` dit comment il s'écrit.

Ce qui justifie ce rangement, c'est qu'on cherche un fichier par ce dont il parle, pas
par sa nature. Quelqu'un qui veut changer la page d'une capacité ouvre le dossier de
cette capacité et y trouve tout ; il n'a pas à se souvenir qu'un provider vit dans un
dossier `providers/` et sa vue dans un dossier `views/`.

## Deux racines : ce qui est partagé, et le reste

```
lib/src/
  common/      ce que plusieurs sujets partagent
  features/    un dossier par sujet de l'application
```

**Les dépendances vont de `features/` vers `common/`, jamais l'inverse.** Un fichier de
`common/` n'importe aucun fichier de `features/`, et un sujet de `features/` n'importe
pas un autre sujet : ce que deux sujets partagent monte dans `common/`. Le routeur et la
navigation, qui assemblent les sujets, sont la seule exception, et c'est leur rôle.

## `features/` : un dossier par sujet, à plat

Un sujet est ce qu'un utilisateur reconnaît : le cadre de l'application, le projet, les
capacités, les comptes. Il a son dossier, et dedans, un dossier par élément, à plat :

```
features/
  studio/            le cadre et la navigation
  project/
    general/
    environments/
    server/
  capabilities/
    _common/         ce que les pages de ce sujet partagent
    auth/
    database/
    queue/
    ...
```

**À plat, sans familles.** Neuf dossiers se lisent d'un coup d'œil ; un niveau de
familles (`messages/`, `storage/`...) oblige à se souvenir de la famille de chaque
élément avant de l'ouvrir. On ne regroupe que quand le nombre ne se lit plus.

**`_common/` porte ce qu'un seul sujet partage entre ses éléments**, et lui seul : la
classe de base de ses pages, un panneau commun, leur provider commun. Le tiret bas le
range en tête et le distingue d'un élément. Ce qui sert à plusieurs sujets n'y va pas,
il va dans `common/`.

## Le dossier d'un élément

```
database/
  database_view.dart       la vue : elle crée le provider et dessine toute la page
  database_provider.dart   l'état, ses phases, le provider, ses extensions
  widgets/
    header/                un dossier par zone de l'écran
    sidebar/
    frame.dart             un écran entier, à la racine de widgets/
    identity_section.dart  une section de la page, un fichier par section
```

**Un élément, c'est une vue et un provider.** Il n'y a pas de fichier qui déclare la page
à part : la navigation porte l'identifiant, le libellé, l'icône et la vue de chaque
entrée (voir plus bas), et le dossier ne garde que ce qui dessine et ce qui calcule.

**Chaque page dessine toute sa page, même quand elle ressemble à sa voisine.** Neuf pages
presque pareilles restent neuf vues qui se lisent seules ; ce qui se factorise, c'est le
calcul, pas le dessin. Les éléments d'un même sujet qui partagent un comportement ont
chacun leur état et leur provider, de quelques lignes, qui étendent ceux de `_common/` :

```dart
final class DatabaseState extends CapabilityState {
  DatabaseState() : super(CapabilityName.database);
}

final class DatabaseProvider extends CapabilityProvider<DatabaseState> {
  DatabaseProvider() : super(DatabaseState());
}
```

**Un widget par fichier, rangé par zone de l'écran.** Tout ce qui appartient au header
va dans `widgets/header/`, tout ce qui appartient à la barre latérale dans
`widgets/sidebar/`. Les écrans entiers restent à la racine de `widgets/`, et une page
faite de sections y range un fichier par section (`<zone>_section.dart`), qui reçoit le
provider et l'état comme un écran entier.

**Les noms de fichiers de `widgets/` ne répètent pas le sujet**, comme le dit « Les
noms » plus bas : `widgets/frame.dart` et `widgets/sidebar/sidebar.dart`.

**L'état vit dans le fichier du provider.** Il n'y a pas de fichier `_state.dart` à
côté : l'état, ses phases et le provider changent ensemble, et `code.md` dit pourquoi.

## La navigation est une liste de groupes d'entrées

Le cadre déclare sa navigation en un seul endroit, en bas du fichier de son provider :
une liste de groupes, chacun avec un titre facultatif et ses entrées. La barre latérale,
le routeur et la recherche lisent tous la même liste.

```dart
List<StudioGroup> get studioGroups => [
  StudioGroup(
    items: [
      StudioPage(
        id: 'general',
        label: S.current.section_general_label,
        icon: LucideIcons.settings,
        view: const GeneralView(),
      ),
    ],
  ),
  StudioGroup(
    heading: S.current.studio_capabilities_heading,
    items: [
      StudioMenu(
        id: 'storage',
        label: S.current.section_storage_label,
        icon: LucideIcons.box,
        submenus: [StudioPage(...), StudioPage(...)],
      ),
    ],
  ),
];
```

**Une entrée étend la donnée du composant qui l'affiche.** Elle hérite de l'élément de la
barre latérale du design system (identifiant, libellé, icône, badge, sous-éléments), si
bien que la barre la reçoit telle quelle, sans conversion, et elle n'ajoute que ce que la
barre ignore : la vue et le chemin. La donnée du design system est donc ouverte à
l'extension (`base class`), ce qui est le seul cas où un type du design system n'est pas
`final`.

**Une entrée est une famille scellée** : une page, qui a sa vue et sa branche dans le
routeur, ou un menu, qui n'a ni vue ni branche et porte ses pages. Le routeur et la
recherche lisent la liste des pages mise à plat, celles des menus comprises, si bien
qu'une page choisie dans un sous-menu ouvre sa branche comme une page du premier niveau.

**Un enum central qui décrit toutes les pages est écarté** : chaque page s'y décrit à
plusieurs endroits (son cas, ses textes dans une extension, son icône et sa vue dans un
`switch` ailleurs), et chaque ajout touche tous ces endroits. Ajouter une page, c'est un
dossier et une entrée dans la liste.

## `common/` : un dossier par sujet partagé

```
common/
  templates/
    common/      ce que toute page partage : layout.dart, message.dart
    settings/    un genre de page
      layout/    la mise en page du genre et ses parties
      widgets/   ce qu'une page de ce genre pose dans son contenu
        suffixes/  une famille de variantes, un fichier par variante
    canvas/      un autre genre, rangé pareil
  extensions/
    api/         une extension partagée, un dossier par type étendu
  router/
  ui/            le design system
```

Les gabarits et le design system peuvent venir d'un paquet partagé, comme ceux d'alchemy
viennent du kit `d-fiber/fiber_web_builder` (`fiber_web_templates`, `fiber_web_ui`) : ils
gardent alors ce rangement dans le paquet, et l'application ne garde dans `common/ui/` que
ce qui lui est propre, réexporté avec le paquet.

**`templates/` porte les gabarits de page**, un dossier par genre : `common/` pour ce que
toute page partage, quel que soit son genre, puis un dossier par genre (`settings/`,
`canvas/`...), et les futurs genres à côté. **Un gabarit est ignorant** : il assemble ce
qu'on lui donne et n'appelle aucun service, ne lit aucune donnée, ne connaît aucun sujet.
Ce qui lit des données appartient à la page qui pose le gabarit.

**Un genre se range en deux dossiers.** `layout/` porte la mise en page et les pièces qui
la composent (l'en-tête, le menu, le contenu, les panneaux, un contrôleur propre au
genre) ; `widgets/` porte ce qu'une page de ce genre pose dans son contenu (une ligne de
réglage, un bouton du genre), et une famille de variantes y a son sous-dossier, un
fichier par variante (`widgets/suffixes/text.dart`, `widgets/suffixes/input.dart`...).

**`ui/` porte le design system**, rangé par nature (`primitives/`, `components/`,
`controls/`, `overlays/`, `layouts/`...), puisque c'est la nature qu'on y cherche. Les
pièces qu'un composant ne montre pas vont dans un `_internal/` à côté de lui, que la
bibliothèque n'exporte pas.

**`extensions/` porte les extensions que plusieurs fichiers partagent**, un dossier par
sujet étendu, en particulier les textes traduits d'un type venu d'ailleurs. Une
extension qui ne sert qu'à un fichier reste dans ce fichier, sans nom, privée.

## Les noms

**Un fichier porte le nom de sa classe principale, en snake case** : `page_frame.dart`
déclare `PageFrame`, `settings_head.dart` déclare `SettingsHead`. On trouve la classe par le
fichier et le fichier par la classe, sans avoir à ouvrir l'un pour connaître l'autre. Le
nom ne dit pas la nature : pas de `_widget`, `_view_model` ni `_helper` en suffixe.

**Un nom ne répète pas ce que son dossier dit déjà.** Dans un dossier partagé par tous,
comme `templates/common/`, les noms sont courts : `layout.dart`, `message.dart`, et les
classes `Layout`, `Message`. Dans `widgets/`, le fichier d'un widget ne reprend pas le nom
du sujet : `widgets/frame.dart`, pas `widgets/studio_frame.dart`. Dans le dossier d'une
famille de variantes, le fichier porte le nom de la variante : `suffixes/input.dart`
déclare `SettingRowInput`.

**Ce qui n'appartient qu'à un genre ou à un sujet porte son préfixe**, fichier et classe
ensemble : dans `templates/settings/`, `settings_head.dart` et `SettingsHead`,
`settings_menu.dart` et `SettingsMenu`, `SettingsMenuItem`, `SettingsMenuBar`. Le préfixe
dit à qui la chose appartient quand elle est lue ailleurs, dans un import ou un appel. Un
nom de classe garde aussi son préfixe quand il évite une confusion avec un composant du
design system (`StudioFrame` à côté de `ToolShell`), même si son fichier n'en a pas.

**Le design system ne préfixe pas ses composants.** Un composant porte le nom de ce qu'il
est (`Button`, `Section`, `Sidebar`), sans `App` ni le nom du produit devant : le
préfixe se paierait à chaque appel pour n'éviter qu'une poignée de collisions. Quand
Flutter ou un paquet importé porte déjà le nom, le composant en prend un autre qui dit
aussi ce qu'il est (`Prose` pour un texte, `Glyph` pour une icône, `Tag` pour un badge,
`Modal` pour un dialogue, `Tones` pour les couleurs), jamais le même nom avec un préfixe.

**Un nom court se vérifie avant d'être pris** : aucune classe des paquets importés, Flutter
compris, ne doit déjà le porter, sinon chaque fichier qui importe les deux doit masquer
l'un. La vérification se fait par l'analyseur, dans un fichier qui importe tous les
paquets de l'application et cite le nom : s'il n'est pas inconnu, il est pris.

**Les dossiers sont en snake case et nomment un sujet ou une zone**, jamais une nature :
`capabilities/`, `header/`, `sidebar/`, `suffixes/`, pas `providers/` ni `views/`. Le
dossier de ce qu'un sujet partage entre ses éléments s'appelle `_common/`, le tiret bas
le range en tête et le distingue d'un élément ; celui de ce que tous les genres d'un même
ensemble partagent s'appelle `common/`. Le design system, rangé par nature, est la seule
exception, pour la raison donnée plus haut.

**Les éléments d'un sujet se nomment par ce qu'ils sont** : `<élément>_view.dart` pour sa
vue, `<élément>_provider.dart` pour son état et son provider (`DatabaseState`,
`DatabaseProvider`), `<zone>_section.dart` pour une section de sa page.

## Les tests suivent en miroir

`test/src/` reprend l'arborescence de `lib/src/` dossier pour dossier. Un déplacement de
code emporte son test au même endroit, et les harnais partagés vivent dans
`test/src/_harness/`.

## Déplacer sans rien casser

Un déplacement réécrit chaque import relatif, depuis l'ancien emplacement des fichiers
déplacés comme depuis les fichiers qui les importent, et l'analyse doit sortir propre
avant le commit. Un commit qui supprime un fichier encore importé ne part pas, même
quand le commit suivant le répare : on se place dans l'état indexé et on vérifie.
