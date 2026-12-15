# Le serveur d'un projet

Le dossier `lib/src/server/` porte le serveur, découpé par rôle : `scribe_server.dart` (la
classe que le projet étend, ses membres et `run`), `server_boot.dart` (`ServerBoot`, interne :
l'environnement, l'ouverture des services, le démarrage, le rechargement et le rattachement du
moteur), `engine_table.dart` (`EngineTable`, la table des routes du moteur), `server_mode.dart`
(`ServerMode`, `DevelopmentMode`, `ProductionMode`, `runServer`), `server_isolate.dart`
(`ServerIsolate`, les isolates de production), `server_migrations.dart`, `shutdown.dart`,
`isolate_count.dart` et `live_reload.dart`. La frontière avec le moteur (`engine_bridge.dart`,
`engine_serve.dart`, `serve.dart`) reste dans la bibliothèque `http/runtime.dart`, sous
`http/engine/`, parce qu'elle lit les champs privés de la requête et de la réponse.

Chaque capacité qu'ouvre le serveur passe par l'interface interne `Capability`
(`server/capabilities/capability.dart`) : `open(CapabilityOpening)` rend `false` quand le projet
ne s'en sert pas (variable absente, aucun rôle, aucune file), `start()` lance son travail de fond
une fois la base migrée, `close()` la ferme. `serviceCapabilities` (Valkey avec le limiteur et le
cache, la base, le courriel, les SMS, le stockage, `auth`) s'ouvrent avant `init`,
`workerCapabilities` (files, tâches) après ; `closeServices` les ferme dans l'ordre inverse de
`serverCapabilities`. Une capacité qui apporte une file (courriel, SMS) ou une tâche (balayage
d'`auth`, réconciliation du stockage) l'ajoute à `CapabilityOpening` : les files des capacités
passent avant celles du projet, les tâches du projet avant celles des capacités.

`ScribeServer` (`server/scribe_server.dart`) est la classe de base du serveur que
`scribe dev` et `scribe build` génèrent : chaque projet en reçoit une sous-classe, `App`, qui
ne redéfinit que ce qu'il déclare (`scribe_cli/templates.md`, « Le serveur généré »). `run(mode)`
ouvre l'environnement, vérifie `PORT`, `ISOLATES`, `MAX_CONCURRENT_REQUESTS` et
`CORS_ORIGINS`, puis `ServerBoot.open` déroule le démarrage : le journal (`LOG_LEVEL`, `LOG_FORMAT`),
Valkey, le limiteur et le cache, Postgres, `registerModels`, le courriel, les SMS et le
stockage s'ils sont configurés, `auth` quand le projet déclare un rôle (`roles`),
l'enregistrement des migrations par `ServerMigrations` (`server_migrations.dart`, que le
programme de `scribe db` emploie aussi, `scribe_cli/database.md`), `init`, les files sur
`QUEUE_URL`, les tâches, la migration, puis le démarrage des réactions, des consommateurs et
des tâches.

## Ce que le serveur lit

Toutes ses variables se lisent avant qu'il écoute, et une valeur absente quand elle est
exigée, ou inutilisable, l'arrête par une `ConfigurationError` qui nomme la variable sans
citer sa valeur. Celles qui touchent au serveur lui-même :

- `PORT`, `ISOLATES` (« Plusieurs isolates en production ») et `MAX_CONCURRENT_REQUESTS`,
  le plafond de requêtes que chaque isolate laisse entrer à la fois, 1024 sans elle, de 1 à
  65 536 : un serveur sans plafond tombe sous la rafale qu'il ne sait pas servir, donc le
  plafond ne se lève pas, et la variable vit dans l'environnement comme `ISOLATES`, puisque
  la mémoire d'une machine change d'un hébergeur à l'autre ; un réglage dans le code de
  `App` est écarté pour cette raison ;
- `VALKEY_URL`, une adresse simple, `+sentinel` ou `+cluster`, dont le `pool` se divise
  entre les isolates et dont le paramètre `prefix` précède chaque clé du cache, des
  verrous, des marques du courriel et des limites de débit, et chaque canal du temps
  réel (`CacheCapability.open(prefix:)`, `backend/clients/valkey.md`) ; `QUEUE_URL` sur Valkey prend les mêmes formes ;
