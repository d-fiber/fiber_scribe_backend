# Le client Postgres

`lib/src/clients/postgres/` porte tout ce qui parle à Postgres : la
connexion et ses pools, le schéma d'une table tel que le serveur le garde à l'exécution,
les tables lues et écrites comme des modèles, la chaîne de requêtes qui filtre par
propriétaire d'elle-même, les transactions, les migrations et la vérification du schéma,
le chiffrement des colonnes, l'historique, la rétention et les réactions aux changements
d'une table. `lib/src/capabilities/storage/database/` en est la face qu'un
projet nomme : `DatabaseCapability`, la façade que le serveur généré ouvre, migre et
ferme, le temps réel d'une table (`realtime/`), et `tables.dart`, que
`package:fiber_scribe_backend/fiber_scribe_backend.dart` exporte. Un seul pilote, celui d'`engine-services` en Rust
(`tokio-postgres` 0.7.18), que `PostgresPoolHandle` de `package:engine/services.dart`
joint (`.claude/scribe/core/services.md`,
« Postgres »), parce que Postgres est le même dans un conteneur, sur Cloud SQL et sur
RDS : seule l'adresse change. scribe y garde l'ordre des instructions d'une transaction,
ses points de sauvegarde et sa portée, sur la connexion que le pool lui prête.

Un projet déclare ses tables dans son dossier `*.alchemy` (`backend/capabilities/storage/database.md`,
« Déclarer une table »), et le générateur de `scribe_cli` en écrit le modèle, son brouillon,
ses colonnes typées, ses setters et sa table, avec son schéma en valeur `TableSchema` ; les
tables de scribe lui-même (`accounts`, l'index des fichiers) sont déclarées dans des fichiers
`scribe.yaml` à côté de leur code généré, lus en mêmes valeurs par le même lecteur
(`scribe_cli/manifest.md`, « Les tables », et `scribe_cli/models.md`). Le runtime ne porte
aucune API qui déclare une table. Ce fichier décrit ce que le client fait de ces tables une
fois le serveur lancé.

## Le rangement

```
capabilities/storage/database/
  database_capability.dart  DatabaseCapability, qui transmet à Postgres
  realtime/                 TableRealtime, TableTopic : le temps réel d'une table
  tables.dart               la bibliothèque que scribe.dart exporte
clients/postgres/
  database/database.dart    Postgres, la façade interne
  connection/               l'adresse, les pools, la transaction de la zone
                            (ZoneTransaction), les réglages locaux
  table/                    TableClient, et session/ (les écritures), field/ (les
                            colonnes typées), condition/, query/, write/ (WriteResult)
  evolution/                migrations/, verification/, schema_difference.dart
  protection/               owner/ (OwnerScope, RowScope), encryption/ (ColumnKeys,
                            SearchKey), audit/
  reaction/                 les réactions aux changements et leur livraison
  retention/                purgeExpiredRows
  codec/                    les conversions de chaque type et les limites vérifiées
                            avant l'envoi
  errors/                   les erreurs, WriteFailure, SqlState
  sql/                      SqlStatement, SqlIdentifier, et raw/ (Row, Column), le
                            résultat d'une instruction brute
```

Le schéma d'une table et ses valeurs (`Generated`, `Identity`, `OnChange`...) vivent dans le
paquet `engine`, puisque le serveur les garde à l'exécution (« Le SQL »).

## Ouvrir, migrer, fermer

Le serveur généré (`ScribeServer._open`, `server/scribe_server.dart`) ouvre la base
après Valkey, le limiteur et le cache, par `DatabaseCapability.open` sur la variable
`DATABASE_URL`, qu'il exige : une variable absente lève une `ConfigurationError` qui la
nomme, une base qui ne répond pas une `StateError` qui nomme ses hôtes, et le serveur ne
démarre pas. Il lui passe aussi, quand elles sont posées et non vides, `DATABASE_CA_CERT`
(`certificateAuthority`), `DATABASE_ENCRYPTION_KEYS` (`encryptionKeys`),
`DATABASE_SEARCH_KEY` (`searchKey`), `DATABASE_READ_URL` (`readUrl`) et
`DATABASE_DIRECT_URL` (`directUrl`), toutes facultatives. Il enregistre ensuite les modèles,
ouvre le courriel, les SMS, le stockage et `auth`, enregistre les tables des capacités et
les migrations du projet (`ServerMigrations`), appelle `init`, ouvre les files et les
tâches, puis appelle `DatabaseCapability.migrate()` et `DatabaseCapability.start()`, qui
lance la livraison des réactions. `closeServices` (`server/shutdown.dart`) la ferme par
`DatabaseCapability.close()`, après les tâches, les files, le courriel, les SMS, le stockage
et `auth`, et avant Valkey.

Chacune de ces variables est vérifiée avant qu'aucun pool ne s'ouvre, et une valeur
inutilisable arrête le démarrage par une `ConfigurationError` qui nomme la variable sans
jamais citer sa valeur : un PEM qui n'est pas un certificat ou posé sans
`sslmode=verify-full`, une clé qui n'est pas de 32 octets en base64, une adresse qui n'est
pas `postgres://`, une adresse directe qui nomme elle aussi un pooler. Sans clé, une table
qui a une colonne `encrypted` ou `searchable` arrête le démarrage à la vérification ; sans
réplique, `fromReplica()` lit la base ; `pooler=transaction` sans `DATABASE_DIRECT_URL`
lève une `ConfigurationError`.

`sharedBy` est le nombre d'isolates du processus : chacun ouvre son pool, et le `pool` de
chaque adresse est divisé entre eux, arrondi au-dessus et au moins deux chacun (10 sur 8
isolates donnent 2 par isolate), pour que le processus tienne environ `pool` connexions
quel que soit son nombre d'isolates (`backend/http/server.md`, « Plusieurs isolates en production »).

`Postgres.open` lit d'abord chaque adresse et les clés, puis ouvre chaque pool et
vérifie qu'il répond (`SELECT 1`) avant d'en garder aucun. Quand l'un ne répond pas, ceux
déjà ouverts sont fermés et la base reste telle qu'elle était. Une fois que tous
répondent, il ferme les pools d'un `open` précédent, comme `close`, puis pose les
nouveaux. Avant `open` et après `close`, chaque membre lève une `BindingError` qui dit
d'appeler `DatabaseCapability.open`.

scribe n'a ni sonde de santé de la base ni suivi des travaux « une fois » en base : rien
n'interroge la base en dehors des requêtes, des migrations et de la livraison des
réactions.

## La connexion

`DATABASE_URL` est une adresse `postgres://` ou `postgresql://`, qui doit porter au moins
un hôte et un nom de base. `DatabaseUrl.parse` (`connection/database_url.dart`) la fait
lire par le kit (`readDatabaseAddress`, `scribe/core/kit.md`, « Les adresses des
services »), pour qu'un langage à venir accepte et refuse les mêmes adresses, puis
construit les réglages du pool ; ses erreurs nomment la variable sans jamais citer
l'adresse, qui porte un mot de passe :

| Paramètre | Défaut | Bornes | Effet |
| --- | --- | --- | --- |
| `sslmode` | `verify-full` | `disable`, `require`, `verify-full` | TLS et vérification du certificat |
| `pool` | `10` | 2 à 100 | connexions du processus, divisées entre ses isolates |
| `query_timeout_ms` | `30000` | 100 à 600 000 | durée maximale d'une requête, côté Dart et `statement_timeout` côté Postgres |
| `lock_timeout_ms` | `10000` | 100 à 600 000 | attente maximale d'un verrou, `lock_timeout` |
| `idle_transaction_timeout_ms` | `60000` | 1000 à 3 600 000 | attente maximale d'une transaction entre deux instructions, `idle_in_transaction_session_timeout` |
| `connect_timeout_ms` | `10000` | 100 à 120 000 | durée maximale d'ouverture d'une connexion |
| `slow_query_ms` | `500` | 1 à 600 000 | au-delà, une instruction écrit une ligne `slow query` |
| `pooler` | `none` | `none`, `transaction` | `transaction` derrière PgBouncer ou un autre pooler en mode transaction |
| `schema` | aucun | un identifiant en minuscules | le schéma où travaille chaque connexion |
| `host` | aucun | des hôtes séparés par des virgules | les hôtes, à la place de ceux qui précèdent le nom de base ; le dossier d'un socket Unix |
| `port` | `5432` | 1 à 65535 | le port d'un hôte qui n'en écrit pas, et de chaque socket Unix |
| `target_session_attrs` | `any` | `any`, `read-write`, `read-only`, `primary`, `standby`, `prefer-standby` | la sorte de session qu'une connexion neuve exige |

Chaque connexion s'ouvre avec le fuseau `UTC` et le nom d'application `backend`
(`backend-replica` sur la réplique, `backend-direct` sur l'adresse directe), que
`pg_stat_activity` montre. Les trois limites sont posées dans Postgres à l'ouverture de
chaque connexion : une requête que Dart cesse d'attendre s'arrête aussi dans la base, au
lieu de garder une connexion, un verrou ou un instantané jusqu'à sa fin, et une
transaction oubliée ouverte est coupée au bout d'une minute, avec ses verrous.

**Une adresse peut nommer plusieurs hôtes**, comme libpq les lit :
`postgres://app:secret@db1:5432,db2:5432,[2001:db8::1]:5432/main?target_session_attrs=read-write`.
Ils partagent l'utilisateur, le mot de passe, la base et chaque paramètre ; un hôte sans
port prend 5432, une adresse IPv6 s'écrit entre crochets, et un hôte vide, un caractère
qu'aucun nom d'hôte ne porte ou un port hors de 1 à 65535 lèvent une
`ConfigurationError`. `DATABASE_READ_URL` et `DATABASE_DIRECT_URL` les lisent de la même
façon. Un pool qui répartirait ses connexions sur ses hôtes à tour de rôle enverrait,
derrière un primaire et sa réplique, une écriture sur deux à un serveur qui les refuse.
Le pool d'`engine-services` (`clients/postgres/pool.rs`), qu'ouvre `DatabasePool`, envoie
donc chaque connexion neuve à un seul hôte, le courant, et passe au suivant dans l'ordre de
l'adresse quand une connexion n'y ouvre pas, ou y ouvre une session d'une autre sorte que
celle de `target_session_attrs` (`TargetSession`, `connection/target_session.dart`) :
`read-write` exige `transaction_read_only` à `off`, `read-only` à `on`, `primary` un
serveur hors de récupération (`pg_is_in_recovery()`), `standby` un serveur en
récupération, et `prefer-standby` essaie chaque hôte pour une réplique avant d'en prendre
un quelconque. La vérification coûte une requête à l'ouverture d'une connexion, et rien
avec `any`, le défaut. Une connexion n'est essayée sur un autre hôte que tant que rien n'y
a tourné : une erreur une fois l'instruction envoyée revient à l'appelant, puisque
l'instruction a pu prendre effet, et l'attente d'une connexion libre dans un pool plein
n'est pas un échec d'hôte. Quand aucun hôte n'ouvre, l'erreur du dernier remonte.
L'hôte courant le reste jusqu'à ce qu'il échoue, là où libpq repart du premier à chaque
connexion : un hôte éteint coûterait sinon à chaque connexion neuve un délai d'ouverture
entier. Une connexion sert douze heures, quatre heures d'usage et cent mille instructions au
plus. Sur un pool dont les sessions acceptent les écritures, une écriture refusée par
`25006` dit que le serveur est devenu réplica : cette connexion et celles qui attendent vers
le même hôte se ferment, et l'hôte suivant devient courant, si bien qu'un pool suit une
bascule qui garde l'ancien primaire en marche, même derrière un seul nom
(`.claude/scribe/core/services.md`, « Postgres »).

**Un hôte qui commence par une barre oblique est le dossier d'un socket Unix**, comme
libpq le lit : `postgres://app:secret@/main?host=/cloudsql/projet:region:instance`, ou
encodé avant le nom de base (`%2Fvar%2Frun%2Fpostgresql`). La connexion ouvre le socket
`.s.PGSQL.<port>` de ce dossier, dont l'adresse lue garde le chemin et dont le pool ne
passe que le dossier à `tokio-postgres` ; le dossier peut porter des deux-points, comme le nom
d'une instance Cloud SQL, donc son port ne vient que du paramètre `port`. C'est ce que
le connecteur de Cloud SQL ouvre sur Cloud Run, et il chiffre lui-même le trafic vers la
base : une adresse de sockets n'a pas de TLS, un `sslmode` autre que `disable` et
`DATABASE_CA_CERT` y lèvent une `ConfigurationError`, et une adresse qui mêle sockets et
hôtes du réseau aussi, puisque le mode TLS vaut pour toute l'adresse. Des hôtes écrits à
la fois avant le nom de base et dans `host=` sont refusés. Le test
`connection/unix_socket_test.dart` passe par un relais local vers la base de test : il
prouve le chemin du pilote jusqu'au socket, pas le connecteur de Cloud SQL lui-même.

**TLS avec vérification du certificat est le défaut.** Une base gérée se joint par un
réseau, et un certificat non vérifié laisse lire et réécrire le trafic à qui se place
entre les deux. `sslmode=disable` s'écrit explicitement, pour une base sur le même réseau
privé ou en développement. `sslmode=require` chiffre sans vérifier, comme le fait libpq :
il arrête un écouteur passif, pas un pair qui répond à la place de la base, et ne
convient qu'à un réseau que le projet tient pour sûr.

**Une base gérée signe souvent son certificat avec une autorité à elle**, absente du
système : c'est le cas de Cloud SQL et de RDS. `DatabaseUrl.parse(certificateAuthority:)`,
que `DatabaseCapability.open` reçoit et que son commentaire associe à
`DATABASE_CA_CERT`, porte son PEM, et devient la seule autorité de confiance pour la
base ; le certificat reste vérifié en entier, nom compris. Une autorité avec un autre
`sslmode` que `verify-full`, ou un texte qui n'est pas un certificat PEM, lève une
`ConfigurationError` qui nomme `DATABASE_CA_CERT`. Une variable plutôt qu'un fichier :
l'image d'un projet est un exécutable sans fichier à côté, et ECS ne donne ses secrets
qu'en variables. `rustls` vérifie le certificat contre elle seule, sous Linux comme sous
macOS. Le serveur généré la lit dans `DATABASE_CA_CERT` (« Ouvrir, migrer, fermer »). Le test
`connection/tls_test.dart`, réservé à Linux, tire ses autorités et son certificat avec
`openssl` et passe par un relais local qui termine le TLS devant la base de test :
`verify-full` accepte le certificat signé par l'autorité pour `localhost` et refuse, par une
`PostgresUnavailable` qui nomme le certificat, le même joint par `127.0.0.1` comme un
certificat d'une autre autorité ; `require` accepte sans vérifier. Ce qui n'est pas prouvé :
le certificat d'un hébergeur réel (Cloud SQL, RDS) et sa chaîne intermédiaire, et la poignée
de main de Postgres lui-même, que le relais remplace.

**Derrière un pooler en mode transaction** (PgBouncer, le pooler géré de Cloud SQL),
chaque transaction reçoit une connexion du serveur, et rien de ce qu'une session pose ne
lui survit : ni les `SET` posés à l'ouverture, ni un verrou consultatif. Avec
`pooler=transaction`, aucune connexion ne pose ses réglages à l'ouverture ; chaque
instruction tourne dans une transaction qui repose les siens par `set_config(..., true)`
(les trois limites, `search_path`, la portée), et les migrations et la vérification du
schéma, qui tiennent une session, passent par l'adresse directe de Postgres
(`directUrl`), exigée dans ce mode et refusée si elle nomme elle aussi un pooler. Le
pilote envoie l'analyse, la liaison et l'exécution d'un seul tenant, sous l'instruction
sans nom, ce qu'un pooler en mode transaction accepte.

**Une lecture lourde peut aller sur une réplique**, `fromReplica()` sur une requête, quand
`open` a reçu `readUrl` : un rapport, un export, un compte affiché sur un tableau de bord.
Hors transaction seulement, et jamais par défaut : une réplique a le retard de la copie,
et une lecture qui doit voir une écriture qu'on vient de faire ne le dit pas. Sans
réplique ouverte, `fromReplica()` lit la base.

Chaque instruction est mesurée par `Postgres.measured` : la requête HTTP qu'elle sert
compte `db_queries` et `db_ms`, que sa ligne d'accès porte, et une instruction plus
lente que `slow_query_ms` écrit un avertissement `slow query` avec la table, le verbe, la
durée et le SQL, coupé à 512 caractères, dont les valeurs sont des paramètres et jamais
dans le texte.

## Le SQL

`SqlStatement` (`sql/sql_statement.dart`) écrit le texte d'une instruction avec des
marqueurs `$1`, `$2` natifs, que le pilote envoie tels quels, sans repasser le texte pour
y chercher des marqueurs. Les valeurs ne sont jamais dans le texte ; les noms (tables,
colonnes, schéma) n'y entrent que par `SqlIdentifier` (`sql/sql_identifier.dart`), qui
refuse tout ce qui n'est pas un identifiant en minuscules plutôt que de l'échapper.
`SqlIdentifier.bounded` ramène un nom que le schéma fabrique aux 63 octets que Postgres
garde : au-delà, il garde les 54 premiers caractères, un souligné et huit chiffres
hexadécimaux d'une empreinte du nom entier, la même à chaque exécution et dans chaque
langage, puisque le kit la calcule, là où Postgres couperait lui-même le nom et
confondrait deux noms qui ne diffèrent qu'après.

Le schéma d'une table (`TableSchema`, `ColumnSchema`, `ForeignKey`, `IndexSchema`,
`MembershipSchema`, `PolicySchema`, `SoftCascade`, `EnumSchema`, `CompositeSchema`,
`ViewSchema`, `Generated`, `Identity`, `OnChange`) vit dans le paquet `engine`
(`scribe/core/bindings/dart/lib/src/kit/clients/postgres/schema/`), que `tables.dart`
réexporte, et tout le SQL qu'il implique, `CREATE TABLE`, index, historique, cascades
douces et sécurité au niveau ligne, est écrit par le kit de `scribe/core`
(`.claude/scribe/core/kit.md`, « Le SQL des tables »). Les
opérateurs de comparaison sont une énumération fermée, `ComparisonOperator`.

Une table passe par le JSON dans les deux sens, en une seule instruction :

```sql
SELECT to_jsonb(t) AS row FROM "orders" AS t WHERE ... LIMIT $n
INSERT INTO "orders" AS t ("id", "status") SELECT "id", "status"
  FROM jsonb_populate_recordset(NULL::"orders", $1::jsonb) RETURNING to_jsonb(t) AS row
UPDATE "orders" AS t SET ("status") = (SELECT "status"
  FROM jsonb_populate_record(NULL::"orders", $1::jsonb)) WHERE ...
```

Le modèle entier part en un seul paramètre `jsonb`, et Postgres convertit chaque champ
dans le type de sa colonne : une date ISO en `timestamptz`, un nombre en `numeric` sans
passer par un `double`, une map en `jsonb`.

**Un `numeric` se lit en `Decimal`** (`package:decimal`, que `scribe.dart` réexporte, si bien
qu'un modèle n'importe rien de plus). `to_jsonb` écrirait un `numeric` en nombre JSON, que
Dart lirait en `double` ; la table connaît le type de chaque colonne, donc elle lit les
`numeric` en texte, `to_jsonb(t) || jsonb_build_object('price', t."price"::text)`, que le
modèle range en `Decimal`. Un montant revient avec tous ses chiffres :
`schema/schema_test.dart` le vérifie sur `1234567890123456.1234`. Un montant demande une
arithmétique exacte, que ni `double` ni un `String` ne donnent ; un type écrit dans scribe
(un `BigInt` et une échelle) est écarté, puisqu'il faudrait y tenir la division arrondie,
les comparaisons et l'analyse que `decimal` fait déjà. `sum` est réservé aux `int` et
`double` ; un `numeric` se somme par `sumDecimal`, exact.

Un `unscopedSql` rend ses lignes (`Row`, lue par `row.get(const Column<int>('n'))`) avec
les types de la liaison : un UUID en texte, `timestamptz` et `date` en `DateTime` UTC,
`jsonb` en `Map`, `numeric` en texte, un tableau en `List`, la valeur d'un type énuméré en
son libellé, et une valeur d'un type que la liaison ne lit pas (`interval`, `time`,
`point`, un type composé...) en `PostgresUndecoded`, son type et ses octets. Son
instruction est décrite avant de tourner (`describe` de `PostgresLease.execute`), un
aller-retour de plus : ses colonnes peuvent être d'un type que la connexion n'a pas encore
rencontré, un type énuméré qu'une migration a créé après l'ouverture du pool, et le pilote
bloquerait sinon la connexion jusqu'au délai de la requête dès une centaine de lignes
(`.claude/scribe/core/services.md`, « Postgres »).

