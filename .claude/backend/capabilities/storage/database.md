# Les tables, la capacité `database`

Ce fichier dit comment un projet scribe se sert de Postgres, comment il déclare ses
tables, ses vues et ses types composés dans son dossier `*.alchemy`, et comment une table envoie
ses changements en temps réel.

## Postgres dans un projet

`lib/src/clients/postgres/` est le client Postgres de scribe, et `lib/src/capabilities/storage/database/`
sa face publique : `DatabaseCapability`, le temps réel d'une table (`TableRealtime`,
`TableTopic`) et `tables.dart`, la surface du client que le code généré et les routes
nomment. Le runtime ne porte aucune API qui déclare une table.
`backend/clients/postgres.md` décrit le client en entier ; ce qui suit dit comment un
projet scribe s'en sert.

- **Le serveur généré l'ouvre et le migre.** `DatabaseCapability.open` avec la clé fixe
  `DATABASE_URL`, après Valkey et avant `init`, et les variables facultatives qui vont avec
  (`backend/clients/postgres.md`, « Ouvrir, migrer, fermer »). Après `init`,
  `DatabaseCapability.migrate()` crée les tables de scribe, joue les migrations du projet et
  vérifie les tables, et `DatabaseCapability.start()` lance la livraison des réactions aux
  changements des tables.
- **Les tables viennent du générateur de `scribe_cli`**, déclarées dans le dossier `*.alchemy`
  (ci-dessous) et là seulement, dont le modèle, le brouillon, les colonnes et la table
  s'écrivent dans `lib/gen/capabilities/database.dart` avec la classe `Database`. Le serveur
  généré enregistre ces modèles, ceux d'un `GenModel` et les tables avec les migrations
  (`.scribe/models.dart`, `projectTables`), un test par `DatabaseTesting` de
  `test/gen/capabilities/database.dart` ; `scribe dev`, `scribe build` et `scribe generate` écrivent ces
  fichiers (`scribe_cli/models.md`). Le modèle généré implémente `JsonModel`, si bien qu'un modèle
  de table est aussi un corps de route.
- **Les migrations du projet** sont les fichiers `.sql` de `migrations/v1/`,
  `migrations/v2/` et ainsi de suite, à la racine du projet, que le serveur généré lit au
  démarrage et enregistre sous le propriétaire `app`, avec les tables des modèles
  (`backend/clients/postgres.md`, « Les migrations »).
- **Les écritures rendent un `WriteResult<T>`** (`Written` ou `Rejected`, avec un
  `Refusal`), et une route traduit l'un dans le `Result` qu'elle rend
  (`backend/clients/postgres.md`, « Écrire »).
- **L'appelant de chaque requête** vit dans un `RequestScope` que `requestScope()`, posé
  par le serveur généré autour de tout le reste, ouvre par requête. Un middleware
  d'authentification dont l'utilisateur est un `Caller`, comme
  `bearerAuthentication<AuthenticatedCaller>`, l'y inscrit ; le filtre par propriétaire
  des tables et la sécurité au niveau ligne de Postgres le lisent sans que la route le
  passe. La capacité `auth` inscrit le sien par `bearerAuthentication` (`backend/capabilities/security/auth/global.md`, « L'appelant de chaque requête »).
- **`System`** se construit par `System.trusted(origin)` là où le projet ne sert aucun
  compte, et l'`origin` écrite avec chaque requête qui passe le filtre dit ensuite qui
  l'a fait. Une tâche, un travail de file et une réaction reçoivent le leur, et une route
  l'obtient par `caller.requireService()` ou `caller.requireRole(...)`
  (`backend/clients/postgres.md`, « Passer le filtre : `System` »).
- **Le client n'a ni suivi des travaux « une fois » ni sonde de santé.** Ce qu'`init`
  doit faire une seule fois par déploiement va dans une migration. Le journal (`Logger`)
  écrit en JSON sur la sortie standard.

## Déclarer une table

Une table, une vue ou un type composé de Postgres d'un projet se déclare dans le
le dossier `*.alchemy` du projet, par un élément `<table>` de `<capability name="database">`, ses
`<columns>` et ses autres parties (`alchemy/sdk/server/lib/src/store/project/model/capabilities/database/`),
qu'alchemy écrit, et nulle part ailleurs : une
fonction de `lib/` annotée `@database` est refusée à sa ligne (`scribe_cli/manifest.md`).
`ManifestTables.read` (`scribe_cli/manifest.md`, « Les tables ») lit ces tables droit en
`TableSpec`, chaque partie avec sa place, une phrase qui la nomme, précédée de la source (« the column title
of the table todos »), si bien qu'un refus du générateur nomme le réglage.

scribe déclare ses propres tables (les comptes, l'index des fichiers) et celles de ses tests
dans un fichier nommé `scribe.yaml` à côté de leur code généré, que `ProjectDocument.fromYaml`
lit en mêmes valeurs ; un projet qui a encore un `scribe.yaml` est lu de même, jusqu'à son
passage dans le dossier `*.alchemy` à la première écriture d'alchemy. Tout ce qui suit vaut pour une table
d'un projet comme pour une table de scribe, et les réglages s'écrivent ici dans cette forme
YAML, la forme du champ `yaml` de l'API d'alchemy ; dans le dossier `*.alchemy`, chacun est un
élément de `<table>`, que les modèles de `alchemy/sdk/server/lib/src/store/project/model/capabilities/database/`
lisent et écrivent.

```yaml
todos:
  columns:
    id: { type: uuid, primary: true, default: uuid }
    title: { type: text, check: notBlank }
    done: { type: boolean, default: false }
    createdAt: { type: timestamptz, default: now }
  indexes:
    - [done]
```

Le générateur de `scribe_cli` écrit d'un coup, dans `lib/gen/capabilities/database.dart`,
le code final : la classe du modèle (`Todo`, un champ documenté par colonne, `implements
JsonModel`), son type de clé (`TodoId`), son brouillon (`TodoDraft`), ses colonnes typées
(`TodoWhere`), ses setters (`TodoUpdate`), sa table (`todoTable`) avec son schéma et le
membre `Database.todos` qui la rend, chacun « declared by `todos` in `scribe` ». Le
fichier ne porte aucune annotation hors `@override` : à l'exécution, rien ne relit la
déclaration, puisque Dart n'a pas de réflexion en AOT ; ce dont le serveur a besoin, le
`CREATE TABLE`, la vérification au démarrage, la sécurité au niveau ligne, l'historique,
il le lit dans la valeur `TableSchema` que le générateur écrit comme une donnée (`const
TableSchema('todos', [ColumnSchema(...), ...])`). La variable `todoTable` reste publique
dans le fichier généré, parce que le code de scribe et les tests la nomment.

**Les noms.** La table se nomme d'après son nom de déclaration, en snake case
(`orderItems` donne `order_items`), sauf `tableName`, qui garde le nom d'une table qui
existe déjà ; le modèle se nomme toujours d'après ce nom, son dernier mot au singulier, en Pascal
case (`modelNameOf` dans `cli/lib/src/project/naming/inflection.dart`) : `todos` donne `Todo`,
`orderItems` donne `OrderItem`, `people` donne `Person`. Le singulier suit des règles de
l'anglais, dans cet ordre : une table de pluriels irréguliers (`people`, `children`,
`movies`, `statuses`, `knives`…), des mots invariables gardés tels quels (`news`, `series`,
`staff`, `data`…), puis `ies` qui donne `y`, `sses`, `xes`, `zzes`, `ches` et `shes` qui
perdent `es`, et un `s` final retiré sauf après `s`, `u` ou `i`. Un mot qui ne ressemble pas
à un pluriel reste tel quel. Une dépendance de pluralisation a été écartée pour une poignée
de règles testées ; un nom que les règles singularisent mal se renomme, ou rejoint la table
des irréguliers. Une colonne se nomme par son champ en camelCase, la clé de sa map sous
`columns`, stockée en snake_case, ou par `columnName`.

**Les colonnes.** Le `type` d'une colonne nomme un type de Postgres (`ColumnMethod`, dans
`scribe_cli`), et chaque famille a son type Dart par défaut :

