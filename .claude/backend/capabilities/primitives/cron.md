# Les tâches périodiques, la capacité `cron`

`lib/src/capabilities/primitives/cron/` porte les tâches périodiques d'un projet,
exécutées **une fois par occurrence sur toute la flotte**, quel que soit le nombre
d'instances et d'isolates : leur planning, la tâche (`CronClient` et son
`CronClientBuilder`), la boucle qui les lance, leurs verrous, leur état et les rappels
qui en rendent compte. Un projet déclare une tâche par un élément `<cron>` de son
dossier `*.alchemy`, écrit son travail dans une fonction publique de `lib/` que l'élément nomme, la
pilote depuis une route d'administration par la classe `Cron` que `scribe_cli` génère, et
entend ses tentatives par les rappels de `CronCapability`.

Les verrous vivent dans Valkey, par le `DistributedLock` et le magasin
`CacheStore.current` de la capacité de cache (`backend/capabilities/storage/cache.md`), que
`CacheCapability.open()` branche sur Valkey avant que les tâches s'ouvrent. Les pauses et
la dernière tentative de chaque tâche vivent dans Postgres, dans `__cron_state__`, pour
partir avec les données (« L'état »). Les tâches n'ont donc pas de pilote à elles et
tournent de la même façon sur toutes les cibles.
Les instants d'un planning, fuseaux compris, sont calculés par le kit de `scribe/core`
(`.claude/scribe/core/kit.md`, « Les plannings »), écrit et testé une fois en Rust :
chaque instance d'une flotte s'accorde sur chaque occurrence, et un langage à venir
atteindrait le même calcul.

## Le rangement

```
cron/
  cron_client.dart      CronClient, CronClientBuilder : la déclaration et ses réglages
  cron_capability.dart  CronCapability : open, start, close, le pilotage, les rappels
  cron_event.dart       CronEvent, CronSkip : ce que les rappels reçoivent
  schedule/             quand une tâche sonne ; time_zone.g.dart est généré
  run/                  une tentative et comment elle finit
  scheduler/            la boucle d'une instance, ses verrous et ses places
  report/               ce qu'on dit d'une tentative : le journal, l'état, les rappels
  state/                ce que la flotte sait d'une tâche
```

`package:fiber_scribe_backend/capabilities.dart` (donc `scribe.dart`) en publie ce qu'un projet nomme,
de `CronCapability` à `TimeZone` ; le reste est privé au sujet. Le sujet s'appuie sur
`capabilities/shared/` pour la règle des noms, le sceau des réglages, la liste de rappels,
le journal d'un échec et les travaux en cours.

## Déclarer une tâche

```json
{
  "dailyDigest": {
    "schedule": { "weekdays": "08:00", "zone": "Europe/Paris" },
    "run": "sendDailyDigest",
    "timeout": "30m",
    "retry": 3,
    "catchUp": "15m",
    "jitter": "30s",
    "onFailure": "alertDigestFailed"
  },
  "cleanupExpiredTokens": {
    "schedule": { "every": "30m" },
    "run": "cleanupExpiredTokens"
  }
}
```

```dart
// lib/services/digests.dart
Future<void> sendDailyDigest(CronRun run) => sendDigests(run.system);

Future<void> alertDigestFailed(CronEvent failure) =>
    alerts.send('digest failed: ${failure.error}');

Future<void> cleanupExpiredTokens(CronRun run) => Database.tokens
    .unscoped(run.system)
    .where((o) => o.expiresAt.lt(Clock.now()))
    .delete();
```

Chaque réglage d'un élément `<cron>` est la méthode du même nom de `CronClientBuilder`.
Le travail et la réaction d'échec, qui sont du code, sont des fonctions publiques de premier
niveau de `lib/`, où le projet veut, que `run` et `onFailure` nomment ; le générateur vérifie
leur signature contre le paramètre de la méthode du builder et refuse, en nommant le membre,
une fonction absente ou d'une autre signature (`scribe_cli/manifest.md`, « Les crons »).
`scribe_cli` écrit, dans `lib/gen/capabilities/cron.dart`, un membre de la classe `Cron`
par tâche, typé comme le `CronClient`, et le serveur généré donne la liste de ces membres à
`CronCapability.open`. Une liste tenue à la main par le projet, à côté des déclarations, est
écartée : une tâche déclarée mais oubliée dans la liste ne tournerait jamais, sans que rien
ne le dise.

- **Le nom est l'identité.** Il vient du nom du membre, en kebab case (`dailyDigest` donne
  `daily-digest`), et doit tenir en 3 à 63 minuscules, chiffres et tirets, commençant par
  une lettre, sans quoi `CronClientBuilder` lève une `ArgumentError` : il entre dans la clé
  des verrous et de l'état. Une tâche renommée repart sans état et laisse expirer ses
  anciens verrous. Deux tâches du même nom font lever une `DuplicateDeclarationError` à
  `CronCapability.open`.
- **`schedule` et `run` sont obligatoires**, `..schedule(planning)` et `..run(travail)`
  sur le builder. `CronCapability.open` lève une `StateError` pour une tâche sans l'un ou
  l'autre, en nommant la méthode à appeler, plutôt que de laisser la tâche échouer à sa
  première occurrence.
- **`timeout`**, `..timeout(durée)`, dix minutes sans lui (`CronClient.defaultTimeout`),
  est le temps qu'on attend une tentative et qu'on tient l'occurrence contre la suivante.
  Au-delà, le travail est prié de s'arrêter et la tentative compte comme dépassée, mais le
  travail garde son verrou d'exécution et sa place jusqu'à sa vraie fin (« Le dépassement
  du `timeout` ») : un travail plus long que sa période se donne un `timeout` plus long.
- **`retry`**, `..retry(n)`, de 1 à 10, bornes que le schéma, la lecture et la règle de `<cron>` refusent aussi, retente une occurrence dont le travail a levé.
- **`catchUp`**, `..catchUp(fenêtre)`, lance, au démarrage d'une instance, l'occurrence
  que toute la flotte a manquée dans la fenêtre (« Les occurrences manquées »).
- **`jitter`**, `..jitter(max)`, décale le démarrage de chaque occurrence (« Le
  décalage »).
- **`onFailure`**, `..onFailure(réaction)`, réagit à l'échec définitif d'une occurrence de
  cette tâche (« Les rappels »).