**Les identifiants voyagent avec la ligne.** La clé d'une ligne écrite par le code se tire
par `Identifier.next()` (`types/values/identifier.dart`), un UUID version 7 : 48 bits de
temps en millisecondes puis 74 bits de `Random.secure`, si bien que les clés restent
triées dans le temps et gardent un index compact. Un dump restauré garde les mêmes
identifiants, et aucune séquence ne dépend de l'ordre de restauration. `default: uuid`
laisse Postgres tirer la clé par `scribe_uuidv7()`, la même disposition faite en SQL : les
48 bits de `clock_timestamp()` en millisecondes, la version 7, puis les bits aléatoires de
`gen_random_uuid()` avec leur variante, 74 en tout, si bien qu'une clé tirée par la base se
trie dans le temps comme une clé tirée par le code. PostgreSQL 17, celui de la CI, n'a pas
de `uuidv7()`, qui n'arrive qu'en 18, d'où la fonction de scribe ; quand scribe exigera 18, la
fonction pourra s'y ramener. Elle est créée avec les tables de scribe, sous le propriétaire
`database` (« Les migrations »), lit seulement `pg_catalog` (`SET search_path =
pg_catalog, pg_temp`), et part avec le dump comme la table qui l'appelle. Son nom n'a pas
les soulignés des objets qu'un projet ne nomme jamais (`__audit__`), puisque la migration
d'un projet l'écrit dans son `DEFAULT`. Une colonne `serial` ou d'identité reste possible,
mais sa séquence se restaure avec la table et ne convient pas à une clé qu'un autre système
connaît déjà.

**Les dates sont en `timestamptz`, en UTC.** Chaque connexion travaille en UTC, et un
`timestamptz` relu est un `DateTime` UTC. Deux hébergeurs n'ont pas forcément le même
fuseau par défaut, et un `timestamp` sans fuseau change de sens en changeant de serveur.

## Les tables

Le générateur écrit pour chaque table une `TableClient<T, K, W, U, D>` (`todoTable`) :
le modèle `T`, le type de sa clé `K`, ses colonnes typées `W`, ses setters `U` et son
brouillon `D`, `Never` pour une vue. La classe générée `Database` la rend
(`Database.todos`) avec les membres qui transmettent à `DatabaseCapability` :
`transaction`, `serializable`, `inTransaction`, `unscopedSql`, `history`,
`purgeExpired`, `estimatedRows`, `refresh`, `changeBacklog`, `retryFailedChanges` et
`exportOwner`. Déclarer n'ouvre rien : la connexion est demandée quand une requête part.

**Chaque clé a son type**, un type d'extension (`TodoId`) qui implémente sa
représentation : il ne coûte rien à l'exécution, un `TodoId` passe partout où un
`String` est attendu, mais pas l'inverse, donc `todoTable.find(commentId)` ne compile
pas. Une valeur venue de l'extérieur, un paramètre de route par exemple, se nomme une
fois, à l'entrée : `TodoId(id)`. Une clé de plusieurs colonnes est un record de leurs
types, dans l'ordre de la clé, que `find`, `upsert`, `updateEach`, `updateIfUnchanged` et
la pagination par curseur prennent entier.

**On écrit un brouillon, on lit un modèle.** `insert`, `insertAll` et `upsert` prennent un
brouillon (`TodoDraft`), sans champ pour une série, une identité ou une colonne calculée,
où une colonne à défaut et le propriétaire sont facultatifs ; `TodoDraft.of(todo)`
réécrit une ligne déjà lue. Une clé absente du JSON écrit n'est pas écrite, une clé
présente à `null` écrit `NULL` : le brouillon laisse de côté une colonne à défaut qu'il
laisse nulle, pour que le défaut s'applique. Une ligne revient telle que stockée, défauts
et séries compris. Un champ `secret` est écrit et lu, mais jamais dans `toJson`.

## Lire

```dart
final paid = await Database.orders
    .where((o) => o.status.eq(OrderStatus.paid)..totalCents.gt(0))
    .order((o) => o.createdAt, descending: true)
    .limit(50)
    .get();

final one = await Database.orders.find(OrderId(id));
final account = await Database.accounts.findByEmail(email);   // une colonne unique
final count = await Database.orders.where((o) => o.status.eq(OrderStatus.paid)).count();
final any = await Database.orders.where((o) => o.status.eq(OrderStatus.open)).exists();
final revenue = await Database.orders.all.sum((o) => o.totalCents);
final page = await Database.orders.all.order((o) => o.createdAt).page(request);
```

`where` reçoit les colonnes typées du modèle, `o`, et ses conditions s'écrivent en
cascade : chaque condition s'ajoute et rend les colonnes, et toutes doivent tenir.
`o.any(...)` ajoute un groupe dont une au moins doit tenir, `o.not(...)` refuse un groupe
en `(...) IS NOT TRUE`, donc une ligne dont la valeur est nulle est gardée là où un `NOT`
de SQL la perdrait. Deux colonnes d'une même ligne se comparent par `eqColumn`,
`neqColumn` et, sur une colonne ordonnée, `gtColumn`, `gteColumn`, `ltColumn`,
`lteColumn`. Une requête est immuable : chaque appel en rend une nouvelle, donc une
requête de base se garde et se spécialise.

**Une colonne n'offre que les conditions que son type permet :**