| Famille | Types de colonne | Type Dart du champ |
| --- | --- | --- |
| uuid | `uuid` | `String`, ou le type de la clé |
| texte | `text`, `varchar` et `char` (`length`) | `String` |
| booléen | `boolean` | `bool` |
| entiers | `smallint`, `integer`, `bigint`, `smallserial`, `serial`, `bigserial` | `int` |
| flottants | `real`, `doublePrecision` | `double` |
| décimal | `numeric` (`precision`, `scale`) | `Decimal` |
| temps | `date`, `timestamptz`, `timestamp` (`precision`), `time` (`precision`, `withTimeZone`), `interval` (`fields`) | `DateTime`, `Duration` pour `time` et `interval` |
| binaire | `bytea`, `bit` et `varbit` (`length`) | `Uint8List`, `String` pour les bits |
| réseau | `inet`, `cidr`, `macaddr`, `macaddr8` | `InternetAddress`, `PgCidr`, `MacAddress` |
| documents | `json`, `jsonb` | `Map<String, Object?>` |
| texte de Postgres | `xml`, `tsvector`, `tsquery`, `line`, `lseg`, `box`, `path`, `polygon`, `circle`, `pgLsn` | `String` |
| géométrie | `point` | `PgPoint` |
| plages | `intRange`, `bigintRange`, `numericRange`, `dateRange`, `timestampRange`, `timestamptzRange` | `PgRange<int>`, `PgRange<Decimal>`, `PgRange<DateTime>` |
| types déclarés | `enumeration`, `composite` | l'énumération ou le modèle que nomme `of` |

Une colonne nomme par `of` le type de son champ quand il n'a pas le type par défaut, que
le côté Dart résout comme le résout l'analyseur (`resolveTableTypes`) : une énumération Dart rangée
dans un `text` par son nom (`{ type: text, of: OrderStatus }`), un type d'extension
(`{ type: text, of: ObjectKey, primary: true }`), un modèle dans un `jsonb`
(`{ type: jsonb, of: Receipt }`), une liste ou toute valeur JSON
(`{ type: json, of: 'List<Object?>' }`, `{ type: json, of: Object, nullable: true }`), un
type générique s'écrivant entre guillemets. Un type que le
générateur écrit lui-même, la clé d'une autre table ou le modèle d'un type composé, se
nomme par son nom généré (`{ type: uuid, of: CustomerId, primary: true }` dans une vue) :
le générateur le retrouve par son nom, puisque `lib/gen/capabilities/database.dart` peut ne pas encore
exister ou porter la version d'avant. Le générateur refuse un type que la colonne ne peut
pas tenir, un type d'extension qui n'implémente pas sa représentation, et une colonne
`enumeration` ou `composite` sans son type.