- `CORS_ORIGINS`, que le moteur reçoit dans ses réglages et qui l'arrête au démarrage sur
  une entrée qui n'est pas une origine, `TRUSTED_PROXY_HOPS`, que le moteur et
  `requestScope()` lisent, et `METRICS_TOKEN`, lue par `withMetrics`, qui refuse un jeton
  de moins de 32 caractères ;
- les variables de chaque service, que décrit sa capacité : `DATABASE_URL` et les
  siennes, `MAIL_URL`, `SMS_URL`, `BUCKET_URL`, celles de `auth`.

Les tâches s'ouvrent toujours `durable` : leurs pauses et leurs dernières tentatives
vivent dans `__cron_state__`, puisque tout serveur a une base, et partent avec un dump
(`backend/capabilities/primitives/cron.md`, « L'état »). Un accesseur `Postgres.isOpen` qui laisserait
la capacité choisir seule est écarté : le serveur sait déjà qu'il a ouvert la base, et
aucun autre appelant n'en a besoin. Aux tâches du projet s'ajoutent le balayage de
`auth` quand un rôle est déclaré et la réconciliation du stockage (`bucket-reconcile`)
quand `BUCKET_URL` est posée.

## Ce que le serveur monte

Le moteur de `scribe/core/` sert le projet, et il est le seul serveur de scribe : aucun
isolate ne lie de port en Dart. Il démarre avec des réglages lus dans l'environnement
(`ServerBoot._engineSettings`, `server/server_boot.dart`) : `PORT` et l'adresse du mode,
`MAX_CONCURRENT_REQUESTS` (un plafond par isolate, que le moteur, qui compte pour tout le
processus, prend autant de fois qu'il y a d'isolates, jusqu'aux 65 536 qu'il accepte),
`CORS_ORIGINS`, `TRUSTED_PROXY_HOPS`,
sans journal d'accès, puisque les routes gardent `requestLogger`, et le préfixe `scribe`
des mesures. Le moteur porte ainsi les protections que décrit
`backend/http/global.md`, « Les protections du moteur ». Aucune variable ne lui
donne de certificat : TLS se termine au mandataire devant le serveur, comme le font Cloud
Run, un équilibreur d'AWS ou Caddy, et un `run` de `main.dart`, qui réglerait le port, TLS
ou un en-tête, n'a pas d'endroit où le faire, si bien que `scribe_cli` le signale
(`MainRun`, `scribe_cli/routes.md`).

Sa table (`EngineTable`, `server/engine_table.dart`) commence par les routes réservées, hors de
CORS et sans les en-têtes de sécurité : `GET /_health/live` et `/_health/ready`, puis
`/_health` et tout chemin en dessous, auxquels `withHealth` répond 404 ou 405, `/_metrics`
(`withMetrics`), et `/_alchemy` et `/_alchemy/<rest|.*>`, qu'alchemy sert en
développement (`withAlchemy`) et qui répondent 404 en production, chacun pour toutes les
méthodes. Une route du projet à paramètre à la racine, comme `/<name>`, n'y répond donc
jamais : le moteur essaie d'abord les chemins sans paramètre, puis les motifs dans l'ordre
de la table, ceux-ci en tête. Viennent ensuite les routes de `ScribeServer.scribeRoutes()`,
que le serveur généré tire de `buildRoutes()` : une `EngineRoute` par méthode de chaque
fichier (`engineRoutesOf`), avec le `maxBodyBytes` et le `bodyTimeout` de sa classe et
pour échéance son `deadline`, ou `defaultRequestDeadline` relevé à son `bodyTimeout`. Une
`Subscription` y est une route WebSocket du moteur, avec ses `allowedOrigins`, son
`heartbeat`, son `maxMessageBytes` et le sous-protocole `scribe` : le moteur vérifie la
poignée de main et l'origine avant scribe. Un `HEAD` est servi par la route `GET` d'un
fichier qui n'a pas de classe `Head`. Un serveur écrit à la main, qui ne donne pas
`scribeRoutes()`, reçoit à la place une route de repli (`fallback`) qui passe à `routes()`
chaque requête que les routes réservées ne prennent pas.

## Le serveur sur le moteur

Le moteur route lui-même : une requête arrive à `EngineDispatch` avec le numéro de sa
route, l'indice de son `EngineRoute` dans la table, et va au gestionnaire composé une
fois pour cette route : les middlewares de scribe (`ServerBoot.protection` : `requestScope()`,
`refusedSocketOpenings()`, puis l'authentification de `auth`), les middlewares de ses
dossiers, puis son `Endpoints`, avec les paramètres que le moteur a lus
(`engineRouteHandler`, qui déplace la requête sous le dossier de sa route comme
`RouteTable`). `requestScope()` prend l'identifiant et l'adresse du client que le moteur a
donnés (`engineIdentityOf`), puisque le moteur écrit son propre `x-request-id` sur la
réponse. Un gestionnaire qui lève répond 500 (`failedRequest`) avec le corps du moteur de
sorte `internal`, et une erreur qu'une route laisse dans un futur que personne n'attend
part au journal, masquée, par une zone gardée créée une fois (`EngineDispatch.guarded`) :
le moteur rappelle Dart hors de toute zone, et l'erreur terminerait sinon le processus.
Une `WebSocketAccepted` dit qu'une montée en WebSocket a accepté son socket :
`EngineDispatch` n'envoie alors rien, et répond 500 par `failedRequest` quand la requête
n'a en fait reçu aucune réponse (`EngineRequest.answered`).

Un chemin qui porte un segment `.` ou `..`, écrit tel quel ou encodé en `%2e`, n'atteint
aucun gestionnaire : le moteur le refuse en 400 dès l'entrée
(`.claude/scribe/core/engine.md`, « Le routeur »). Il route le chemin tel que le client l'a
écrit, alors que l'adresse qu'une `Request` lit est une `Uri` de Dart, qui résout ces
segments : sans ce refus, `/admin/..` atteindrait la route `/admin/<name>` pendant que la
requête lirait `/`, si bien qu'un middleware qui garde un préfixe laisserait passer la
requête, que le journal écrirait un autre chemin et qu'une clé d'idempotence se rangerait
sous cet autre chemin. `EngineDispatch` ne refait pas la vérification : tout serveur de
scribe, celui d'un test compris, sert par le moteur.

Ce que le moteur fait pour toutes les routes :

- un chemin qu'aucune route ne sert, une méthode qu'une route ne sert pas, un serveur au
  plafond et une réponse qui ne se répond pas reçoivent le corps JSON du moteur
  (`{"error":{"kind":"missing"|"methodNotAllowed"|"unavailable"|"internal",...}}`), et
  une méthode inconnue reçoit 405 ; les refus que scribe écrit lui-même, ceux de
  `RouteTable`, des sondes et de la lecture des mesures, ont les mêmes corps ;
- une requête ordinaire vers une `Subscription` reçoit le 404 en JSON du moteur, sans que
  `send` tourne ; une origine se compare à l'hôte et au schéma que le moteur a lus ; et un
  client qui lit moins vite que les événements n'arrivent est compté sur la file du moteur
  (`backend/http/endpoints/subscription.md`, `maxBufferedBytes`) ;
- `X-Forwarded-Proto` et `X-Forwarded-Host` ne se lisent que derrière
  `TRUSTED_PROXY_HOPS`, et l'adresse d'une requête ne se construit jamais depuis ses
  en-têtes, si bien qu'un `X-Forwarded-Host: x/admin?` ne change pas le chemin qu'une
  route voit ; un `Host` illisible reçoit 400 avant Dart ;
- le plafond garde la place d'une route en retard au-delà de son échéance, jusqu'à ce que
  la route se règle, et le moteur lit et jette lui-même, dans ses bornes, un corps que rien
  n'a lu ;
- les sondes et la lecture des mesures sont comptées par le moteur sous leur route.

Sur plusieurs isolates, le premier démarre le moteur, qui en est le premier worker, puis
passe son adresse native aux autres (`ServerIsolate.spawn`, dernier champ du tuple),
qui s'y attachent par `EngineWorker.attach` une fois leurs services ouverts
(`ScribeServer._attach`) : chacun construit la même table, si bien qu'une route a le même
numéro partout. `ISOLATES` garde son sens, le nombre d'isolates qui servent ; le moteur
donne chaque requête au worker qui en a le moins en cours. La lecture de `/_metrics`
finit par le texte du moteur, que le premier isolate lit par `EngineServer.metrics` et
chaque autre par son worker (`EngineWorker.metrics`), qui tient une référence au serveur :
chacun le confie à `Metrics.appended`, après les mesures du processus que tous partagent
(`backend/process/metrics.md`). À
l'arrêt, `shutDown` passe par un `HttpServer` : `EngineHttpServer` représente le moteur ou
le worker de l'isolate, son `close` arrête le moteur en laissant huit secondes aux
requêtes en cours, et `connectionsInfo().active` compte les requêtes que l'isolate tient
encore, ce qu'attend `shutDown` avant de lâcher le worker et de fermer les services. Les
réglages de dart:io d'un `HttpServer`, comme `idleTimeout`, lèvent une `UnsupportedError` :
le moteur les prend dans ses réglages.

`serve` démarre aussi le moteur, avec une table vide et la route de repli : c'est le
serveur d'un test ou d'un serveur écrit à la main. Il rend un `EngineHttpServer` (son
port, son adresse, son `close`), lit `TRUSTED_PROXY_HOPS` dans l'`Environment` ouvert,
pose `X-Powered-By` seulement avec `poweredByHeader`, partage le port avec `shared`
(`SO_REUSEPORT`) et refuse un plafond hors de 1 à 65 536 par une `ArgumentError`.

## Les migrations et les deux modes

Les migrations du projet s'enregistrent après celles du courriel, du stockage et de
`auth`, et avant celles des files et des tâches : une table du projet qui référence
`__accounts__` trouve la table des comptes déjà créée sur une base neuve, alors que l'ordre
inverse ferait tomber `REFERENCES __accounts__` au premier démarrage.

`ServerMode` est scellée, avec deux cas. `DevelopmentMode(port:, host:, alchemyApi:,
alchemySite:)` écoute sur
l'hôte donné, toutes les adresses quand il est vide, et se recharge à chaud (« Le
rechargement à chaud ») : à chaque rechargement, l'environnement est reposé depuis
`fileVariables` et les modèles réenregistrés, puis les routes reconstruites ; les
services ouverts restent ouverts. Il
sert sur un seul isolate quel que soit `ISOLATES`, puisque le rechargement remplace le
code des isolates que connaît le service de la VM et qu'un seul isolate garde les points
d'arrêt et le journal dans l'ordre. Lui seul sert alchemy, l'outil de développement de
scribe, sous `/_alchemy/`, une route réservée de la table du moteur, et seulement à la
machine qui le lance (`withAlchemy`, `alchemy.md`), depuis le dossier `alchemySite` que
`scribe dev` lui donne, `alchemy/site/compiled/` du dépôt de scribe.

`ProductionMode()` écoute sur toutes les adresses, 8080 sans `PORT`, sert sur plusieurs isolates (ci-dessous),
écrit `Running on http://...`, attend SIGTERM ou SIGINT et sort en 0. La classe est
scellée parce que la CLI n'écrit que ces deux modes, et que chacun touche aux membres
privés de `ScribeServer` : un mode écrit par un projet n'aurait rien à redéfinir, le
démarrage du moteur (`_start`) et son rechargement (`_reload`) étant privés.

## Plusieurs isolates en production

Un isolate Dart ne tourne que sur un cœur à la fois : un serveur d'un seul isolate
laisse les autres cœurs de sa machine inactifs. `ProductionMode` sert donc sur
`ISOLATES` isolates, par défaut un par processeur que le processus peut utiliser, au
plus 64 (`server/isolate_count.dart`) ; une valeur hors de 1 à 64 arrête le
démarrage en nommant la variable, et `ISOLATES=1` sert sur un seul.
`Platform.numberOfProcessors` compte les cœurs de la machine même dans un conteneur
limité par `docker run --cpus` ou une limite Kubernetes : `availableProcessors` le
ramène au quota de `cpu.max` (cgroup v2), arrondi au-dessus, quand le fichier existe.
Cloud Run et ECS Fargate donnent au conteneur une machine de la taille demandée, que le
compte de la machine reflète déjà.

Le premier isolate ouvre tout et migre, démarre le moteur, dont il est le premier worker, puis démarre les
autres (`ServerIsolate.spawn`), qui reçoivent l'instance d'`App` telle quelle (une classe
constante sans champ, ou dont les champs s'envoient d'un isolate à l'autre) et l'adresse
native du moteur. Chacun relit l'environnement, ouvre ses
propres services, lance `init`, migre, et s'attache au moteur comme un worker de plus (`EngineWorker.attach`), comme une
instance de plus derrière un répartiteur : l'état statique de Dart (les pools, les
modèles inscrits, ce qu'`init` enregistre) appartient à un isolate.
Valkey relie déjà les instances d'un projet, et chaque capacité a été passée en revue
pour deux isolates d'un même processus :

- la migration tourne une fois : le premier isolate l'a faite avant que les autres
  démarrent, et le `Migrator` la prend de toute façon sous un verrou consultatif ; les
  autres ne trouvent rien à appliquer, et l'installation des réactions, sous son propre
  verrou, n'écrit rien quand le catalogue est à jour ;
- les tâches périodiques prennent leur occurrence par un verrou dans Valkey, les files
  partagent leur broker (le consommateur de Valkey porte un identifiant aléatoire par
  isolate), les événements temps réel passent par les canaux de Valkey (une connexion
  d'abonnement par isolate), la limite de débit et celle des files comptent dans Valkey,
  et le cache partage ses calculs en cours dans l'isolate puis par le verrou de Valkey ;
- ce qui reste propre à un isolate : le transport en mémoire du temps réel
  (`RealtimeCapability.useMemory`, pour les tests, qui ne relie pas deux isolates), les sessions
  SMTP et les connexions de stockage (une par isolate), la concurrence des
  consommateurs de chaque file et des tâches, qui vaut par isolate comme par instance,
  et tout état qu'un projet garde en mémoire, un compteur ou une liste, qui existe une
  fois par isolate : un tel projet pose `ISOLATES=1`. Ce qu'`init` doit faire une seule
  fois par déploiement va dans une migration ;
- le pool de Postgres : un pool par isolate multiplierait les connexions, huit fois
  `pool=10` sur huit cœurs, soit 80 des 100 connexions par défaut de Postgres.
  `DatabaseCapability.open(sharedBy:)` divise le `pool` de chaque adresse (`DATABASE_URL`,
  `DATABASE_DIRECT_URL`, `DATABASE_READ_URL`) entre les isolates, arrondi au-dessus et au
  moins deux chacun : 10 sur 8 isolates donnent 2 par isolate, soit 16 pour le processus.
  `Valkey.open(sharedBy:)` divise de même le `pool` de `VALKEY_URL` (4 par défaut),
  arrondi au-dessus et au moins une connexion par isolate, qui suffit puisqu'elle
  pipeline toutes ses commandes ; les clients dédiés aux lectures bloquantes et ceux des
  brokers de files ne sont pas divisés (`backend/clients/valkey.md`) ;
- le journal : chaque isolate écrit ses lignes sur la sortie standard, une écriture par
  ligne ; quatre isolates qui écrivent 20 000 lignes JSON chacun dans un tube n'en mêlent
  aucune (relevé du 2026-10-09).

Un isolate qui échoue avant d'écouter arrête le serveur avant `Running on`, avec son
erreur (`RemoteError`) ; un isolate qui se termine pendant qu'il sert termine le
processus en 1, comme une erreur non rattrapée termine un serveur d'un isolate, pour que
la plateforme en relance un plutôt que de servir sur moins de cœurs. Aucun isolate ne lie
de port : seul le moteur écoute, si bien qu'aucun `run` de projet ne peut empêcher les
autres isolates de servir (`scribe_cli/routes.md`, `MainRun`). Le signal n'est écouté que par le premier isolate,
dès avant `Running on` pour qu'un SIGTERM envoyé aussitôt ne tue pas le processus ; il
arrête les autres par un message, et chacun passe par `shutDown` sur ses propres
services. Le processus sort en 0 quand tous ont fini.

Les suites qui protègent ce démarrage sont `test/src/server/ et test/src/http/engine/` et, côté `scribe_cli`,
`server_source_test.dart`. `scribe_server_test.dart` lance `test/src/support/project_server.dart`,
un `ScribeServer` en `ProductionMode`, dans un sous-processus dont il pose tout
l'environnement, et lit l'état des services par une route, parce qu'un défaut de
`ScribeServer` touche tous les projets à la fois. Le test `migrates once, from the first
isolate` passe pour intermittent : relevé du 2026-10-11 sur le VPS, il est passé 28 fois sur
28, sans qu'aucune cause ne se montre à la lecture du `Migrator` ni du démarrage des
isolates ; ses assertions impriment toute la sortie du serveur, pour que le prochain échec
dise lequel des isolates a migré et pourquoi. Le débit se mesure par le banc
(`scribe/bench.md`).

## L'arrêt

`closeOnSignal(server, {grace})` (`server/shutdown.dart`, une bibliothèque à part, si
bien que `runtime.dart` n'importe aucun des services qu'il ferme) attend SIGTERM ou SIGINT
(`signalled`), puis passe la main à `shutDown`. `ProductionMode` appelle les deux pièces
lui-même avant `exit(0)` : `signalled` dans son premier isolate, `shutDown` dans chacun.
`DevelopmentMode` n'y passe pas : `scribe dev` relance son serveur par SIGTERM et n'a pas à
attendre. Sous Windows, où SIGTERM ne peut pas être écouté, seul SIGINT l'est.

`shutDown` cesse d'accepter des connexions, arrête les tâches périodiques, ferme le bus du
temps réel (`RealtimeBus.closeCurrent`), si bien que chaque socket de `Subscription` se ferme
en 4503 et que son client se reconnecte ailleurs, ferme avec le même code chaque socket
qu'a ouvert `webSocketHandler` (`closeWebSockets`), laisse aux requêtes en cours et aux
fermetures des sockets `grace` pour finir, coupe ce qui reste, puis ferme les services de
l'isolate (`closeServices`) : les tâches, les files, le courriel, les SMS, le stockage, les
clients de `auth` vers Google et Apple, la base, Valkey, puis oublie le texte du moteur
qu'ajoutaient les mesures (`Metrics.appended`). `grace` vaut 8 s, sous les 10 s que Cloud
Run laisse avant de tuer le processus (ECS en laisse 30 par défaut). Sans lui, un
déploiement couperait toutes les requêtes en cours et fermerait les sockets en 1006.

Un socket qu'une route ouvre elle-même par `webSocketHandler` n'est pas suivi par le bus :
`upgrade.dart` tient l'ensemble des sockets ouverts de l'isolate (`_openSockets`), où chacun
entre à sa montée et d'où il sort quand il se termine. Le suivi ne se voit pas sur le coût
d'un socket (216 à 249 µs par ouverture, écho et fermeture sans lui, 207 à 233 µs avec,
relevé du 2026-10-09). `test/src/server/shutdown_test.dart` lance un vrai serveur, lui
envoie SIGTERM pendant des requêtes lentes et vérifie leurs 200, le 4503 d'un socket de
`Subscription` et d'un socket brut, et la sortie en 0.

## Servir un fichier

Le serveur ne sert que des routes. Un fichier que lisent les clients passe par une route,
qui rend ses octets (`Response.bytes`, ou `Response.stream` pour un gros fichier) derrière
l'authentification et les middlewares de son dossier, ou par le seau public du bucket, lu à
l'adresse que donne `url`, derrière `PUBLIC_BUCKET_URL` sur un VPS
(`backend/capabilities/storage/bucket.md`). Un projet qui garde un dossier `public/` à sa racine est
refusé par `scribe generate`, `scribe dev` et `scribe build` (`ScribeCommand.validate`,
`scribe_cli/global.md`).

Le site d'alchemy, servi par `scribe dev` sous `/_alchemy/`, a ses propres fichiers, ceux
d'`alchemy/site/compiled/` du dépôt, qu'alchemy sert lui-même (`_siteFiles`, `http/alchemy/alchemy.dart`) :
la liste se fait une fois, et une requête ne nomme un fichier que s'il est dans la liste,
si bien que `..`, une barre encodée ou un NUL n'atteignent jamais le disque
(`alchemy.md`).

## Le rechargement à chaud

`hotReload` ouvre le serveur, puis surveille chaque fichier `.dart` sous le dossier
courant, sauf `.dart_tool/`, `build/` et `.git/`. Après un changement, et une demi-seconde
de calme pour regrouper les enregistrements, il demande à la VM, par son service,
`reloadSources` pour chaque isolate, puis ferme le serveur et en rouvre un sur le
nouveau code. Il écrit les lignes que `scribe dev` lit :
`[hotreload] Hot reload is enabled.`, puis `[hotreload] HH:MM:SS - Application
reloaded.` à chaque rechargement, et sur la sortie d'erreur
`[hotreload] HH:MM:SS - Hot reload failed: ...` quand la VM refuse. Sans le service de
la VM, le serveur démarre une fois et une ligne dit que le rechargement est éteint. La
surveillance est prête avant la première ligne, si bien qu'un changement fait dès que
le serveur répond n'est pas perdu.

`DevelopmentMode` passe par `reloadInPlace`, la même boucle, dont la fonction reçoit le
serveur en cours et décide de ce qu'il devient (`ScribeServer._reload`). Elle reconstruit
la table et les réglages du moteur, puis les compare, dans le JSON que le moteur lit
(`_tableOf`), à ceux de son démarrage (`EngineHttpServer.swapHandlers`) : quand ils sont
identiques, seul le code d'une route a changé, et le moteur garde sa table, ses
connexions et ses compteurs, l'`EngineDispatch` de son démarrage prenant les
gestionnaires construits sur le nouveau code (`EngineDispatch.adopt`) ; une requête en
cours finit sur l'ancien. Une route ajoutée ou retirée, un motif, une méthode, une borne
d'une route (`maxBodyBytes`, `bodyTimeout`, `deadline`, les réglages d'une
`Subscription`) ou un réglage lu dans l'environnement (`CORS_ORIGINS`,
`TRUSTED_PROXY_HOPS`, `MAX_CONCURRENT_REQUESTS`) qui change demande une autre table, que
le moteur ne sait pas changer une fois qu'il écoute : le moteur s'arrête, sans délai de
grâce, et un autre démarre sur le même port, qu'il prend aussitôt puisque le moteur pose
`SO_REUSEADDR` sur son socket ; aucune attente n'est nécessaire. Arrêter le moteur à
chaque rechargement est écarté : il fermerait les connexions et les WebSockets ouverts,
et remettrait ses compteurs à zéro, pour un changement que le moteur ne voit pas.
`engine_serve_test.dart` vérifie l'échange et ses refus, et les tests de `scribe_cli` le
rechargement de bout en bout (`.claude/scribe/scribe_cli/dev_server.md`).

Le rechargement est écrit sur `vm_service` et `watcher` (`server/live_reload.dart`).
`hotreloader`, la bibliothèque de rechargement courante, est écarté (relevé du 2026-10-06, version
4.4.0) : elle ne surveille que `bin/`, `lib/`, `test/` et les fichiers de configuration de
pub, si bien que ni la modification ni l'ajout d'une route de `routes/` ne rechargeraient
le serveur, et elle ne sait pas ajouter un dossier à sa liste, seulement en retirer.
