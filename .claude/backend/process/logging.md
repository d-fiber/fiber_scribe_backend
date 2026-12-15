# Le journal, `Logger` et `Redaction`

`lib/src/process/logging/` porte le journal de scribe : une ligne par
événement sur la sortie standard, et le masquage des secrets qu'elle pourrait citer. Le
serveur, chaque capacité et chaque client écrivent par un `Logger`, et une route ou le code
d'un projet fait de même. `package:fiber_scribe_backend/process.dart` publie `Logger`, `LogLevel`,
`LogFormat` et `TraceContext` ; `Redaction` et `LogSink` restent internes.

```
process/logging/
  logger.dart          Logger, LogLevel, LogFormat, LogSink
  redaction.dart       Redaction : le masquage des secrets
  trace_context.dart   TraceContext : la trace W3C de la requête en cours
```

Les règles du masquage et la lecture de `traceparent` vivent dans le kit de `scribe/core`
(`.claude/scribe/core/kit.md`, « Le masquage des secrets » et « La trace W3C »), écrites
une fois en Rust pour tout langage qu'une liaison sert.

## Le journal va sur la sortie standard

Docker sur un VPS, Cloud Logging sur Google Cloud et CloudWatch sur AWS ramassent tous
ce qu'un conteneur écrit sur sa sortie standard. Le `Logger` écrit donc là, et nulle
part ailleurs : pas de fichier de journal, pas d'envoi vers un service depuis le code.
C'est à la fois le plus simple et le seul choix qui reste vrai sur les trois cibles :
changer de cible ne change pas le journal.

Un serveur qui expédie lui-même ses lignes vers un service (un client Cloud Logging, un
agent CloudWatch embarqué, un fichier tourné par le processus) est écarté : il lierait le
code à une cible et ajouterait un réseau et ses pannes sur le chemin de chaque ligne, pour
faire ce que la plateforme fait déjà en lisant la sortie standard.

Chaque isolate du serveur écrit sur la même sortie standard ; `stdout.writeln` fait une
seule écriture par ligne, si bien que des isolates qui écrivent en même temps ne mêlent
pas leurs lignes (`backend/http/server.md`, « Plusieurs isolates en production »).

## Une ligne

`const Logger(scope)` donne un journal pour un scope, et ses méthodes `debug`, `info`,
`warning`, `error` et `critical` écrivent une ligne à ce niveau. `error` et `critical`
prennent en plus l'erreur et sa pile.

```dart
const log = Logger('auth:sign-in');
log.info('session issued', fields: {'account_id': id});
log.error('refresh failed', error: error, stackTrace: stackTrace);
```

Par défaut, la ligne est un objet JSON, parce que Cloud Logging et CloudWatch le lisent
comme une entrée structurée et permettent de chercher par champ :

```json
{"severity":"INFO","time":"2026-10-01T09:12:03.412Z","scope":"auth:sign-in","message":"session issued","request_id":"01J9...","trace_id":"4bf92f35...","span_id":"b7ad6b71...","account_id":"01J8..."}
```

- **`severity`** suit les noms que Cloud Logging reconnaît : `DEBUG`, `INFO`,
  `WARNING`, `ERROR`, `CRITICAL` (`LogLevel.severity`). CloudWatch lit le même JSON sans
  convention particulière.
- **`time`** est l'heure UTC de `Clock.now()`, qu'un test fixe par `Clock.use`.
- **`scope`** nomme le paquet et le sujet, en minuscules, avec `:` pour préciser. scribe
  écrit sous `server`, `http`, `http:access`, `http:upload`, `http:webhook`, `auth`,
  `bucket`, `bucket:uploads`, `cache`, `cron`, `database`, `database:migrations`,
  `database:verify`, `health`, `mail`, `metrics`, `queue`, `rate_limit`, `realtime`, `sms`,
  `trigger`, `trigger:install` et `valkey`.
- **`message`** est en anglais, court, en minuscules, et dit ce qui s'est passé
  (`session issued`, `job failed, tried again later`, `slow query`). Les valeurs vont
  dans `fields`, jamais concaténées dans la phrase, sinon on ne peut plus chercher par
  valeur.
- **`request_id`** relie les lignes d'une même requête. Il n'apparaît que dans la
  portée qu'ouvre le middleware `requestScope()`, qui le renvoie dans l'en-tête
  `x-request-id` de la réponse ; « La corrélation d'une requête », plus bas, dit d'où il
  vient.
