# Les capacités, la famille `capabilities/`

`lib/src/capabilities/` porte ce qu'un projet déclare et que le serveur généré ouvre,
publié par `package:fiber_scribe_backend/capabilities.dart`. Les capacités se rangent par famille, un
dossier par famille et un sous-dossier par capacité, et `shared/` porte ce que plusieurs
partagent. Ce fichier dit le modèle commun, la déclaration dans le dossier `*.alchemy`, le
bâtisseur et le client, puis résume les capacités qui ont leur propre fichier :

| Famille | Capacités | Fichiers |
| --- | --- | --- |
| `security/` | `auth/`, les comptes | `backend/capabilities/security/global.md`, puis `backend/capabilities/security/auth/global.md` |
| `storage/` | `database/`, `cache/`, `bucket/` (les fichiers) | `backend/capabilities/storage/global.md`, puis `database.md`, `cache.md`, `bucket.md` |
| `primitives/` | `cron/`, `queue/` | `backend/capabilities/primitives/global.md`, puis `cron.md`, `queue.md` |
| `messages/` | `sms/`, `smtp/` | `backend/capabilities/messages/global.md`, puis `sms.md`, `smtp.md` |
| `realtime/` | le temps réel | `backend/capabilities/realtime.md` |
| `shared/` | ce que plusieurs capacités partagent | `backend/capabilities/shared.md` |

Le regroupement par famille garde chaque capacité entière dans son sous-dossier, avec son
arbre intérieur : un `gen/` reste à côté de sa bibliothèque, comme le générateur de
`scribe_cli` le suppose. Les tables de scribe sont les seules déclarations qui restent en
YAML : chacune vit dans un `scribe.yaml` à côté de son `gen/`
(`capabilities/security/auth/tables/`, `capabilities/storage/bucket/index/`), que le
générateur de `scribe_cli` trouve par son adresse `package:`. Les programmes que
`scribe_cli` écrit (`scribe doctor`, `scribe db`, la copie des fichiers) importent quelques
bibliothèques de scribe par leur chemin : un déplacement se vérifie par la suite de tests
de `scribe_cli`, que l'analyse seule ne voit pas.

## Déclarer ce qu'un projet utilise

Un projet déclare chaque chose qu'il utilise dans son dossier `*.alchemy`, des fichiers texte posés à
sa racine sous `proj/`, commité avec lui et qu'alchemy écrit (`scribe_cli/manifest.md`,
`scribe_cli/scribe_xml.md`). Le markup `<capabilities>` dit quelles capacités sont allumées,
la base de données l'étant toujours, et chaque membre d'une capacité est un élément de son
`<capability>`, nommé en lower camel case : `<table>`, `<email>`, `<sms>`, `<queue>`,
`<cron>`, `<cache>`, `<bucket>`, `<family>` et `<role>`, chaque liste d'un membre en élément
au pluriel (« Les membres des capacités » de `scribe_cli/manifest.md`). Un projet qui a encore un `scribe.yaml` y passe à la première
écriture d'alchemy.

Le code que le fichier ne peut pas tenir, le `run` d'une tâche, le `handle` d'une file, le
`onSignUp` d'un rôle, est une fonction publique de premier niveau de `lib/` que le réglage
nomme ; un courriel ou un SMS est un gabarit qui écrit les champs de son modèle entre
doubles accolades. Les fichiers de ce dossier écrivent un membre dans son JSON, la forme
qu'alchemy envoie et que le journal garde (`DeclaredCron.fromJson`, `toJson`...), que la
base range en colonnes :

```json
{ "newsletters": { "model": "Newsletter", "handle": "sendNewsletter", "retries": 3 } }
```

avec, n'importe où dans `lib/`, la fonction que le membre nomme :

```dart
Future<void> sendNewsletter(QueueMessage<Newsletter> message) => send(message.data);
```

puis, n'importe où dans le projet :

```dart
await Smtp.welcome.send(member, to: MailAddress(member.email));
await Sms.loginAlert.send(member);
await Database.todos.find(id);
await Database.transaction(() async { ... });
await Queue.newsletters.push(newsletter);
await Bucket.avatars.upload(bytes, [userId], filename: 'me.png');
await Auth.user.signIn.password(email: email, password: password, device: device);
```

Le générateur de `scribe_cli` (`scribe_cli/manifest.md`, `scribe_cli/models.md`) écrit,
dans `lib/gen/capabilities/` du projet, un fichier et une classe par capacité allumée,
`Database`, `Smtp`, `Sms`, `Queue`, `Cron`, `Cache`, `Bucket`, `Realtime` et `Auth`, avec un
membre statique par déclaration, construit une fois à sa première lecture par la chaîne
du bâtisseur que ses réglages représentent :

