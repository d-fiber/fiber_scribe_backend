---
paths:
  - "**/lib/src/features/**/*.dart"
  - "**/lib/src/common/**/*.dart"
---

# Écrire le code d'une application Flutter

À lire après `../commun/code.md` et `structure.md` : ce fichier dit à quoi ressemble le
code d'une page, de son état et de ses widgets.

La règle qui commande le reste : **ce qui s'affiche se calcule dans l'état, et le widget
ne fait que l'afficher.** Un widget qui décide d'un texte, d'une icône ou d'un cas cache
une règle là où personne ne la cherche, et la règle se recopie dans le widget voisin qui
a besoin de la même décision.

## Le fichier du provider

Un fichier `<sujet>_provider.dart` porte, dans cet ordre :

1. **l'état** (`final class XState`), qui tient les données et calcule tout ce que la vue
   affiche ;
2. **ses phases**, une famille scellée ;
3. **le provider** (`final class XProvider`), qui suit les services et porte les actions ;
4. **les extensions** que ce fichier seul utilise, en bas.

Ils changent ensemble : un écran de plus est une phase de plus, que l'état calcule et
que la vue montre. Les couper en plusieurs fichiers oblige à en ouvrir trois pour un
seul changement.

### L'état calcule, la vue affiche

```dart
final class StudioState {
  ScribeProject? project;
  bool isRefreshing = false;

  StudioState(this.project);

  StudioPhase get phase => switch (project) {
    ScribeProject(isStored: false) => StudioMissingStore(
      isRefreshing: isRefreshing,
    ),
    _ => const StudioOpen(),
  };

  String? get headline => switch (project) {
    final project? => S.current.studio_project_headline(
      project.name,
      project.language.label,
    ),
    null => null,
  };
}
```

Un libellé, une icône, un résumé, l'entrée choisie, le texte d'un message : tout cela est
un accesseur de l'état. Le widget reçoit des valeurs prêtes (`String`, `IconData`,
`VoidCallback`) et ne teste rien de plus qu'un `null` pour savoir s'il pose un élément.
Une donnée qui dépend d'une liste se présente par une entrée prête à afficher
(`VariableEntry` : libellé, valeur, erreur, secret caché ou montré), construite par l'état.

Cela vaut aussi pour ce qui ressemble à de la mise en forme : une date écrite pour un
humain, une liste mise à plat, un sous-titre qui devient le refus du serveur, en rouge,
quand il y en a un. Le widget qui recevait une date ISO et la formatait cachait une règle
que la page voisine aurait recopiée.

```dart
String get createdAt => _moment(project?.createdAt);

SettingRowSubtitle subtitleOf(ProjectTextDraft<String?> draft, String about) =>
    switch (draft.refusal) {
      final refusal? => SettingRowSubtitle(
        refusal,
        color: Tones.feedback.destructiveText.color,
      ),
      null => SettingRowSubtitle(about),
    };
```

**Un contrôleur appartient à l'état.** Un `TextEditingController`, un contrôleur de
canevas ou d'onglets vit dans l'état de la page, que le provider crée et libère : la vue
le passe au widget, qui ne le crée pas. Un comportement que la page doit maîtriser
entièrement, comme le déplacement et le zoom d'un canevas, s'écrit dans un contrôleur à
soi (un `ChangeNotifier` avec ses méthodes nommées, `panBy`, `zoomAt`) plutôt que de
passer par un widget générique dont on ne tient pas les gestes.

### Les phases sont une famille scellée

```dart
sealed class StudioPhase {
  const StudioPhase();
}

final class StudioOpen extends StudioPhase {
  const StudioOpen();
}

final class StudioMissingStore extends StudioPhase {
  final bool isRefreshing;

  const StudioMissingStore({required this.isRefreshing});
}
```

La vue les parcourt par un `switch` exhaustif, si bien qu'une phase ajoutée ne compile
pas tant que la vue ne lui donne pas d'écran. Un cas porte ce que son écran affiche (un
titre, un texte), calculé par l'état. Un enum de statut plus un test dans la vue est
écarté : rien n'oblige à traiter un nouveau cas.

### Le provider