- **`trace_id`** et **`span_id`** viennent du `TraceContext` de la requête : la trace
  W3C qu'elle continue ou commence, et le segment que ce serveur y ouvre. Ils relient
  les lignes de ce serveur à celles de l'équilibreur et des services appelés.
- **`error`** et **`stack_trace`** portent le texte de l'erreur, masqué, et sa pile.
  Une erreur ou une pile dont le `toString` lève s'écrit par son type, suivi de `(its
  toString threw)` (`Redaction.textOf`) : sans cela, la ligne lèverait à son tour, au
  milieu du `catch` qui journalisait, et une file n'enterrerait jamais le travail épuisé
  dont l'erreur ne s'affiche pas.

Les clés de la ligne, `severity`, `time`, `scope`, `message`, `request_id`, `trace_id`,
`span_id`, `error` et `stack_trace`, gardent toujours ce que le `Logger` y a écrit : un champ qui prend l'un de
ces noms, ou un nom déjà pris dans la ligne, s'écrit `field_<nom>` et garde sa valeur.
Un appelant ne forge donc ni l'identifiant de requête ni le niveau d'une ligne. Une
valeur que JSON ne sait pas écrire s'écrit par son texte (`'$value'`).

`LOG_FORMAT=text` donne une ligne lisible dans un terminal, `SEVERITY [scope] message`
suivi des champs en `clé=valeur`, sans l'heure :

```
WARNING [test:log] slow ms=40
```

## La corrélation d'une requête

Une requête traverse un équilibreur, ce serveur, puis les services qu'il appelle, et
chacun écrit son propre journal. `requestScope()`
(`http/middleware/request_scope_middleware.dart`) ouvre autour de chaque requête un `TraceContext`, à côté
du `RequestScope`, et le `Logger` écrit `trace_id` et `span_id` sur chaque ligne écrite
dans cette portée, comme `request_id`.

Ce qu'envoie le client ne sert que derrière des proxies de confiance, ceux que
`TRUSTED_PROXY_HOPS` déclare, la règle qui décide déjà de lire `X-Forwarded-For`
(`backend/http/context.md`). Avec au moins un proxy déclaré :

- un `x-request-id` reçu devient l'identifiant de la requête s'il compte de 1 à 64
  caractères parmi les lettres, les chiffres, `-`, `_`, `.` et `:` ; une autre valeur est
  écartée entière, plutôt que nettoyée. Sur le moteur, c'est lui qui lit l'en-tête et donne
  l'identifiant (`.claude/scribe/core/engine.md`) ; `forwardedRequestId` applique la même
  règle à une requête construite en mémoire ;
- un `traceparent` valide fait continuer sa trace : ce serveur garde le `trace-id`, tire un
  `span_id` neuf de 8 octets et ne garde que le bit « échantillonné » des drapeaux, le seul
  que la version `00` définit. `TraceContext.continuing`, par le `TraceSpan` du kit, suit la
  spécification W3C Trace Context : 55 caractères pour la version `00`, les 55 premiers
  suivis d'un `-` pour une version plus récente, `ff` refusée, des identifiants en
  hexadécimal minuscule et jamais tout à zéro. Un `tracestate` de 512 caractères au plus,
  tous ASCII visibles ou espaces, part avec la trace ; un plus long est jeté plutôt que
  coupé au milieu d'une entrée.

Sans proxy déclaré, ou pour une valeur refusée, la requête reçoit un identifiant neuf et
une trace neuve, non échantillonnée, dont le kit tire les identifiants de l'aléa du
système. Un client qui parle directement au serveur écrit ces en-têtes comme il veut, et
accepter ses valeurs lui laisserait coller ses requêtes sur l'identifiant ou la trace d'un
autre dans le journal ; un proxy de confiance, lui, écrit ou vérifie le sien. La même règle
vaut pour les deux en-têtes, plutôt qu'une confiance à part pour `traceparent`, pour qu'un
réglage unique dise à quoi le serveur se fie.

La réponse renvoie `x-request-id`, et pas `traceparent`, que la spécification ne renvoie
pas. `CloudClient` envoie `traceparent`, et `tracestate` s'il existe, à chaque appel vers
AWS ou Google fait pendant la requête (`backend/clients/cloud.md`, « Le client »). Les
pilotes de SMS et de courriel parlent à des tiers, à qui l'identifiant d'une trace
n'apprend rien d'utile, et ne l'envoient pas.

## Le niveau et le format

`LogLevel` va de `debug` à `critical`, et une ligne sous le minimum n'est pas écrite :
le test du niveau est la première instruction de `log`, et une ligne filtrée coûte
8 ns (relevé du 2026-10-09, binaire AOT). `Logger.isEnabled(level)` permet à un appelant
dont les champs coûtent à construire de ne pas les construire pour une ligne que le
niveau supprimera.

Le niveau, le format et la destination sont des réglages du processus, statiques, posés
par `Logger.configure(minimum:, format:, sink:)`. Les défauts sont `info`, JSON et
`stdout.writeln`, et `Logger.reset()` les remet. `Logger.configureFrom(environment)` lit
`LOG_LEVEL` (un nom de `LogLevel`, `info` par défaut) et `LOG_FORMAT` (`json` ou `text`,
`json` par défaut), en toute casse ; une autre valeur lève une `ConfigurationError` qui
nomme la variable et les valeurs admises.

Le serveur généré appelle `configureFrom` en premier dans `ScribeServer._open`, dans chaque
isolate, puisque ces réglages sont statiques et propres à l'isolate, et avant d'ouvrir
Valkey : une valeur inconnue arrête le démarrage avant tout service. Un outil qui n'est pas
le serveur généré l'appelle lui-même.

`LogSink`, une fonction qui reçoit la ligne finie, permet d'envoyer les lignes ailleurs
que sur la sortie standard. C'est ce que fait `LogRecorder` (`package:fiber_scribe_backend/testing.dart`)
dans un test, dont `entries` relit les lignes JSON :

```dart
final log = LogRecorder();
Logger.configure(sink: log.call, format: LogFormat.json);
expect(log.entries.single['message'], 'session issued');
```

## Ce qui n'est jamais écrit

Un journal est lu par plus de monde que les secrets qu'il contiendrait. Le `Logger`
masque donc avant d'écrire, par `Redaction` : chaque champ passe par
`Redaction.redact`, et le texte de l'erreur par `Redaction.redactText`, parce qu'une
erreur cite souvent l'adresse, l'en-tête ou le corps sur lequel elle a échoué. Un
mot de passe, un jeton, une clé d'API, un cookie ou l'en-tête `Authorization` ne
partent donc pas en clair, dès que le nom du champ ou la forme du texte les trahit. Un
secret posé sous un nom anodin (`fields: {'value': password}`) n'est pas reconnu : le
masquage est un filet, et un appelant ne journalise pas un secret.

`Redaction.isSensitiveKey` dit si un nom de champ trahit un secret. La comparaison
ignore la casse, les tirets et les soulignés (`X-Api-Key` et `apiKey` sont pris
tous les deux), et c'est le kit qui la fait (`isSensitiveKey` de `package:engine/kit.dart`). Un nom est sensible s'il contient `password`, `passwd`, `passphrase`,
`pwd`, `secret`, `token`, `authorization`, `cookie`, `apikey`, `privatekey`,
`signature`, `credential`, `jwt`, `sessionid`, `csrf` ou `xsrf`, ou s'il vaut tout
entier `key`, `sig`, `otp`, `pin` ou `auth`. Ces cinq noms courts ne comptent pas au
milieu d'un mot plus long, où ils nomment autre chose (`cache_key_count`, `author`) ; le
cache écrit donc sa clé sous `cache_key`, qui reste lisible. Le verdict sur chaque nom
est gardé côté Dart, jusqu'à 512 noms, ce qui épargne un appel du kit par champ, pour qu'un nom venu de l'extérieur, comme les clés d'un
corps JSON journalisé, ne fasse pas grandir la table sans fin.

`Redaction.redact` rend une copie des champs où chaque valeur d'un nom sensible vaut
`[redacted]`, à toute profondeur, dans une table comme dans une liste. Chaque autre chaîne
passe par `redactText` : un champ `reason` porte souvent le texte d'une erreur. Une valeur
que JSON ne porte pas telle quelle, une `Uri`, un ensemble, une table aux clés qui ne sont
pas des chaînes ou tout autre objet, devient son texte (par `Redaction.textOf`), masqué de
même : une `Uri` de base de données écrit son mot de passe, et une table affichée ses
jetons. Un nombre, un booléen et null restent tels quels.

`Redaction.redactText` garde les mots d'un texte et masque, par `redactText` du kit, les
formes qu'un identifiant y prend :

- les informations d'utilisateur d'une adresse, entre `://` et un `@` sans espace ni
  `/` avant lui ;
