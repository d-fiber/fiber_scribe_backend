# L'exemple

`example/dart/` est un projet scribe en Dart, le paquet `scribe_example`, créé par
`scribe create` puis étendu : une petite API de tâches rangées dans Postgres, qui montre
chaque pièce du runtime dans un vrai projet, une classe par méthode, et chaque capacité
déclarée comme un projet la déclare : dans son dossier `scribe_example.alchemy`
(`scribe_cli/manifest.md`), qui allume la base, `auth`, le stockage, le cache, les tâches
périodiques, les files et le courriel, laisse éteints le SMS et les familles temps réel,
et porte leurs réglages, les tables comprises ; chacune est servie par une route et
couverte par un test.

```
routes/_middleware.dart           requestLogger
routes/index.dart                 Welcome (Get<void>)
routes/todos/index.dart           TodoList (Pagination<Todo>), du plus ancien, et TodoAdd (Post<NewTodo>), 201
routes/todos/done.dart            DoneTodoList (Pagination<Todo>), les faites, du plus récent, 10 par page, 50 au plus
routes/todos/purge.dart           TodoPurge (Service<void>), qui retire les faites, pour un service seulement
routes/todos/live.dart            TodosLive (Subscription, send), chaque changement de la table todos
routes/todos/[id]/index.dart      TodoGet, TodoPatch (Patch<TodoChanges>), TodoDelete, qui retire aussi la pièce jointe
routes/todos/[id]/live.dart       TodoLive (Subscription, send), une tâche et ses commentaires, 404 avant
                                  l'ouverture, ou fermeture en 4404 d'un upgrade
routes/todos/[id]/comments.dart   CommentList (Pagination<Comment>) et CommentAdd (Post<NewComment>), 201
routes/todos/[id]/attachment.dart AttachmentPut (Put<void>, le fichier en corps, ?name=), AttachmentGet
                                  (une adresse signée dix minutes), AttachmentDelete, et
                                  AttachmentUpload (Upload<void>, le même fichier envoyé en
                                  parties, refusé avant la première quand la tâche manque)
routes/todos/[id]/reminder.dart   ReminderAdd (Post<NewReminder>), un rappel au propriétaire de la liste, 202
routes/auth/sign-up.dart          AccountSignUp (Post<PasswordCredentials>), 201 avec les jetons
routes/auth/sign-in.dart          PasswordSignIn (Post<PasswordCredentials>), 200 avec les jetons, ou 202 et un
                                  code par courriel pour un appareil sans la confiance du compte
routes/auth/code.dart             CodeSend (Post<CodeRequest>), un code par courriel ou par SMS, 202
routes/auth/confirm.dart          CodeConfirm (Post<CodeConfirmation>), 201 pour un compte créé, 200 sinon
routes/auth/refresh.dart          TokenRefresh (Post<RefreshRequest>), de nouveaux jetons, ou 401
routes/auth/nonce.dart            NonceIssue (Post<DeviceKey>), le nonce d'une connexion par Google
routes/auth/google.dart           GoogleSignInPost (Post<GoogleSignIn>), qui dépense ce nonce
routes/auth/sign-out.dart         SessionSignOut (Post<void>, AllowedCaller.authenticated), 204
routes/auth/sessions.dart         SessionList (Get<void>, AllowedCaller.authenticated), les sessions du compte
routes/admin/_middleware.dart     basicAuthentication<AuthenticatedCaller>, utilisateur admin, mot de passe lu
                                  dans ADMIN_TOKEN, comparé en temps constant
routes/admin/stats.dart           Stats (Get<void>, AllowedCaller.authenticated), les comptes du cache stats
routes/admin/crons/index.dart     CronList, l'état de chaque tâche périodique
routes/admin/crons/[name].dart    CronPatch (Patch<CronChange>), pause et reprise, et CronTrigger (Post<void>) ;
                                  les quatre routes de admin/ nomment le SDK admin
routes/hooks/todos.dart           TodoHook (Webhook<NewTodo>), signé selon Standard Webhooks avec
                                  TODO_HOOK_SECRET (whsec_...), qui crée une tâche une seule fois par webhook-id
routes/ws.dart                    EchoSocket (Subscription, receive), qui répond à chaque message
migrations/v1/create_todos.sql    la table todos
migrations/v2/create_comments.sql la table comments et son index (todo_id, created_at)
migrations/v3/order_keys_by_time.sql
                                  les défauts des deux clés passés à scribe_uuidv7()
scribe                            les capacités et leurs réglages :
  database                        les tables todos, en temps réel sur todos et todos:<id>, et
                                  comments, qui référence todos, en temps réel sur comments:<todoId>
  auth                            le rôle user, connecté par mot de passe, par code par courriel, ou
                                  par SMS vers un numéro français (le préfixe +33)
  bucket                          le stockage attachments, privé, PNG, JPEG ou PDF de 5 Mio au plus
  cache                           le cache stats, de TodoStats, une minute
  cron                            la tâche purgeDone, chaque nuit à 3 h, heure de Paris
  queue                           la file reminders, de Reminder
  smtp                            les courriels reminder, au HTML échappé, et todoAdded, de Todo
lib/services/capabilities/        les fonctions qui servent une capacité, rangées par capacité :
  database/todos.dart             ce que plusieurs routes partagent : todoIdIn, todoIn, createTodo,
                                  removeDoneTodos, et purgeDone, le travail que scribe_example.alchemy nomme
                                  pour la tâche purgeDone
  smtp/todo_added.dart            mailOwner, qui envoie todoAdded à NOTIFY_EMAIL
  queue/reminders.dart            remind, ce que fait un travail de la file reminders, et
                                  deliverReminder, le gestionnaire que scribe_example.alchemy nomme
  cache/stats.dart                todoStats, statsKey et countTodos
  auth/user.dart                  proofOf, answerOf (un SignInResult traduit en réponse) et sessionOf
lib/models/capabilities/          les modèles JSON, un dossier par capacité et un fichier par modèle :
                                  les corps des routes, la charge de reminders, la valeur du cache
                                  stats ; DeviceKey, l'appareil de chaque corps de routes/auth/
lib/gen/capabilities/             écrit par scribe_cli depuis scribe_example.alchemy, commité, un fichier par
                                  capacité : database.dart (Todo, Comment, leurs clés, brouillons et
                                  tables, et Database, avec todoRealtime et commentRealtime), smtp.dart,
                                  queue.dart, cron.dart, cache.dart, bucket.dart et auth.dart
test/gen/capabilities/            écrit par scribe_cli, commité, un fichier par capacité : database.dart
                                  (DatabaseTesting), smtp.dart (SmtpTesting), queue.dart, cache.dart et
                                  bucket.dart
test/support/                     database.dart (useTestDatabase, nextChange, pngBytes), server.dart
                                  (ask, useFreshLimits), admin.dart, valkey.dart (useTestValkey, sous
                                  un préfixe tiré par fichier) et accounts.dart (askAuth,
                                  useFakeDelivery, mailedCode, textedCode, signedUp)
test/routes/                      les tests des routes, avec package:fiber_scribe_backend/testing.dart
test/capabilities/, test/models/, test/services/
                                  les tests de chaque capacité que scribe_example.alchemy déclare, rangés par
                                  capacité, puis ceux de lib/models/capabilities/ et de
                                  lib/services/capabilities/, dans le même arbre
```