| Famille | Types | Conditions |
| --- | --- | --- |
| `Field` | `uuid`, booléen, énumération, `bytea`, bits, réseau, plage | `eq`, `neq` (`IS NULL` et `IS NOT NULL` avec `null`), `isIn` (au plus 1000 valeurs, en un seul paramètre tableau), `eqColumn`, `neqColumn` |
| `OrderedField` | nombres, `numeric`, dates, heures, durées | les mêmes, et `gt`, `gte`, `lt`, `lte` et leurs formes `...Column` |
| `TextField` | `text`, `varchar`, `char` | les mêmes, et `startsWith`, `contains`, `containsIgnoringCase`, dont `%`, `_` et `\` sont échappés |
| `ArrayField` | une colonne `array: true` d'un type qui se compare | `eq`, `hasAny` (`&&`), `hasAll` (`@>`) |
| `JsonField` | `jsonb` d'une map, d'une liste ou d'un modèle | `eq`, `hasKey` (`?`), `includes` (`@>`) |
| `OpaqueField` | `json`, `point`, composite, une colonne chiffrée | aucune comparaison |
| `BlindField` | une colonne chiffrée `searchable` | `eq`, `isIn`, sur l'empreinte |

Chacune a sa variante nullable, la seule qui porte `isNull` et `isNotNull`. Une condition
mal typée, une comparaison d'ordre sur un booléen ou un champ mal écrit ne compilent pas.

**Le type d'une requête dit ce qu'elle peut faire.** Une méthode n'existe qu'à l'étape qui
la rend sûre, donc une page sans ordre ou une écriture sans condition ne compile pas :

| Étape | Obtenue par | `get`, `one` | `page`, `pageAfter` | `update`, `delete` |
| --- | --- | --- | --- | --- |
| `Query` | `all` | oui | non | non |
| `FilteredQuery` | `where`, `entireTable()` | oui | non | oui |
| `SortedQuery` | `all.order` | oui | oui | non |
| `FilteredSortedQuery` | `where` puis `order`, ou l'inverse | oui | oui | oui |

Une vérification à l'exécution est écartée : elle ne se voit qu'au premier appel, souvent
en production, alors que le compilateur refuse l'erreur là où elle s'écrit. Trois bornes
restent à l'exécution, parce qu'elles dépendent des données : `get()` sans `limit` lit au
plus 1000 lignes (`QueryBase.maxRows`) et en trouver plus lève une `UnsafeQueryError`
plutôt que de rendre une liste tronquée ; `one()` lit au plus deux lignes, et deux là où
une était attendue lèvent une `StateError` ; un `where` sans condition, ou un `any` vide,
lève.

**`count`, `exists` et `sum` comptent dans la chaîne**, sous le même filtre par
propriétaire qu'une lecture, sur toutes les lignes que les conditions laissent passer.
`explain()` rend le plan de Postgres sans exécuter la requête, et
`DatabaseCapability.estimatedRows(system, schema)` le nombre de lignes d'après les
statistiques (`reltuples`), -1 avant le premier `ANALYZE`, sous une preuve `System`
puisqu'il compte les lignes de tous les propriétaires.

**Une page se lit par curseur**, `pageAfter(CursorRequest)` sur une requête ordonnée : la
clé de la table suit l'ordre pour départager les égalités, et la condition reprend après
la dernière ligne lue, dont les valeurs voyagent dans le curseur et repartent en
paramètres. La page ne relit ni ne saute une ligne quand d'autres s'ajoutent avant elle,
et coûte le même prix à la millième page qu'à la première, là où un décalage parcourt
toutes les lignes qu'il saute. Un ordre sur une colonne qui accepte `NULL` lève une
`ArgumentError`. Le curseur, une liste JSON en base64, n'est pas signé : un curseur forgé
ne déplace qu'à l'intérieur des lignes que le filtre par propriétaire laisse passer, et
une liste de la bonne longueur dont une valeur ne se lit pas dans le type de sa colonne
fait refuser l'instruction par Postgres avec une erreur de classe `22`, que `_keysetPage`
rend en refus `invalid` sur `after`, et non en échec du serveur.

**Une table entière se lit par lots**, `inBatches(500)`, un `Stream<List<T>>` qui suit
l'ordre de la requête puis la clé, chaque lot repris après le précédent par sa propre
instruction, sans décalage ni transaction tenue entre deux lots : la lecture d'un export,
au-delà des 1000 lignes de `get()`.

**`order`** prend `nulls: Nulls.first` ou `Nulls.last`. `sample(n)` lit n lignes au
hasard (`ORDER BY random()`), ce qui trie toutes les lignes atteintes et convient à
quelques milliers de lignes. `distinctOn((o) => o.ownerId)`, sur une requête dont l'ordre
commence par ces colonnes, garde la première ligne de chaque valeur ; un compte, une
somme, un regroupement ou une page par curseur d'une telle requête lèvent une
`StateError`.

**`select` lit des valeurs typées, et `groupBy` les regroupe :**

```dart
final byStatus = await Database.orders
    .where((o) => o.createdAt.gte(since))
    .groupBy((o) => o.status)
    .having((h) => h.count().gt(5))
    .select((g) => (
      status: g.value((o) => o.status),
      orders: g.count(),
      total: g.sum((o) => o.totalCents),
    ));
```

La fonction rend un record ou une classe, et son type est celui du résultat. Elle tourne
une première fois pour relever ce qu'elle lit, puis une fois par ligne, et lève une
`StateError` quand elle demande d'autres valeurs selon la ligne, ou mêle des valeurs par
ligne et des agrégats. Les agrégats sont `count()`, `countDistinct`, `sum`,
`sumDecimal`, `avg`, `min` et `max` ; `having` compare `count`, `countDistinct`, `sum` et
`sumDecimal` par `eq`, `gt`, `gte`, `lt`, `lte`. Un temps se regroupe par tranche,
`groupByTime((o) => o.createdAt, TimeUnit.month)` (`hour`, `day`, `week`, `month`,
`year`), coupée par `date_trunc` en UTC.

**Une colonne unique a sa recherche et son upsert**, générés : `findByEmail(email)` rend
la ligne ou `null`, et `upsertByEmail(draft)` remplace la ligne de même valeur en gardant
sa clé (`ON CONFLICT (email) WHERE email IS NOT NULL`). La base garde la colonne unique,
et la vérification du schéma exige qu'elle le fasse, donc la recherche ne lit jamais deux
lignes.

**Une condition porte sur les lignes liées**, dans le `where` :
`o.comments.some((c) => c.body.contains('x'))`, `o.comments.none()`,
`c.todo.matches((t) => t.done.eq(true))`. Elle s'écrit
`t.id IN (SELECT todo_id FROM comments AS t WHERE ...)`, sans corrélation, sous le filtre
par propriétaire de la table liée ; une ligne marquée supprimée n'y compte pas, et `none`
écarte les clés nulles, que `NOT IN` ferait tout refuser. Quand la table liée garde ses
lignes, l'instruction envoie la portée de l'appelant même si sa propre table n'en garde
aucune, donc la sécurité au niveau ligne de la table liée tient aussi.

**Les relations s'embarquent par `include`, s'imbriquent, et s'ajoutent par `and`**, avec
un résultat typé :

```dart
final rows = await Database.todos.all
    .include((t) => t.comments.where((c) => c.body.contains('urgent')))
    .and((t) => t.comments.count)
    .get();
final (todo, comments, total) = rows.first;   // Todo, List<Comment>, int
```

Chaque référence donne deux relations, générées : un `HasMany` sur la table référencée
(`comments`, une liste jamais nulle) et un `BelongsTo` sur la table qui référence
(`todo`, toujours nullable, puisque le filtre, la sécurité au niveau ligne ou une
suppression douce peuvent cacher la ligne visée). `count` sur un `HasMany` lit le compte
des lignes liées, et `through` traverse une table de liaison. Jusqu'à trois relations
sœurs par niveau, en records positionnels, qui se composent dans le code générique des
tables à toute profondeur.

**Il n'y a pas de jointure dans la chaîne.** Chaque relation est lue par une requête de
plus par niveau, sur la liste des clés des lignes lues (`todo_id = ANY(...)`), sous le
filtre par propriétaire et la sécurité au niveau ligne de sa propre table, au plus 1000
lignes par relation et par niveau. Une jointure est l'endroit où un filtre appliqué à la
table principale oublie la table jointe ; ici chaque table passe par sa propre session.
Une requête SQL déclarée dont le générateur typerait les lignes est écartée aussi : elle
demanderait de redéclarer les types que le modèle porte déjà, ou une base au moment de
la génération, et ne poserait pas le filtre. Ce que la chaîne ne dit pas, une CTE ou une
fonction de fenêtre, passe par `unscopedSql`, dont le nom dit qu'aucun filtre n'y est
appliqué.

## Écrire

```dart
final created = await Database.orders.insert(draft);                  // WriteResult<Order>
final many = await Database.orders.insertAll(drafts);                 // au plus 1000
final stored = await Database.orders.upsert(OrderDraft.of(order));
final changed = await Database.orders
    .where((o) => o.id.eq(id))
    .update((o) => o.status(OrderStatus.paid)..paidAt(Clock.now()));  // WriteResult<int>