```dart
static final SmtpClient<Member> welcome = SmtpClientBuilder<Member>('welcome')
  ..subject((data) => 'Bienvenue ${data.name}')
  ..text((data) => 'Ton compte est prêt.');
```

Le membre est typé par le client, `SmtpClient<Member>`, si bien qu'il n'offre que ce que
le code appelle en service ; le fichier généré importe, sous le préfixe de leur
bibliothèque, les modèles et les fonctions que le dossier `*.alchemy` nomme.

**Le nom.** Le nom d'exécution se tire du nom du membre : en snake case pour une table
(`orderItems` donne `order_items`, le modèle `OrderItem`), en kebab case pour tout le reste
(`welcomeEmails` donne la file `welcome-emails`, `todoDeleted` la famille `todo-deleted`,
`backOffice` le rôle `back-office`). Ce nom passe par les règles de chaque capacité
(longueur, caractères, suffixe `-dead` d'une file), vérifiées par le bâtisseur à sa
construction.

**Le bâtisseur et le client.** Chaque capacité a deux types, dans le même fichier
(`*_client.dart`, sauf `auth_client_builder.dart`) : le client, `XClient<T>`, qui porte ce
que le code appelle en service, et le bâtisseur, `XClientBuilder<T>`, qui l'étend et
n'ajoute que les réglages. Le code généré construit le bâtisseur, le règle en cascade et
le range dans un membre typé par le client, si bien que `Cache.stats.lifetime(...)` ou
`Queue.newsletters.retries(3)` ne compilent pas. Dart ne convertit pas un type en un autre
sans qu'on l'écrive : le bâtisseur est donc un sous-type du client, et la cascade, qui rend
le bâtisseur lui-même, se range telle quelle dans un membre du type du client.

| Bâtisseur | Réglages (bâtisseur) | Obligatoires | Vérifié par |
| --- | --- | --- | --- |
| `SmtpClientBuilder<T>` | `subject`, `text`, `html`, `tag`, `translation`, `attach`, `unsubscribe`, `sample` | `subject`, `text` | `send`, `preview` et `render` (`StateError`) |
| `SmsClientBuilder<T>` | `to`, `text` | `to`, `text` | `send` (`StateError`) |
| `QueueClientBuilder<T>` | `handle`, `handleBatch`, `retries`, `concurrency`, `batchSize`, `timeout`, `backoff`, `retryWhen`, `unique`, `debounce`, `rateLimit` | `handle` ou `handleBatch` | `QueueCapability.open` (`StateError`) |
| `CronClientBuilder` | `schedule`, `run`, `timeout`, `retry`, `catchUp`, `jitter`, `onFailure` | `schedule`, `run` | `CronCapability.open` (`StateError`) |
| `CacheClientBuilder<T>` | `lifetime` (15 jours), `earlyRefresh` (1) | aucun | scellé au premier appel |
| `BucketClientBuilder` | `public`, `private`, `accept`, `keepMetadata` | `public` ou `private`, `accept` | le premier appel (`StateError`) |
| `RealtimeClientBuilder<T>` | `replay` | aucun | |
| `AuthClientBuilder` | `onSignUp`, `admits`, `trustNewDevices`, `requireVerifiedEmail`, `emails`, `notices`, `phonePrefix`, `smsPerHour`, `smsText`, `rejectBreachedPasswords`, `requireMfa`, `totpIssuer`, `openId`, `muteNotice` | aucun | scellé par `AuthCapability.open` (`StateError`) |

Le constructeur d'un bâtisseur ne prend que le nom, que le code généré passe ; celui du
client est privé, si bien qu'un client ne naît que d'un bâtisseur. Un réglage passe par
la même `DeclarationSeal` partout : donné deux fois, il lève `DuplicateDeclarationError`,
donné après usage, une `StateError`. Un réglage obligatoire est une méthode, vérifiée là
où la déclaration sert pour la première fois.

L'état des réglages vit dans le client, en champs privés à la bibliothèque, puisque le
bâtisseur est dans le même fichier et les écrit. Ce que scribe relit en service passe par
des membres du client marqués `@internal` (`package:meta`), dont l'analyseur signale
l'usage hors du paquet `scribe`. Le cache et le stockage ne lisent leurs réglages que dans
leur propre fichier ; `ttl`, `beta`, `template`, `visibility`, `types` et `maxSize` restent
publics en lecture seule, puisqu'une route s'en sert (le `maxBodyBytes` d'une route de
l'exemple vaut `Bucket.attachments.maxSize.bytes`) et qu'aucun ne change la déclaration.

**La table, sans bâtisseur.** Une table est la seule déclaration sans bâtisseur ni
client : `ManifestTables.read` lit les `DeclaredTable` de la base en données
(`scribe_cli/manifest.md`, « Les tables »), et le générateur écrit le code final de la
table, que le projet interroge par `Database.todos`, un `TableClient` du modèle, avec son
schéma en valeur `TableSchema`. Rien ne construit de table à l'exécution : le runtime ne
porte aucune API de déclaration des tables, ni pour un projet ni pour scribe, dont les
tables sont dans des fichiers `scribe.yaml`. Garder un bâtisseur Dart des tables, lu dans
la source par `scribe_cli`, est écarté par choix de l'auteur : deux lecteurs des tables finiraient par diverger.

**L'annotation refusée.** Une fonction d'un projet encore annotée comme une déclaration
(`@cron`, `@database`...) est refusée à sa ligne avant toute lecture
(`annotationRefusals`, `scribe_cli/manifest.md`), reconnue à sa forme écrite, puisque
scribe ne porte aucune annotation de déclaration vers laquelle elle se résoudrait.

Deux formes sont écartées. Un seul type, que le code généré construit et que le membre
expose, laisse chaque route changer un réglage du membre généré, et ce réglage soit vaut
pour toute la flotte depuis une route, soit est refusé à l'exécution par
`DeclarationSeal`, ce que la compilation dit plus tôt avec deux types. Deux classes sans
lien, avec une méthode `build()` qui passerait du bâtisseur au client, demanderaient au
code généré d'écrire l'appel, et à chaque capacité de recopier son état d'une classe à
l'autre ; le sous-type ne coûte que d'accepter que le bâtisseur soit aussi un client.

`BucketClient` déclare une sorte de fichier : le gabarit de sa clé, dont chaque
`{paramètre}` se remplit dans l'ordre des arguments, sa visibilité, ses types et sa taille.
Un arbre de dossiers déclarés (des nœuds et des feuilles) est écarté : une déclaration
par sorte de fichier se nomme et s'appelle comme les autres capacités, et l'imbrication
s'écrit dans le gabarit (`contracts/{userId}/{documentId}`). `list` et `removeAll` prennent
les premiers arguments seulement et parcourent le dossier qu'ils désignent
(`KeyTemplate.prefix`). Deux déclarations ne commencent jamais par le même premier segment,
sauf avec le même gabarit, ce qu'un changement de visibilité demande : leurs clés ne
peuvent pas se rencontrer.

**Les classes de capacité.** Ce que toutes les déclarations d'une capacité partagent vit
sur une classe statique de scribe, `DatabaseCapability`, `SmtpCapability`, `SmsCapability`,
`QueueCapability`, `CronCapability`, `CacheCapability`, `BucketCapability`,
`RealtimeCapability` et `AuthCapability`. Ce que scribe déclare lui-même y vit aussi : les
files du courriel et des SMS (`SmtpCapability.queue`, `SmsCapability.queue`), la table de
l'index des fichiers (`BucketCapability.objects`), et les tâches `AuthCapability.sweep` et
`BucketCapability.reconciliation`, comme les rappels que reçoivent les tâches, le courriel
et les comptes (`CronCapability.onFailed`, `SmtpCapability.onSent`,
`AuthCapability.onSignedIn`...).

**Trois endroits pour les membres statiques.** Le générateur range chaque membre d'une
classe de capacité selon qui l'appelle, et les listes vivent une seule fois, dans
`cli/lib/src/generation/code/dart_capability.dart`, que ce tableau résume :

| Capacité | `lib/gen/` (le code du projet en service) | `test/gen/capabilities/<capacité>.dart` (les tests) | `.scribe/` seulement (le serveur généré) |
| --- | --- | --- | --- |
| database | les tables ; `transaction`, `serializable`, `inTransaction`, `unscopedSql`, `history`, `purgeExpired`, `estimatedRows`, `refresh`, `changeBacklog`, `retryFailedChanges`, `exportOwner` | `DatabaseTesting.registerModels`, `tables`, `registerMigrations` | `open`, `migrate`, `start`, `close` ; `verify` et `differences` restent sur `DatabaseCapability` |
| smtp | les gabarits ; `unsuppress` | `SmtpTesting.fake`, `reset` | `open`, `openWith`, `close`, `queue` |
| sms | les gabarits | `SmsTesting.fake`, `reset` | `open`, `openWith`, `close`, `queue` |
| queue | les files ; `status` | `QueueTesting.fake`, `drain`, `reset` | `open`, `openWith`, `start`, `close` |
| cron | les tâches ; `states`, `pause`, `resume`, `trigger`, `find` | aucun | `open`, `start`, `close` |
| cache | les caches | `CacheTesting.useMemory` | `open` |
| bucket | les dossiers | `BucketTesting.useMemory`, `reset` | `open`, `openWith`, `close` |
| realtime | les familles | `RealtimeTesting.useMemory` | aucun : le bus s'ouvre à son premier usage |
| auth | les rôles ; `refresh`, `signOut`, `signOutEverywhere`, `ban`, `unban`, `changeRole`, `onRoleChanged`, `deleteAccount`, `requestEmailVerification`, `verifyEmail` | aucun | `open`, `sweep`, `authentication`, `close` |

Les classes de `test/gen/` portent le suffixe `Testing` : un test importe à la fois
`lib/gen/` et `test/gen/`, et les noms courts sont pris par `lib/gen/`, `TestDatabase`
par `package:fiber_scribe_backend/testing.dart`. Le serveur généré, lui, n'importe rien de `lib/gen/` pour
ouvrir ou fermer : `ScribeServer` appelle les classes de capacité, et `.scribe/app.dart` ne lit
de `lib/gen/` que les membres de `Queue`, de `Cron` et de `Auth`, qui vont à
`QueueCapability.open`, `CronCapability.open` et `AuthCapability.open`.

**Ce qui a été écarté.**

- **La forme minuscule en instance** (`smtp.welcome.send(...)`, un objet `smtp` global
  dont chaque déclaration serait un getter) : elle demande une instance par capacité et
  fait passer chaque appel par une indirection, sans rien apporter à la lecture.
- **Les extensions** (`extension SmtpDeclarations on SmtpCapability`) : une extension
  ajoute des membres d'instance, jamais des membres statiques à une classe, si bien que
  `Smtp.welcome` resterait hors de portée.
- **Les membres statiques d'extension**, l'expérience `static-extensions` du SDK : elle
  écrirait `Smtp.welcome` sur une classe de scribe, mais Dart 3.12.2 ne la publie pas en
  stable et elle échoue à la compilation AOT, que `scribe build` demande. La classe générée
  par capacité, dans le projet, donne le même appel sans expérience.
- **Les variables de premier niveau** (`final welcome = MailTemplate(...)`,
  `final todos = CreateTable(...)`) : Dart ne donne pas à une variable son propre nom à
  l'exécution, si bien que chaque déclaration répéterait son nom en chaîne, et une liste
  tenue par le serveur reposerait sur une lecture du source sans résolution.
- **Les fonctions annotées dans le projet**, comme seconde façon de déclarer à côté de
  la base : alchemy ne pourrait ni les lire ni les éditer, et deux façons de déclarer la
  même chose se contredisent tôt ou tard (`scribe_cli/manifest.md`).

## Le cache

`lib/src/capabilities/storage/cache/` donne à un projet un cache partagé par toutes ses
instances, dans le Valkey de `VALKEY_URL`. Un cache est un élément `<cache>` : son nom
en kebab case donne l'espace de noms, `model` le type de ses valeurs, un `JsonModel`, et
`lifetime` et `earlyRefresh` règlent sa durée de vie et son rafraîchissement anticipé. Le
serveur appelle `CacheCapability.open()` juste après `RateLimiter.open()`, et un test pose
un `MemoryCacheStore` par `CacheStore.use`.

Un cache est une optimisation, jamais une dépendance : une panne du magasin ou une entrée
que son modèle ne sait plus lire se lisent comme une absence, journalisée. `upsert` lance
un seul calcul par clé dans le processus et, par un `DistributedLock` tenu
`CacheCapability.lockHold`, sur toute la flotte ; une entrée proche de l'expiration est
recalculée en arrière-plan par un lecteur tiré au sort.
`backend/capabilities/storage/cache.md` décrit la capacité en entier.

## Les files

`lib/src/capabilities/primitives/queue/` donne à un projet des files de travaux : un
travail mis de côté, exécuté plus tard sur n'importe quelle instance, rejoué en cas
d'échec et mis en file morte quand il a épuisé ses tentatives. Une file est une ligne de
`<queue>`, dont le corps est une fonction de `lib/` que nomme `handle` ou `handleBatch` ;
le serveur généré les ouvre toutes, avec les files `mail` et `sms`, sur `QUEUE_URL`.

Le broker se choisit par `QUEUE_URL` : `valkey://`, `sqs://` ou `pubsub://`, si bien qu'un
projet change de cible sans changer de code. Quel que soit le broker, les délais et les
nouvelles tentatives attendent dans `__queue_delayed__`, un `push` fait dans une
transaction s'écrit dans `__queue_outbox__` et ne part qu'une fois la transaction validée,
et la file morte se lit et se rejoue par `deadLetters`. Le contrat est « au moins une
fois » : un corps doit pouvoir tourner deux fois pour le même travail.
`backend/capabilities/primitives/queue.md` décrit la capacité en entier.

## Les tâches périodiques

`lib/src/capabilities/primitives/cron/` donne à un projet des tâches exécutées une fois par
occurrence sur toute la flotte, quel que soit le nombre d'instances et d'isolates, grâce
à des verrous dans Valkey. Une tâche est un élément `<cron>` : un planning typé, sans
expression cron en texte, et un travail, une fonction de `lib/` que nomme `run`. Le serveur
généré les donne à `CronCapability.open`, puis démarre la boucle en dernier.

Une route d'administration, que le projet écrit et protège, lit l'état de chaque tâche
gardé dans `__cron_state__` (`Cron.states()`), met en pause, reprend ou déclenche une tâche
à la main. Quatre rappels de `CronCapability` rendent compte des tentatives
(`backend/capabilities/shared.md`, « Les rappels des tâches et du courriel »).
`backend/capabilities/primitives/cron.md` décrit la capacité en entier.

## Le courriel

`lib/src/capabilities/messages/smtp/` envoie des courriels par SMTP, le seul transport, SES
compris par son point d'accès SMTP, si bien qu'un projet change d'hébergeur en ne changeant
que `MAIL_URL`. Un gabarit est un élément `<email>`, typé par le `model` de ses
données. `send` rend le courriel et le pousse, scellé, dans la file `mail`, que n'importe
quelle instance livre, avec nouvelles tentatives, une marque dans Valkey contre les
doublons, la liste blanche d'un serveur de recette (`MAIL_ALLOW`), la liste de suppression
dans `__mail_suppressions__` et trois rappels. Seul un refus du courriel lui-même est
définitif ; tout le reste se rejoue jusqu'à la file morte.

Le serveur généré ouvre le courriel quand `MAIL_URL` est posée, avant `init`, ce qui rend
obligatoires `MAIL_FROM`, `QUEUE_URL` et `DATABASE_ENCRYPTION_KEYS`.
`backend/capabilities/messages/smtp.md` décrit la capacité en entier.

## Les SMS

`lib/src/capabilities/messages/sms/` envoie des SMS par le fournisseur que nomme `SMS_URL`
(Twilio, Amazon SNS, Vonage, Brevo ou OVHcloud). Un SMS est un élément `<sms>`,
avec le `model` de sa donnée, le numéro `to` et le `text`, deux gabarits qui lisent les
champs du modèle ; `Sms.loginAlert.send(member)` met le message dans la file `sms`, que
n'importe quelle instance livre. Le serveur généré l'ouvre quand `SMS_URL` est posée, ce
qui rend `QUEUE_URL` et `DATABASE_ENCRYPTION_KEYS` obligatoires.
`backend/capabilities/messages/sms.md` décrit la capacité en entier.

## Le stockage

`lib/src/capabilities/storage/bucket/` porte les fichiers d'un projet. Chaque sorte de
fichier est un élément `<bucket>`, qui devient un `BucketClient`. Un fichier envoyé
est vérifié à l'entrée (type lu dans les octets, taille, aperçu blurhash calculé par le
client et seulement vérifié), écrit dans l'un des deux seaux `<nom>-public` et
`<nom>-private`, et indexé dans `__storage_objects__` : la base ne garde qu'une clé, jamais
une adresse de fournisseur, si bien qu'une copie des seaux et un dump de la base déplacent
un projet avec ses fichiers.

Deux pilotes se choisissent par `BUCKET_URL` : S3, qui sert aussi SeaweedFS sur un VPS, et
Cloud Storage ; un test prend le magasin en mémoire par `BucketTesting.useMemory()`. Le
serveur généré ouvre le stockage quand `BUCKET_URL` est posée. Un fichier stocké se joint à
un courriel par `MailAttachment.stored` (« Le courriel »).
`backend/capabilities/storage/bucket.md` décrit la capacité en entier.