```dart
final class StudioProvider extends StateNotifier<StudioState> {
  final ProjectService _projects;

  StudioProvider() : this._(Services.project);

  StudioProvider._(this._projects)
    : super(StudioState(_projects.project.data)) {
    _projects.project.stream.distinct().listen(_show).store(this);
  }

  Future<void> refresh() async {
    _setRefreshing(true);
    try {
      await _projects.refresh();
    } finally {
      _setRefreshing(false);
    }
  }
}
```

- **Le service arrive par un constructeur privé**, jamais par un champ `static` : un champ
  statique garde le premier service lu, celui du premier test, et un test suivant qui
  enregistre le sien ne le voit jamais.
- **Un indicateur de chargement se remet à faux dans un `finally`**, pour qu'une erreur
  imprévue ne laisse pas un bouton tourner pour toujours.
- **Une valeur qu'un autre objet tient à jour se lit au moment du dessin**, pas par une
  copie dans l'état : une copie prise dans un écouteur peut précéder la mise à jour de la
  source.
- **Pas de provider qui ne fait que passer un argument au provider commun.** Une page qui
  n'a rien de propre utilise le provider commun directement ; elle aura le sien le jour
  où elle portera quelque chose.

## La vue et ses widgets

```dart
final class StudioView extends StatelessWidget {
  final StatefulNavigationShell shell;

  const StudioView({super.key, required this.shell});

  @override
  Widget build(BuildContext context) {
    return StateProvider<StudioProvider, StudioState>(
      create: StudioProvider.new,
      builder: (_, provider, state) => switch (state.phase) {
        StudioOpen() => StudioFrame(shell: shell, provider: provider, state: state),
        StudioMissingStore(:final isRefreshing) => MissingStore(
          isRefreshing: isRefreshing,
          onRefresh: provider.refresh,
        ),
      },
    );
  }
}
```

La vue crée le provider et choisit l'écran selon la phase. Un widget d'écran entier peut
recevoir le provider et l'état ; un widget plus petit reçoit seulement ses valeurs et
ses rappels.

## La forme d'une classe

**Les champs d'abord, l'un sous l'autre sans ligne vide, puis une ligne vide, puis les
constructeurs, puis le reste.** Ce qu'une classe reçoit se lit d'un bloc, en premier.

```dart
final class HeaderBar extends StatelessWidget {
  final String? headline;
  final String themeToggleLabel;
  final IconData themeToggleIcon;
  final VoidCallback onToggleTheme;

  const HeaderBar({
    super.key,
    required this.headline,
    required this.themeToggleLabel,
    required this.themeToggleIcon,
    required this.onToggleTheme,
  });
}
```

**Chaque classe a un modificateur.** `final class` par défaut ; `sealed class` pour une
famille fermée dont on traite tous les cas ; `abstract base class` pour une famille
ouverte qu'on étend ailleurs, comme une destination de page. Une classe ouverte sans
modificateur n'existe que si quelqu'un l'étend vraiment.

## Le type dit ce qu'est une chose

**Une sous-classe plutôt qu'un champ nul et un booléen.** Une entrée de navigation qui
ouvre une page est une `StudioPage`, avec sa vue obligatoire ; une entrée qui ouvre un
sous-menu est un `StudioMenu`, avec ses pages, et n'a pas de champ `view => null`. Ce qui
distingue les deux le fait par motif :

```dart
category: switch (item) {
  StudioMenu(:final label) => label,
  StudioPage() => group.heading,
},
```

Mieux encore, chaque sous-classe répond elle-même à ce qui lui est propre (`pages`, la
page elle-même ou celles du menu), et l'appelant n'a même plus de motif à écrire.

**Pas d'accesseur qui ne sert qu'un cas.** Un `showsX => true` redéfini à faux par une
seule page signale que cette page n'est pas du genre qu'elle étend : elle sort de ce
genre et s'assemble autrement, et l'accesseur disparaît.

**Pas d'accesseur dérivé que personne ne lit.** Un `isX => y != null` qui ne sert plus
après un changement se retire avec lui.

## Un gabarit reçoit un contenu et des panneaux

Une mise en page de genre ne prend pas dix paramètres : elle reçoit un objet de contenu,
qui regroupe ce que la page remplit (le titre, le sous-titre, le menu, les enfants, et le
contrôleur quand le genre en a un), et ses panneaux facultatifs, chacun avec sa largeur.