final removed = await Database.orders.where((o) => o.status.eq(OrderStatus.draft)).delete();
```

**Une écriture rend un `WriteResult<T>`, une lecture lève.** `Written` porte la valeur,
`Rejected` un `Refusal`. `map` transforme la valeur écrite et garde le refus, `then`
enchaîne une écriture qui dépend de la précédente et s'arrête au premier refus. Le nom
`Result` reste à ce que rend une route, et une route traduit l'un dans l'autre.
`WriteFailure.capture` (`errors/write_failure.dart`) rend :

- un refus d'une contrainte (`23xxx` : unicité, clé étrangère, valeur requise, règle
  `CHECK`) en `conflict` dont le message ne nomme ni la contrainte ni la colonne, la
  contrainte journalisée à part ;
- `22003`, un nombre hors de la plage de sa colonne, en `invalid` ;
- tout autre code de classe `22`, une valeur que sa colonne ne peut pas lire (NUL dans le
  JSON d'une écriture, `22P05` ; une clé qui n'est pas un uuid, `22P02` ; une date hors
  bornes), en `invalid` qui ne cite pas la valeur, avec le code seul dans une ligne
  `warning` ;
- `21000`, une même ligne écrite deux fois par une instruction, la liste d'un `upsertAll`
  qui porte deux fois une clé, que Postgres ne remplace pas deux fois, en `invalid` : la
  liste vient de l'appelant, et les instructions d'une table ne lisent aucune sous-requête
  qui rendrait plusieurs lignes là où une est attendue, l'autre cause de ce code ;
- `42501`, la sécurité au niveau ligne qui refuse une ligne d'un groupe dont l'appelant
  n'est pas membre, en `denied` ;
- une base qui ne répond pas en `unavailable`, journalisée en erreur, comme `57014`, une
  instruction que le délai d'une requête annule sur le serveur, et que le pilote rend en
  erreur de Postgres en gardant la connexion ;
- un `Refusal` levé par la première barrière contre NUL (ci-dessous) en `Rejected`.

Le reste est un défaut, et remonte.

**Dans une transaction, une écriture refusée s'annule seule.** Postgres annule toute la
transaction à la première erreur d'une instruction et refuse les suivantes (`25P02`)
jusqu'à sa fin : une écriture rendue en `conflict` dans le corps d'une transaction, une
adresse déjà prise, laisserait sinon le corps continuer sur une transaction morte, et la
fin lèverait l'erreur de Postgres, un 500 au lieu du 409 prévu. `WriteFailure.capture`
fait donc passer son écriture par `ZoneTransaction.guarded` : dans une transaction,
l'instruction part sous un point de sauvegarde, `SAVEPOINT scribe_write`, envoyé dans le
même échange que la portée qui la précède, et une erreur que la capture rend en refus
(classes `23` et `22`, `21000`, `42501`) revient à ce point, ce qui n'annule que l'écriture
refusée. Le point est relâché avec l'échange suivant, ou par le `COMMIT` : une écriture
réussie ne coûte aucun aller-retour de plus, une écriture refusée en coûte un. Une autre
erreur, un défaut ou un conflit de sérialisation, laisse la transaction annulée comme sans
point de sauvegarde. Hors transaction, l'instruction est sa propre transaction et n'en a
pas besoin. Un point de sauvegarde autour de chaque instruction, lectures comprises, est
écarté : une lecture qui échoue n'est rattrapée par personne. Chaque écriture réussie sous
son point reçoit un identifiant de sous-transaction, et au-delà de 64 dans une même
transaction Postgres déborde le cache de ces identifiants que chaque processus garde, ce
qui ralentit les instantanés des autres sessions tant qu'elle dure ; une transaction de
plus de 64 écritures, un `importAll` de plus de 64 lots, le paie.

**Une valeur que sa colonne ne peut pas porter est refusée avant l'envoi**, en `invalid`
qui nomme le champ : un texte plus long que son `varchar(n)` ou son `char(n)`, compté en
caractères comme Postgres les compte, un `numeric(precision, scale)` qui a trop de
chiffres d'un côté du point (Postgres arrondirait sans rien dire), des bits hors de `0` et
`1` ou de leur longueur, un entier hors d'un `smallint` ou d'un `integer`, une condition
typée d'une colonne (`Check`). Le brouillon et les setters portent ces contrôles,
générés (`pgCheck…`, `pgLimit…`) ; Postgres vérifie encore, pour tout autre client.

**Un texte qui porte NUL (U+0000) est un refus, pas une panne.** Il n'entre dans aucune
colonne `text` ni `jsonb` : en paramètre il fait refuser l'instruction par `22021`, dans le
JSON d'une écriture par `22P05`, et chaque requête de ce genre rendrait sinon un 500 et
une ligne d'erreur portant la valeur. Deux barrières, chacune là où elle coûte le moins.
Avant d'envoyer, `_TableAccess.execute` refuse par un `Refusal.invalid` qui ne nomme
aucune valeur toute instruction dont un paramètre est un texte portant NUL, seul, dans
une liste ou dans une map (`SqlStatement.holdsNul`) : une lecture le lève, que le serveur
rend en 400, sans aller-retour vers la base ni ligne d'erreur ; le balayage coûte environ
0,8 µs par millier de caractères (relevé du 2026-10-09, trois séries, de 100 caractères à
un million). Une écriture passe en plus par `WriteFailure.capture`, qui couvre ce que le
balayage ne voit pas, NUL échappé en `\u0000` par l'encodage JSON, et toute autre valeur
illisible de classe `22`. Refuser NUL partout en amont, dans chaque valeur écrite, est
écarté : il faudrait relire chaque valeur avant l'encodage JSON, alors que la classe `22`
couvre aussi les autres valeurs illisibles pour le prix d'un aller-retour qui n'arrive
qu'en cas de refus.

**Une lecture qui reçoit une valeur illisible est un refus aussi.** Un `find` sur une clé
qui n'est pas un uuid, un `isIn` qui en porte une, une date hors bornes font refuser
l'instruction par Postgres avec une erreur de classe `22` (`22P02` pour l'uuid), au
moment où il lit les paramètres. `_TableAccess.execute` rend une telle erreur, sur une
lecture (`SELECT` ou `EXPLAIN`) d'une table, en `unreadableValueRefusal`, un
`Refusal.invalid` qui ne cite pas la valeur, que le serveur rend en 400, avec le code
seul dans une ligne `warning`. Une instruction de table ne convertit aucune valeur
qu'elle lit, donc l'erreur vient d'un paramètre, c'est-à-dire de l'appelant. Une vue est
laissée de côté : son propre SQL peut convertir une valeur stockée et échouer sur elle,
ce qui est un défaut de la vue, que le 500 doit garder visible ; un `find` mal formé sur
une vue reste donc un 500. Valider la clé avant l'envoi est écarté : le type d'une
colonne n'est connu que du schéma, pas des conditions qui portent la valeur, et la
même erreur couvre toute valeur illisible pour le prix d'un aller-retour qui n'arrive
qu'en cas de refus. `pageAfter` rend ce refus en celui d'un curseur forgé, sur `after`.

**Les autres écritures :**

- `update` et `delete` n'existent qu'après un `where`, et `entireTable()` dit que toute la
  table est visée. `update` écrit en cascade sur les setters générés ; la clé, le
  propriétaire, le groupe, une série, une identité, une colonne calculée, la version et la
  date de changement n'en ont pas, donc une ligne ne sort pas de la portée de son
  propriétaire par une mise à jour. Une mise à jour qui ne pose aucune valeur lève.
- `incrementStock(-1)`, généré pour chaque colonne de nombres, écrit
  `stock = t.stock + $1` : rien n'est lu avant, donc aucune écriture concurrente n'est
  perdue.
- `insertAll` écrit tout ou rien, en une instruction. `insertMissing` écrit les lignes
  dont la clé ou une valeur unique est libre et rend celles écrites (`ON CONFLICT DO
  NOTHING`). `upsertAll` remplace les lignes de même clé, tout ou rien, aussi dans une
  transaction déjà ouverte, sous un point de sauvegarde ; une liste qui porte deux fois
  une clé est refusée en `invalid`. `updateEach` change chaque ligne à sa façon en une
  instruction, ses lignes en une liste JSON. `deleteEach` supprime, ou marque supprimées, les
  lignes de ces clés. Chacune au plus 1000 lignes (`TableSession.maxBatch`) ; une clé hors de
  portée est passée.
- `importAll(values)` écrit un `Iterable` par lots de 1000, chaque lot une instruction,
  tous dans une transaction, ou sous un point de sauvegarde de celle déjà ouverte, si bien
  qu'un lot refusé n'écrit rien, et rend leur nombre sans relire les lignes. `COPY` serait
  plus rapide, mais le pilote n'expose pas le protocole de copie.
- `updateReturning` et `deleteReturning` rendent les lignes touchées, en une instruction.
- `upsert` remplace chaque colonne que le modèle écrit, sauf la clé et le propriétaire, et
  ne s'empare pas de la ligne d'un autre : une clé qui existe déjà chez quelqu'un d'autre
  n'est pas remplacée (`ON CONFLICT ... DO UPDATE ... WHERE owner = appelant`), et la
  réponse est `denied`.

**Une écriture peut exiger que la ligne n'ait pas changé.** Une colonne `version: true`
compte les écritures : la base la met à 1 à la création, chaque `update` ou `upsert` lui
ajoute un, et la table reçoit `updateIfUnchanged(row, ...)` et `deleteIfUnchanged(row)`,
qui répondent `conflict` quand la ligne n'est plus à la version lue. Une colonne
`changedAt: true` reçoit `now()` à chaque écriture, par la base.

**Une ligne peut être supprimée sans disparaître.** Avec une colonne `deletedAt: true`,
`delete()` pose la date au lieu de retirer la ligne, et toute lecture, tout compte et
toute écriture laissent de côté les lignes marquées. `withDeleted()` les reprend,
`restore()` les rend, `purge()` les efface pour de bon. Une table qui référence une table
à suppression douce avec `OnChange.cascade` est marquée à la même date que son parent, et
rendue avec lui, par un trigger que son `createSql` pose sur le parent : il vaut pour tout
client de la base, atteint les lignes de tous les propriétaires, et tient la version et la
date de changement de l'enfant. Une contrainte `unique` compte encore les lignes
marquées ; un index unique partiel `where: { isNull: deletedAt }` ne les compte pas.

## Les transactions

```dart
await Database.transaction(() async {
  await Database.orders.insert(draft);
  await Database.stock.where((o) => o.id.eq(item)).update((o) => o.reserved(true));
  await reserveShipping(order);          // ses requêtes en font partie aussi
});
```

Une exception dans le corps annule tout. **La transaction est portée par la zone**
(`ZoneTransaction`) : chaque requête que le corps lance, sur une table ou par
`unscopedSql`, et dans chaque fonction qu'il appelle, en fait partie sans qu'on la lui
passe. Un objet `tx` passé à chaque
table est écarté : il suffit d'un appel qui l'oublie, trois niveaux plus bas, pour qu'une
écriture survive à l'annulation sans que rien le signale. Le prix est qu'une requête
lancée sans être attendue, qui part après la fin du corps, lève une `StateError` plutôt
que de partir hors transaction. `Database.inTransaction` dit si la zone est dans une
transaction ; les files s'en servent pour garder un travail poussé jusqu'au `COMMIT`
(`backend/capabilities/primitives/queue.md`).

**Une transaction ouverte dans une autre tourne sous un point de sauvegarde**
(`ZoneTransaction.nested`, `SAVEPOINT scribe_t1`, `scribe_t2` un niveau plus bas) : quand
son corps lève, ou qu'une de ses instructions a échoué hors d'une écriture gardée, la
transaction revient au point, ce qu'elle a écrit est défait et l'externe continue ; sinon
le point est relâché avec l'échange suivant, et ce qu'elle a écrit part ou s'annule avec
l'externe. C'est ce qui garde `upsertAll` et `importAll` tout ou rien dans une transaction
déjà ouverte. Son corps tourne seul : une instruction de l'externe lancée à côté, sous
`Future.wait`, ou une seconde transaction imbriquée ouverte en même temps, lève une
`StateError`, puisque le point de sauvegarde l'emporterait avec lui. Rejoindre l'externe
sans point de sauvegarde est écarté : un refus que rendrait `upsertAll` ou `importAll`
laisserait validées les lignes déjà écrites. Un corps qui n'envoie rien n'envoie aucun
`SAVEPOINT`, et une transaction qui n'envoie rien n'envoie pas de `BEGIN`.

**Un corps qui lève rend sa connexion au pool.** Un `Refusal` levé dans une transaction,
une inscription sur une adresse déjà prise, ne doit pas rouvrir une connexion complète,
authentification comprise. `ZoneTransaction.open` attrape donc l'erreur du corps, envoie
`ROLLBACK`, rend la connexion prêtée (`PostgresLease.release`), puis relance l'erreur ; le
pool d'`engine-services` garde aussi la connexion d'une erreur de Postgres, à laquelle le
serveur a répondu. Une connexion dont l'état n'est pas connu, une socket perdue, un délai dépassé,
un `ROLLBACK` qui échoue, un `COMMIT` qui échoue autrement que par une erreur de Postgres,
est fermée plutôt que rendue. Un corps qui rend normalement alors qu'une de ses
instruction a échoué hors d'une écriture gardée est annulé, et lève l'erreur de cette
instruction.

**`Database.serializable`** ouvre une transaction `SERIALIZABLE` : deux réservations qui
comptent les places puis prennent la dernière ne peuvent pas réussir toutes les deux.
Celle que Postgres refuse (`40001`, ou un interblocage `40P01`) est rejouée depuis le
début, jusqu'à 5 fois (`serializableAttempts`) avec une courte attente aléatoire. Le corps
peut donc tourner plusieurs fois et ne fait rien hors de la base. Ouverte dans une
transaction d'un autre niveau, elle lève une `StateError`. `Database.transaction` reste en
`READ COMMITTED` et ne rejoue rien.

**Une ligne se verrouille dans une transaction.** `forUpdate()` verrouille les lignes lues
jusqu'à la fin de la transaction, `skipLocked()` passe sur celles qu'une autre tient ; lus
hors transaction, les deux lèvent une `StateError`, puisque le verrou tomberait avec sa
propre instruction.

## Le filtrage par propriétaire

Une table qui appartient à quelqu'un porte une colonne `owner: true`, qui référence les
comptes. Chaque requête sur elle est bornée au moment où elle part, d'après l'appelant de
la requête HTTP en cours, que `requestScope()` ouvre et qu'un middleware
d'authentification inscrit (`backend/capabilities/storage/database.md`, « Postgres dans un projet ») :

| Appelant | Lecture | Écriture |
| --- | --- | --- |
| un compte authentifié | ses lignes, et celles qu'une politique lui accorde | la colonne propriétaire est remplie avec lui ; une ligne qui nomme quelqu'un d'autre est refusée en `denied` |
| tout autre appelant | aucune ligne, sauf celles qu'une politique accorde | refusée en `denied` |
| aucun, hors requête | `UnscopedAccessError` | `UnscopedAccessError` |

L'appelant a trois états, pas deux : identifié, anonyme, et « personne n'a regardé », le
cas d'un travail de file ou d'une tâche. Ce troisième cas lève au lieu de tout lire, ce
qui distingue « personne ne possède ceci » de « on n'a pas encore vérifié ».
`OwnerScope.resolve` (`protection/owner/owner_scope.dart`) choisit entre ses quatre cas :
`Unrestricted`, `OwnedBy`, `MemberOf`, `OwnedByNobody`.

**La sécurité au niveau ligne de Postgres est la seconde barrière.** Le `createSql` d'une
table possédée (ou partagée, ou qui a une politique, ou d'une vue matérialisée) écrit,
après la table :

```sql
ALTER TABLE "orders" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "orders" FORCE ROW LEVEL SECURITY;
CREATE POLICY owner_scope ON "orders"
  USING (current_setting('fiber.scope', true) = 'system'
         OR "owner_id" = nullif(current_setting('fiber.owner', true), '')::uuid)
  WITH CHECK (...la même condition...);