- ce qui suit `Bearer` ou `Basic`, en toute casse, puisque HTTP lit le schéma sans
  casse, et le jeton du sous-protocole `bearer.<jeton>` qu'ouvre un WebSocket
  (`backend/http/auth.md`) ;
- la valeur qui suit un nom sensible écrit `nom=valeur` (une requête), `nom: valeur`
  (un en-tête, une table affichée par Dart) ou `"nom": "valeur"` (du JSON, que cite
  l'erreur d'un corps mal formé).

Après `=`, la valeur court jusqu'à une espace, `&`, `;` ou `,` ; après `:`, jusqu'à la
fin de la ligne, `,`, `;` ou `}` ; entre guillemets, jusqu'au guillemet qui la ferme. La
valeur d'un nom qui n'est pas sensible est relue elle aussi, si bien qu'une requête
citée dans une autre (`next=https://app/cb?token=abc`) perd son jeton. Le masquage
penche du côté du secret : `token: expired` perd son dernier mot, et
`Authorization: Bearer abc password=x` tout ce qui suit les deux-points.

```
postgres://app:hunter2@db/x      s'écrit postgres://[redacted]@db/x
GET /x?token=abc&page=2          s'écrit GET /x?token=[redacted]&page=2
{"password":"hunter2"}           s'écrit {"password":[redacted]}
x-api-key: abc123                s'écrit x-api-key: [redacted]
```