```dart
SettingsPageLayout(
  panel: SettingsPanel(children: [...]),
  content: SettingsContent(title: …, subtitle: …, menu: …, children: [...]),
)

CanvasPageLayout(
  leftPanel: CanvasPanel(children: [...]),
  rightPanel: CanvasPanel(children: [...]),
  content: CanvasContent(controller: state.canvas, children: [...]),
)
```

Le contenu et les panneaux sont des classes de données, pas des widgets : la mise en page
décide seule où ils vont, si bien qu'un panneau ajouté plus tard ne change aucun appel
existant.

## Les options se regroupent en classes

**Des paramètres qui vont ensemble forment une classe.** Le titre, le sous-titre, l'icône
et le pied d'une ligne de réglage sont son préfixe ; ils ne s'alignent pas comme quatre
paramètres de la ligne :

```dart
SettingRow(
  prefix: SettingRowPrefix(
    title: 'Port',
    subtitle: SettingRowSubtitle('The port the server listens on.'),
    media: SettingRowMedia.icon(LucideIcons.plug),
  ),
  suffix: SettingRowSuffix.input(controller: state.port),
)
```

**Une chose qui a plusieurs formes est une famille scellée, construite par des
factories.** Un média est une icône ou une image, un badge un texte, une icône ou un
chiffre : chaque forme est une sous-classe, et la classe de base offre une factory par
forme (`SettingRowMedia.icon`, `SettingRowMedia.image`). Chaque forme sait se dessiner (un
accesseur qui rend son widget), si bien que le widget qui la reçoit ne teste jamais de
quelle forme il s'agit. Un champ nul par forme (`icon`, `image`, l'un des deux rempli)
est écarté : rien n'empêche de remplir les deux, ni d'oublier le cas d'une forme ajoutée.

**Un réglage d'apparence passe par la même porte** : un alignement est un enum qui porte
sa valeur (`SettingRowMediaAlign.center` porte son `CrossAxisAlignment`), une couleur un
paramètre facultatif lu au moment du dessin, pour suivre le mode clair ou sombre.

## Une famille de variantes de widgets

Quand un emplacement accepte plusieurs widgets d'un même rôle, comme le suffixe d'une
ligne de réglage (un texte, un champ, une case, une liste, un bouton), le rôle devient une
classe abstraite dont chaque factory renvoie vers un widget simple, dans son propre
fichier du dossier de la famille :

```dart
abstract base class SettingRowSuffix extends StatelessWidget {
  final Widget? footer;

  const SettingRowSuffix({super.key, this.footer});

  const factory SettingRowSuffix.text(String text, {Key? key, Color? color}) =
      SettingRowText;

  const factory SettingRowSuffix.input({
    Key? key,
    required TextEditingController controller,
    Widget? footer,
    bool isEnabled,
  }) = SettingRowInput;

  static SettingRowSuffix select<T>({
    required List<SettingSelectItem<T>> items,
    required ValueChanged<T> onChanged,
    T? value,
  }) => SettingRowSelect<T>(items: items, onChanged: onChanged, value: value);

  const factory SettingRowSuffix.custom({Key? key, required Widget child}) =
      SettingRowCustom;

  const factory SettingRowSuffix.empty({Key? key}) = SettingRowEmpty;

  Widget buildControl(BuildContext context);

  @override
  Widget build(BuildContext context) => ...;
}
```

- **Le type du paramètre est la classe de la famille**, pas `Widget` : l'appelant voit à
  l'autocomplétion ce que l'emplacement accepte.
- **Chaque variante reçoit ses valeurs et ses rappels, sans état à elle**, et les mêmes
  noms d'une variante à l'autre (`isEnabled`, `onChanged`, `placeholder`).
- **Ce que toutes les variantes partagent, la classe de base le dessine une fois** : elle
  pose le pied sous le contrôle, et chaque variante ne décrit que son contrôle, par
  `buildControl`.
- **Une factory ne prend pas de paramètre de type** : une variante générique, comme une
  liste de choix typés, s'offre par une méthode statique générique, qui s'appelle de la
  même façon, sans `const`.
- **Deux portes de sortie** : `.custom(child)` pour ce que les variantes ne couvrent pas,
  et `.empty()` pour un emplacement qui ne montre rien.