Les réglages que toute colonne prend, en plus de ceux de son type : `tags` est un
`text[]`, une `List<String>` en Dart, `default: 0` s'écrit aussi `{ value: 0 }`, et un
secret n'est jamais dans `toJson`.

```yaml
columns:
  id: { type: uuid, primary: true, default: uuid }
  note: { type: text, nullable: true }
  email: { type: text, unique: true }
  status: { type: text, index: true }
  tags: { type: text, array: true }
  attempts: { type: integer, default: 0 }
  settings: { type: jsonb, default: { sql: "'{}'::jsonb" } }
  passwordHash: { type: text, secret: true }
  phone: { type: text, nullable: true, readableBy: { role: support } }
  legacyName: { type: text, columnName: name_v1 }
```

`nullable: true` rend la colonne et le champ nullables ; le champ d'un secret est toujours
nullable, puisque `toJson` ne le porte pas, et `nullable:` dit alors seulement si la colonne
l'est : le brouillon et le setter d'un secret qui refuse null exigent une valeur, et
`Draft.of(row)` la lit dans la ligne relue, qui la porte. Les réglages propres à un type ne
vont qu'avec lui (`columnOptionsOf`), et le lecteur refuse ailleurs, en le nommant, un
réglage que le type ne prend pas : `collation`, `encrypted` et `searchable` sur `text`
(`collation` aussi sur `varchar` et `char`), `identity` et `version` sur les entiers,
`changedAt` et `deletedAt` sur les dates :

```yaml
columns:
  apiToken: { type: text, nullable: true, encrypted: true }
  code: { type: text, nullable: true, encrypted: true, searchable: true, unique: true }
  key: { type: text, primary: true, collation: C }
  version: { type: integer, version: true }
  changedAt: { type: timestamptz, changedAt: true }
  deletedAt: { type: timestamptz, nullable: true, deletedAt: true }
  codeKey: { type: text, generated: { lower: code } }
  fullName: { type: text, generated: { concat: [firstName, lastName], separator: ' ' } }
```

Une colonne d'identité, le numéro que Postgres tire pour chaque ligne, s'écrit
`invoiceNumber: { type: bigint, identity: true, unique: true }` (`Identity`, que
`{ always: false }` laisse une ligne écrire elle-même), et une somme de colonnes
`total: { type: integer, generated: { sum: [subtotal, tax] } }` (`Generated.sum`) ; `Identity` et
`Generated` sont les valeurs du schéma que le code généré porte.

**La clé.** Une table a au moins une colonne `primary: true`. Une clé seule reçoit un type
d'extension que le générateur déclare, `TodoId` ; chaque colonne d'une clé de plusieurs
colonnes reçoit le sien, nommé d'après le modèle et le champ (`ItemRegion` et `ItemNumber`
pour `items`, clé `(ItemRegion, ItemNumber)`). Une clé qui référence une autre table prend
le type de la clé qu'elle désigne, et une clé qui nomme son type (`of: ObjectKey`) le
garde. Une clé dont le type serait un `String` nu est refusée.

**Les références.** Une référence nomme l'autre table, une table du projet ou une
table de scribe (`accounts`, lue dans le `scribe.yaml` des comptes de scribe sans que le
projet en génère rien ; une table du projet nommée `accounts` l'emporte sur elle) : une
référence à une table que personne ne déclare est refusée à la place du réglage. La
colonne prend le type de la clé désignée : une colonne qui référence `customers` est un
`CustomerId`, jamais un `String` qui accepterait l'identifiant d'une autre table. Une
référence vers une colonne unique qui n'est pas la clé s'écrit en map :

```yaml
orders:
  columns:
    customerId: { type: uuid, references: customers, onDelete: cascade }
    noteBody: { type: text, references: { table: notes, column: body } }
    articleId: { type: uuid }
  foreignKeys:
    - { columns: [customerId, articleId], table: favorites, onDelete: cascade }
```

`foreignKeys` déclare une clé étrangère de plusieurs colonnes vers une clé de plusieurs
colonnes, dans l'ordre de cette clé, et l'index qui la sert (`CompositeForeignKey` dans le
schéma). Le générateur refuse une
clé étrangère vers ce qui n'est pas une table, une vue par exemple, une colonne d'une autre famille que la clé,
un compte de colonnes différent, et une cascade depuis une table à suppression douce vers
une table qui n'a pas sa propre colonne `deletedAt`.

**Les index et les règles.** Chaque entrée de `indexes`, `unique`, `exclusions` et
`rules` devient un index, une contrainte d'unicité, une exclusion ou une contrainte
`CHECK` du schéma de la table ; une exclusion s'écrit `EXCLUDE USING gist`, avec
`btree_gist` pour les colonnes de `sameAs`.

```yaml
indexes:
  - { columns: [ownerId, createdAt], descending: [createdAt] }
  - { columns: [email], unique: true, where: { isNull: deletedAt } }
unique:
  - { columns: [ownerId, slug], where: { isNotNull: slug } }
exclusions:
  - { overlap: slot, sameAs: [roomId] }
rules:
  - { before: [startsAt, endsAt] }
  - { notAfter: [opensAt, closesAt] }
  - { oneOf: [cardId, transferId] }
  - { sql: quantity > 0 OR cancelled }
```

Une colonne porte sa propre condition, son `check` : `{ atLeast: 0 }`, `{ atMost: 10 }`,
`{ between: [1, 5] }`, `{ oneOf: [a, b] }`, `{ length: [1, 200] }`,
`{ matches: '^card_[a-z0-9]+$' }`, `notBlank`, `{ sql: ... }`, que le générateur écrit en
`CHECK` dans le schéma de la table. Une condition typée est aussi vérifiée en Dart avant
l'envoi, par le brouillon et les setters (`pgCheckRange`, `pgCheckNotBlank`,
`pgCheckMatches`...).