```

**La politique compare dans le type de la colonne.** `fiber.owner` est un texte, et
`ScopeSetting.matchSql` le convertit vers le type de la colonne propriétaire, ou de la
remplit), plutôt que de convertir la colonne en texte. Une colonne convertie échappe à
son index : la politique d'une table partagée, `team_id IN (SELECT team_id FROM
team_members WHERE ...)`, parcourrait alors toute la table des membres à chaque
instruction. Relevé du 2026-10-17 sur le Postgres 17 de la pile de test du VPS, 300 000
membres et 600 000 documents, deux lectures bornées par forme : de 50 à 61 ms avec la colonne
en texte (`Parallel Seq Scan on team_members`), de 0,13 à 0,16 ms avec la comparaison typée
(`Index Scan using team_members_account_id`). Un réglage vide devient nul par `nullif`,
donc ne laisse rien passer. Un réglage que le type refuse, un propriétaire qui n'est pas un
`uuid` pour une colonne `uuid`, fait échouer l'instruction, comme le fait déjà la même valeur
liée par le filtre du code.

Chaque politique déclarée est une politique permissive de plus, `grant_1`, `grant_2`, que
Postgres ajoute à la première par un OU ; une table partagée dont un rôle décide qui écrit
coupe `owner_scope` en deux, `owner_scope` pour la lecture (`FOR SELECT`) et
`owner_scope_write` pour le reste. Une requête qui échappe au filtre du code, par un bogue
du constructeur de requêtes par exemple, ne lit donc toujours que les lignes de son
propriétaire ; un filtre dans le code seul est écarté pour cette raison. Les politiques ne
lisent que des réglages de session et aucun rôle propre à un hébergeur, donc elles sont
les mêmes partout et partent dans un dump avec les tables.

**La portée se pose pour chaque instruction.** `Postgres.execute` pose `fiber.owner`,
`fiber.scope` et `fiber.role` par `set_config(..., true)`, pour la seule transaction de
l'instruction, depuis un `RowScope` (`protection/owner/row_scope.dart`), scellé à trois
cas qui donnent chacun leurs trois réglages : `OwnerRowScope`, l'appelant connecté, pose
son compte dans `fiber.owner` et son rôle dans `fiber.role` ; `SystemRowScope` pose
`fiber.scope = system` ; `NobodyRowScope`, un appelant sans compte, laisse les trois
vides, et un réglage vide vaut nul. Un réglage pour la session, qui coûterait un seul
aller-retour, est écarté : la connexion retourne au pool, et la requête suivante d'un
autre compte hériterait du propriétaire. Rien de déclaré, la politique ne laisse rien
passer.

- **Hors transaction**, une instruction sur une table sous sécurité au niveau ligne ouvre
  la sienne (`ZoneTransaction.once`) : `BEGIN` et le `set_config` partent juste avant
  elle et `COMMIT` juste après, sans attendre de réponse entre les trois, soit un seul
  aller-retour attendu pour trois échanges. Sur une table sans sécurité au niveau ligne,
  une instruction coûte un seul échange (`Postgres.plain`).
- **Dans une transaction**, `ZoneTransaction.statement` fait passer les instructions une à
  une, la portée puis le texte : deux instructions lancées ensemble sous `Future.wait`
  n'enverraient sinon que leurs deux portées puis leurs deux textes, et la première
  lirait la portée de la seconde, celle du système le cas échéant. La portée ne part que si
  elle change depuis l'instruction précédente ; après du SQL brut (`unscopedSql`), qui peut
  la modifier lui-même, elle repart. Une instruction qui ne lit aucune portée (`plain`,
  `internalSql`) n'en envoie pas et laisse en place celle qui l'est.
- **Une lecture qui envoie plusieurs instructions**, un `include` (une par niveau) ou un
  `groupBy(...).select` (deux), les passe dans une seule transaction (`QueryBase._together`)
  quand sa table est sous sécurité au niveau ligne ou que c'est une vue, hors transaction et
  hors réplique : les instructions après la première n'ont plus leur `BEGIN` ni leur
  `COMMIT`. Sur une autre table, la lecture reste telle quelle, puisqu'une transaction
  porterait une instruction d'un échange à trois.

**Ce qui voyage ensemble.** Une instruction peut partir entre deux textes sans valeurs,
envoyés juste avant et juste après elle sans attendre leur réponse (`before` et `after` de
`PostgresLease.execute`, `.claude/scribe/core/services.md`, « Postgres ») : trois échanges
pour un seul aller-retour attendu. La transaction se pilote donc elle-même
(`ZoneTransaction.open`, `_Line`), sur une connexion que le pool lui prête, plutôt que
d'envoyer `BEGIN` seul : `BEGIN`, la portée et le point de sauvegarde d'une écriture gardée
partent juste avant la première instruction, et le relâchement d'un point part avec
l'instruction suivante ou attend le `COMMIT`. Une erreur parmi eux annule la transaction, si
bien que l'instruction échoue au lieu de tourner sans sa portée. La portée part dans le texte
quand chacun de ses noms et de ses valeurs ne porte que des lettres, des chiffres et
`_.:@/+=,"-` (`setLocalSql`, `connection/local_settings.dart`), aucun caractère qui
terminerait ou échapperait un littéral, quel que soit `standard_conforming_strings` ; toute
autre valeur repasse par `setLocal` et ses paramètres, un échange à part. Le risque d'une
transaction pilotée à la main, rendre au pool une connexion encore dans la transaction d'un
autre appelant, est tenu ainsi : la fin (`_Line.end`) passe après toutes les instructions
lancées avant elle, une instruction lancée après la fin lève avant de toucher la connexion, et
une connexion dont le `COMMIT` ou le `ROLLBACK` n'a pas abouti est fermée. Le compte de
l'appelant entre dans le texte de cette instruction : un journal de Postgres qui écrit le
texte des requêtes (`log_statement`) l'y écrit, comme il écrit déjà les valeurs des
paramètres.