Une durée s'écrit comme un nombre entier suivi de `ms`, `s`, `m`, `h` ou `d`. La lecture
d'un membre (`DeclaredCron.fromJson`) refuse, en le nommant, une durée mal écrite ou un
réglage inconnu, mais ne borne `retry` qu'à partir de zéro : le 1 à 10 reste au builder, qui
lève une `ArgumentError` au démarrage, comme pour une durée nulle ou négative de `timeout`,
`catchUp` ou `jitter`. Sur le builder, chaque réglage se donne une seule fois, sinon
`DuplicateDeclarationError`. `CronCapability.open` scelle chaque tâche qu'il lit, et un
réglage donné ensuite lève une `StateError`, puisque la boucle ne le relirait pas.

**Le travail reçoit un `CronRun`.** Il n'y a pas de requête quand une tâche tourne, donc
pas d'appelant : `run.system` est la preuve `System`, nommée `cron:<nom>`, par laquelle
une table possédée se lit et s'écrit au-delà de son filtre par propriétaire
(`unscoped(run.system)`). `run.occurrence` est l'instant prévu de l'occurrence, en UTC,
avant décalage, le même sur toutes les instances et pour toutes les tentatives : c'est
lui qui sert de clé à ce que le travail écrit, pas l'horloge de l'instance qui le lance,
qui changerait d'une tentative à l'autre. `run.attempt` dit quelle tentative tourne, à
partir de un. Un test construit un `CronRun` pour appeler le travail d'une tâche
directement.

`auth` et le stockage déclarent chacun leur tâche, `AuthCapability.sweep` (`auth-sweep`,
toutes les heures, `backend/capabilities/security/auth/tables.md`) et
`BucketCapability.reconciliation` (`bucket-reconcile`), que le serveur ajoute aux tâches du
projet quand `auth` ou le stockage est ouvert.

## Comment les tâches sont construites

Le chemin d'une occurrence traverse cinq rôles, chacun dans sa classe :

1. **`Scheduler` décide quand.** Il tient une `ScheduledCron` par tâche, qui sait sa
   prochaine occurrence, son décalage, la nouvelle tentative due et le bail en cours, et
   il dort jusqu'au prochain réveil. Il porte aussi l'arrêt et le pilotage (états,
   pause, reprise, déclenchement).
2. **`OccurrenceStarter` décide si.** Avant chaque occurrence due, il pose trois
   questions dans leur ordre : la tentative précédente tourne-t-elle ici, cette
   instance a-t-elle pris l'`OccurrenceLock`, la tâche est-elle en pause. La pause se
   lit après le verrou, par la seule instance qui a gagné l'occurrence : lue avant, elle
   coûterait une lecture en base par isolate de la flotte à chaque occurrence, et chaque
   isolate journaliserait le même saut. Une nouvelle tentative ne pose que la
   troisième.
3. **`TryRunner` lance une tentative**, sous le `RunningLease` et une place de `Slots`,
   dans son `timeout`, et la résume en un `Outcome`. Il repose la première question pour
   toute tentative, puisqu'un déclenchement à la main ne passe pas par
   l'`OccurrenceStarter`, et refuse de son côté une tentative dont le bail dit qu'elle
   tourne ailleurs. Sur un `Failed`, il demande à la `CronRetry` de la tâche quand la
   suivante démarre.
4. **Un `CronObserver` est mis au courant** par une `CronNews` : `TryStarted` au début,
   `TryRetried` à la nouvelle tentative, `TryEnded` à la fin, `TrySkipped` au saut,
   chacune avec ses seules données. `Scheduler` en tient un seul, une `ObserverChain` de
   trois observateurs dans cet ordre : `LogObserver`, `StateObserver`,
   `CallbackObserver`. L'état est donc écrit avant qu'un rappel l'entende, et un rappel
   qui le relit y trouve la tentative dont il parle.
5. **`StateStore.current` garde l'état et la pause** : `PostgresStateStore` dans
   `__cron_state__`, ou `CacheStateStore` dans les clés que nomme `CronKeys`, et
   `StoredState` décode ce que l'un ou l'autre rend. `CronKeys` nomme aussi les clés des
   verrous, à un seul endroit.

La hiérarchie ne sert que là où plusieurs cas sont réellement interchangeables :

- **`Outcome`, `MonthDay`, `Schedule` et `CronNews` sont scellées** : le compilateur exige de
  compléter chaque `switch` le jour où un cas s'ajoute.
- **`CronObserver` est une interface à trois implémentations**, plus la chaîne qui les
  enchaîne. Un observateur n'a qu'une méthode, `hear(news)`, qui fait un `switch` sur la
  nouvelle. L'interface reste une classe plutôt qu'un type de fonction, malgré son membre
  unique, parce que la chaîne nomme l'observateur qui lève par son type, qu'une fermeture
  réduirait à `Closure`. Un observateur qui lève est rattrapé par l'`ObserverChain`, qui
  journalise `observer failed` en `ERROR`, avec sa trace et le type de l'observateur, puis
  met au courant les suivants. `TryRunner` attend la chaîne trente secondes au plus à chaque
  nouvelle (`TryRunner.defaultObserverLimit`), puis la laisse tourner sans l'attendre, avec
  l'avertissement `cron observers still running, no longer waited for` : la boucle renouvelle
  le bail tant que la tentative le tient, et un rappel du projet qui ne rend jamais la main
  tiendrait sinon la tâche hors service sur toute la flotte. Rendre le bail avant les rappels
  de fin est écarté : le rappel de début tourne avant le travail, sous le bail, et un seul
  mécanisme couvre les deux.
- **`StateStore` est une interface à deux implémentations**, réellement interchangeables : un
  serveur garde l'état en base, un test sans base dans le cache. Le magasin en cours est
  `StateStore.current`, que `CronCapability.open` règle, comme `CacheStore.current` pour le
  cache : les observateurs qui l'écrivent sont des constantes de la chaîne du `Scheduler`, et
  un magasin passé en instance à chacun ne les rendrait pas plus simples.

Ailleurs, pas d'héritage : une classe abstraite pour une seule implémentation (le verrou, les
places, la politique de nouvelle tentative) serait une indirection sans rien à substituer. Les
constantes vivent avec ce qu'elles règlent. L'horizon de trente ans d'un planning est celui du
kit (`calendar::HORIZON_YEARS`).

## Le planning