**L'accès.** Le propriétaire est une colonne `owner: true` qui référence les comptes ; le
partage avec un groupe passe par `members:` sur la colonne du groupe ; les autres appelants
reçoivent des lignes par `readableBy` et `writableBy` :

```yaml
columns:
  ownerId: { type: uuid, owner: true, references: accounts, onDelete: cascade }
  teamId:
    type: uuid
    members: { table: teamMembers, role: role, writers: [TeamRole.editor] }
    references: teams
    onDelete: cascade
readableBy:
  - { to: anyone, where: { isTrue: published } }
  - signedIn
writableBy: { role: editor }
```

Le générateur refuse un propriétaire sans référence, deux propriétaires, un propriétaire et
un groupe ensemble, et une colonne `readableBy` sur une table sans propriétaire, groupe ni
accès.

**La durée de vie.** `audited` garde l'historique de la table, ici purgé après un an, et
`expires` supprime une ligne trente jours après sa date `deletedAt` :

```yaml
audited: { keep: 365d }
expires: { after: 30d, from: deletedAt }
```

**Les vues.** Une vue se déclare sous `tables` comme une table, avec `view` ou
`materializedView`, la requête en SQL, et les colonnes de sa requête :

```yaml
orderTotals:
  view: SELECT owner_id, count(*)::int AS orders FROM orders GROUP BY owner_id
  columns:
    ownerId: { type: uuid, of: CustomerId, primary: true }
    orders: { type: integer }
```

La vue se lit avec les mêmes colonnes typées que la table et se range au même endroit,
`Database.orderTotals` ; seule sa table refuse l'écriture (`Never` comme brouillon, aucun
setter) et une vue matérialisée reçoit `refresh(system)`. Une section à part pour les vues
est écartée : elle dupliquerait `columns` et tout le vocabulaire des colonnes pour ne
changer qu'un réglage, alors qu'un seul réglage de la table dit la différence, et le
générateur refuse sur une vue ce qu'elle ne peut pas porter : propriétaire,
groupe, référence, version, date de changement ou de suppression, index, règle, exclusion,
clé étrangère, accès, historique, expiration et temps réel.

**Les types composés et les énumérations.** Un type composé est un schéma de Postgres, et
se déclare dans la même forme : une entrée de `tables` avec `compositeType: true` déclare
le type, nommé d'après sa clé, et son modèle ; une colonne
`composite` le range, et le migre par un `CREATE TYPE address` avant la table. Le même
modèle se range aussi en JSON dans un `jsonb`. Une énumération du projet se range dans une
colonne `enumeration`, un `CREATE TYPE mood AS ENUM (...)`, ou dans un `text`, que garde un
`CHECK mood_text IN (...)` :

```yaml
address:
  compositeType: true
  columns:
    street: { type: text }
    zip: { type: varchar, length: 10, nullable: true }
people:
  columns:
    home: { type: composite, of: Address, nullable: true }
    document: { type: jsonb, of: Address }
    mood: { type: enumeration, of: Mood }
    moodText: { type: text, of: Mood }
```

Un type composé n'a pas de membre dans `Database`, puisque rien ne l'interroge, et le
générateur refuse ce qu'une table seule porte : une clé, un propriétaire, un groupe, une
référence, un index, une règle, un accès, un historique, une expiration, le temps réel,
une colonne que la base remplit ou chiffre.

**Les valeurs.** Chaque valeur s'écrit d'après ce que le réglage de
la colonne tient (`ColumnOptionKind`, `scribe_cli/manifest.md`), un booléen, un nombre, un
texte, une fonction du runtime (`now`, `uuid`) ou un grantee par son nom, ou l'une des maps
que `scribe_cli/manifest.md` liste ; un réglage que le type de la colonne ne prend pas est
refusé en nommant la colonne et le réglage, comme tout refus du générateur. Une valeur
simple, le `default` d'une colonne par exemple, devient une `SourceValue` (`StringValue`,
`NumberValue`, `BoolValue`, `EnumValue`), que le générateur vérifie contre le type de la
colonne : « defaults to now, which a text column ... » refuse `default: now` sur un texte,
et « `{ sql: ... }` says what a value cannot » renvoie vers le SQL ce qu'une valeur ne dit
pas. Le générateur refuse aussi deux tables de même nom, deux qui donnent le même modèle,
et une table nommée comme un membre que `Database` transmet (`transaction`, `history`...),
avec « rename the table ».

`scribe.dart` exporte, par `capabilities/storage/database/tables.dart`, `DatabaseCapability`,
`TableRealtime`, `TableTopic` et `Decimal`, puis la surface du client que le code généré et
les routes nomment (les tables, la chaîne de requêtes et ses colonnes typées, le schéma
avec `Generated`, `Identity`, `OnChange`, `ForeignKey` et `PolicySchema`, les migrations,
les conversions de `codec/`, sans la façade interne `Postgres` ni `DatabaseUrl`) ;
`Identifier`, `Clock`, la pagination, l'appelant, `requestScope` et `Logger` viennent des
autres familles. Les valeurs du schéma vivent dans le paquet `engine`, avec le SQL que le
kit écrit pour elles, parce que le schéma les garde à l'exécution
(`ColumnSchema.generated`, `ForeignKey.onDelete`), et `tables.dart` les réexporte.