Relevé du 2026-10-24 sur le VPS de l'équipe, Postgres 17.11, par le relais de
`connection/round_trips_test.dart`, qui compte les `ReadyForQuery` du serveur (les
échanges), et le même relais qui retarde de 150 ms chaque envoi du client (les
allers-retours attendus, d'après la durée) :

| Ce qui part | Échanges | Allers-retours attendus |
| --- | --- | --- |
| dans une transaction, une écriture d'une table gardée, une lecture par `unscopedSql` et une écriture par `internalSql` | 8 | 6 (900 ms) |
| une lecture d'une table gardée hors transaction | 3 | 1 (153 ms) |
| une lecture d'une table gardée dans une transaction | 3 | 2 (347 ms) |
| une instruction du moteur hors transaction (`internalSql`) | 1 | 1 |

Envoyés l'un après l'autre en attendant chaque réponse, les mêmes échanges coûteraient trois
allers-retours à une lecture hors transaction (457 ms par le même relais). Deux des huit
échanges de la première ligne viennent de la description de la lecture par `unscopedSql`
(« Le SQL ») : sa préparation, attendue, et la fermeture de l'instruction préparée, que le
pilote envoie sans l'attendre. `package:postgres` 3.5.20, le pilote Dart écarté, fait 9 et 4
échanges pour les deux premières lignes sans cette description, chacun attendu : dans une
transaction, il ferme le portail de chaque instruction à paramètres par un échange de plus.

La première ligne a la forme de `POST /todos` dans l'exemple : l'insertion de la tâche, la
lecture de la liste de suppression du courriel par `unscopedSql`, et la boîte d'envoi des
files par `internalSql`. La liste de suppression, une table du serveur sans sécurité au
niveau ligne, passée par `internalSql`, ne renverrait plus la portée du système et ne
serait plus décrite, trois échanges de moins par courriel, mais ne journaliserait plus son
passage du filtre ; ce choix revient à la capacité `smtp`. Descendre plus bas
demanderait d'envoyer deux instructions à paramètres sans attendre la première, ce que la
transaction ne fait pas : la seconde dépend souvent de la réponse de la première, et la
portée d'une instruction se pose juste avant elle.

**Ce qui reste écarté.** Envoyer la portée dans l'instruction elle-même : Postgres ne
garantit pas l'ordre, les conditions des politiques passent avant celles de la requête, si
bien qu'un `set_config` placé dans une sous-requête ou un `WITH` peut s'évaluer après
elles. Poser la portée pour la session : derrière un pooler en mode transaction, le réglage
et l'instruction peuvent tomber sur deux connexions du serveur, et sur une connexion
directe le réglage survivrait à l'instruction pour la requête suivante, celle d'un autre
appelant, si une instruction l'atteignait sans repasser par `Postgres.execute`. Mettre
toute valeur en littéral, échappée : une valeur qui sort de la liste fermée de
`setLocalSql` garde ses paramètres, puisqu'un échappement dépend des réglages du serveur.

**Le serveur se connecte sous un rôle sans `SUPERUSER` ni `BYPASSRLS`**, propriétaire des
tables. `FORCE` applique les politiques au propriétaire des tables ; un superutilisateur
ou un rôle `BYPASSRLS` les ignorerait, donc la vérification du schéma
refuse de démarrer sous un tel rôle dès qu'une table gardée est déclarée, et
son contrôle des règles du catalogue compare `ENABLE`, `FORCE` et chaque politique de la table à ceux du
modèle. Le rôle des tests et de la CI est `backend_app`. Un dump se restaure sous ce
rôle, avec `pg_restore --no-owner`, pour qu'il possède les tables restaurées : restaurées
sous un superutilisateur, elles lui resteraient.

**Une table se partage entre les membres d'un groupe**, par `members:` sur la colonne du
groupe (`members: { table: teamMembers, role: role, writers: [TeamRole.editor] }`) : le filtre
devient `team_id IN (SELECT team_id FROM team_members WHERE <membre> = appelant)`, la
politique tient la même règle, et une ligne écrite pour un groupe dont l'appelant n'est
pas membre est refusée par la base en `denied`. Avec `role` et `writers`, tout membre lit
et seuls les membres de ces rôles écrivent. Une appartenance marquée supprimée ne donne
plus rien. Une table est possédée par un compte ou partagée par un groupe, jamais les deux.

**Une politique accorde des lignes à d'autres appelants que leur propriétaire**,
`readableBy` et `writableBy` (`anyone`, `signedIn`, `{ role: editor }`), restreinte au
besoin par `where: { isTrue: ... }`, `isFalse`, `isNull` ou `isNotNull` sur une colonne. Il n'y a pas de forme SQL libre : une politique s'écrit deux fois, en condition
des requêtes et en politique Postgres, et seule une condition que les deux savent dire est
acceptée. Le filtre devient `owner_id = appelant OR "published" IS TRUE OR ...`, avec les
seules politiques accordées à l'appelant. Une table qui a des politiques sans
propriétaire n'est atteinte que par elles, et une politique de lecture n'accorde aucune
écriture.

**Une colonne peut n'être lue que par certains**, `readableBy:` sur la colonne : le
propriétaire (ou un membre du groupe), les appelants qu'elle nomme et le code passé par
`unscoped(system)` la lisent, tout autre appelant la reçoit nulle. Postgres décide, dans
l'expression de lecture (`CASE WHEN <qui peut lire> THEN t.phone END`), d'après les mêmes
réglages que les politiques, donc aussi pour les lignes que rend une écriture
(`RETURNING`). Une colonne n'a pas de droit par ligne dans Postgres, seulement par rôle de
connexion, et le serveur n'a qu'un rôle : c'est la seule barrière, et `unscopedSql` la
contourne. La colonne n'a aucune condition générée, pour qu'aucun filtre ne devine sa
valeur.

**La colonne propriétaire référence le compte et a son index.** Sans clé étrangère, les
lignes d'un compte supprimé lui survivraient sans propriétaire que la politique
reconnaisse ; sans index, chaque lecture bornée parcourt toute la table. `createSql` pose
l'index, et la vérification refuse de démarrer sans lui (le contrôle des colonnes de tête), comme
pour chaque colonne de `TableSchema.leadingColumns`. Une table
d'un projet appartient à un compte de `auth` en le référençant par `references: accounts`,
que le générateur lit dans le `scribe.yaml` des comptes de scribe
(`backend/capabilities/security/auth/tables.md`).

**Une ligne change de propriétaire par `transferTo(owner, system)`**, généré pour chaque
table possédée : la preuve dit que la route a décidé le transfert, puisque les lignes
quittent la portée de l'appelant ; la mise à jour passe le filtre et s'écrit au journal
des contournements.

### Passer le filtre : `System`

`unscoped(system)`, généré pour toute table, retire le filtre pour le code qui n'a pas
d'appelant ou qui a prouvé un droit plus large ; sur une table qui ne garde rien, il lève
le filtre des conditions sur ses relations. La preuve est un `System`
(`types/scope/system.dart`), dont `origin` dit qui l'a obtenue :

| Qui | `origin` |
| --- | --- |
| une tâche périodique | `cron:<nom>` |
| un travail de file | `job:<identifiant>` |
| une réaction à un changement de table | `trigger:<numéro du changement>` |
| une route, par `caller.requireService()` | `service` |
| une route, par `caller.requireRole('admin')` | `role:admin` |
| la liste de suppression du courriel | `mail` |
| `TestDatabase` | `tests` |

`System.trusted(origin)` reste un constructeur public : Dart n'a pas de visibilité
réservée à un paquet. Un projet l'appelle là où il ne sert aucun compte ; l'`origin` qu'il
écrit est journalisée avec chaque requête qui passe le filtre. Dans ce dépôt,
`.github/system/check.sh`, que la CI lance, refuse `System.trusted` dans les fichiers Dart
de `routes/` et de `lib/` et dans `main.dart` de l'exemple
(`example/dart/`) ; il ne regarde pas un autre projet. Un accès « à
moi-même » ne passe jamais par `System` : la portée y est une protection.

**Chaque passage du filtre se journalise.** `Postgres.recordBypass` écrit une ligne
`owner filter bypassed` avec l'origine, la table, le verbe, la requête HTTP et le compte
derrière elle, pour chaque instruction d'une session `unscoped(system)` sur une table
gardée, chaque `unscopedSql`, chaque `history`, `purgeExpired`, `estimatedRows`,
`refresh`, `exportOwner` et `retryFailedChanges`. `Postgres.internalSql`, marqué
`@internal`, lance une instruction sans portée et sans cette ligne : il ne sert qu'aux
instructions du moteur sur les tables du serveur, qui n'ont pas de sécurité au niveau
ligne (`__trigger_*__`, la boîte d'envoi et les travaux différés des files, l'état des
tâches périodiques), et sur le catalogue, que les réactions et les files interrogent
toutes les demi-secondes sur chaque instance, et qui enterreraient sinon les
contournements du projet sous les leurs. Il passe par `Postgres.plain` : hors transaction
en un échange au lieu de trois, dans une transaction sans renvoyer de portée. Une table
du serveur qui recevrait une sécurité au niveau ligne ne lui laisserait plus rien voir, et
passerait par `unscopedSql`.

**`unscopedSql(system, sql, parameters)`** est la sortie pour ce que la chaîne ne dit
pas. Aucun filtre n'y est appliqué, ni celui du code ni la sécurité au niveau ligne, donc
la requête restreint ses lignes elle-même ; les valeurs vont toujours dans `parameters`,
jamais dans `sql`. Dans une transaction, il en fait partie.

## L'historique, la rétention et l'export

**Une table peut garder l'historique de ses lignes**, `audited: { keep: ... }`. Un trigger
`AFTER INSERT OR UPDATE OR DELETE`, que `createSql` pose et que la vérification exige, appelle
`__audit_row__()` et écrit chaque changement dans `__audit__`, la table que scribe crée par
ses propres tables (sous le propriétaire `database`, « Les migrations ») : l'opération, le
compte de `fiber.owner` (nul pour une tâche ou une file), `by_system` quand `fiber.scope`
vaut `system`, la ligne avant et après en JSON, et l'heure de Postgres. Une colonne
`secret` n'y entre pas ; une colonne chiffrée y reste chiffrée ; une mise à jour qui ne
change rien n'écrit rien. Le trigger est dans la base, donc il voit aussi `unscopedSql`,
les cascades douces et tout autre client.

Pour que l'auteur soit juste, **une écriture sur une table auditée envoie la portée**
même sans sécurité au niveau ligne : `_TableAccess._run` fait passer par
`Postgres.execute`, avec la portée de l'appelant ou celle du système, toute instruction
d'une table auditée qui ne commence pas par `SELECT` ou `EXPLAIN` ; une lecture reste en
un échange. Sans cela, l'écriture partirait sans réglage, et l'historique ne nommerait
personne, ou dans une transaction l'appelant de la dernière instruction qui en a envoyé un. Le prix est celui d'une
instruction sous sécurité au niveau ligne : hors transaction, trois échanges au lieu d'un
(« Le filtrage par propriétaire »).

L'historique mêle les lignes de tous les propriétaires : il se lit par
`history(key, system)`, généré pour chaque table auditée, ou
`Database.history(system, table, key)`, qui rendent les `limit` derniers changements (1000
par défaut), du plus récent au plus ancien, et s'écrivent au journal des contournements.
Une ligne changée plus de `limit` fois rend donc ses derniers changements, ceux qu'un
audit cherche d'abord, et pas ses premiers. Ils sont rangés par l'identifiant de
`__audit__`, qui croît d'un changement à l'autre d'une même ligne, puisque le verrou de la
ligne sérialise ses écritures. Le plus ancien en tête est écarté : avec la limite, il
cacherait les derniers changements d'une ligne très modifiée.
Le trigger range chaque changement sous `row_key`, le texte de la première colonne de la
clé (`->>` sur la ligne en JSON), que `readHistory` compare au `toString` de la clé
demandée : une clé UUID ou texte se retrouve, une clé numérique ou une date peut ne pas se
retrouver quand le texte de Dart diffère de celui de Postgres. Le générateur refuse
l'historique sur une table à clé de plusieurs colonnes.

**Une ligne peut avoir une durée de vie**, `expires: { after: 30d, from: deletedAt }` : une
ligne dont la date `from` est plus vieille que la durée est supprimée pour de bon, une
ligne dont `from` est nul n'expire jamais. La colonne `from` mène un index, que
`createSql` pose et que la vérification exige : sans lui, chaque lot de la purge
parcourrait toute la table. Quand la colonne accepte nul et ne mène rien d'autre (ni
propriétaire, ni référence, ni `indexed`), l'index est partiel, `WHERE "deleted_at" IS NOT
NULL` : il ne garde que les lignes qui peuvent expirer, souvent peu nombreuses à côté des
lignes vivantes, et la comparaison de la purge avec une date en découle. Une base dont la
table date d'avant cet index s'arrête au démarrage avec le `CREATE INDEX` à mettre dans
une migration du projet, `CREATE INDEX CONCURRENTLY` sur une grosse table. `DatabaseCapability.purgeExpired(system)` le
fait pour chaque table enregistrée avec les migrations, et pour l'historique au-delà de
son `keep`, par lots de mille lignes, chaque lot dans sa transaction pour ne jamais tenir
un verrou longtemps, et rend le nombre de lignes retirées par table (`__audit__:<table>`
pour un historique). Un lot de l'historique lit les changements d'une table par l'index
`__audit_table_at__` (`table_name, at`), que les tables de scribe posent, et sans ordre
(`historyPurgeSql`, `retention/expiry_purge.dart`) : rangé par `id`, Postgres parcourait la
clé de tout l'historique pour trouver les premiers changements expirés d'une table. Relevé
du 2026-10-24 sur le VPS, Postgres 17.11, deux millions de changements anciens d'une table
gardée des années et un million de changements récents d'une table gardée trente jours :
794 ms par lot rangé par `id`, 0,12 ms par l'index sans ordre. Le démarrage supprime
`__audit_at__`, l'ancien index sur la seule date ; une base dont l'historique est gros
construit `__audit_table_at__` au premier démarrage qui le pose, en bloquant les écritures sur
`__audit__` le temps de la construction. Rien n'appelle la purge tout seul : un projet qui
déclare une durée de vie déclare dans son dossier `*.alchemy` la tâche qui la tient
(`<cron>`, ici toutes les heures), dont le `run` nomme une fonction publique de premier
niveau de `lib/`.

```dart
Future<void> purgeExpiredRows(CronRun run) async {
  await DatabaseCapability.purgeExpired(run.system);
}
```

**Les données d'un compte s'exportent**, `Database.exportOwner(system, accountId)`, un
`Stream` de `(table, ligne)` : chaque table enregistrée avec les migrations qui a une
colonne propriétaire et une clé primaire, mille lignes à la fois, les pages suivant la clé
entière comparée comme une ligne (`(a, b) > ($2, $3)`). Un secret reste dehors, une colonne
chiffrée sort en clair, puisque la personne concernée la reçoit ; l'empreinte d'une
colonne `searchable` sort telle quelle et n'apprend rien. C'est le droit d'accès du RGPD ;
l'effacement passe par la suppression du compte, que les clés étrangères `ON DELETE
CASCADE` du propriétaire suivent. Une table partagée par un groupe n'est pas exportée par
ce chemin, ni une table qui tient un compte sans colonne propriétaire, comme celles de
`auth`.

## Le chiffrement des colonnes

**Une colonne se chiffre**, `encrypted: true` sur un `text`. La valeur est rangée
`fiber1.<clé>.<nonce, chiffré et tag en base64url>`, en AES-256-GCM, avec
`table.colonne` en données associées, et relue en clair. Le kit de `scribe/core` chiffre,
déchiffre et calcule l'index aveugle (`ColumnCipher` et `SearchIndexKey` de
`package:engine/kit.dart`, `core/kit.md`), si bien que l'écriture et la lecture d'une
valeur ne peuvent pas diverger ; `ColumnKeys` et `SearchKey` ne
gardent que leur poignée. Les clés viennent de
`ColumnKeys.use`, une liste `id:base64,id:base64` de clés de 32 octets aux identifiants
de 1 à 16 caractères (`[A-Za-z0-9_-]`), que `DatabaseCapability.open(encryptionKeys:)`
reçoit : la première chiffre, toutes déchiffrent, donc une rotation pose la nouvelle en
tête et garde l'ancienne tant qu'une valeur en dépend. Une colonne chiffrée n'a pas de
condition (deux chiffrements d'une valeur diffèrent), ne peut être ni clé, ni
propriétaire, ni unique, ni porter de règle ou de défaut, et la vérification refuse de démarrer
sans clé. Un chiffrement par `pgcrypto` dans Postgres est écarté : la clé passerait dans
chaque requête, donc dans les journaux de la base. Les clés partent avec les données lors
d'un changement d'hébergeur : sans elles, rien ne se relit.

**Une colonne chiffrée ne lit que du chiffré.** `pgDecrypt` refuse, par une `StateError`
qui nomme `table.colonne` et jamais la valeur, tout texte qui n'est pas
`fiber1.<clé>.<...>` avec un identifiant de clé valide, en plus d'une clé absente et d'un
tag faux ; la lecture de la ligne échoue avec elle, et la requête avec. Quiconque écrit
dans la base (un mot de passe volé, un dump restauré, un autre service sur le même
serveur) y poserait sinon un texte que l'application prendrait pour authentique. Rendre
chiffrée une colonne qui porte déjà des valeurs demande donc de les réécrire chiffrées par
le serveur, seul à tenir les clés, avant de la lire comme chiffrée.

**Un chiffré n'est pas lié à sa ligne.** Les données associées sont `table.colonne`, si
bien que quiconque écrit dans la base peut échanger les valeurs chiffrées d'une même
colonne entre deux lignes, et l'application les lit comme authentiques ; il ne peut ni en
forger une, ni la déplacer vers une autre colonne. Lier le chiffré à la clé de sa ligne
demanderait de connaître cette clé partout où une valeur se chiffre, et le code que
`scribe_cli` génère ne la connaît pas : `pgEncrypt(valeur, 'table.colonne')` et
`pgDecrypt(valeur, 'table.colonne')` ne reçoivent que la colonne ; le brouillon chiffre
avant l'insertion, quand la clé vient d'un défaut de Postgres et n'existe pas encore ; et
un setter de mise à jour chiffre une seule fois une valeur qu'un `where(...).update(...)`
écrit dans toutes les lignes qu'il atteint. Le faire suppose de changer le générateur :
passer au déchiffrement la clé de la ligne lue, tirer côté client la clé de chaque ligne
qui a une colonne chiffrée, et refuser une colonne chiffrée dans une mise à jour par
condition, ou la chiffrer ligne par ligne. Un format `fiber2.` le porterait, et `fiber1.`
serait alors refusé.

**Une colonne chiffrée se cherche par égalité**, `searchable: true` : la colonne
`<nom>_hash` porte un HMAC-SHA256 de la valeur sous la clé de recherche (`SearchKey.use`,
32 octets en base64, que `DatabaseCapability.open(searchKey:)` reçoit), avec
`table.colonne` devant la valeur pour qu'une même valeur ne relie pas deux colonnes. Le
brouillon et le setter écrivent les deux ensemble ; la colonne typée est un `BlindField`,
qui n'offre que `eq` et `isIn` sur l'empreinte. Avec `unique: true`, c'est l'empreinte qui
est unique. La base apprend quelles lignes partagent une valeur, jamais la valeur ;
l'égalité est exacte, donc l'application normalise d'abord. La clé de recherche est
distincte des clés de chiffrement ; la changer demande de réécrire chaque colonne
cherchable, et la vérification refuse de démarrer sans elle.

## Les vues

Une vue se déclare comme une table, sous la forme `view` ou `materializedView`, et se lit
avec les mêmes colonnes typées. Une vue simple est créée `WITH (security_invoker =
true)` : la sécurité au niveau ligne des tables qu'elle lit s'applique à l'appelant, et
la vérification refuse une vue sans cette option, qui lirait avec les droits de son
propriétaire. Une vue matérialisée garde ses lignes et n'a pas de sécurité au niveau
ligne, que Postgres ne sait pas lui appliquer : un appelant n'y lit rien, et elle se lit
par `unscoped(system)`. `refresh(system)` la recalcule, en `CONCURRENTLY` quand elle a une
clé, dont `createSql` pose l'index unique. Une vue ne s'écrit pas : son brouillon est
`Never`, et une mise à jour ou une suppression lève une `StateError`. La vérification contrôle
qu'elle existe et compare ses colonnes et leurs types, pas sa requête.

## Les migrations

```
migrations/
  v1/
    create_todos.sql
  v2/
    create_comments.sql
  v3/
    order_keys_by_time.sql
