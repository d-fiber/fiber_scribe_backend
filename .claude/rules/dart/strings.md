---
paths:
  - "**/lib/src/features/**/*.dart"
  - "**/lib/src/common/**/*.dart"
  - "**/l10n/strings.csv"
---

# Les textes d'une application Flutter

Ce fichier dit comment une application Flutter range et lit ses textes, pour qu'une
langue s'ajoute par une colonne et qu'aucun texte affiché ne reste écrit dans le code.

## La source : `strings.csv`

Tous les textes vivent dans un seul fichier, `lib/l10n/strings.csv`, séparé par des
points-virgules :

```
Comment;id;en;fr
Common - Save button;common_save;Save;Enregistrer
Studio - Project in the header;studio_project_headline;{s_name}, {s_language};{s_name}, {s_language}
Settings - Several values refused;settings_refused;{d_count} values do not read.;{d_count} valeurs ne se lisent pas.
```

- **`Comment`** dit où le texte paraît, pour qui le traduit.
- **`id`** est le nom du texte, en snake case, préfixé par sa zone : `common_` pour ce qui
  sert partout, puis un préfixe par sujet ou par composant (`studio_`, `settings_`,
  `ui_` pour le design system).
- **une colonne par langue**, la première étant celle qu'on charge par défaut.
- **une variable** s'écrit entre accolades, préfixée par son type : `{s_name}` pour une
  chaîne, `{d_count}` pour un entier, `{f_x}` pour un double, `{p_x}` pour un nombre.

Un texte du design system qui avait une valeur par défaut constante passe aussi par le
CSV : le paramètre devient nullable, et le widget prend `S.current.ui_...` quand il est
nul.

## La chaîne

```
strings.csv
  python3 -I lib/l10n/strings.py      un .arb par colonne de langue
  dart run intl_utils:generate         la classe S dans lib/generated/
```

Un script `strings.sh` à la racine du paquet enchaîne les deux, pose l'en-tête de licence
du projet en tête de chaque fichier généré, puis les formate. `strings.py` lit le CSV
avec le module `csv`, refuse un `id` répété, donne son type à chaque variable d'après
son préfixe, et écrit les `.arb` par le module `json`, qui échappe les guillemets.

Le `pubspec.yaml` porte `flutter_localizations`, `intl` (dans la version que
`flutter_localizations` épingle pour la version de Flutter de la CI), `intl_utils` en
dépendance de développement, et :

```yaml
flutter_intl:
  enabled: true
```

`lib/generated/` sort de l'analyse (`analysis_options.yaml`), puisque le code
d'`intl_utils` n'a ni les types ni les noms que les règles demandent.

## Lire un texte

```dart
Text(S.current.common_save)
S.current.environments_saved(key)
```

`S.current` ne demande pas de `BuildContext`, ce qui laisse un état, un provider ou une
extension calculer ses textes. Il lève tant qu'aucune langue n'est chargée, donc :

- **`main` charge la première langue avant `runApp`**, puisque le titre de l'application
  le lit déjà :

```dart
await S.load(S.delegate.supportedLocales.first);
```

- **l'application reçoit les délégués** : `S.delegate` et
  `GlobalMaterialLocalizations.delegates`, avec `S.delegate.supportedLocales` ;
- **les tests chargent la langue avant chaque fichier**, par un
  `test/flutter_test_config.dart` :

```dart
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await S.load(const Locale('en'));
  await testMain();
}
```

## Ce qui se commite, ce que la CI vérifie

Le CSV, les `.arb` et `lib/generated/` se commitent ensemble, comme tout code généré. La
CI relance `strings.sh` et tombe si `lib/generated/` ou `lib/l10n/` en sortent changés ;
deux passes du script doivent donner les mêmes octets.

Un texte dont le dernier usage disparaît quitte le CSV dans le même commit, et la classe
`S` se régénère avec lui : une clé que plus rien ne lit est du code mort qu'aucun
analyseur ne signale, puisque la classe générée la déclare toujours.

Une langue s'ajoute par une colonne du CSV : le script écrit son `.arb`, `intl_utils` sa
classe, et `S.delegate.supportedLocales` la compte d'elle-même.