**`GenModel` reste une annotation.** Un `GenModel` (`types/models/gen_model.dart`, exporté
par `package:fiber_scribe_backend/types.dart`) est un modèle qui ne voyage qu'en JSON, une tâche de file ou
une donnée d'événement : il ne décrit rien de la base, et sa place n'est pas parmi les
tables d'un projet. Le générateur écrit son `fromJson` et son `toJson` dans la `part` `.g.dart` de
sa bibliothèque, chaque champ lu et écrit d'après son type Dart, sans option par champ : un
`DateTime` y est un instant ISO 8601 en UTC, et un jour seul s'écrit à la main. Un champ peut avoir le type d'un modèle
généré, comme `Address`.

**Ce qui a été écarté.**

- **Des annotations sur une classe écrite à la main** (une annotation de table sur la
  classe, une annotation de colonne sur chaque champ) : chaque colonne s'y écrit trois fois,
  dans son champ, son annotation et le constructeur, et deux formes d'une même table
  coexisteraient avec la déclaration de la base.
- **Une source annotée intermédiaire** (écrire en mémoire une classe annotée que la table
  déclarée représente, puis en relire les annotations) : elle lit deux fois chaque
  déclaration et publie un vocabulaire d'annotations pour elle seule. Le générateur lit
  les tables en données (`TableSpec`, `ColumnSpec`, `cli/lib/src/description/spec/`) et écrit le code
  final directement.
- **Des tables en fonctions `@database` Dart**, lues par un lecteur de ces fonctions, pour
  scribe ou pour un projet : deux lecteurs des tables finiraient par diverger. Il n'y a qu'un lecteur des tables, `ManifestTables`, par
  choix de l'auteur.
- **Une référence qui nomme le modèle** (`Customer`) plutôt que la table : la classe
  n'existe qu'une fois le fichier généré, si bien que la déclaration dépendrait de sa
  propre sortie ; la table `customers` se nomme par son nom de déclaration.
- **`concat` qui mêle champs et textes** : un texte et un nom de champ ne se distinguent
  plus ; `separator` couvre le cas qui sert, un nom complet.

**Les tables de scribe.** L'index des fichiers stockés, `__storage_objects__`, est la
table `indexedObjects` de `capabilities/storage/bucket/index/scribe.yaml` (avec
`tableName: __storage_objects__`) ; les comptes sont dans
`capabilities/security/auth/tables/scribe.yaml` (`backend/capabilities/security/auth/tables.md`).
scribe ne peut pas lancer `scribe_cli`, qui dépend de lui : le fichier généré,
`capabilities/storage/bucket/index/gen/database.dart` (`IndexedObject`,
`IndexedObjectDraft`, `indexedObjectTable`), est commité, et `model_golden_test.dart` de
`scribe_cli` copie ce `scribe.yaml` dans un projet temporaire, le régénère et le compare
octet pour octet (`scribe_cli/models.md`). `StoredObject`, ce que le stockage rend, est
écrit à la main : la ligne de l'index plus son adresse publique, qui n'est pas une
colonne. Les autres tables de scribe (l'historique, la boîte d'envoi des réactions, les
migrations, la liste de suppression du courriel) sont écrites en SQL par le kit
(`ownTablesOf`, `backend/clients/postgres.md`, « Les migrations ») et n'ont pas de
modèle.

`test/src/clients/postgres/` lit les tables que déclare
`test/src/clients/postgres/models/scribe.yaml`, qui couvrent chaque famille de colonnes, les
clés d'une et de plusieurs colonnes, les références, le propriétaire, le partage, les accès,
la version, la suppression douce, l'historique, l'expiration, le chiffrement, la recherche,
les tableaux, les vues, les types composés et les énumérations ; `everything.dart` n'y garde
que `enum Mood` et le `GenModel` `Receipt`, et `shop.dart` que `enum TeamRole`, les types que
nomment les `of`. Le code généré, `models/gen/capabilities/database.dart` et
`models/everything.g.dart`, est écrit par le générateur de `scribe_cli` et commité. On le
régénère en copiant ce `scribe.yaml` à la racine d'un projet temporaire qui dépend de
`scribe`, avec `everything.dart` et `shop.dart` dans son `lib/`, en y lançant `ModelCodegen`,
puis en recopiant `lib/gen/capabilities/database.dart` dans `models/gen/capabilities/`, ses
imports `package:` du projet rendus relatifs, et `lib/everything.g.dart` à côté de sa
bibliothèque ; `model_golden_test.dart` de `scribe_cli` fait exactement cela et compare.

## Le temps réel d'une table

```yaml
todos:
  columns: { ... }
  realtime: {}
comments:
  columns: { ... }
  realtime: { key: todoId }
```

```dart
// dans une Subscription
List<Topic> send(SendContext context) => [Database.comments.topic(todo.id)];
```