Un planning est fait de valeurs typées, jamais d'une chaîne que la boucle lirait : une
heure, un jour ou un fuseau qui n'existe pas ne compile pas, ou au plus tard fait
échouer la déclaration de la tâche. Les heures que la base écrit en texte (`"03:00"`, ou
ses colonnes `hour` et `minute`) sont lues par le générateur, qui refuse, en nommant la tâche,
une heure fausse ou une zone inconnue, et deviennent ces valeurs dans le code généré.

| Fabrique | Sonne |
| --- | --- |
| `Schedule.every(période)` | à période fixe, sur la grille de l'époque Unix, en UTC |
| `Schedule.hourly(minute:, zone:)` | à une minute de chaque heure |
| `Schedule.daily([TimeOfDay...], zone:)` | à des heures de chaque jour |
| `Schedule.weekdays(TimeOfDay, zone:)` | à une heure, du lundi au vendredi |
| `Schedule.weekly([Weekday...], at:, zone:)` | à une heure, les jours de la semaine donnés |
| `Schedule.monthly(MonthDay, at:, zone:)` | à une heure, un jour de chaque mois |

```dart
Schedule.every(const Duration(minutes: 30));
Schedule.hourly(minute: 15);
Schedule.daily(const [TimeOfDay(8), TimeOfDay(20, 30)], zone: TimeZone.europeParis);
Schedule.weekdays(const TimeOfDay(9));
Schedule.weekly(const [Weekday.monday, Weekday.friday], at: const TimeOfDay(9));
Schedule.monthly(MonthDay.last, at: const TimeOfDay(18));
Schedule.monthly(const MonthDay.nth(2, Weekday.friday), at: const TimeOfDay(9));
Schedule.monthly(const MonthDay.nearestBusinessDay(15), at: const TimeOfDay(8));
```

Un projet n'écrit pas ces fabriques lui-même : son membre porte l'une de `every: "30m"`,
`hourly: 15` (la minute), `daily: ["08:00", "20:30"]`, `weekdays: "09:00"`,
`weekly: { days: ["monday", "friday"], at: "09:00" }` et
`monthly: { day: 1, at: "06:00" }`, avec une `zone` nommée comme l'IANA, et le générateur
écrit la fabrique qui lui répond (`scribe_cli/manifest.md`, « Les crons »). Le jour de
`monthly` y est un nombre de 1 à 31, `last`, `lastBusinessDay`, `{ beforeLast: 2 }`,
`{ nth: 2, weekday: friday }`, `{ lastOf: friday }` ou `{ nearestBusinessDay: 15 }`, chacun
la fabrique de même nom de `MonthDay`.

- **`Schedule.every`** sonne sur la grille qui part de l'époque Unix, pas une période
  après le démarrage de l'instance : comptée depuis le démarrage, deux instances
  nommeraient deux séries d'instants décalées, et une tâche d'une minute tournerait une
  fois par instance. La période est un nombre entier de minutes, au moins une, sinon
  `ArgumentError`.
- **`TimeOfDay`** est une heure et une minute. Son constructeur est `const`, avec des
  `assert` sur les bornes : `const TimeOfDay(25)` ne compile pas, et l'analyse le signale
  dans l'éditeur. Les `assert` sont coupés hors des tests et du mode de développement,
  donc un `TimeOfDay` bâti à l'exécution (`TimeOfDay(heure)` lu d'un réglage) est
  revérifié par la fabrique qui le reçoit, qui lève une `ArgumentError` ; `MonthDay` fait
  de même. `TimeOfDay.midnight` vaut 00:00, et `toString` l'écrit `HH:mm`.
- **`Weekday`** est un enum, ce qui retire le piège du dimanche, 0 pour cron et 7 pour
  `DateTime.weekday`. `Weekday.workdays` vaut du lundi au vendredi.
- **`MonthDay`** est scellée, un cas par façon de nommer un jour du mois : `on(15)`,
  `last`, `beforeLast(2)`, `nth(2, Weekday.friday)`, `lastOf(Weekday.friday)`,
  `nearestBusinessDay(15)` (le jour ouvré le plus proche sans quitter le mois : un samedi
  1er donne le lundi 3, un dimanche qui finit le mois le vendredi d'avant) et
  `lastBusinessDay`. Un mois qui n'a pas le jour demandé, le 31 avril ou un cinquième
  lundi, est sauté.
- **Le fuseau** est un `TimeZone`, UTC par défaut, et tout planning sauf `every` lit les
  horloges de son fuseau, `hourly` compris : la minute 0 à Calcutta, décalée de cinq
  heures et demie, est la minute 30 en UTC.
- **Une liste vide** de `daily` ou de `weekly` lève une `ArgumentError`, comme une minute
  de `hourly` hors de 0 à 59.

Il n'y a pas d'expression cron en texte, et c'est un choix : `'0 9 * * MON-FRI'` se lit
vite mais se trompe aussi vite, et sa règle des deux champs de jour (un jour qui
correspond à l'un ou à l'autre sonne) surprend même ceux qui l'écrivent. Ce que le texte
disait au-delà des fabriques, comme toutes les quinze minutes entre 9 h et 18 h en
semaine ou un mois précis de l'année, n'a pas de fabrique : un besoin réel s'ajoute dans
`schedule/`, typé, avec ses tests. Il n'y a pas non plus de secondes : les verrous d'une
occurrence se prennent à la minute et la boucle dort jusqu'à trente secondes, et un
travail plus fréquent qu'une minute est un travail de file (`backend/capabilities/primitives/queue.md`).

**Les changements d'heure** : une heure locale sautée par le passage à l'heure d'été
n'arrive pas ce jour-là, et une heure répétée par le retour à l'heure d'hiver n'arrive
qu'une fois, au second de ses deux instants dans un fuseau à l'est d'UTC et au premier à
l'ouest, même demandée entre ses deux passages (`.claude/scribe/core/kit.md`, « Les
plannings », dit pourquoi).