- **Les données que les appelants passent** (l'élément d'une liste, le contenu d'un badge,
  le suffixe d'un champ) sont exportées par le fichier principal de la famille, pour
  qu'un seul import suffise.

## Les contrôles d'un même formulaire se ressemblent

Un champ, une liste et un bouton posés sur une même ligne ou l'un sous l'autre ont la
même hauteur, et les contrôles qui tiennent une valeur ont le même fond : une liste prend
le fond et la bordure d'un champ, une case vide et un interrupteur éteint le fond d'un
champ. Ces décisions se prennent une fois, dans le design system (une variante de bouton
qui a l'allure d'un champ, une taille commune), jamais page par page : une page qui
corrige une hauteur à la main la corrige pour elle seule, et la page suivante l'oublie.

## Les noms des variables

**Un nom dit ce qui est, jamais ce qui n'est pas.** Un booléen se nomme à l'affirmative,
par `is`, `has`, `can` ou `shows` suivi de ce qui est vrai : `isEnabled`, `isVisible`,
`hasError`, `canSave`, `showsBorder`. La forme négative est écartée : `isDisabled`,
`isHidden`, `noBorder`, `notReady`, `hideLabel`. Une négation dans le nom se double
d'une négation à chaque test, `if (!isDisabled)`, que le lecteur doit retourner deux fois
avant de savoir ce qui se passe, et un même dépôt qui dit `isDisabled` ici et `enabled`
là oblige à se souvenir de la forme de chaque composant.

```dart
final class Button extends StatelessWidget {
  final bool isEnabled;

  const Button({super.key, this.isEnabled = true});
}

Button(isEnabled: !isSaving);
```

**La valeur par défaut est le cas courant**, si bien qu'un appel ordinaire ne passe rien :
un composant est actif tant qu'on ne lui donne pas `isEnabled: false`. Un accesseur de
l'état suit la même règle (`isSwitchEnabled`, pas `isSwitchDisabled`), et c'est la vue qui
écrit la négation, une seule fois, quand elle en a besoin.

**Les autres variables aussi** : un nombre dit ce qu'il compte (`remaining`, pas
`notDone`), une liste ce qu'elle tient (`choices`, `pages`), un rappel l'événement qui
l'appelle (`onChanged`, `onSelected`), et aucun nom ne porte sa nature en suffixe
(`labelString`, `itemsList`) : le type la dit déjà.

## Les extensions

- **Une extension qui sert à un seul fichier est sans nom, en bas de ce fichier.** Elle
  nomme une correspondance (la section d'une branche, la ligne d'un header) sans exposer
  un nom que personne d'autre n'utilise.
- **Une extension partagée a son dossier dans `common/extensions/<sujet>/`**, en
  particulier pour les textes traduits d'un type venu d'un autre paquet :

```dart
extension ApiResultMessage on ApiResult {
  String get message => switch (this) {
    ApiResult.unreachable => S.current.api_unreachable,
    ApiResult.refused => S.current.api_refused,
    ApiResult.unexpected => S.current.api_unexpected,
  };
}
```

## Les textes

Aucun texte affiché n'est écrit dans le code. Tout passe par la chaîne de `strings.md` et
se lit par `S.current.<clé>`. Un composant réutilisable ne choisit pas les mots de la
page : un bouton de réglages prend un `label`, et c'est la page qui écrit
`S.current.common_update`, plutôt qu'une factory par libellé dans le composant. Restent dans le code ce qui n'est pas une phrase : un nom
de produit, un format, un exemple de code montré à l'utilisateur, un message d'`assert`.

## Les commentaires

**La couche d'interface d'une application ne porte aucun commentaire**, en-tête de
licence et directives d'outil mis à part : les dossiers de `features/`, les gabarits de
`common/templates/`, les sujets partagés de `common/` et `common/extensions/`. Une page
et ses widgets se lisent sans aide ; ce qu'un commentaire y dirait se dit par un nom de
classe, un fichier de plus dans `widgets/` ou un découpage plus fin.

La règle de `comments.md`, un `///` sur chaque déclaration, vaut pour le reste : le
design system, le sdk, les services, les paquets publiés, tout ce qu'un autre
développeur appelle sans en lire le code. Le projet dit dans son fichier d'instructions
quels dossiers forment sa couche d'interface.

## Avant de pousser

Après un changement de code d'une application qui se publie compilée, la compilation
se refait avec la version d'outil que la CI épingle, pas celle de la machine : un verrou
de dépendances ou un site compilé avec une autre version ne passe pas une CI qui résout
avec `--enforce-lockfile`.