`realtime` envoie chaque ligne
créée, modifiée ou supprimée aux clients qui suivent ses sujets, sans qu'une route publie
quoi que ce soit. Sans `key`, une table a deux familles de sujets : le sien, `todos`, qui
reçoit chaque changement, et celui de chaque ligne, `todos:<id>` ; avec `key`, seul
`comments:<valeur de la colonne>`, ici `comments:<todoId>`, existe. Le nom est celui de
la table, son nom de déclaration en kebab case, comme une famille de
la capacité `realtime`. Le générateur écrit
pour la table une `TableRealtime` (`todoRealtime`,
`capabilities/storage/database/realtime/table_realtime.dart`), la passe au `TableClient`
comme son observateur (`watcher:`) et donne à la table `topic` et `events`, typés par le
champ : `topic([TodoId? id])` sans clé, `topic(TodoId todoId)` avec, pour qu'une
`Subscription` ne rende pas un sujet sur lequel rien ne part.

**D'où part l'événement.** De la boîte d'envoi des réactions (`backend/clients/postgres.md`,
« Les réactions aux changements d'une table ») : le trigger capture le changement dans la
transaction de l'écriture, et la livraison le passe à l'observateur une fois la
transaction validée, sur n'importe quelle instance. Un webhook, un cron ou `unscopedSql`
sont annoncés comme une route, et une écriture annulée ne l'est jamais. Publier depuis la
route, après l'écriture, est écarté : c'est ce qu'oubliait chaque écriture faite ailleurs,
et ce qui annonçait une transaction qui échouait ensuite. L'observateur ne prend pas la
place des réactions du projet : `onCreated`, `onUpdated` et `onDeleted` restent libres sur
la même table, et la capture enregistre les trois sortes dès qu'une table est en temps
réel. Le changement part dès la validation de son écriture : l'instance qui écrit réveille
sa livraison au `COMMIT` (`Reactions.written`), sans `NOTIFY`, écarté pour le verrou
global qu'il prend à chaque validation. Seule une écriture faite hors du serveur attend le
tour suivant, une demi-seconde au plus (`Reactions.interval`).

**Ce que coûte une écriture.** Une sorte qu'aucune réaction du projet n'attend n'est
capturée que pendant qu'une instance suit la table. La capture lit d'abord la séquence
`__follow_<table>__`, qui tient en secondes depuis 1970 le moment jusqu'où la table est
suivie, et ne copie rien quand il est passé : une table que personne ne suit ne coûte
rien de plus à ses écritures qu'une lecture de séquence. Quand quelqu'un la suit, le
changement coûte une ligne de `__trigger_outbox__`, supprimée par l'instruction même qui la
prend (`backend/clients/postgres.md`, « La livraison »), une écriture et un aller-retour.
Une sorte qu'une réaction attend reste capturée toujours, et `__trigger_declared__` garde
dans `reacted_at` le moment où une version l'a déclarée pour la dernière fois avec une
réaction, pour que deux versions qui partagent la base pendant un déploiement écrivent le
même trigger ; une ligne sans cette date compte comme une réaction, et garde sa
capture entière jusqu'à ce qu'aucune version ne la déclare plus pendant un jour.

Une séquence plutôt qu'une ligne de table : une séquence se lit hors du snapshot de la
transaction, si bien qu'une écriture voit le suivi dès qu'il est prolongé, quel que soit
son niveau d'isolation, quand une transaction `REPEATABLE READ` ou `SERIALIZABLE` lirait
une ligne de table telle qu'à son début et perdrait son changement (relevé du 2026-10-17
sur le VPS : sous `REPEATABLE READ`, la séquence montre la valeur posée par une autre
session après le début de la transaction, la ligne d'une table non). L'installation crée la
séquence d'une table dont une sorte n'est capturée que suivie, à 0, et la supprime quand
plus aucune capture ne la lit ; celle d'une table qu'une autre version capture seule
reste, puisque sa fonction peut la lire.