**Le calcul.** Un planning ne calcule rien lui-même : chaque fabrique vérifie ses
valeurs, lève ses propres `ArgumentError`, puis décrit le planning au kit, qui le garde
derrière une poignée (`CronSchedule` de `package:engine/kit.dart`) : une période pour
`Every`, et pour `Calendar` le nom du fuseau, les jours (`ScheduleDays`, que
`MonthDay.days` et `Weekday.number` fournissent) et les heures en paires `(heure,
minute)`, `hourly` donnant ses vingt-quatre heures. `Schedule.next` demande l'instant
suivant au kit, à la microseconde, et lève une `StateError` (`This pattern has no
occurrence in 30 years.`) quand le kit n'en trouve pas dans les trente ans, ce
qu'aucune fabrique ne construit. La recherche elle-même, ses sauts de jour en heure et
en minute et le choix d'une heure locale sautée ou répétée, est décrite dans le kit.
`Calendar.zone` garde le `TimeZone` du planning.

### Les fuseaux

Les fuseaux se nomment par une constante de `TimeZone` (`TimeZone.europeParis`,
`TimeZone.utc` par défaut), jamais par une chaîne : une faute de frappe ne compile pas, et
l'éditeur propose la liste. `TimeZone` est un `extension type` sur le nom IANA, sans coût
à l'exécution, dont le constructeur est privé, si bien qu'aucun nom inventé ne peut en
devenir un. `TimeZone.values` les liste toutes. Les zones `Etc/GMT` gardent le signe
POSIX de leur nom, inversé : `TimeZone.etcGmtPlus5` est cinq heures derrière UTC.

Les 340 constantes, plus `utc`, sont générées depuis la liste des zones de
`package:timezone` 0.11.2 (base IANA 2026e), une dépendance de développement de `scribe`
que seuls l'outil et le test lisent, par `tools/generate_time_zones.dart`.
Les règles de chaque zone sont celles de la base que le kit embarque, `jiff-tzdb` 0.1.9, de
la même version 2026e : la liste de `timezone` sert parce qu'elle ne retient que les zones
canoniques, quand la base du kit compte aussi les liens (598 noms contre 340). Monter
`timezone` demande de monter `jiff-tzdb` à la même version, de relancer l'outil depuis
`` (`dart run tools/generate_time_zones.dart`) puis `dart format lib`.
`test/src/capabilities/primitives/cron/schedule/time_zone_test.dart` échoue tant que le
fichier, la base de `timezone` et celle du kit divergent : c'est lui qui tient le fichier à
jour, aucun autre contrôle ne relance l'outil.

Au-delà de 2037, les deux bases divergent, et c'est le kit qui a raison : les données de
`timezone` s'arrêtent à 2037 et ne connaissent plus d'heure d'été ensuite, quand celles du
kit appliquent la règle qui continue (relevé du 2026-10-20, heure par heure de 2020 à
2045 sur toutes les zones : aucun écart avant le 2038-03-14, puis 99 zones à heure d'été
qui en restent à l'heure d'hiver chez `timezone`).

### Le décalage

`..jitter(max)` démarre chaque occurrence jusqu'à `max` après son instant. Le décalage
(`Jitter`) est tiré par le kit (`jitteredStart`) du nom de la tâche et de l'instant, par
le hachage FNV-1a sur 32 bits des unités UTF-16 de `<nom>@<millisecondes>`, et non au
hasard ni par `String.hashCode`, que rien ne garantit d'un processus à
l'autre : toutes les instances tirent le même pour la même occurrence, se réveillent
ensemble, et le verrou les départage comme sans décalage. Tiré au hasard sur chaque
instance, il ferait gagner la plus pressée, et la répartition ne vaudrait plus rien.
Deux tâches qui partagent un instant, `Schedule.hourly()` par exemple, démarrent donc à
deux moments différents, ce qui étale la charge du début d'heure sur la base et les
services appelés. Le décalage reste sous le temps qui sépare l'occurrence de la
suivante, pour que l'ordre des occurrences tienne même quand `max` dépasse la période.
Les verrous et `run.occurrence` gardent l'instant prévu, pas l'instant décalé.

## Une occurrence, une fois

Ce qui fait qu'une flotte s'accorde sur une occurrence n'est pas le verrou, c'est le
calendrier : chaque instance calcule les mêmes instants à partir du même planning. Le
verrou départage ensuite celles qui y arrivent ensemble. Trois gardes, qui ne traitent
pas le même risque :

| Garde | Portée | Contre quoi |
| --- | --- | --- |
| le verrou d'occurrence, `cron:lock:<nom>:<instant en millisecondes>` | la flotte | deux instances qui atteignent la même occurrence |
| le verrou d'exécution, `cron:running:<nom>`, renouvelé | la flotte | une occurrence qui démarre alors que la précédente court encore, ici ou ailleurs |
| les places, 20 par défaut, au moins une | une instance | beaucoup de tâches qui sonnent la même minute et saturent le processus |

Une instance, ici, est un isolate : un serveur de production en lance plusieurs, chacun
ouvre ses propres services et sa propre boucle (`backend/http/server.md`, « Plusieurs isolates en
production »). Les verrous, dans Valkey, valent pour tous les isolates de toutes les
machines ; les places valent par isolate.

- **Le verrou d'occurrence n'est jamais rendu.** Il est tenu jusqu'à l'occurrence
  suivante, avec le `timeout` pour plancher : rendu à la fin du travail, il laisserait
  une instance plus lente prendre la même occurrence un instant plus tard et la rejouer.
- **Le verrou d'exécution est rendu à la fin du travail**, même au-delà de son `timeout`,
  et tenu entre-temps par un bail de deux minutes (`RunningLease.lease`), que la boucle
  renouvelle à chacun de ses réveils, au plus toutes les trente secondes, dès que le
  dernier renouvellement a vingt secondes (`RunningLease.renewEvery`). Une instance qui
  meurt le libère donc deux minutes plus tard au plus, et non après le `timeout`, qui
  peut valoir des heures ; une instance vivante le garde aussi longtemps que son travail
  court. Le bail survit à trois réveils manqués avant qu'une autre instance puisse le
  prendre. Il vaut deux minutes quel que soit le `timeout` : un bail ramené à un
  `timeout` de trente secondes expirerait entre deux réveils pendant qu'un travail
  dépasse ce `timeout`. Le renouvellement est fait par la boucle, sans minuteur à part,
  parce que la boucle tourne déjà à ce rythme. Un renouvellement refusé, parce que le
  verrou a expiré entre-temps, est journalisé `running lock lost, another occurrence may
  start`. Chaque verrou est posé sous un jeton aléatoire, et seul son détenteur le rend
  ou le prolonge (`backend/capabilities/storage/cache.md`). Une occurrence qui trouve le verrou pris est sautée,
  journalisée.