Le kit parcourt le texte à la main, sans expression régulière : chaque séparateur est lu
une fois, le nom qui le précède n'est relu que jusqu'à la valeur masquée d'avant, et la
valeur n'est lue qu'après un nom sensible, donc le parcours reste linéaire quoi qu'un
attaquant écrive. Les expressions régulières sont écartées parce qu'un binaire Dart
compilé en avance les interprète : trois d'entre elles y coûtent environ 13 µs pour une
phrase de 60 caractères. Un appel du kit coûte de 170 à 350 ns de plus que le parcours en
Dart pur pour un texte de 30 à 70 caractères, et rien de plus pour un texte d'un Kio ;
une ligne `info` de quatre champs coûte 3,3 à 4,0 µs (relevé du 2026-10-09, binaire AOT).
Le tableau des mesures, et la raison pour laquelle scribe n'a pas de raccourci « rien à
masquer » hors du texte vide, sont dans `.claude/scribe/core/kit.md`.

Deux écritures du serveur masquent ce qu'elles écrivent au-delà des champs :

- **le journal des requêtes**, le middleware `requestLogger()`
  (`http/middleware/access_log.dart`), écrit par `Logger('http:access')` une ligne
  `request answered` (info) avec `method`, `path`, `status` et `duration_ms`, ou
  `request failed` (erreur) avec l'erreur et sa pile, et porte donc `request_id` et
  `trace_id` sous `requestScope()`. Il passe la requête de l'adresse par `redactText`
  (`/live?token=[redacted]`). Avec un `logger`, il écrit à la place une ligne de texte
  (`_Access.textLine`), masquée de même. Une montée en WebSocket n'écrit pas de ligne ;
- **l'échec d'un handler**, que `requestScope()` rattrape et répond en 500
  (`failedRequest`, `http/engine/serve.dart`), s'écrit par `Logger('http')` avec la
  méthode et le chemin sans la requête, l'erreur masquée et l'identifiant de la requête.
  La réponse ne dit rien de l'erreur.

Les lignes du moteur arrivent par `logEngineRecord` (`http/engine/engine_serve.dart`), qui
les écrit sous le `Logger` qu'elles nomment et masque leur champ `query`.

## Les tests

`test/src/process/logging/` couvre la ligne JSON, le format texte, le filtrage, le refus
d'une valeur inconnue et le `toString` qui lève (`logger_test.dart`), chaque forme de nom et
de `redactText` et le temps linéaire (`redaction_test.dart`), la lecture de `traceparent` et
le tri du `tracestate` (`trace_context_test.dart`). Le groupe `requestScope correlation` de
`test/src/http/middleware/request_scope_middleware_test.dart` couvre l'identifiant et la
trace derrière un proxy de confiance et sans lui.
