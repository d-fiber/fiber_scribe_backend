# Les types, la famille `types/`

`lib/src/types/` porte le vocabulaire que les autres familles partagent, publié par
`package:fiber_scribe_backend/types.dart`, et ne dépend d'aucune d'elles (`backend/global.md`, « Le
rangement »). Ses cinq dossiers ont peu à dire chacun, donc ils tiennent dans ce fichier.
`errors/` porte `Refusal`, dont les sortes et les statuts sont dans
`backend/http/endpoints/global.md`, « Les routes en classes », et `ProgrammingError` ;
`scope/` porte `Caller`, `RequestScope` et `System`, décrits dans `backend/http/context.md`
et `backend/capabilities/storage/database.md` (« Postgres dans un projet ») ; `pagination/` porte la
page que rend une `Pagination` (`backend/http/endpoints/global.md`, « Les listes
paginées ») ; `models/` et `values/` sont décrits ci-dessous, et `GenModel` dans
`backend/capabilities/storage/database.md`, au paragraphe « `GenModel` reste une
annotation ».

## Les modèles JSON

`JsonModel` est la classe de tout modèle : elle impose `toJson()`, et un modèle déclare
aussi un constructeur `fromJson(Map<String, Object?> json)`. Dart n'a pas de membre
statique qu'une sous-classe serait obligée d'écrire, et `T.fromJson` ne compile pas pour
un paramètre de type, d'où `Models`, le registre qui tient, par type, la fonction qui le
relit (`Models.register<User>(User.fromJson)`, `Models.read<User>(json)`). **Le projet
n'écrit aucun enregistrement** : `scribe_cli` trouve chaque classe publique et non
abstraite de `lib/` qui hérite de `JsonModel`, et le serveur généré l'importe par son URI
`package:` et l'enregistre avant `init` (et à chaque rechargement à chaud en
développement). Un modèle sans `fromJson` est signalé (`ModelWithoutFromJson`) et
`scribe build` le refuse. Seul `lib/` est lu : un modèle y est importé par la même URI que
les routes, si bien que le serveur et les routes voient un seul type `User`. Un second
enregistrement du même type remplace le premier, ce que demande un rechargement à chaud.
`Models.read` et `Models.has`, que le décodage d'un corps typé appelle avant `read`,
gardent par paramètre de type (`User` et `User?` à part) le lecteur trouvé, et `register`
vide cette table : chercher parmi les lecteurs coûte deux allocations de liste par type
enregistré, soit 1,1 à 2,5 µs par corps pour le dernier de 47 modèles, contre 20 à 27 ns
par la table (relevé du 2026-10-09, binaire AOT).
`Models.read` rend toute erreur d'un `fromJson` en `FormatException`, pour qu'une réponse
ne montre pas au client comment le serveur est écrit, sauf `NotReadableYet` : un
`fromJson` la lève pour un JSON que cette instance ne sait pas encore lire et lira plus
tard, et elle passe telle quelle. C'est le cas d'un travail scellé sous une clé qu'une
instance plus récente a ajoutée (`UnknownSealKey`, `backend/capabilities/shared.md`), que
la file rejoue au lieu de l'enterrer.
La classe s'appelle `JsonModel` plutôt que `Model` parce qu'elle ne dit que la forme
JSON d'une valeur, sans table : une table se déclare à part, dans la capacité `database` de
le dossier `*.alchemy` du projet (`scribe_cli/manifest.md`, « Les tables »).

## Les identifiants

Chaque requête reçoit un identifiant (`Identifier.next`, un UUID version 7). Le kit le
fabrique (`engine_kit::types::identifier`, op `0x1C01`) à partir de l'instant de `Clock`, que
Dart lui passe pour que les tests qui figent l'horloge figent aussi l'identifiant ; il tire
les octets aléatoires de cent identifiants d'un coup par fil, et l'appel complet depuis Dart
coûte environ 0,36 µs (relevé du 2026-12-13, `dart run`), autant que l'ancienne écriture en
Dart. `Identifier.isValid` et `timeOf` lisent par l'op `0x1C02`. `Backoff` (op `0x1C10`
et `0x1C11`) et le nombre d'un paramètre de requête (`readQueryNumber`, op `0x1C20`, la
lecture de `int.tryParse` que partagent les adresses de Valkey) passent aussi par le kit.
Les octets tirés d'avance ne sont pas un secret de plus : un identifiant est unique et difficile à
deviner, mais il circule dans les URL et les journaux, et un jeton qui doit rester secret
se tire à part.