- **Au-delà des places**, une occurrence attend qu'une se libère, dans l'ordre
  d'arrivée. `Slots(size)`, le `Scheduler` et donc `CronCapability.open(concurrency:)`
  refusent moins d'une place par une `ArgumentError` (« must be 1 or more ») : sans
  place, chaque tentative attendrait sans fin.
- **Un échec de Valkey ou de la base saute l'occurrence**, quoi qu'il lève :
  l'`Exception` d'un service qui ne répond pas comme la `StateError` d'un client fermé.
  Chaque frontière qui parle à l'un ou à l'autre rattrape tout : la lecture de la pause,
  le verrou d'occurrence, la prise du verrou d'exécution, son renouvellement, sa
  libération et l'écriture de l'état. `Logger.failure`
  (`capabilities/shared/failure_log.dart`) journalise une `Exception`, une panne du
  moment, en `WARNING` avec sa `reason`, et tout le reste, une faute, en `ERROR` avec la
  trace qui la situe ; les deux lignes portent le même message. Un bail qui ne se
  renouvelle pas ou ne se rend pas expire seul, journalisé de la même façon. Ce qui
  échapperait quand même à ces frontières, une faute de la boucle, est journalisé `cron
  work failed` en `ERROR`, donc `settled()` et `stop()` ne lèvent jamais. Perdre une
  occurrence vaut mieux que faire tomber la boucle.
- **Une pause qui ne se lit pas saute l'occurrence** (`CronSkip.pauseUnread`, journalisé
  `occurrence skipped, the pause could not be read` avec l'erreur) : une pause est la
  décision d'une personne d'arrêter une tâche, et ce qui protège ferme en cas de doute.
  La pause vit en base et les verrous dans Valkey, donc le verrou qui précède a pu
  réussir alors que la pause ne se lit pas.

## Les échecs, les nouvelles tentatives, l'annulation

Un travail qui lève, sans `..retry`, est journalisé `occurrence failed` en `ERROR`, et
l'occurrence suivante tourne normalement.

**Avec `..retry(n)`**, la même occurrence est retentée jusqu'à n fois. `CronRetry`
attend dix secondes avant la première nouvelle tentative, puis le double à chaque
suivante, cinq minutes au plus (`CronRetry.firstDelay`, `CronRetry.maxDelay`), par un
`Backoff` (`types/values/backoff.dart`), et n'en prévoit aucune au-delà de `n`. Chaque
tentative ratée qui sera retentée est un `WARNING` (`attempt failed, retried later`,
avec `retry_at`) ; seule la dernière est un `ERROR`. `run.attempt` dit laquelle tourne,
et `run.occurrence` reste le même d'une tentative à l'autre.

- **Une tentative ne déborde jamais sur l'occurrence suivante.** Celle qui démarrerait
  après n'est pas prévue, et celle que la boucle trouve rattrapée par l'occurrence
  suivante, après un sommeil trop long, est abandonnée et journalisée (`retry dropped,
  the next occurrence came first`) : elle tournerait à côté. C'est la même règle que pour
  le chevauchement, sauter plutôt qu'empiler, celle que Temporal, la politique `Forbid`
  de Kubernetes ou gocron appliquent par défaut. C'est aussi ce qui distingue
  `CronRetry` des nouvelles tentatives d'une file, qui finissent en file morte
  (`backend/capabilities/primitives/queue.md`).
- **C'est la boucle qui lance une tentative**, à son réveil, comme une occurrence : une
  tentative prévue entre dans le calcul de son sommeil, et les tests la déclenchent en
  avançant l'horloge, sans attendre.
- **La tentative est prévue par l'instance qui a raté la précédente**, en mémoire, sous le
  verrou d'occurrence qu'elle tient déjà, et reprend le verrou d'exécution pour tourner.
  Une tâche mise en pause entre-temps ne la lance pas. Une instance qui s'arrête perd
  ses tentatives en attente, et n'en prévoit plus aucune pendant l'arrêt. C'est le prix
  de tâches sans stockage : un travail qui ne doit jamais être perdu reste un travail de
  file, avec ses propres nouvelles tentatives et sa file morte (`backend/capabilities/primitives/queue.md`).
- **Un dépassement du `timeout` n'est pas retenté.** Son échec est définitif dès le
  dépassement, pour l'état, les rappels et `onFailure`, et une nouvelle tentative ne
  pourrait démarrer qu'à la fin du travail, qui ne vient peut-être jamais. Un
  `TimeoutException` levé par le travail lui-même, un appel distant qui expire, est un
  échec ordinaire, et se retente : la boucle attend le `timeout` par-dessus la fin du
  travail, qui ne lève jamais, donc rien de ce que lève le travail ne se confond avec son
  propre dépassement.

**L'annulation.** Dart ne sait pas interrompre une fonction : la boucle *demande* l'arrêt,
et le travail le lit. `run.cancelled` devient vrai, et `run.whenCancelled` se complète,
quand le `timeout` de la tentative passe ou quand le serveur s'arrête. Un travail en
plusieurs étapes vérifie `run.cancelled` entre deux, et un travail qui attend autre
chose fait la course avec `run.whenCancelled` :

```dart
for (final page in pages) {
  if (run.cancelled) return;
  await process(page);
}

await Future.any([upload.done, run.whenCancelled]);
if (run.cancelled) await upload.abort();
```

Un travail qui n'en lit aucun tourne jusqu'au bout. C'est le seul moyen sûr dans un
processus Dart, où tuer un isolat pour une tâche emporterait ses connexions, et c'est le
contrat du `CancellationToken` de Hangfire.

### Le dépassement du `timeout`

Au `timeout`, la tentative est dite finie tout de suite : `TimedOut`, journalisée
`occurrence timed out, its work is asked to stop` en `ERROR`, l'état `timedOut`, les
rappels de `onFailed` et la réaction `onFailure`. Le travail, lui, n'est pas interrompu,
et il garde le verrou d'exécution et sa place jusqu'à ce que son future se complète
vraiment. La boucle renouvelle son bail comme celui de n'importe quel travail en cours,
donc les occurrences qui sonnent entre-temps sont sautées, `runningHere` sur cette
instance et `runningElsewhere` sur les autres, et l'instance ne fait jamais tourner plus
de travaux que ses places : une tâche qui attend une place attend aussi la fin d'un
travail en dépassement. Rendre le verrou et la place au dépassement laisserait
l'occurrence suivante tourner à côté d'un travail qui court encore, ici ou ailleurs, ce
qu'aucune garde ne rattraperait ; les garder coûte des occurrences sautées, que
`CronState.overdue` et le journal montrent.