```

```sql
-- migrations/v1/create_todos.sql
CREATE TABLE todos (
  id uuid PRIMARY KEY DEFAULT scribe_uuidv7(),
  title text NOT NULL CHECK (btrim(title) <> ''),
  done boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
)
```

- **Les migrations d'un projet sont des fichiers `.sql` rangés par version**, dans
  `migrations/` à la racine du projet : `v1/`, `v2/`, `v3/` et ainsi de suite. Une version
  est le changement qu'une livraison apporte. Le SQL reste un fichier qu'un éditeur
  colore et que `psql -f` joue seul. Les tables de scribe lui-même ne sont pas des
  migrations : le kit de `scribe/core` écrit, par propriétaire, des instructions qui se
  rejouent sans rien changer sur une base qui les tient (`ownTablesOf(owner)`,
  `.claude/scribe/core/kit.md`, « Les tables de scribe »), et
  `DatabaseCapability.migrate()` les lance à chaque démarrage, sans rien
  enregistrer dans `__migrations__`.
- **`Migrations.read('migrations')` lit le dossier au démarrage**
  (`evolution/migrations/migrations.dart`) et rend une `Migration` par version, nommée
  d'après son dossier (`v1`), dans l'ordre des numéros (`v10` après `v9`). Les fichiers
  d'une version se suivent dans l'ordre de leur nom et sont joints par une ligne qui ne
  porte qu'un point-virgule, si bien qu'un fichier n'a pas à finir sa dernière instruction
  par un point-virgule et qu'un commentaire `--` sur sa dernière ligne n'avale pas le
  séparateur ; la version tourne en une seule transaction, appliquée entière ou pas du
  tout. Les lignes vides en fin de fichier ne comptent pas dans l'empreinte, donc une
  version d'un seul fichier a l'empreinte du texte de ce fichier. Un nom qui commence par
  un point (`.DS_Store`) est ignoré.
- **Le dossier se lit depuis le répertoire de travail** : la racine du projet sous `scribe
  dev`, `scribe db` et `dart test`, et `/` dans l'image de `scribe build`, dont le
  `Dockerfile` copie le dossier dans `/migrations/` quand il existe
  (`scribe_cli/production.md`). Lire au démarrage est un choix de l'auteur : générer des
  constantes Dart dans `lib/gen/` depuis les fichiers garderait un exécutable seul, et
  c'est écarté pour que le SQL reste des fichiers que le serveur lit tels quels. Le prix
  est que l'image porte le dossier, et qu'un serveur lancé ailleurs qu'à sa racine ne
  trouve pas ses migrations : `Migrations.read` lève alors une `MigrationError` qui nomme
  le dossier et le répertoire de travail.
- **Un dossier mal formé arrête le démarrage** par une `MigrationError.folder` qui nomme le
  chemin et la correction : un dossier absent, une entrée de `migrations/` qui n'est pas
  `v` suivi d'un numéro sans zéro en tête, un numéro sauté (`v1` et `v3` sans `v2`), un
  fichier d'une version qui n'est pas `.sql`, une version sans fichier, un fichier vide, et
  un lien, fichier ou dossier, pour que ce qui tourne soit ce que le projet contient.
- **Chaque propriétaire enregistre les siennes** par `Migrations.register(propriétaire,
  liste, tables: [...])`, et un second enregistrement du même propriétaire lève une
  `MigrationError`. Le serveur généré enregistre `Migrations.read('migrations')` sous
  `app`, avec les tables du projet (`projectTables`), quand le projet a un dossier
  `migrations/`, et une liste vide avec ces mêmes tables sinon : un projet qui déclare
  une table sans avoir encore écrit de version voit son démarrage refusé tant que la
  table manque, au lieu de servir des requêtes qui tomberaient. Le mécanisme reste ouvert à
  tout propriétaire : un paquet peut enregistrer sa propre liste à côté de celle du projet.
  Les capacités de scribe, elles, n'enregistrent pas de migrations mais leurs tables, en
  s'ouvrant, chacune par sa `registerTables` (`mail`, `storage`, `auth`, `queue`, `cron`),
  qui appelle `Migrations.registerOwn` et qu'un second appel laisse en place ; le serveur
  passe par `ServerMigrations` (`server/server_migrations.dart`), et le programme de
  `scribe db` par la même classe sans rien ouvrir (`scribe_cli/database.md`).
  `DatabaseCapability.migrate()` crée d'abord, sous le verrou des migrations, les tables
  de scribe (`database` : `__audit__` et la fonction `scribe_uuidv7()`, `trigger` : la
  file des réactions, puis celles de chaque capacité enregistrée), chaque propriétaire dans
  sa transaction, sans rien enregistrer : une base à laquelle manque une table ou une
  fonction la reçoit à son démarrage suivant. Il joue ensuite les migrations dans l'ordre
  des enregistrements et de chaque liste, si bien qu'une migration du projet peut viser
  `__accounts__`, puis vérifie les tables déclarées et installe la capture des
  changements.
- **Le numéro d'une migration est sa place dans la liste**, la première valant 1, donc
  celui de son dossier pour un projet. Le serveur joue toutes les versions que la base n'a
  pas enregistrées, de la plus basse à la plus haute : une base restée en `v1` quand le
  projet en est à `v3` joue `v2` puis `v3`, et une base déjà en `v3` ne joue rien. Jouer
  seulement la dernière laisserait une base qui a manqué une version sans les tables de
  celle-ci. Une version s'ajoute après la dernière, et ne se modifie, ne se retire ni ne
  se renumérote jamais : une version modifiée change d'empreinte, une version retirée de la
  fin laisse en base un numéro que la liste ne porte plus, et les deux arrêtent le
  démarrage par une `MigrationError` qui nomme la migration appliquée.
- **Chaque migration tourne dans une transaction avec la ligne qui l'enregistre** dans
  `__migrations__` (`owner`, `version`, `name`, `checksum`, `applied_at`), donc elle est
  appliquée et enregistrée, ou ni l'un ni l'autre. Son SQL part en protocole simple, si
  bien que plusieurs instructions se suivent. Une migration déjà appliquée dont le SQL a
  changé arrête le démarrage, d'après l'empreinte SHA-256 enregistrée.
- **Un verrou consultatif** fait qu'une seule instance les joue quand plusieurs démarrent
  ensemble. Les autres le demandent par essais, toutes les 250 ms
  (`pg_try_advisory_lock`), jusqu'à 30 minutes : attendre dans `pg_advisory_lock`
  laisserait une transaction ouverte, qu'un `CREATE INDEX CONCURRENTLY` attendrait à son
  tour, et Postgres couperait l'une des deux pour interblocage.
- **Une migration n'a pas la limite de temps des requêtes** : `statement_timeout` est levé
  pour elle, et le pilote l'attend jusqu'à un jour, puisqu'une modification d'une grosse
  table prend son temps et qu'une migration coupée ne fait que recommencer au démarrage
  suivant. Elle garde `lock_timeout` : une migration qui attend un verrou fait échouer le
  démarrage plutôt que de bloquer toutes les requêtes derrière elle.
- **Une migration peut tourner hors transaction**, `Migration.concurrently(nom, 'CREATE
  INDEX CONCURRENTLY IF NOT EXISTS ...')`, une seule instruction, pour construire un index
  sur une table pleine sans bloquer ses écritures. Dans un projet, c'est un fichier
  `*.concurrently.sql`, seul dans son dossier : joint à d'autres fichiers, la partie en
  transaction serait validée avant lui et rejouée après un démarrage interrompu. Elle est
  enregistrée une fois son instruction réussie, donc un démarrage interrompu entre les deux
  la rejoue, d'où `IF NOT EXISTS`. Un index dont la construction a échoué reste en base,
  marqué invalide, et `IF NOT EXISTS` le prendrait pour construit : avant une telle
  migration, le migrateur supprime les index invalides du schéma, ce qu'il peut faire
  puisqu'il tient le verrou.
- **Une migration ne laisse rien sur le pool.** Son SQL peut changer sa session (un
  script de `pg_dump` pose `search_path`, un autre ferait `SET ROLE` ou `SET
  fiber.scope`), et rendue au pool, cette connexion passerait ces réglages à la requête
  suivante, `fiber.scope` à `system` compris. Un lancement de `Migrator.run` qui applique au
  moins une migration ferme donc sa connexion au lieu de la rendre, qu'il aboutisse ou
  qu'une migration lève : une migration hors transaction lève `statement_timeout` pour la
  session, et rendue après l'échec d'une migration suivante, la connexion servirait des
  requêtes sans limite de temps. Il remet aussi après chaque migration le `search_path`
  qu'elle avait trouvé, réglé pour la session même dans sa transaction (un `SET` y survit au
  `COMMIT`), si bien que son enregistrement et la migration suivante restent dans le schéma
  du serveur. Un autre réglage reste valable pour les migrations suivantes du même lancement,
  qui partagent la connexion : une connexion par migration les isolerait, au prix d'une
  ouverture de connexion chacune. Un lancement qui n'applique rien rend sa connexion, si
  bien qu'un démarrage ordinaire ne paie rien.
- **Le lancement vit dans `scribe/core/services`** (`POSTGRES_MIGRATE`, voir
  `.claude/scribe/core/services.md`) : `Migrator.run` passe les migrations à
  `PostgresPoolHandle.migrate`, écrit au journal chaque migration qui commence et chaque
  index invalide supprimé, et traduit `PostgresMigrationChanged` et
  `PostgresMigrationMissing` en `MigrationError`. `Migration.checksum` reste la même somme
  SHA-256 que le service calcule.
- **Les migrations restent du SQL relu et commité à la main.** Une migration tirée du
  modèle et jouée seule confondrait un renommage avec une suppression suivie d'un ajout, et
  une migration qui touche des données reste une décision ; la vérification du schéma tient
  lieu de typage. `DatabaseCapability.differences(schemas)` rend les écarts sans rien
  changer, et `MigrationDraft.of(differences)` les sépare : le SQL de chaque écart d'un
  côté (`sql`), ce qui demande une décision (`notes`) de l'autre. Son `file` est le texte
  du fichier `.sql`, le SQL tel quel, barres obliques inverses et dollars compris, avec un
  saut de ligne final. `scribe db draft <nom>` l'appelle contre la base de développement
  migrée et l'écrit dans `migrations/v<suivant>/<nom>.sql` (`cli/lib/src/tool/commands/backend/db/`).
- **Le SQL reste celui que tout Postgres géré accepte** : pas d'extension qui manque à RDS
  ou à Cloud SQL, pas de fonction propre à un hébergeur, pas de rôle dont une table
  dépendrait. Les seules extensions que scribe crée sont celles qu'une déclaration demande,
  `btree_gist` pour une exclusion, que le rôle du serveur doit pouvoir créer (posséder la
  base ou y avoir `CREATE`). `__migrations__` part avec le dump, donc une base restaurée
  ailleurs sait où elle en est et le serveur ne rejoue rien.

## La vérification du schéma

Le modèle et la migration décrivent la même table, et rien d'autre ne garantirait qu'ils
disent la même chose. `DatabaseCapability.migrate()` appelle `verify` sur les tables
enregistrées, qui lit le catalogue de Postgres et compare. Les requêtes, les copies
temporaires et ce que leurs réponses veulent dire sont écrits par le kit de `scribe/core`
(`SchemaVerification`, `.claude/scribe/core/kit.md`, « La vérification d'une base »),
: `differencesOf`
(`evolution/verification/verification.dart`) lance les instructions de chaque étape sur le
pool, écrit les avertissements au journal et rend les différences. Les contrôles portent
d'abord sur le serveur, le rôle qui tient la sécurité au niveau ligne puis les clés de
chiffrement et de recherche, puis sur chaque table dans cet ordre : son existence, ses
colonnes, l'index de chaque colonne de tête, les cascades douces, l'historique, la clé
primaire, les clés étrangères, les règles du catalogue, les énumérations ; une vue n'a
que le sien, et une table absente s'arrête à cette seule différence. Une vérification lit
et ne change rien.

Sont comparés l'existence de la table, ses colonnes, leur type tel que `format_type` le
nomme et `NOT NULL`, la clé primaire, les clés étrangères, les valeurs de chaque énumération
de Postgres, l'index qui mène chaque référence et la colonne propriétaire, les triggers de
l'historique et des cascades douces, ce que le modèle déclare au-delà du type (unicité,
défaut, règle `CHECK`, collation, exclusion), la sécurité au niveau ligne et ses
politiques, et une colonne que le modèle ignore quand elle refuse `NULL` sans défaut,
puisque chaque insertion échouerait. Postgres range un défaut ou une règle dans ses propres
mots (`'open'::text`, `CHECK ((count >= 0))`), donc une copie temporaire de la table les
prend dans une transaction, et la copie et la table sont relues de la même façon ; une
comparaison de textes normalisés à la main est écartée, puisque chaque version de Postgres
peut écrire un défaut autrement. La comparaison ne va que dans un sens : ce que le modèle
déclare doit exister en base, et ce que la base ajoute sans que le modèle le dise ne casse
rien de ce qu'il suppose.

Deux écarts sont acceptés avec un avertissement. Le premier est un écart de défaut : une
colonne `uuid` dont la base donne `gen_random_uuid()` quand le modèle dit `scribe_uuidv7()`.
Une table créée avant `scribe_uuidv7()` porte le premier, et les deux donnent une clé
valide ; refuser l'écart arrêterait au premier démarrage après une mise à jour de scribe
tout projet dont une table date d'avant, pour des clés qui ne sont que moins bien rangées.
La vérification écrit à la place un avertissement (`database:verify`) qui nomme la table et
la colonne et donne l'`ALTER TABLE ... SET DEFAULT scribe_uuidv7()` à mettre dans une
migration du projet, comme le fait la version `v3` de l'exemple. Une colonne sans défaut, ou
avec un autre, reste un écart.

Le second est une sécurité au niveau ligne dont les politiques comparent le propriétaire
ou le membre en texte, `"owner_id"::text = current_setting('fiber.owner', true)`, là où le
modèle compare dans le type de la colonne. Une base migrée avant la comparaison typée les
porte, écrites par une migration publiée qui ne se réécrit jamais ; elles gardent les
mêmes lignes, seulement par un parcours de table. Quand les politiques de la table ne sont
pas celles du modèle et que la table a exactement leur forme en texte
(`TableSchema.textRowSecuritySql`, posée sur une seconde copie temporaire,
`__text_<table>`), la vérification écrit un avertissement (`database:verify`) avec la
table et les `DROP POLICY` puis `CREATE POLICY` du modèle, pour une migration du projet,
au lieu d'arrêter le démarrage. Refuser l'écart arrêterait, à la première mise à jour de
scribe, chaque projet qui a une table possédée ou partagée, pour une lenteur. Réécrire les
politiques au démarrage est écarté : une vérification lit et ne change rien, et le
changement d'une base reste une migration relue. Aucune table de scribe ni de l'exemple
n'est possédée ou partagée, donc scribe n'a pas de migration à ajouter pour elles.

Une différence arrête le démarrage avec une `SchemaMismatchError`, qui nomme chaque écart
et donne le SQL qui le fermerait : le `CREATE TABLE` d'une table absente, l'`ALTER TABLE
... ADD COLUMN` d'une colonne manquante, l'`ALTER TYPE ... ADD VALUE` d'une valeur
d'énumération. Ce SQL est à relire puis à copier dans une nouvelle migration, jamais joué
tout seul. `todoTable.schema.createSql`, que le kit écrit, donne les instructions qui créent une
table neuve, pour écrire sa première migration : les types, la table, les index, les
cascades douces, l'historique et la sécurité au niveau ligne.

## Les réactions aux changements d'une table

Une table générée réagit à ses lignes créées, modifiées ou supprimées, sans que le projet
écrive de SQL. Le code vit dans `reaction/`.