**Quand la table est suivie.** `TableRealtime` inscrit `follow` comme ce qu'attend un
socket qui suit un de ses sujets (`RealtimeBus.prepareWith`), et `Subscription` l'attend
avant la trame `open` (`RealtimeBus.prepare`). `Reactions.follow` (`table_follows.dart`)
porte la séquence deux minutes après l'horloge de Postgres et la prolonge toutes les
trente secondes tant qu'un socket de l'instance suit la table ; deux minutes après le
départ du dernier, la capture s'arrête. Une table qui n'était pas suivie peut avoir des
écritures en vol dont la capture a lu la séquence avant sa prolongation : le premier suivi
attend donc la fin de chaque transaction qui avait un identifiant à ce moment
(`pg_snapshot_xmin(pg_current_snapshot())` jusqu'au `xmax` relevé après la prolongation),
comme Postgres les attend avant de créer un slot de réplication logique, pour que le
client qui relit l'état après `open` voie leurs écritures. Au-delà de cinq secondes, le
socket s'ouvre quand même avec l'avertissement `table followed before every write in
flight ended`. Un socket suivant d'une table déjà suivie n'attend rien. Une base
injoignable refuse l'ouverture en 503 ; une instance qui ne peut plus prolonger avant la
fin du bail, une prolongation sans réponse après trente secondes comptant comme un échec,
ferme en 4503 les sockets de la table (`RealtimeBus.endFollowersOf`), qui se
reconnectent, suivent à nouveau et relisent l'état. Une table demandée depuis moins de
trente secondes reste tenue même sans flux, puisque le socket ne s'abonne au bus qu'un
instant après la fin du suivi. `Database.todos.events()` rend son
flux une fois la table suivie, pour qu'un test écrive ensuite. Mettre `realtime` sur
une table n'a donc de coût qu'à l'usage, comme le flux de Supabase qui ne lit le WAL que
tant qu'un client écoute.

Relevé du 2026-10-17 sur le VPS, 300 insertions dans une table en temps réel sans réaction,
chacune attendue jusqu'à son annonce : du `COMMIT` à l'observateur, 2,3 ms en médiane et
3,3 ms au 95e centile, une insertion et une suppression dans `__trigger_outbox__` par
changement, et aucune écriture quand personne ne suit la table.

**L'événement.** Un JSON par changement, encodé une fois pour tous ses sujets :

```json
{"change": 812, "kind": "updated", "primaryKey": {"id": "..."}, "row": {...}}
```

`change` est le numéro du changement dans la boîte d'envoi, croissant ; `kind` vaut
`created`, `updated`, `deleted` ou `left` ; `primaryKey` porte les colonnes de la clé ;
`row` est la ligne telle que `toJson` l'écrit, sans les secrets, et, pour une suppression
d'une table que tout le monde lit, la ligne telle qu'elle était. Un événement qui
dépasserait 64 Kio avec sa ligne part sans `row`, et le client relit la ligne par une
route. La livraison peut rendre un changement
deux fois et dans le désordre (deux instances, un lot de cinquante lancé d'un coup, une
réservation expirée, un événement essayé à nouveau après un refus de Valkey) : le socket
du SDK généré garde pour chaque ligne d'un sujet le `change` le plus haut reçu et laisse
tomber un événement égal ou plus bas (`scribe_cli/sdk.md`), et un client écrit à la main
fait de même. Une modification qui fait passer la colonne de `key` d'une
valeur à une autre part sur les deux sujets, pour que les abonnés de l'ancienne valeur
voient la ligne partir. Une valeur nulle ne part sur aucun sujet de clé ; une valeur
qu'un sujet ne peut pas porter (un texte avec une espace) est écrite dans le journal
(`change not announced on its key`) et sautée.

**Un événement que Valkey ne prend pas** est essayé à nouveau après 50, 200 puis 800 ms
(`TableRealtime.retryWaits`), un peu plus d'une seconde en tout, ce qui couvre un
basculement ou une connexion saturée ; un événement en retard d'une seconde reste rangé à
sa place par son numéro de changement. Après le quatrième refus, il est écrit dans le
journal en erreur (`change not announced`, avec `attempts`), compté dans
`scribe_realtime_events_lost_total` et perdu, sans faire échouer le changement. Le rendre
à la boîte d'envoi est écarté : rejoué dix secondes plus tard, il atteindrait un client
qui a relu la ligne par une route entre-temps, sans numéro de changement pour dire
laquelle est la plus récente, et une réaction du projet sur la même table tournerait une
fois de plus pour rien. Quand l'abonnement d'une instance casse, ses sockets ferment en
4503 et leurs clients relisent l'état (`backend/capabilities/realtime.md`), ce qui couvre
la coupure. `scribe_realtime_event_delay_seconds` mesure le délai du début de la
transaction à l'événement (`backend/process/metrics.md`). Supabase Realtime, dans sa
diffusion depuis la base, journalise un événement qu'il ne peut pas diffuser et passe au
suivant, sans nouvel essai (`replication_connection.ex`, relu le 2026-10-17).

**Qui reçoit quoi.** Une table dont les lignes ou les colonnes ne sont pas lues par tous,
un propriétaire, un groupe, un accès ou une colonne `readableBy`, est lue par appelant
(`perCaller: true`, que le générateur écrit seul). Son événement ne porte dans Valkey que
le numéro, la sorte et la clé, jamais la ligne ; chaque instance qui a des sockets sur le
sujet relit la ligne au moment de l'événement, sous les droits de chaque appelant qui la
suit, par la requête typée de la table (`read: (filter) => todoTable.where(filter).one()`)
dans une `RequestScope` de cet appelant : filtre par propriétaire, groupes et sécurité au
niveau ligne de Postgres, comme sa propre requête. L'appelant reçoit la ligne telle qu'il
la lit, ses colonnes `readableBy` remplies seulement s'il en est ; une modification d'une
ligne qu'il ne lit plus, passée à un autre propriétaire ou à une autre valeur de `key`,
lui arrive en `left` avec la clé seule ; une création qu'il ne lit pas ne lui arrive pas ;
une suppression arrive avec la clé seule, la ligne n'étant plus là pour être relue. Le
droit de suivre le sujet reste celui que la `Subscription` vérifie. Les appelants sont
regroupés par compte et rôle, ce que lisent le filtre, les groupes et les accès
(`CallerReads.keyOf`) : les sockets d'un même compte partagent une lecture par événement,
et les lectures d'un événement passent ensemble dans une seule transaction, un `BEGIN` et
un `COMMIT` pour toutes, chaque requête posant d'abord les réglages de son appelant. Un
événement de cent appelants distincts coûte donc cent lectures par clé primaire sur
l'instance qui les sert, comme Supabase, qui vérifie chaque changement pour chaque abonné
(`realtime.apply_rls`). Ces lectures passent l'une après l'autre sur la connexion de leur
transaction : une lecture lente retarde les autres sockets du même événement, prix d'une
seule transaction plutôt qu'une par appelant, qui prendrait autant de connexions au pool. La session montre les événements de ces familles dans leur ordre,
chacun une fois sa ligne lue (`RealtimeBus.viewWith`) ; au-delà de 1000 événements en
attente (`Subscription.maxPendingEvents`) elle ferme en 4408, et une lecture qui échoue la
ferme en 4503, pour que le client relise l'état. Un événement d'une telle famille qui n'a
pas la forme d'un changement, ce que seul qui peut publier dans Valkey enverrait, est
journalisé et laissé. Une table que tout le monde lit garde la ligne dans l'événement et
ne relit rien.

**Un sujet filtré.** `topic` rend un `TableTopic<TodoWhere>` (`realtime/table_topic.dart`),
qu'une `Subscription` restreint par une condition écrite comme une requête de la table :

```dart
List<Topic> send(SendContext context) => [
  Database.todos.topic().where((o) => o.done.eq(false).priority.gte(2)),
];
```

Le bus transporte toujours le sujet `todos` ou `todos:<clé>`, sans canal par condition :
la condition s'applique dans la vue de la famille, sur l'instance de chaque abonné. La
ligne y est relue avec la condition et la clé primaire (`read((o) =>
filter(o)...)`), sous les droits de l'appelant pour une table lue par appelant : une ligne
gardée arrive avec sa sorte, une modification d'une ligne que la condition ne garde plus
arrive en `left`, une création qu'elle ne garde pas n'arrive pas, une suppression arrive
toujours, la ligne n'étant plus là pour être jugée. Pour une table que tout le monde lit,
l'événement de Valkey porte aussi la ligne d'avant (`before`), que la vue retire avant
d'envoyer : quand les colonnes que la condition lit (`columnsRead`) n'ont pas changé, une
ligne qu'elle ne garde pas maintenant ne la tenait pas avant non plus, et rien ne part ;
quand elles ont changé, ou pour une table lue par appelant dont l'événement ne porte pas
de ligne, `left` part, et un client qui ne connaît pas la ligne l'ignore. La vue d'un
événement est partagée par les sockets d'une même clé d'appelant et d'une même condition,
comparée par son texte SQL et ses valeurs, si bien que mille sockets d'une même condition
sur une table publique coûtent une lecture par événement. Une condition qui ne tient
aucune clause (`where((o) => o)`) lève une `ArgumentError`. Supabase filtre par
`eq`, `neq`, `lt`, `lte`, `gt`, `gte` et `in` écrits par le client ; ici la route choisit
la condition, avec tous les champs d'une requête typée, et le client ne peut pas en
inventer une.

**Le rejeu.** `realtime: { key: ownerId, replay: 72h }` garde les
événements de la table pour qu'un client qui se reconnecte reçoive ce qu'il a manqué au
lieu de relire l'état (`backend/capabilities/realtime.md`, « Le rejeu »). L'événement
gardé est celui du bus, sans ligne pour une table lue par appelant : il repasse par la
vue de la famille au moment du rejeu, donc sous les droits et la condition du socket qui
le reçoit, la ligne relue telle qu'elle est maintenant. Un changement fait pendant que
personne ne suivait la table n'a pas été capturé : le premier suivi après un tel moment
(`Reactions.follow` rend faux quand la séquence `__follow_<table>__` était passée, lue
avant d'être prolongée dans une étape `MATERIALIZED`) marque un trou dans les événements
gardés (`RealtimeBus.markGap`), et un rejeu qui le traverse répond `gap`, pour que le
client relise l'état.

Le sujet entier d'une table enverrait chaque ligne à quiconque le suit, sans qu'aucune
relecture puisse refuser les lignes d'une clé que l'appelant ne lit pas. Le générateur refuse donc `realtime` sans `key` sur une table qui
a un propriétaire, un groupe ou un accès (`readableBy`, `writableBy`), et il n'existe
aucune option pour l'y forcer. La `Subscription` qui rend le sujet d'une clé vérifie que
son appelant peut lire les lignes de cette clé, le plus souvent `key: ownerId` et le
compte de l'appelant. Le générateur refuse aussi une clé qui n'est pas un champ, une clé
secrète, chiffrée ou `readableBy`, parce que sa valeur nomme un canal Valkey et une ligne
de journal en clair, une clé qui n'est ni un texte ni un entier, une table sans `key`
dont la clé a plusieurs colonnes, une table de plus de 51 caractères ou de scribe
(`__...__`), que la capture refuse, et un nom de table de plus de 64 caractères en
kebab case.

**Face à Supabase Realtime** (`supabase/realtime`, relu au commit `5bce1ee2` le
2026-10-17). La relecture par appelant, le sujet filtré, le rejeu et la présence
(`backend/capabilities/realtime.md`, « La présence ») couvrent ce que Supabase vérifie à
chaque changement (`realtime.apply_rls`), ses filtres, son rejeu et sa présence. Restent
différents, par choix : la lecture du WAL par réplication logique, écartée pour la
portabilité (`backend/clients/postgres.md`, « Ce qui est écarté ») ; le filtre écrit par
la route et non par le client ; le rejeu fait seul à la reconnexion plutôt qu'à la
demande.

`test/src/capabilities/storage/database/realtime/` porte `table_realtime_test.dart`, les
sujets, les trois sortes de changements, le sujet filtré, la ligne trop grande, la clé
déplacée, Valkey qui refuse, puis, contre une vraie base, l'annonce de chaque écriture validée
et d'aucune écriture annulée et le premier suivi, et `table_realtime_rights_test.dart`, la
relecture par appelant sur une table à propriétaire. `reactions_test.dart` vérifie la
séquence de suivi, `realtime_test.dart` l'ordre des événements d'une famille à vue et les
fermetures, et `model_codegen_test.dart` de `scribe_cli` le code écrit et ses refus.
