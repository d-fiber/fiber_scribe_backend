# fiber_scribe_backend, le runtime serveur d'un projet scribe

Ce fichier est le point d'entrée de la doc interne du dépôt public
`d-fiber/fiber_scribe_backend`. La doc vit dans le dépôt, sous `.claude/`, que `.gitignore`
n'exclut pas : elle se clone et se pousse avec le reste.

Le dépôt porte le paquet Dart `fiber_scribe_backend`, à la racine : ce qu'un projet scribe
importe pour servir ses routes, sur le moteur compilé. Il vient de `scribe/clients/dart` du
dépôt `d-fiber/backend`, dont il garde l'historique (un `subtree split`, puis une réécriture
qui donne à chaque commit l'adresse noreply et remplace deux identifiants Twilio d'exemple
que la protection des secrets de GitHub refusait). Le paquet s'appelait `scribe` ;
`services/` est parti dans `d-fiber/fiber_scribe_services`.

```
pubspec.yaml           fiber_scribe_backend 1.0.0 : engine (git, d-fiber/fiber_scribe), decimal, ...
analysis_options.yaml  les règles de lib/lints.yaml, avec les imports relatifs
lib/                   fiber_scribe_backend.dart, http.dart, process.dart, capabilities.dart,
                       types.dart, testing.dart, lints.yaml, src/
test/                  les tests, dont une partie demande Postgres, Valkey et les émulateurs
tools/                 les générateurs des langues et des fuseaux horaires
.github/               les workflows, les scripts qu'ils lancent et dependabot
```

| Dépôt | Visibilité | Ce qu'il porte |
| --- | --- | --- |
| `d-fiber/fiber_scribe_core` | privé | le moteur en Rust |
| `d-fiber/fiber_scribe` | privé | `engine`, la liaison Dart du moteur, et ses bibliothèques compilées |
| `d-fiber/fiber_scribe_backend` | public | ce paquet |
| `d-fiber/fiber_scribe_services` | public | les services d'un projet |
| `d-fiber/fiber_scribe_cli`, `d-fiber/fiber_scribe_alchemy` | privés | la commande `scribe`, alchemy |

Le dépôt est public mais le paquet est propriétaire, sous la licence de `LICENSE`. Il prend
`engine` par git, à un tag `engine-v<version>` de `d-fiber/fiber_scribe` (`path: engine`),
qui porte ses bibliothèques compilées : le résoudre demande l'accès à ce dépôt privé, mais
pas Rust. Les capacités restent ici pour l'instant ; leur passage
dans `fiber_scribe_services` est une étape suivante.

## Les notes

`backend/` porte les notes du paquet, venues de `d-fiber/backend:.claude/scribe/clients/dart/` ;
`backend/global.md` est la carte, à lire d'abord. Les chemins de code y sont relatifs à la
racine de ce dépôt. Une note qui cite `backend/<chemin>` désigne une note d'ici ; un autre
chemin de note (`core/...`, `scribe_cli/...`, `.claude/scribe/...`, `alchemy.md`) désigne
une note de `d-fiber/backend:.claude/scribe/`, désormais portée par le dépôt de son sujet.

## Comment on travaille : `rules/`

`rules/` est le dossier générique de `d-fiber/backend`, copié tel quel. `rules/global.md`
donne les sept portes, dans l'ordre : recherche, code, commentaires, doc, test, revue, push.

| Rôle | Ici |
| --- | --- |
| la commande qui analyse | `dart analyze --fatal-infos` et `dart format --output=none --set-exit-if-changed .`, à la racine |
| la commande qui teste | `dart test`, à la racine, avec les `*_TEST_URL` de `CONTRIBUTING.md` pour les tests qui joignent un service |
| le format d'un commit | `[TAG]: message`, en anglais, sous 72 caractères |
| les branches | une PR d'un seul commit par sujet vers `main` ; une version est un tag `v<version>` |
| l'en-tête de licence | sur chaque fichier Dart (`.github/headers/header.txt`), aucun commentaire en YAML ou JSON |

Les tags : `DEV`, `BUGFIX`, `REFACTO`, `DOC`, `TEST`, `CI`, `PERF`, `SECURITY`, `BREAKING`,
`RELEASE`, `REVERT`, `CHORE`. Aucun message ne mentionne un outil ou une IA, ni
`Co-Authored-By`. Comme le dépôt est public, aucun commit ne porte d'adresse personnelle :
auteur et committer sont l'adresse noreply du compte. Les deux vérifications se lancent en
local avant de pousser :

```
bash .github/commits/check.sh origin/main..HEAD
bash .github/headers/check.sh
```

## La CI

`ci.yml` vérifie les en-têtes, le format et l'analyse, puis lance tous les tests avec
Postgres, Valkey, les émulateurs SQS, Pub/Sub, S3 et Cloud Storage, et Mailpit ;
`commits.yml` vérifie les messages. Pour résoudre `engine`, `ci.yml` lit le secret
`FIBER_SCRIBE_TOKEN`, un jeton qui lit `d-fiber/fiber_scribe` : sans lui, la CI s'arrête
en le nommant.

## Travailler avec le moteur

Pour essayer une version d'`engine` qui n'est pas encore livrée, un `pubspec_overrides.yaml`,
ignoré par git, pointe `engine` vers un checkout local (`CONTRIBUTING.md`).