```dart
// main.dart, appelé depuis init
void orderReactions() {
  Database.orders
    ..onCreated((change) => Queue.receipts.push(Receipt(orderId: change.row.id)))
    ..onUpdated((change) async {
      if (change.changed((o) => o.status) && change.after.status == OrderStatus.paid) {
        await Queue.invoices.push(Invoice(orderId: change.after.id));
      }
    })
    ..onDeleted((change) => invoice.remove([change.row.id]));
}
```

**Déclarer.** Les réactions se déclarent sur la table, dans une fonction qu'`init` appelle,
avant `DatabaseCapability.migrate`, qui les installe puis en refuse toute nouvelle par une
`StateError`. Une par sorte et par table : une seconde lève une `DuplicateDeclarationError`,
et c'est ce qui l'identifie sans nom, stable d'une version à l'autre. La table est une table
du projet de 51 caractères au plus, pour que sa fonction `__trigger_<table>__` tienne dans
les 63 octets d'un nom ; une vue, une table du serveur (`__...__`) ou un nom trop long lèvent
une `ArgumentError`. Un `TableClient` construit avec `watcher:` y ajoute un observateur,
qui reçoit chaque changement des trois sortes à côté de la réaction déclarée à chacune, sans
occuper sa place : c'est par lui que le temps réel d'une table annonce ses changements
(`backend/capabilities/storage/database.md`, « Le temps réel d'une table »). Il s'installe
avec les réactions, donc la table se construit avant `migrate`, ce que fait la liste des
tables des migrations. Un observateur qui lève fait échouer le changement comme une
réaction quand une réaction l'attend aussi, et le changement est rejoué ; sinon le
changement est déjà supprimé, et l'échec n'est qu'une ligne du journal. La réaction prend le changement entier ; une mise à jour la déclenche
dès qu'une colonne change, et `change.changed((o) => o.status)` dit laquelle, en comparant
les valeurs par leur contenu. Une mise à jour qui ne change rien n'est pas enregistrée.

| Changement | Champs |
| --- | --- |
| `CreatedRow<T>` | `id`, `at`, `system`, `row` |
| `UpdatedRow<T>` | `id`, `at`, `system`, `before`, `after`, `changed((o) => o.champ)` |
| `DeletedRow<T>` | `id`, `at`, `system`, `row`, la ligne telle qu'elle était |

`id` est le numéro du changement, unique et croissant, la clé qui fait le travail une seule
fois ; `at` le début de la transaction qui l'a fait, en UTC ; `system` la preuve
`trigger:<id>`. La ligne est relue par le lecteur généré de la table, les `numeric` copiés
en texte par la capture comme par une lecture.

**La capture.** `installCaptures` écrit pour chaque table la fonction
`__trigger_<table>__()`, qui copie la ligne en `jsonb`, et le trigger
`__trigger_row__`, `AFTER ... FOR EACH ROW`, sur les seules sortes qui ont une réaction. Le
changement entre dans `__trigger_outbox__` dans la même transaction que l'écriture : rien
de ce qui est validé n'est manqué, quel que soit le code qui a écrit, et rien de ce qui est
annulé n'est vu. La fonction, son corps et le trigger sont écrits par le kit de
`scribe/core` (`CaptureSql`, `.claude/scribe/core/kit.md`, « Les captures des
réactions »). Une sorte qu'aucune version ne déclare avec une réaction, celle que seul
l'observateur du temps réel attend (`Capture.followed`), n'est copiée que tant que la
séquence `__follow_<table>__` tient un moment à venir, en secondes depuis 1970 : la
fonction la lit avant de copier la ligne, et la séquence se lit hors du snapshot, donc
sous n'importe quel niveau d'isolation (`backend/capabilities/storage/database.md`, « Ce
que coûte une écriture »). La fonction porte le nom de la table plutôt que `TG_TABLE_NAME`, qui vaut
le nom de la partition sur une table partitionnée ; elle compare une mise à jour sur les
deux lignes déjà copiées, et tourne avec `search_path = pg_catalog, pg_temp`, la boîte
d'envoi nommée avec son schéma, pour qu'un objet de même nom placé en tête d'un chemin ne
la remplace pas. Tout est du PL/pgSQL sans extension, qui part avec le dump.

**La livraison.** Sur chaque instance, une boucle que `DatabaseCapability.start()` lance
prend jusqu'à 50 changements dus par `UPDATE ... FROM (SELECT ... FOR UPDATE SKIP
LOCKED)`, les réserve quinze minutes (`claimed_until`) et compte la tentative, lance leurs
réactions ensemble, puis supprime en une instruction (`DELETE ... WHERE id = ANY($1)`)
les changements dont la réaction a réussi, chaque instruction de la boîte d'envoi en un
aller-retour par `internalSql`. Un changement dont seul un observateur est prévenu (une
sorte qu'aucune réaction ne déclare, sur une table en temps réel) est supprimé par
l'instruction qui le prend, un `DELETE ... RETURNING` dans la même requête que la
réservation des autres : une écriture et un aller-retour au lieu de deux. Il est annoncé
une fois et jamais rejoué ; un observateur qui lève sur lui est écrit dans le journal
(`watcher failed, change dropped`), et une instance qui s'arrête entre la prise et
l'annonce le perd, comme le temps réel perd un événement que Valkey refuse. Deux
instances ne prennent jamais le même. Elle enchaîne les lots pleins, attend une
demi-seconde (`Reactions.interval`) après un lot partiel, et après un échec de la base
une attente qui double jusqu'à trente secondes. Une écriture du serveur coupe cette
attente : `_TableAccess.execute`, après chaque écriture réussie, et `unscopedSql`, après
chaque instruction qui n'est pas un `SELECT`, appellent `Reactions.written`, qui réveille
la boucle tout de suite hors transaction, et au `COMMIT` de la transaction la plus
externe sinon (`ZoneTransaction.whenCommitted`), jamais pour une transaction annulée.
L'instance qui écrit livre donc son changement dès qu'il est lisible, en quelques
millisecondes ; plusieurs réveils pendant un tour n'en ajoutent qu'un. Seules réveillent
les tables capturées et celles qu'une table capturée référence par une clé qui la
change (`CASCADE`, `SET NULL`, `SET DEFAULT`), pour qu'une écriture sur une table que
rien ne regarde ne coûte pas une réservation. Une écriture faite hors du serveur, par
`psql` ou un autre programme, attend toujours la demi-seconde. Une réaction qui lève rend sa réservation, garde l'erreur
(`last_error`, 2000 caractères au plus) et repousse le changement de dix secondes, le
double à chaque échec, dix minutes au plus ; après six tentatives il est marqué en échec
(`failed_at`), journalisé en erreur, et attend `Database.retryFailedChanges(system)`. Une
instance arrêtée au milieu d'une réaction laisse sa réservation expirer : une réaction
peut tourner deux fois, d'où la clé `id`. `Database.changeBacklog()` rend le nombre de
changements en attente, compté jusqu'à 100 000, le moment du plus ancien et le nombre de
changements en échec ; un projet qui veut l'exposer écrit la route.

**L'installation** aligne le catalogue sur les déclarations, dans une transaction, sous un
verrou consultatif et `lock_timeout` à dix secondes. Elle n'écrit rien quand tout
correspond déjà, puisque créer un trigger verrouille la table contre les écritures ; elle
remet un trigger désactivé à la main ; une table absente arrête le démarrage. Chaque
installation inscrit ses couples table et sorte dans `__trigger_declared__`, et chaque
instance qui livre les réinscrit toutes les cinq minutes (`declarationRefresh`) : pendant
un déploiement progressif, deux versions partagent la base, et cette table dit à chacune
quelles réactions l'autre déclare encore ; sa colonne `reacted_at` dit quand une version a
déclaré le couple avec une réaction pour la dernière fois, nulle pour un couple que seul un
observateur attend, si bien qu'une sorte qu'une version attend avec une réaction reste
capturée entière pour toutes. L'installation crée la séquence de suivi d'une table dont
une sorte n'est copiée que suivie, et supprime celle qu'aucune de ses captures ne lit plus,
sauf pour une table qu'une autre version capture seule. Une installation ne fait qu'élargir ; un couple
n'est oublié qu'au bout d'un jour sans déclaration (`declarationLease`), et alors sa capture
sort du trigger et ses changements en attente sont supprimés, avec l'avertissement
« changes no release reacts to any more, deleted ». Les noms `__trigger_...` et
`__follow_...` sont réservés.

**Ce qui échappe à la capture.** `TRUNCATE` ne passe pas par `onDeleted`, puisqu'il ne
visite pas les lignes. Un trigger ne se déclenche pas sous `session_replication_role =
replica` (`pg_restore --disable-triggers`) ou `DISABLE TRIGGER`, que l'installation défait
au démarrage suivant ; scribe n'offre pas de moyen d'écrire sans déclencher. Une réaction
`onUpdated` qui écrit dans sa propre table se redéclenche dès que l'écriture change une
colonne, et vérifie `change.changed` avant d'écrire.

**Ce qui est écarté.** Passer par une file : la ligne entière sortirait de Postgres, avec
ses mots de passe hachés et ses jetons, une file s'arrête à 256 Kio quand une ligne de 300
Kio arrive entière ici, et la boîte d'envoi est à la fois le registre des changements et la
file de leurs réactions, sans dépendance de la base vers les files. `NOTIFY` pour réveiller
la livraison : à la validation, il prend un verrou global qui sérialiserait chaque écriture
sur une table surveillée ; le réveil par l'instance qui écrit couvre les écritures du
serveur sans ce verrou, et seule une écriture venue d'ailleurs attend la boucle. Les triggers au niveau de l'instruction, que Postgres refuse sur
un trigger à plusieurs événements, alors qu'un backend écrit surtout une ligne à la fois.
La réplication logique : `wal_level = logical`, un réglage propre à chaque hébergeur, un rôle
de réplication, et un slot qui retient le WAL tant que personne ne le lit. Un filtre de
colonnes sur `onUpdated` et une réaction nommée, que `change.changed` et l'identité par
table et par sorte rendent inutiles.

## Ce qui part avec les données

Un changement d'hébergeur se fait par un `pg_dump` et un `pg_restore --no-owner` sous le
rôle du serveur, une copie des fichiers et un changement d'adresse. `scribe db dump` et
`scribe db restore` jouent ces deux étapes avec les programmes de Postgres de la machine,
au format personnalisé et sous le rôle de `DATABASE_URL`, et `scribe bucket copy` copie
les fichiers d'un seau à l'autre (`cli/lib/src/tool/commands/backend/db/postgres_tools.dart`). Côté Postgres, partent
avec le dump :

- `__migrations__`, qui dit à la nouvelle base ce qui a déjà été joué ;
- `__audit__`, l'historique ;
- `__trigger_outbox__` et `__trigger_declared__`, avec les fonctions et les triggers de
  capture, et les séquences `__follow_<table>__`, dont la valeur restaurée est un moment
  passé, si bien que la nouvelle cible ne capture une sorte suivie que lorsqu'un client
  la suit à nouveau : les changements validés dont la réaction n'a pas encore réussi sont livrés sur
  la nouvelle cible, ceux en échec y attendent `retryFailedChanges` ; une restauration avec
  `--disable-triggers` ne déclenche rien, ce qui est voulu, puisque ces changements ont
  déjà eu lieu ;
- les politiques de sécurité au niveau ligne, qui ne lisent que des réglages de session ;
- les énumérations et les types composés, avec les tables qui les utilisent.

Les clés de chiffrement et la clé de recherche ne sont pas dans la base, et se recopient
avec l'environnement.

## Ce qui reste ouvert

- **Une autorité de certification n'a jamais été exercée contre le TLS d'un hébergeur
  réel** : le test passe par un relais qui termine le TLS devant la base de test.
- **Le socket Unix n'a jamais été ouvert par le connecteur de Cloud SQL** : le test passe
  par un relais local vers la base de test.

## Les tests

`test/src/clients/postgres/` reproduit `clients/postgres/`, sauf les
tests du schéma, sous `schema/`. `test/src/capabilities/storage/database/database_capability_test.dart`
exerce la façade, et `test/src/http/middleware/request_scope_middleware_test.dart` la
portée de chaque requête et l'appelant que l'authentification y inscrit.

Les tables viennent de `test/src/clients/postgres/models/scribe.yaml`, avec les types que
nomment ses `of` dans `everything.dart` et `shop.dart`, dont le code généré est écrit par
`scribe_cli` et commité (`backend/capabilities/storage/database.md`, « Les tables de
scribe ») ; `support/postgres_relay.dart` relaie une connexion, d'un port local ou d'un socket
Unix, vers la base de test, en changeant au besoin sa session ou en terminant son TLS, et
compte les échanges que le serveur termine ; `support/shop_database.dart` migre les tables de
la boutique dans le schéma que `TestDatabase` ouvre pour chaque fichier. `everything` porte
une colonne de chaque famille de types : sa table est créée par son propre `createSql`, la
vérification la trouve conforme, et chaque valeur revient telle qu'elle a été écrite, `numeric`
exact compris.

Les tests qui atteignent Postgres lisent `DATABASE_TEST_URL` (et
`DATABASE_TEST_DIRECT_URL` derrière un pooler) par `TestDatabase`, qui crée un schéma neuf
par fichier, et échouent au lieu d'être sautés quand elle manque. Ils tournent un fichier à
la fois (`dart_test.yaml`, `concurrency: 1`), sous le rôle `backend_app`.
