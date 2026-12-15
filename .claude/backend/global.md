# Le paquet `fiber_scribe_backend`, le runtime

`fiber_scribe_backend` (anciennement `scribe`) est ce qu'un projet importe : `package:fiber_scribe_backend/fiber_scribe_backend.dart` expose le runtime HTTP,
les routes en classes, le serveur d'un projet (`ScribeServer`), les capacités, les modèles
et le temps réel, et `package:fiber_scribe_backend/testing.dart` les aides de test. La surface exacte se
lit dans les bibliothèques de `lib/`, dont chaque `export` nomme ce qu'il publie par `show`.

## Le rangement

`lib/src/` est rangé en six familles, une par rôle, sans dossier de ports à part : un port
vit avec le sujet qu'il sert. Chaque famille a sa bibliothèque publique dans `lib/`, du même
nom, et `scribe.dart` réexporte `types`, `process`, `http` et `capabilities`, si bien qu'un
projet importe `package:fiber_scribe_backend/fiber_scribe_backend.dart` et rien d'autre, ou une seule famille s'il le
veut. `clients/` n'a pas de bibliothèque publique : un projet n'atteint Postgres, Valkey,
AWS et Google que par ses capacités (`backend/capabilities/global.md`, « Déclarer ce
qu'un projet utilise »).

Les dépendances vont d'un seul côté. `types/` ne dépend d'aucune autre famille, `process/`
de `types/`, `clients/` de ces deux-là, jamais de `http/` ni de `capabilities/`. `http/` et
`capabilities/` s'appuient sur les trois et se croisent : `capabilities/` prend à `http/`
le limiteur de `rate_limit/` (les files, `auth`) et les aides d'authentification de `auth/`
et `routing/pipeline.dart` (`auth`), et `http/` prend à `capabilities/` ce qu'il ouvre et
ferme au démarrage et à l'arrêt (`server/`), le bus temps réel de `Subscription` et le
stockage d'`Upload`.

| Famille | Bibliothèque | Ce qu'elle porte |
| --- | --- | --- |
| `types/` | `lib/types.dart` | le vocabulaire : `errors/` (`Refusal`, `ProgrammingError` et ses cas), `values/` (`Clock`, `Identifier`, `Size`, et `Backoff`, non exporté), `pagination/` (`Page`, `PageRequest`, `CursorPage`), `scope/` (`Caller`, `RequestScope`, `System`), `models/` (`JsonModel`, `Models`, `GenModel`) ; voir `backend/types.md` |
| `process/` | `lib/process.dart` | le processus : `config/` (`Environment`, et, non exporté, `configuredAddress`), `logging/` (`Logger`, le masquage des secrets, `TraceContext`), `metrics/` (`Metrics`, façade du registre du processus du kit) ; voir `backend/process/global.md` |
| `http/` | `lib/http.dart` | `runtime.dart`, une seule bibliothèque dont les `part` vivent dans `messages/`, `context/`, `endpoints/` (les classes de route, `subscription/`, `upload/`, `webhook/`, l'idempotence), `routing/`, `middleware/access_log.dart` et `server/` ; à côté, en bibliothèques : le reste de ces dossiers, `health/`, `metrics/`, `alchemy/`, `auth/`, `rate_limit/` avec ses pilotes et `web_socket/` ; voir `backend/http/global.md` |
| `capabilities/` | `lib/capabilities.dart` | les capacités, rangées par famille : `security/auth/`, `storage/` (`database/`, `cache/`, `bucket/`), `primitives/` (`cron/`, `queue/`), `messages/` (`sms/`, `smtp/`), à côté de `realtime/` et `shared/`. Chacune a à la racine de son dossier son client et son bâtisseur (`*_client.dart`) et sa classe de capacité (`*_capability.dart`), puis ses sous-dossiers par sujet, dont `testing/` pour ses doubles ; voir `backend/capabilities/global.md`, qui dit quel fichier ouvrir pour chacune |
| `clients/` | aucune | `postgres/`, `valkey/`, `cloud/` (les appels signés vers AWS et Google) ; voir `backend/clients/global.md`. Les tests de scribe les atteignent par `test/src/support/clients.dart` |
| `testing/` | `lib/testing.dart` | les aides de test d'un projet, voir `backend/testing.md` ; `scribe.dart` ne la réexporte pas. Les doubles et les suites de conformité de chaque capacité vivent dans son propre `testing/`, que `lib/testing.dart` exporte aussi |

Deux capacités s'écartent de cette forme. `database/` n'a ni client ni bâtisseur, puisqu'une
table se déclare dans le dossier `*.alchemy` : elle porte `DatabaseCapability`, `realtime/`
(`TableRealtime`, `TableTopic`) et `tables.dart`, la bibliothèque qui publie ce qu'un projet
nomme du client Postgres. `realtime/` ne garde que son client et sa capacité : le bus, les
sujets, la présence et leur transport vivent dans `shared/realtime/`, parce que `database/`
et `http/` s'en servent aussi. `shared/` porte aussi `DeclarationSeal`, la règle des noms
déclarés, `InFlight`, `Callbacks` (`backend/capabilities/shared.md`, « Les rappels des
tâches et du courriel »), `Logger.failure` et `Duration.wholeSeconds`, non exportés. Les
tables de `auth` et l'index des fichiers sont déclarés chacun dans un `scribe.yaml` à côté
de leur `gen/`.

`Refusal` vit dans `types/` plutôt que dans `http/` : le client Postgres refuse une écriture
avec lui, et `clients/` ne dépend pas de `http/`. `requestScope()` vit dans `http/middleware/`
et non dans `types/scope/`, parce que c'est un middleware, qui dépend du pipeline.

`lib/clients.dart` n'existe pas : elle laisserait à tout projet le moyen d'importer `Valkey`
ou le client Postgres et de contourner ses capacités. Les tests importent
`test/src/support/clients.dart`, qui réexporte depuis `lib/src/` ce qu'ils exercent, et
qu'aucun projet ne voit.

`DatabaseCapability` vit dans `capabilities/storage/database/` mais ne fait que transmettre
à `Postgres`, dans `clients/postgres/database/`. Déplacer la façade elle-même ferait
dépendre `clients/` de `capabilities/`, puisque les tables, les migrations, les réactions et
le chiffrement appellent `Postgres`. Le prix est une méthode d'une ligne par membre que
publie `DatabaseCapability`, tous vérifiés par
`test/src/capabilities/storage/database/database_capability_test.dart`.

## Où lire quoi

La doc du paquet suit les familles de `lib/src/`. Chaque famille qui a plusieurs
sous-dossiers a son dossier, dont le `global.md` est l'entrée ; une famille qui a peu à dire
par sous-dossier tient dans un seul fichier.

| Ce qu'on cherche | Fichier |
| --- | --- |
| `types/` : les modèles JSON, les identifiants | `backend/types.md` |
| `process/` : l'environnement, le journal et la trace, les mesures | `backend/process/global.md`, puis `backend/process/config.md`, `backend/process/logging.md` et `backend/process/metrics.md` |
| `http/` : le runtime, les routes en classes, le contexte, le routeur, le serveur d'un projet, les sondes de santé, l'authentification, la limite de débit, les WebSockets, les choix du runtime | `backend/http/global.md` |
| `capabilities/` : déclarer ce qu'un projet utilise, puis chaque capacité | `backend/capabilities/global.md` |
| `clients/` : Postgres, Valkey, AWS et Google | `backend/clients/global.md` |
| `testing/` : les aides de test d'un projet | `backend/testing.md` |
| `example/dart/` : le projet d'exemple | `backend/example.md` |

## Les règles d'analyse d'un projet

`lib/lints.yaml` porte les règles d'analyse d'un projet : un projet l'inclut depuis son
`analysis_options.yaml` (`include: package:fiber_scribe_backend/lints.yaml`, la ligne qu'écrit `scribe
create`), et le dépôt l'inclut aussi pour son propre code. Il n'y a aucune règle maison. Le
fichier vit dans `scribe` plutôt que dans un paquet `scribe_lint` : un projet dépend déjà de
`scribe`, et une dépendance de moins suffit à un fichier YAML.

Il porte 203 règles du linter (relevé du 2026-11-01), les trois modes stricts de l'analyseur,
l'exclusion de `build/**` et le formateur à 120 colonnes qui garde les virgules finales.
Un projet scribe importe ses fichiers de `lib/` par `package:` (`always_use_package_imports`),
comme le code que le CLI génère. Les paquets Dart du dépôt suivent la règle inverse dans leur
`analysis_options.yaml` : imports relatifs dans un paquet (`prefer_relative_imports`).

## Les tests

`test/src/` reprend l'arbre de `lib/src/` : le test d'un fichier vit dans le dossier qui
reflète le sien et porte son nom (`lib/src/http/routing/router.dart` est testé par
`test/src/http/routing/router_test.dart`), et un test qui couvre tout un sujet vit dans le
dossier de ce sujet. Les doubles de chaque capacité sont testés sous son `testing/`, comme
dans `lib/`. Les aides partagées par plusieurs familles vivent dans `test/src/support/`, avec
`clients.dart`, celles d'une seule famille dans un `support/` de son dossier
(`clients/postgres/support/`, `capabilities/messages/smtp/support/`). Le nombre de tests est
dans `tests.md`, « Le dernier relevé ».

Presque tout passe par un vrai serveur (`support/serving.dart` sert un handler sur un port
libre de la boucle locale et envoie une requête avec `HttpClient`), parce que le constructeur
de `RequestContext` est privé et que c'est ce que voit un client : `serve` et le serveur que
lance `scribe_server_test.dart` passent par le moteur, le seul serveur de scribe
(`backend/http/server.md`, « Le serveur sur le moteur »), et `support/serving.dart` donne
aussi les corps JSON du 404 et du 405 du moteur. `generated_shape_test.dart` écrit à la main
la forme exacte de la liste de `ScribeRoute` qu'écrit `scribe_cli` et vérifie que la
`RouteTable` la sert ; un serveur écrit à la main sert de même une `RouteTable`.

`hotReload` n'a pas de test dans ce paquet : il démarre un serveur qu'il ne rend pas et ne
s'arrête qu'avec le processus. Les tests de `scribe dev` (`scribe_cli/dev_server.md`)
l'exercent de bout en bout : modification d'une route, ajout d'une route, refus de la VM.