Un travail qui finit plus de cinq secondes après son `timeout`
(`TryRunner.overrunAllowance`) est journalisé `cron work ended after its timeout` en
`WARNING`, avec `overrun_ms`, le temps passé au-delà du `timeout`. Un travail qui lit
l'annulation finit dans l'instant et n'écrit rien de plus. `settled()` n'attend pas un
travail en dépassement, pour se compléter dans les `timeout` des tâches même quand un
travail ne finit jamais ; `stop()` l'attend, dans son délai de grâce (« La boucle, son
ouverture et son arrêt »). Un travail qui ne finit jamais tient donc le verrou tant que
l'instance vit : c'est au travail de lire `run.cancelled`, et c'est l'avertissement qui
le signale.

## Les occurrences manquées

Une boucle en retard, parce qu'elle a dormi ou manqué de processeur, ne se réveille pas en
devant trois heures de travail : elle lance la **dernière** occurrence échue, celle que
le reste de la flotte lance au même moment, et saute les autres.

Une occurrence que **toute la flotte** a manquée, parce qu'aucune instance ne tournait à
cet instant (un déploiement qui remplace tout, une panne), est perdue, sauf avec
`..catchUp(fenêtre)`. Une instance qui démarre part alors du début de la fenêtre, et
lance à son premier réveil l'occurrence la plus récente de la fenêtre, une seule, quel
que soit le nombre que la fenêtre contient. Son verrou d'occurrence dit si elle a déjà
tourné : il est tenu au moins jusqu'à l'occurrence suivante, donc une occurrence qu'une
autre instance a lancée le tient encore, et elle n'est pas rejouée. C'est le
comportement de la `misfire_grace_time` d'APScheduler avec `coalesce`. Sans fenêtre, rien
n'est rattrapé, ce qui convient à une tâche de ménage que l'occurrence suivante fera de
toute façon ; une fenêtre se donne à une tâche quotidienne qu'un déploiement à 3 h ne
doit pas faire sauter un jour.

Un Valkey vidé entre-temps oublie les verrous, et une occurrence de la fenêtre déjà jouée
peut alors être rejouée : un travail rattrapable doit pouvoir tourner deux fois. Un
travail qui ne doit jamais être manqué ni doublé est un travail de file, poussé par une
tâche et tracé en base, pas une tâche seule.

## L'état

`CronCapability.states()`, que la classe générée expose en `Cron.states()`, rend pour
chaque tâche ce que la flotte en sait, en un aller-retour vers le magasin de l'état : la prochaine
occurrence que l'instance connaît, la pause, le retard, la dernière tentative (son
occurrence, son numéro, son statut `running`, `succeeded`, `failed` ou `timedOut`, son
début, sa fin, sa durée, le type de ce qu'elle a levé) et le dernier succès.
`CronState.toJson` le prépare en snake case pour une route d'administration, que le
projet écrit et protège lui-même.

- **Il vit dans Postgres**, une ligne par tâche dans `__cron_state__`, écrite par
  `PostgresStateStore` :

  | Colonne | Type | Ce qu'elle porte |
  | --- | --- | --- |
  | `name` | `text`, clé primaire | le nom de la tâche |
  | `paused` | `boolean`, faux par défaut | la pause de toute la flotte |
  | `last_try` | `jsonb`, nul avant la première tentative | la dernière tentative, réécrite à son début puis à sa fin |
  | `last_success` | `timestamptz`, nul avant le premier succès | la fin du dernier succès |
  | `updated_at` | `timestamptz` | la dernière écriture |

  Chaque écriture est un seul `INSERT ... ON CONFLICT (name) DO UPDATE` : aucune n'a à
  lire d'abord, un échec écrase la dernière tentative sans effacer le dernier succès
  (`COALESCE`), une pause garde l'état, et la première écriture d'une tâche crée sa
  ligne. Une tâche renommée ou retirée laisse sa ligne, quelques octets, que personne ne
  lit plus. Toute la flotte lit ce qu'une instance a écrit, et la ligne part avec le
  dump. La table n'est pas une migration : `CronCapability.open(durable: true)` inscrit le
  propriétaire `cron` (`registerTables`), une fois par processus, et
  `DatabaseCapability.migrate()` la crée à chaque démarrage par les instructions du kit.
- **Sans base**, `CronCapability.open` sans `durable` garde l'état dans le cache, par
  `CacheStateStore`, sous trois clés par tâche : `cron:state:<nom>` pour la dernière
  tentative, `cron:success:<nom>` pour le dernier succès, écrite dans le même
  aller-retour que la fin, et `cron:paused:<nom>`. Les deux premières vivent 400 jours
  (`CacheStateStore.keep`), pour qu'une tâche annuelle garde le sien jusqu'à la
  suivante. C'est ce que font les tests, sur le cache en mémoire, et ce que perd un
  Valkey qui redémarre vide.
- **Les verrous restent dans Valkey**, dans les deux cas. Ils ne valent qu'une minute
  ou deux, expirent seuls quand une instance meurt, et se prennent à chaque occurrence
  sur chaque instance : en base, ils demanderaient une écriture par occurrence et par
  instance, et un verrou de session de Postgres (`pg_advisory_lock`) se perdrait avec la
  connexion que le pool reprend. Un verrou perdu avec Valkey coûte au plus une
  occurrence jouée deux fois, ce qu'une tâche doit déjà supporter (« Les occurrences
  manquées »).
- **Seul le type de l'erreur est gardé**, `StateError` par exemple. Un message peut
  porter un secret, et l'état est fait pour être montré ; l'erreur complète est dans le
  journal de l'instance qui a lancé la tentative.
- **Un état qui ne s'écrit pas est journalisé** (`state not written`), en `WARNING` pour
  une `Exception`, en `ERROR` avec sa trace pour tout le reste, et n'empêche jamais le
  travail : il sert à surveiller, pas à décider.
- **Un état gardé qui ne se décode pas**, un JSON écrit à la main ou par une autre
  version, est journalisé (`state not read`) : cette tâche se lit comme une tâche jamais
  lancée, mais garde sa pause, qui est une colonne ou une clé à part, et les états des
  autres tâches sont rendus. Une valeur abîmée ne cache jamais toute la flotte.