`Todo` vient de la table `todos` du dossier `*.alchemy` : `Database.todos.find`, `insert(TodoDraft(...))`,
`where(...).updateReturning(...)` et `delete()`, dont les écritures rendent un
`WriteResult` que les routes traduisent en `Ok` ou `Failure`. Postgres tire l'identifiant
(`scribe_uuidv7()`) et la date d'ajout ; un identifiant de chemin qui n'est pas un uuid
reçoit 404 avant la requête, au lieu de l'erreur de valeur de Postgres (`todoIdIn`, que
chaque route de `todos/[id]/` appelle). Les fichiers générés sont commités, pour que
l'analyse et les tests tournent sans passer par `scribe dev`, et `scribe generate --check` les
trouve à jour. Les deux tables sont en temps réel, et aucune route ne publie : une tâche
ajoutée, modifiée ou supprimée, par une route, par le webhook ou par la purge nocturne,
part sur `todos` et `todos:<id>`, un commentaire sur `comments:<todoId>` (la colonne
`realtime_key` de `<table>` vaut `todoId`), une fois l'écriture validée
(`backend/capabilities/storage/database.md`, « Le temps réel d'une table »). Retirer une
tâche envoie aussi la suppression de chacun de ses commentaires, que la cascade retire. Les
sujets se nomment par `Database.todos.topic(...)` et `Database.comments.topic(...)`, et
l'exemple n'allume pas les familles temps réel, puisque tout ce qu'il annonce est une
ligne. La route d'une tâche vit dans
`todos/[id]/index.dart` et non `todos/[id].dart`, parce que le dossier `todos/[id]/` porte
aussi d'autres routes : un `[id].dart` à côté serait une route orpheline.

Chaque capacité y sert à quelque chose qu'une API de tâches demande vraiment :

- **`comments`** référence `todos`, avec `cascade` à la suppression, si bien que
  `Comment.todoId` est un `TodoId` et qu'une tâche retirée emporte ses commentaires ; l'index `(todoId, createdAt)` sert la liste d'une
  tâche dans son ordre. `CommentAdd` répond 404 avant l'insertion pour une tâche absente,
  plutôt que le refus de la référence.
- **`createTodo`**, que `POST /todos` et le webhook appellent, insère la tâche puis
  appelle `mailOwner`, dans la même transaction : `mailOwner` met `Smtp.todoAdded` pour
  `NOTIFY_EMAIL` dans la file `mail`, et rien sans elle. Dans la transaction,
  `QueueRuntime.send` écrit le travail dans la boîte d'envoi des files
  (`__queue_outbox__`) au lieu de le publier, et le relais ne le publie qu'une fois la
  ligne validée : une tâche n'est jamais ajoutée sans son courriel, ni un courriel envoyé
  pour une tâche annulée, ce que `queue_outbox_test.dart` vérifie (« holds a job pushed in
  a transaction until it commits », « drops a job pushed in a transaction that rolls
  back »). Le courriel part ensuite par la file, si bien qu'un serveur de courriel lent ne
  ralentit pas la requête. `NOTIFY_EMAIL` sans `MAIL_URL` fait échouer l'ajout
  (`BindingError`, la file `mail` n'étant pas ouverte) : l'exemple pose les deux.
- **`Smtp.todoAdded` et `Smtp.reminder`** sont typés par `Todo`, leurs textes des gabarits
  du dossier `*.alchemy` (`{{title}}`). Le titre reste hors du sujet, puisqu'un titre peut
  porter un saut de ligne qu'un sujet refuse, et le HTML de `reminder` l'échappe, comme le
  générateur le fait de chaque champ d'un HTML.
- **`Queue.reminders`** reçoit un `Reminder` (l'identifiant de la tâche seul) poussé avec
  le délai demandé (`{"minutes": 30}`) : la route répond 202 aussitôt, et le travail relit
  la tâche quand il tourne, si bien qu'une tâche faite ou retirée entre-temps n'envoie
  rien. Le rappel part à `NOTIFY_EMAIL`, le propriétaire de la liste, et à personne
  d'autre : la route est ouverte comme les tâches, et écrire à l'adresse du corps ferait du
  serveur un relais, n'importe qui lui faisant écrire, sous le domaine du projet, à n'importe
  quelle adresse. Écrire à l'adresse du compte appelant est écarté : `package:fiber_scribe_backend` ne
  donne à un projet aucune lecture d'un compte par son identifiant. La route a sa limite,
  dix par minute et par appelant (`todos:reminders`), puisque chaque rappel est un courriel
  différé. `Reminder.fromJson` ignore un `email` à côté de `todoId`.
- **`Cron.purgeDone`** retire chaque nuit les tâches faites et leurs pièces jointes, par
  la fonction `purgeDone` que le dossier `*.alchemy` nomme, qui appelle `removeDoneTodos`, comme
  `POST /todos/purge` ; `/admin/crons` montre son
  état, le met en pause, le reprend ou le lance tout de suite.
- **`Cache.stats`** garde une minute les comptes de `GET /admin/stats` dans un
  `TodoStats`, pour que Postgres ne compte pas la table à chaque lecture. Aucun changement
  ne l'oublie : les comptes ont au plus une minute de retard.
- **`Auth.user`** est le seul rôle : `routes/auth/` monte ce qu'une application de tâches
  expose pour ses comptes. Chaque route qui ouvre une session est ouverte à tous, puisque
  c'est son rôle ; `sign-out` et `sessions` déclarent `AllowedCaller.authenticated` et
  `sessionOf` refuse en 403 un appelant prouvé autrement que par une session du rôle. Les
  corps portent l'appareil sous `device` (`DeviceKey`, qui vérifie la forme de l'identifiant,
  si bien qu'un identifiant invalide reçoit 400 et jamais l'`ArgumentError` de `DeviceProof`),
  et `answerOf` traduit chaque `SignInResult` en statut. Les réponses sont des `Map` plutôt que
  `SessionTokens` ou `Session`, deux types de scribe que le SDK ne recopie pas, et portent
  `Cache-Control: no-store` (`noStore`), que scribe ne pose pas lui-même, pour qu'aucun cache
  ne garde jetons, défi ou nonce. Les SMS ne vont qu'aux numéros en `+33` : un SMS coûte, et
  un rôle qui ne nomme aucun préfixe n'en envoie pas. Rattacher les todos à un compte est
  écarté ici : l'exemple montre chaque capacité sur la même API, et ses tests de file, de
  courriel et de stockage devraient alors ouvrir des comptes sans rapport avec eux.
- **`/admin`** se prouve en Basic, utilisateur `admin` et mot de passe `ADMIN_TOKEN` :
  dès qu'un rôle est déclaré, `Authorization: Bearer` appartient à `auth`, dont le
  middleware, posé par le serveur généré avant ceux du projet, répondrait 401 au jeton
  d'administration présenté en Bearer. Un second rôle `admin` est écarté pour l'instant :
  il demanderait une console d'inscription des administrateurs que l'exemple n'a pas, alors
  qu'un jeton d'exploitation suffit à ses quatre routes.
- **`TodoHook`** suit Standard Webhooks plutôt que le HMAC du seul corps
  (`WebhookSignature.hmacSha256`) : la signature couvre `webhook-id` et l'horodatage, si
  bien qu'une requête signée copiée d'un journal ou d'un mandataire ne crée rien sous un
  autre identifiant ni cinq minutes plus tard, alors que le HMAC du corps la laisserait
  créer une tâche et un courriel par identifiant neuf. Le test de la route ouvre Valkey
  (`useTestValkey`), où vit le registre des livraisons, pour vérifier qu'une livraison
  envoyée vingt fois à la fois ne crée qu'une tâche.
- **`Bucket.attachments`** garde un fichier par tâche, privé, sous
  `todos/{todoId}/attachment`, lu par une adresse signée plutôt que servi par le serveur ;
  le type se lit dans les octets, si bien qu'un PNG nommé `.pdf` reçoit 400. Elle se
  remplit d'un coup par le `PUT`, ou en parties reprenables par le `POST` d'`AttachmentUpload`,
  qui range le fichier par `uploadStream` une fois entier. Une tâche
  retirée, par la route ou par la tâche périodique, emporte sa pièce jointe, que Postgres
  ne voit pas. La route lit la tâche avant le corps, qui arrive au rythme du client, et une
  suppression pendant ce temps ne trouve encore aucun fichier : les deux envois relisent
  donc la tâche une fois le fichier rangé (`_keptFor`), le retirent et répondent 404 quand
  elle manque, et une suppression postérieure à cette lecture trouve le fichier.
  Tenir un verrou sur la ligne pendant l'envoi est écarté : il garderait une connexion de
  Postgres le temps qu'un client lent envoie cinq mégaoctets.

L'exemple n'a ni `main.dart` ni code d'ouverture : le serveur généré ouvre chaque
service d'après l'environnement. Comme il déclare une file, un courriel et un
stockage dont ses routes se servent, son `.env`, à sa racine, que `.gitignore` laisse
hors du dépôt, pose toutes ces variables ; `.env.example`, commité, liste avec des valeurs
d'exemple celles que scribe exige, que `scribe generate` y a ajoutées pour chaque capacité
allumée. Par exemple, contre des services qui écoutent en local :

```
VALKEY_URL=valkey://:backend@127.0.0.1:56379/7
DATABASE_URL=postgres://backend_app:backend@127.0.0.1:55432/<une base à lui>?sslmode=disable
QUEUE_URL=valkey://:backend@127.0.0.1:56379/7
MAIL_URL=smtp://tester:secret@127.0.0.1:59425?tls=none
MAIL_FROM=Todos <todos@example.com>
NOTIFY_EMAIL=owner@example.com
PUBLIC_URL=http://localhost:8080
SESSION_SECRET=<32 caractères au moins>
TOKEN_SECRET=<32 caractères au moins, un autre>
DATABASE_ENCRYPTION_KEYS=k1:<32 octets en base64>
BUCKET_URL=s3://backend:backend-secret@fiber-dev?endpoint=http://127.0.0.1:59402
ADMIN_TOKEN=...
INTERNAL_SECRET=...
TODO_HOOK_SECRET=whsec_<une clé en base64>
```

`QUEUE_URL` est exigée par la file `reminders` et le courriel ; sans
elle, ou sans `MAIL_FROM` à côté de `MAIL_URL`, le serveur s'arrête au démarrage en la
nommant. Il s'arrête de même sans `SESSION_SECRET` ni `TOKEN_SECRET`, que le rôle `user`
demande, sans `PUBLIC_URL` à côté de `MAIL_URL`, et sans `DATABASE_ENCRYPTION_KEYS`, qui
scelle les courriels qui attendent dans la file `mail`. `MAIL_URL` et `BUCKET_URL` restent facultatives pour scribe, mais sans elles un
envoi ou une pièce jointe échoue en 500 (`BindingError`) : l'exemple les pose toujours.
Mailpit présente un certificat qu'il signe lui-même, d'où `?tls=none`, que scribe n'accepte
que vers la machine locale. `fiber-dev` donne les buckets `fiber-dev-public` et
`fiber-dev-private` ; Mailpit
n'accepte que des destinataires en `@example.com`. La base de développement est une base
à elle, jamais `backend`.

Il diffère d'un projet créé sur deux points, tous deux dus au dépôt : il prend `scribe` par
chemin (`../../scribe/clients/dart`) au lieu de la dépendance git, et `scribe_cli` aussi, en
dépendance de développement, pour lancer `dart run scribe_cli:scribe` ; et il n'a pas de
`README.md`, comme tout exemple du dépôt. Tout ce que le CLI sait écrire vient du CLI, tel
quel : `.gitignore`, `analysis_options.yaml` et `.env.example` de `scribe create`, le dossier
`scribe_example.alchemy` de `scribe create` puis de l'API d'alchemy (`PUT capabilities/<nom>`),
`lib/gen/` et `test/gen/` de `scribe generate`. Le reste est le code de l'auteur, qui porte
l'en-tête de licence que le dépôt exige ; `lib/gen/` et `test/gen/` le reprennent du premier
fichier de `lib/`. `ADMIN_TOKEN`, `INTERNAL_SECRET` et `NOTIFY_EMAIL` se
lisent dans l'`Environment` (donc dans son `.env` sous `scribe dev`, ou dans les variables
du processus) : sans `ADMIN_TOKEN`, aucun jeton n'ouvre `/admin`, plutôt qu'un jeton vide,
et sans `INTERNAL_SECRET`, aucun service n'appelle `POST /todos/purge`.

Les corps des routes sont des `JsonModel` que le serveur généré enregistre seul : un titre
vide ou de plus de 500 caractères (`NewTodo.maxTitleLength`), un commentaire de plus de
5000 (`NewComment.maxBodyLength`), un `done` qui n'est pas un booléen ou un délai de rappel
hors d'une minute à une semaine reçoit un 400 avant la route, avec le message du
`fromJson`. Ces bornes sont celles du métier : la limite d'un mébioctet du corps ne suffit
pas, puisqu'un titre de 200 000 caractères ferait dépasser au courriel de `todoAdded` les
256 Kio d'un travail de file, et cent tâches d'un mébioctet feraient lire cent mébioctets à
chaque page de `GET /todos?size=100`.

**Les migrations de l'exemple sont ses trois versions de `migrations/`**, que le serveur
généré et le harnais des tests lisent par `Migrations.read('migrations')`. Les clés des deux
tables ont pour défaut `scribe_uuidv7()`, la fonction que créent les migrations de scribe,
pour qu'elles se rangent dans le temps comme celles d'`Identifier.next()`. `v1` et `v2`
écrivent `gen_random_uuid()`, et comme une version publiée ne se modifie jamais, `v3`
déplace les deux défauts ; un projet neuf écrit `DEFAULT scribe_uuidv7()` dans son `CREATE
TABLE`. Une version d'un seul fichier a pour empreinte celle de son texte sans les lignes
vides finales, si bien qu'une base déjà migrée ne rejoue rien.

**Les tests tournent contre une vraie base**, lue dans `DATABASE_TEST_URL`, dans un schéma
Postgres à eux, `scribe_example`, que le harnais crée s'il manque : toutes les suites du dépôt
partagent la base de test, et le schéma tient à part les tables et l'historique des migrations
de l'exemple. `useTestDatabase` (`test/support/database.dart`, dont le commentaire dit le
détail) enregistre modèles et migrations par `DatabaseTesting`, ouvre `auth` pour `Auth.user`
avec un hacheur aux paramètres bas, garde fichiers et événements en mémoire, et lance la
livraison des changements comme le serveur généré, si bien qu'un test reçoit l'annonce d'une
écriture dès sa validation ; `nextChange` attend le changement d'une sorte, puisque le nettoyage
et la mise en place d'un test envoient les leurs. Les autres capacités se remplacent test par
test : `SmtpTesting.fake`, `QueueTesting.fake`, dont les travaux poussés se lancent par `run`, et
`CacheTesting.useMemory`. Une tâche périodique s'ouvre par `CronCapability.open(crons:
[Cron.purgeDone])`, que `test/gen/` n'écrit pas : la liste ne nomme que la tâche que le fichier
exerce. `QueueTesting.drain` ne sert pas ici : il vide des files ouvertes, que seul le serveur
généré ouvre, sur Valkey. `dart_test.yaml` fait tourner les fichiers l'un après l'autre
(`concurrency: 1`), parce qu'ils partagent les tables, que le harnais vide avant chaque test.

Les routes de `routes/auth/` se testent derrière un vrai serveur (`ask`), `requestScope` puis le
middleware de `auth`, parce que c'est lui qui prouve le jeton porteur que `sign-out` et `sessions`
demandent ; toutes les requêtes viennent de `127.0.0.1`, si bien que `useFreshLimits` compte les
limites de chaque test dans une mémoire à lui. Les courriels et les SMS tombent dans les boîtes
de `useFakeDelivery` : aucun SMS réel ne part, et un test vérifie que le préfixe du rôle refuse un
numéro américain avant tout envoi.

Ses SDK, `scribe_example_sdk` pour les routes sans nom et `scribe_example_admin_sdk` pour celles
de `admin/`, avec `CronChange` pour seul modèle, ne sont écrits que par `scribe build`, dans
`build/sdk/default/` et `build/sdk/admin/` (`scribe_cli/sdk.md`). L'exemple ne les importe pas,
et l'appel de routes par un SDK se vérifie dans `scribe_cli` (`sdk_round_trip_test.dart`). Le
markup `<sdks>` de son dossier `*.alchemy` est vide : la CI part donc sans contrat, et un changement
de l'exemple qui casse ses SDK ne la fait pas tomber, tant qu'aucun build n'en commite un.

**Le même code tourne sur d'autres pilotes.** Les tests remplacent la file, le courriel
et le stockage par des doubles en mémoire, si bien qu'ils ne disent rien des pilotes ;
c'est l'image de production qui les exerce. Après l'avoir démarrée contre Valkey et
SeaweedFS, le job `check` de la CI lance `.github/drivers/check.sh`, qui la relance,
sans la reconstruire, avec `QUEUE_URL` sur SQS (ElasticMQ, `create=true` et un préfixe à
elle) et `BUCKET_URL` sur l'émulateur de Cloud Storage, dans une base à elle : une tâche
ajoutée doit faire arriver son courriel à Mailpit, ce qui ne se peut qu'après le passage
par la boîte d'envoi, la file `mail` sur SQS et un travailleur, la file doit être listée
par SQS, et une pièce jointe PNG doit revenir de Cloud Storage, par son adresse signée,
avec le SHA-256 que la route a rendu. Le script lit toutes ses adresses dans
l'environnement (`.github/example/serve.sh`, partagé avec le déménagement), parce que la CI
et le VPS n'ont pas les mêmes ports. ElasticMQ n'a pas de compte : le
script pose de faux `AWS_ACCESS_KEY_ID` et `AWS_SECRET_ACCESS_KEY`, sans lesquels le
pilote SQS refuse de démarrer. Rejouer les tests de l'exemple contre ces pilotes est
écarté : leur harnais ouvre des doubles, et les ouvrir sur SQS et Cloud Storage
demanderait un second harnais pour vérifier ce que l'image vérifie déjà.

**L'exemple déménage avec ses données.** Le dernier pas du job `check`,
`.github/move/check.sh`, rejoue le changement d'hébergeur que `principles.md` promet,
avec la même image et rien d'autre que des adresses qui changent. Sur l'ancien hôte, une
base A et les buckets S3 de SeaweedFS, il écrit par les routes un compte (d'où une session et
un appareil de confiance), deux tâches dont une faite, un commentaire, un PNG et un PDF en
pièces jointes, et relève les lignes et le SHA-256 de chaque fichier relu par son adresse
signée. Il arrête le serveur, lance `scribe db dump` sur A, `scribe db restore` dans une base B
neuve, `scribe bucket copy` de S3 vers l'émulateur de Cloud Storage et `scribe db status` sur B,
qui doit dire `Every migration is applied.`. Le même conteneur redémarre sur B et Cloud Storage,
avec les mêmes secrets, et le script vérifie que son journal n'applique aucune migration, que
les lignes sont identiques au JSON près, que chaque fichier revient avec sa somme, que le jeton
d'accès de l'ancien hôte ouvre `GET /auth/sessions` sur la même session, que son jeton de
rafraîchissement tourne, et que le mot de passe ouvre une session depuis l'appareil de confiance.
L'exemple n'a pas de colonne chiffrée : `DATABASE_ENCRYPTION_KEYS`, recopiée, ne scelle ici que
les courriels en attente dans la file.

Les commandes `scribe` du script tournent dans un environnement vidé (`env -i`), avec les
seules variables que chacune lit, pour qu'une variable de la CI ne change pas ce qu'elles
font. `scribe db status` reçoit pourtant tout l'environnement du serveur de B : il ne
connaît les migrations du courriel, du stockage et de `auth` que si `MAIL_URL`,
`BUCKET_URL` et `SESSION_SECRET` sont posées, et sinon les dit inconnues et sort en 1.
Le script passe de bout en bout sur le VPS, et privé de sa copie des fichiers il tombe sur
la première pièce jointe, que Cloud Storage n'a pas (relevé du 2026-10-11).

La CI lance ses tests avec ceux des paquets (leur nombre est dans `tests.md`, « Le dernier
relevé »). Ils lisent `DATABASE_TEST_URL`, et `VALKEY_TEST_URL` pour les fichiers qui
appellent `useTestValkey` (le webhook, les clés d'idempotence de `POST /todos` et de `POST
/auth/refresh`). « a TestRequestContext with an Idempotency-Key reaches the route »
(`test/routes/todos/index_test.dart`) montre qu'un contexte de test porte une clé
d'idempotence comme une vraie requête, et « closes the session when an old refresh token
comes back under the Idempotency-Key it was first sent with »
(`test/routes/auth/refresh_test.dart`) qu'un ancien jeton de rafraîchissement renvoyé avec
la clé de sa requête d'origine ferme la session au lieu de recevoir la réponse gardée :
scribe ne garde ni ne rejoue une réponse `no-store`
(`backend/http/endpoints/global.md`, « La clé d'idempotence d'une écriture »).

**L'exemple sert de terrain d'essai de scribe vu de l'extérieur.** Le 2026-10-24, l'image
que `scribe build` produit a tourné sur le VPS, dans le réseau du projet compose
`scribe-test`, sans port publié, avec `TRUSTED_PROXY_HOPS=1` pour que chaque client simulé
ait son adresse, et `scribe dev` a servi le même projet sur `127.0.0.1`. Un client gardé
hors du dépôt a envoyé à chacun ce qu'un attaquant envoie : traversées de chemins, routes
réservées aux en-têtes falsifiés, `/admin` et la purge sans la bonne preuve, corps hostiles
(JSON imbriqué deux cent mille fois, NUL, UTF-8 invalide), en-têtes de 70 Ko, cinq mille
en-têtes, `Content-Length` avec `Transfer-Encoding`, le parcours d'authentification complet
avec jetons forgés ou volés, rafales concurrentes (trente essais d'un code, quarante mots de
passe, vingt copies d'une livraison), pièces jointes au type mensonger ou au nom piégé, envois
en parties falsifiés, sockets (message de 4 Mio, mille sockets d'une adresse). Tout ce que
scribe borne a tenu, sauf ce que liste « Ce qui reste ouvert », et chacun des quatre défauts
de l'exemple trouvés ainsi a son test : la borne du titre, la signature du webhook, le rappel
au seul propriétaire et la pièce jointe relue après l'envoi.

La charge, sur le même VPS de huit cœurs partagé avec d'autres suites, le client et le
serveur sur la même machine, 64 clients pendant 30 secondes par phase, huit isolates :
lectures `GET /todos/<id>` 3161 par seconde (p50 18 ms, p99 54 ms), écritures de
commentaires 1322 par seconde (p50 44 ms, p99 122 ms), mélange d'un cinquième d'écritures
2199 par seconde (p50 25 ms, p99 86 ms), sans une erreur ni une réponse hors de 2xx, et
chaque écriture répondue 201 relue en base (52 906). Sur une machine moins chargée, le
premier passage avait donné 5043, 2310 et 2902 par seconde. La mémoire du processus part
de 35 Mo au démarrage, monte à 440 Mo pendant les rafales de connexion, où Argon2 prend
19 Mio par hachage, quatre à la fois par isolate, puis reste plate sous la charge (459 Mo
après, 486 Mo à 515 Mo sur deux passages de 300 000 requêtes) : pas de fuite, mais une
mémoire que le processus ne rend pas au système.

## Ce qui reste ouvert

- **`maxSocketsPerCaller` compte par isolate** : `_OpenSockets._open` est une map statique,
  et mille sockets ouverts depuis une adresse sur le serveur de huit isolates en gardent 303
  au lieu de 100 (relevé du 2026-10-24).
- **Un projet ne peut pas ouvrir Valkey dans ses tests** : ni `package:fiber_scribe_backend/fiber_scribe_backend.dart`
  ni `package:fiber_scribe_backend/testing.dart` ne publient `Valkey`, et `test/support/valkey.dart`
  l'importe des sources de scribe.
- `GET /todos?size=1&size=2` prend une des deux valeurs au lieu de refuser ; un corps qui
  n'arrive pas répond 503 au bout des 30 s de `bodyTimeout`, là où 408 dirait le délai.