- **Pas d'historique en base**, à la différence de `cron.job_run_details` de pg_cron : une
  ligne par occurrence demanderait une écriture de plus par occurrence et une purge,
  pour un besoin que le journal couvre déjà. La dernière tentative suffit à dire si une
  tâche va bien, et la table n'a qu'une ligne par tâche.

Les cinq clés d'une tâche, les deux verrous et, sans base, les deux de l'état et la
pause, se nomment dans `CronKeys` et nulle part ailleurs : c'est tout ce qu'une tâche
écrit dans Valkey. `CronKeys` les demande à `CronKeyNames` de `package:engine/kit.dart`,
qui les tient d'`engine-kit` (`.claude/scribe/core/kit.md`, « Les clés des crons »), si
bien que les noms des verrous ne s'écrivent qu'à un endroit, que tout langage à venir
reprendrait.

## Les rappels

scribe n'a pas de capacité d'événements : un projet entend les tentatives de ses tâches
par quatre rappels de `CronCapability`, donnés depuis `init`, avant ou après
`CronCapability.open` (`backend/capabilities/shared.md`, « Les rappels des tâches et du courriel ») :

```dart
CronCapability.onFailed((event) async => alerts.send('${event.cron} failed (${event.error})'));
CronCapability.onSucceeded((event) async => metrics.time(event.cron, event.duration!));
```

| Rappel | Quand |
| --- | --- |
| `onStarted` | une tentative démarre, avec le statut `running` |
| `onSucceeded` | une tentative réussit, avec sa durée |
| `onFailed` | une occurrence échoue pour de bon : sa dernière tentative a levé ou dépassé son `timeout` |
| `onSkipped` | une occurrence ne tourne pas, avec sa raison dans `CronSkip` |

`CronSkip` vaut `paused`, `runningHere`, `runningElsewhere` (la précédente court encore,
ici ou ailleurs), `lockFailed` (Valkey n'a pas répondu, l'occurrence est perdue),
`retryDropped` (une nouvelle tentative rattrapée par l'occurrence suivante) ou
`pauseUnread` (la pause ne s'est pas lue, l'occurrence est perdue). Une
occurrence qu'une autre instance a prise n'est pas sautée, elle tourne là-bas, et
n'appelle rien ici. Le journal suit la même raison : `occurrence skipped, paused` en
`INFO`, les autres sauts en `WARNING`, et un saut causé par une erreur par
`Logger.failure`.

`CronEvent` porte la tâche, l'occurrence, le numéro de tentative, le statut, la durée, le
type de l'erreur et la raison du saut, jamais le message d'une erreur, pour la même
raison que l'état. Une tentative qui sera retentée n'appelle rien : un rappel de
`onFailed` n'entend qu'une fois par occurrence. L'ordre, plusieurs rappels et un rappel qui
lève suivent `backend/capabilities/shared.md` ; la chaîne des observateurs est attendue
trente secondes au plus (« Comment les tâches sont construites »).

`..onFailure(réaction)` est la réaction propre à une tâche : elle reçoit le même
`CronEvent`, sur l'instance qui a lancé la tentative, après les rappels de `onFailed`.
Les deux servent à des choses différentes : `onFailed` à une alerte commune à toutes les
tâches, `onFailure` à ce qu'une tâche précise doit défaire ou signaler. Une réaction qui
lève est journalisée `failure reaction failed` en `ERROR`, et la tâche continue.

## Le retard

`CronState.overdue` vaut vrai quand l'occurrence qui suit la dernière tentative
enregistrée aurait dû démarrer depuis plus de deux minutes (`ScheduledCron.lateAfter`,
quatre réveils de la boucle, décalage compris) : aucune instance ne l'a lancée, ou toutes
l'ont sautée parce que la précédente courait encore. Ce qui ne s'est pas produit
n'appelle aucun rappel, donc ça se lit. Il est faux pour une tâche en pause, et pour une
tâche dont aucune tentative n'est enregistrée, puisque rien ne dit alors si elle est en
retard.

Le retard ne décide pas si une instance reçoit du trafic : une tâche quotidienne en
retard ferait échouer une telle sonde sur toutes les instances à la fois, et un retard
deviendrait une panne. Le projet expose plutôt `Cron.states()` sur une route de service,
qui répond `503` quand une tâche est en retard ou que sa dernière tentative a échoué, et
qu'un service de surveillance extérieur interroge : c'est lui qui remarque une flotte
entière arrêtée, ce qu'aucun code du serveur ne peut remarquer de l'intérieur.

## Le pilotage de la flotte

```dart
await Cron.pause(Cron.dailyDigest);               // toutes les instances sautent ses occurrences
await Cron.resume(Cron.dailyDigest);              // reprend à l'occurrence suivante
final ran = await Cron.trigger(Cron.dailyDigest); // lance tout de suite, ici

final cron = Cron.find(name);                     // depuis un nom reçu dans une route
if (cron == null) return Response(statusCode: HttpStatus.notFound);
```

La classe `Cron` générée transmet chacune de ces méthodes à `CronCapability`, qui les
porte. Une tâche se pilote par son objet, jamais par son nom : un nom mal écrit dans le
code ne compile pas. Le nom ne sert d'entrée qu'à `find`, pour une route qui le reçoit
dans son chemin ; elle rend un `CronClient?`, et le `null` oblige la route à répondre à
un nom inconnu.

- **`pause`** passe `paused` à vrai dans la ligne de la tâche de `__cron_state__` (sans
  base, pose `cron:paused:<nom>` dans le cache, pour dix ans, `CacheStateStore.pauseFor`,
  Valkey demandant une durée), que chaque instance lit avant de prendre une occurrence
  ou de lancer une nouvelle tentative. L'occurrence sautée est journalisée et n'est pas
  rattrapée à la reprise. Le travail en cours continue. Une pause tient jusqu'à
  `resume`, à travers les redémarrages et, en base, à travers un déménagement par dump ;
  `CronState.paused` la montre.
- **`resume`** lève la pause ; la tâche reprend à son occurrence suivante.
- **`trigger`** lance la tâche tout de suite sur l'instance qui reçoit l'appel, même en
  pause, et rend, une fois la tentative finie ou dépassée, `true` si elle a tourné. Elle
  prend le verrou d'exécution, donc ne tourne pas pendant que la précédente court, ici
  ou ailleurs (`false`) ; elle ne prend pas de verrou d'occurrence, puisqu'un seul appel
  la demande. Son `run.occurrence` est l'instant de l'appel. Un échec se retente selon
  `..retry`, par la boucle, et son état s'écrit comme celui d'une occurrence.
- **Une tâche qui n'a pas été donnée à `CronCapability.open`** lève une `ArgumentError`,
  et tout appel avant `CronCapability.open` une `StateError`.

scribe n'expose aucune route pour les tâches : le projet les écrit, derrière l'appelant
qu'il choisit, parce qu'une route qui met en pause la flotte se protège comme toute
écriture sensible. L'exemple en a deux, `routes/admin/crons/index.dart` (les états) et
`routes/admin/crons/[name].dart` (`PATCH` pour la pause et la reprise, `POST` pour le
déclenchement), réservées à un appelant authentifié et rangées dans le SDK `admin`
(`backend/example.md`).

## La boucle, son ouverture et son arrêt

Le serveur généré ouvre les tâches et les démarre dans `ScribeServer._open`
(`lib/src/server/scribe_server.dart`) : `CronCapability.open(crons:, durable: true)`,
avec les tâches du projet, `auth-sweep` quand `auth` est ouvert et `bucket-reconcile`
quand le stockage l'est, après `init` et l'ouverture des
files, puis `CronCapability.start()` en dernier, après les migrations,
`DatabaseCapability.start()` et `QueueCapability.start()`, puisqu'une tâche peut écrire
la base ou pousser un travail. Un projet sans aucune tâche n'ouvre pas la capacité. Il
n'y a pas de cycle de vie à part : ces appels sont écrits dans l'ordre, une fois.

La boucle dort jusqu'à la prochaine occurrence ou nouvelle tentative connue, trente
secondes au plus et cinquante millisecondes au moins (`Scheduler.maxSleep`,
`Scheduler.minSleep`), pour remarquer un changement d'horloge, une pause ou un départ
tardif, et renouveler les baux, sans jamais tourner à vide. À chaque réveil, `tick()`
lance ce qui est échu ; un test l'appelle directement après avoir avancé l'horloge, sans
démarrer la boucle.

Sur `SIGTERM`, `shutDown` (`lib/src/server/shutdown.dart`) lance
`CronCapability.close()` dès le signal, pendant que les requêtes en cours finissent, et
l'attend avant de fermer les files, qu'une tentative peut encore remplir. La boucle
s'arrête, oublie les tentatives en attente, demande l'arrêt du travail en cours, et
l'attend huit secondes au plus, travail en dépassement de son `timeout` compris. Celui
qui court encore après ce délai n'est plus attendu ; son bail, que la boucle arrêtée ne
renouvelle plus, expire seul en deux minutes au plus, si le processus vit jusque-là.

Une plateforme qui arrête une instance sans requête, ou la prive de processeur, arrête
la boucle avec elle : un projet qui a des tâches se déploie avec le processeur toujours
alloué et une instance au moins, deux réglages que Cloud Run demande explicitement.
Faire appeler
une route `Service` par un ordonnanceur extérieur, qui appellerait `Cron.trigger`, reste
possible ; il changerait le déclencheur, pas les tâches, et le verrou d'exécution
empêche toujours deux tentatives de se chevaucher.

## Ce qui part avec les données

`__cron_state__` part avec le dump : une tâche en pause l'est encore sur la nouvelle
cible, et `Cron.states()` y montre la dernière tentative et le dernier succès d'avant le
déménagement. Une tentative notée `running` au moment du dump le reste jusqu'à la
tentative suivante, qui la réécrit. Les verrous vivent dans Valkey et ne partent pas :
une tâche reprend à la prochaine occurrence sur la nouvelle cible, et une occurrence de
la fenêtre de `..catchUp` déjà jouée peut l'être une fois de plus (« Les occurrences
manquées »).

L'état ne part ainsi qu'avec des tâches ouvertes par `CronCapability.open(crons:,
durable: true)`, ce que fait toujours `ScribeServer._open`.

## Les tests

Ils sont sous `test/src/capabilities/primitives/cron/`, rangés comme les
dossiers des tâches. Deux `Scheduler` sur les mêmes tâches et le même `MemoryCacheStore`
simulent deux instances, une `FixedClock` avance le temps, et `tick()` lance ce qui est échu
sans démarrer la boucle. `support/cron_harness.dart` pose l'horloge, le magasin en mémoire et
le journal enregistré ; `support/stores.dart` porte quatre magasins qui échouent, en entier,
sur leurs verrous, en écriture ou à la libération, chacun levant l'`Exception` d'un Valkey en
panne ou la `StateError` d'un client fermé.

Ce qui n'a pas de fichier de test à son nom est exercé par les tests de la boucle et du
lanceur (`log_observer.dart`, `occurrence_lock.dart`, `occurrence_starter.dart`,
`cron_capability.dart`, `cron_run.dart`) ou par `state_observer_test.dart`
(`stored_state.dart`, `state_store.dart`, `cache_state_store.dart`). La recherche de l'instant
suivant a ses propres tests dans le kit, en Rust et par chaque liaison
(`.claude/scribe/core/kit.md`, « Les plannings »).

`dart test test/src/capabilities/primitives/cron`, lancé depuis ``
avec `DATABASE_TEST_URL`, que seul `state/postgres_state_store_test.dart` lit, passe 120
tests (relevé du 2026-10-24, sur le VPS) ; sans la variable, ce fichier échoue et les
autres passent. La vérification à l'exécution de `TimeOfDay` et de `MonthDay`, faite pour le
cas où les `assert` sont coupés, ne se teste pas par `dart test`, qui les garde actifs : elle
a été exercée par `dart run`, sans `assert` (relevé du 2026-10-10).

Hors de ce dossier, `scribe_server_test.dart` vérifie que `auth-sweep` rejoint les tâches
quand `auth` s'ouvre et que les tâches gardent leur état dans Postgres ; côté `scribe_cli`,
`server_source_test.dart` et `model_codegen_test.dart` vérifient les membres de `Cron`, les
refus d'une tâche et le refus d'une fonction annotée `@cron`. L'exemple teste sa tâche
`purge-done` (`test/capabilities/cron/purge_done_test.dart`) et ses deux routes
d'administration (`test/routes/admin/crons/`).
