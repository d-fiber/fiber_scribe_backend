# Les files de travaux, la capacité `queue`

`lib/src/capabilities/primitives/queue/` porte les files : un travail mis de
côté, exécuté plus tard sur n'importe quelle instance, rejoué en cas d'échec, et mis en
file morte quand il a épuisé ses tentatives. C'est l'un des deux services dont le
fournisseur change vraiment selon la cible, avec le stockage (`backend/capabilities/storage/bucket.md`) : le broker
se choisit par `QUEUE_URL`, et le reste des files ne sait pas lequel tourne. Un projet
déclare une file par un élément `<queue>` de son dossier `*.alchemy`, dont le générateur écrit
la chaîne d'un `QueueClientBuilder` ; un corps de file est une fonction publique de `lib/`
que la déclaration nomme, reçoit un `QueueMessage`, et peut lever `JobDiscarded` ou
`JobSnoozed`. Les capacités `smtp` et `sms` déclarent leurs files (`SmtpCapability.queue`,
`SmsCapability.queue`), que le serveur ouvre avec celles du projet.

## Le rangement

```
queue/
  queue_client.dart      QueueClient : push, pushAll, cancel, deadLetters ;
                         QueueClientBuilder : handle, handleBatch et les réglages
  queue_capability.dart  QueueCapability : open, openWith, brokerFor, status, drain,
                         start, close, fake, reset
  declaration/           ce qu'une déclaration règle
  job/                   ce qu'un travail est en chemin
  runtime/               QueueRuntime : ce qu'une ouverture construit ensemble
  sending/               ce qui le fait partir : gate/, outbox/, delayed/
  consumer/, loop/       ce qui le consomme
  dead/                  lire, rejouer et vider la file morte
  addressing/, brokers/  ce qui le porte chez le fournisseur
  testing/               ce que les tests emploient, jamais la production
```

`package:fiber_scribe_backend/capabilities.dart` en publie ce qu'un projet nomme, dont le port `Broker` avec
`ReceivedMessage`, `SqsBroker` et `PubSubBroker`. Le port vit dans le sujet, à côté de ses
brokers, puisque scribe n'a pas de famille `interfaces/`. `ValkeyBroker` reste interne : seul
`QueueCapability.brokerFor` le construit. `package:fiber_scribe_backend/testing.dart` publie `MemoryBroker`,
`PushedJobs`, `PushedJob` et `brokerConformity`. Le sujet s'appuie sur `capabilities/shared/`
pour `NameRule`, `DeclarationSeal`, `FailureLog` et `InFlight`.

## Déclarer une file

```json
{ "welcomeEmails": { "model": "WelcomeEmail", "handle": "welcome", "retries": 3, "timeout": "2m" } }
```

```dart
// lib/services/welcome.dart
Future<void> welcome(QueueMessage<WelcomeEmail> message) =>
    sendWelcome(message.data);

// dans une route
await Queue.welcomeEmails.push(WelcomeEmail(accountId: id));
final reminder = await Queue.welcomeEmails.push(r, delay: const Duration(hours: 24));
await Queue.welcomeEmails.cancel(reminder);
```

Le nom du membre, en kebab case, nomme la file (`welcomeEmails` donne `welcome-emails`).
`model` nomme le modèle des travaux, un `JsonModel` du projet ou le modèle qu'écrit le
générateur pour une table, et chaque autre réglage est la méthode du même nom de
`QueueClientBuilder` (`scribe_cli/manifest.md`, « Les files »). `scribe_cli` écrit un membre
de la classe `Queue` par file, dans `lib/gen/capabilities/queue.dart`, typé
`QueueClient<WelcomeEmail>`, et le serveur généré les donne tous à `QueueCapability.open`. Le
membre généré pousse et annule, et n'offre aucun réglage : une route qui changerait les
tentatives d'une file les changerait pour toute la flotte, ou serait ignorée une fois la
boucle partie.

Les files se trouvent donc toutes dans le dossier `*.alchemy`. Une liste tenue à la main à côté des
déclarations est écartée : une file oubliée dans la liste n'est jamais consommée, et rien ne
le signale. Une file construite ailleurs, par un `QueueClientBuilder` écrit dans le code du
projet ou dans un autre paquet, n'est pas vue.

Le corps se donne par `handle`, une fonction qui reçoit un `QueueMessage` à la fois, ou
par `handleBatch`, une fonction qui reçoit jusqu'à dix messages d'un coup, acquittés
ensemble ou rejoués chacun. Chacun nomme une fonction publique de premier niveau de
`lib/`, dont le générateur vérifie le type contre le modèle de la file :
`Future<void> Function(QueueMessage<WelcomeEmail>)` pour `handle`,
`Future<void> Function(List<QueueMessage<WelcomeEmail>>)` pour `handleBatch`. L'un des deux
est obligatoire et un seul se donne : le générateur refuse, en nommant le membre, une file sans
gestionnaire, et `QueueCapability.open` refuse de même par une `StateError`, qui nomme
les deux façons d'en donner un, une file bâtie sans corps. Chaque réglage se donne au plus
une fois :

| Réglage | Défaut | Effet |
| --- | --- | --- |
| `retries: n` | 5 | au-delà, file morte : `n + 1` tentatives en tout |
| `concurrency: n` | 10, 1 en lot | corps qui tournent en même temps sur chaque isolat |
| `batchSize: n` | 10 | messages remis d'un coup à un corps en lot, de 1 à 10 ; refusé sans `handleBatch` |
| `backoff: { first, max }` | 1 s, 5 min | l'attente doublée entre deux tentatives, dont une part au hasard, la moitié au plus, est retirée |
| `timeout: durée` | 5 min, 1 h au plus | la durée d'un corps avant que la tentative compte comme un échec |
| `retryWhen: fonction` | l'attente doublée | l'attente avant de rejouer, choisie selon l'erreur et la tentative ; `null` garde l'attente doublée |
| `unique: { key, within }` | aucune | un seul travail par clé pendant `within`, les autres jetés |
| `debounce: { key, quiet }` | aucun | un travail par clé, lancé `quiet` après la dernière poussée, avec ses données |
| `rateLimit: { jobs, per, by }` | aucune | au plus `jobs` travaux par `per` sur toute la flotte, par seau quand `by` en nomme un |

`retryWhen`, `key` et `by` nomment aussi des fonctions de `lib/` : `retryWhen` une
`RetryWait`, `Duration? Function(Object error, int attempt)`, `key` et `by` une fonction
qui rend le texte de la clé ou du seau d'un travail, `String Function(WelcomeEmail job)`.
Une durée s'écrit comme un nombre entier suivi de `ms`, `s`, `m`, `h` ou `d`.

Sur le builder, un réglage écrit deux fois lève une `DuplicateDeclarationError`.
`QueueCapability.open` scelle chaque file qu'il reçoit : un réglage écrit ensuite lève une
`StateError`, puisque la boucle a déjà lu les réglages. Un `..timeout` ne coupe pas le corps,
il cesse seulement de l'attendre : c'est une raison de plus pour qu'un corps puisse tourner
deux fois. Le corps dépassé garde pourtant sa place de `..concurrency` jusqu'à ce qu'il rende
vraiment la main (`Worker._overruns`) : la rendre au dépassement ferait tourner plus de corps
à la fois que la file ne le permet, contre un fournisseur qui les compte. Un corps qui ne rend
jamais la main tient donc sa place jusqu'à l'arrêt ; `drain` ne l'attend pas, pour qu'un test
ne reste pas bloqué derrière lui.

Le nom et les réglages numériques restent des valeurs vérifiées : les règles de `<queue>`
et `DeclaredQueue.fromJson` refusent à sa place un réglage inconnu, une durée mal écrite ou un
nombre sous son plancher, et le builder lève pour un nom invalide ou un nombre hors de ses
bornes (`batchSize` au-delà de 10, un `timeout` au-delà d'une heure), au plus tard au premier
démarrage ou au premier test. Un enum du projet pour les noms est écarté : chaque file
demanderait un cas d'enum en plus de sa déclaration, pour une faute que la génération attrape
déjà. Des types dédiés aux nombres sont écartés pour la même raison.

Les bornes sont celles du broker le plus strict, pour qu'une file se comporte pareil sur
les trois cibles :

- **un nom** de 3 à 58 caractères, minuscules, chiffres et tirets, commençant par une
  lettre, et qui ne finit pas par `-dead`, réservé à la file morte ;
- **un message** de 256 Kio au plus une fois encodé (`QueueClient.maxMessageBytes`), la
  limite de SQS. Au-delà, `push` lève une `ArgumentError` : le travail s'écrit en base et
  la file porte son identifiant ;
- **un corps** d'une heure au plus (`QueueClient.maxProcessingTimeout`). La boucle
  prolonge la visibilité d'un message tant que son corps tourne, donc la borne n'est celle
  d'aucun broker : c'est la durée pendant laquelle les bibliothèques clientes de Pub/Sub
  prolongent par défaut, et un travail plus long est un traitement par lots, à couper en
  travaux qui survivent chacun à un déploiement.

**Le nom d'une file est un type.** `QueueClient.name` est un `QueueName`, un `extension
type` sur `String` dont le constructeur vérifie la règle, et qui sait nommer sa file morte
(`dead`) et la reconnaître (`isDead`). `QueueName.trusted` reprend sans vérifier le nom qu'un
broker reçoit, puisque le port `Broker` reste en `String`. Le préfixe de `QUEUE_URL` reste une
concaténation dans chaque broker et dans `QueueKeys` : chacun l'applique à sa façon (une clé,
un nom de sujet, une URL de file), et un type de plus n'y apprendrait rien. La règle commune
aux noms déclarés est `NameRule`, que les files (3 à 58 caractères) et les tâches périodiques
(3 à 63) partagent.

**Le modèle d'une file est un `JsonModel`** : la file l'écrit par son `toJson`, et le relit
par son type dans le registre `Models`, que le serveur généré remplit pour chaque
`JsonModel` de `lib/`. `QueueCapability.open` refuse une file dont le modèle n'est pas
enregistré, par une `UnregisteredModelError`. Un message dont la charge n'est pas un objet
JSON, ou que le `fromJson` du modèle refuse, est illisible et part en file morte.

`push` rend l'identifiant du travail, un `JobId<T>`, le `QueueMessage.id` que verra le
corps, gardé d'une tentative à l'autre ; `pushAll` rend ceux de ses travaux, dans leur
ordre. Un `push` sur une file que `QueueCapability.open` n'a pas reçue lève une
`BindingError` : la file doit être celle-là même, pas seulement une file du même nom.

## Ce qu'un corps de file reçoit et dit

**`QueueMessage`** est ce que le corps reçoit : l'identifiant du travail, la charge relue
dans le type de sa file, la tentative, et `system`, la preuve `job:<identifiant>` par
laquelle le corps lit et écrit une table possédée (`Database.orders.unscoped(message.system)`),
puisqu'aucun appelant ne l'a lancé.

**L'identifiant est un `JobId<T>`**, un `extension type` sur le texte, typé par le modèle
de sa file. Il n'a pas de constructeur public et n'a aucun lien avec `String` : seule la
file en fabrique, `cancel` ne prend que ceux de son modèle, et une chaîne ne passe jamais.
L'identifiant d'un rappel donné à l'annulation des courriels, ou un identifiant de compte
passé par erreur, ne compile pas, alors qu'il compilerait et n'annulerait rien avec du
texte. `id.value` donne le texte, pour le ranger ou s'en servir de clé, sans rien coûter à
l'exécution.

**`Envelope`** est ce qu'un broker transporte : l'identifiant, le numéro de tentative que
la file a programmé, et la charge en JSON. `Envelope.encode` écrit U+FFFE et U+FFFF en
échappements JSON (`\ufffe`, `\uffff`), que la lecture rend tels quels : SQS refuse un
message qui porte l'un de ces deux caractères, que `jsonEncode` écrit tels quels, et un
travail qui en porterait un serait refusé à chaque publication. Les surrogats isolés n'ont
besoin de rien, `jsonEncode` les échappe déjà. **`Broker`** est le port des brokers : déclarer
une file, publier, recevoir, prolonger, acquitter, compter ce qui attend (`null` quand le
broker ne sait pas le dire), fermer. **`ReceivedMessage`** est un message reçu d'un
broker : son corps, son reçu, et `redeliveries`, les livraisons que le broker a refaites
sans acquittement, qu'il compte lui-même.

### Ce qu'un corps peut dire

Un corps qui rend la main a réussi, un corps qui lève a échoué et sera rejoué. Deux
exceptions de `JobInterruption`, une classe scellée, disent autre chose :

```json
{ "charges": { "model": "Charge", "handle": "charge", "retryWhen": "chargeRetryWait" } }
```

```dart
Future<void> charge(QueueMessage<Charge> message) async {
  final response = await bank.charge(message.data);
  if (response.declined) throw const JobDiscarded('card declined');
  if (response.retryAfter case final wait?) throw JobSnoozed(wait);
}

Duration? chargeRetryWait(Object error, int attempt) => switch (error) {
      TimeoutException() => const Duration(seconds: 30),
      _ => null,
    };
```

- **`JobDiscarded(raison)`** envoie le travail en file morte tout de suite, sans autre
  tentative, et journalise la raison en `ERROR` avec l'identifiant du travail. C'est pour
  ce que rejouer ne sauvera pas : une carte refusée, une entrée fausse. La raison est lue
  par qui ouvre la file morte, donc elle nomme la cause et ne porte aucune donnée
  personnelle.
- **`JobSnoozed(délai)`** rejoue le travail après le délai, **à la même tentative** : un
  fournisseur qui demande de revenir plus tard n'a pas fait échouer le travail, qui garde
  toutes ses tentatives. Le délai passe par les travaux différés, comme une nouvelle
  tentative. Un travail qui se reporte à chaque fois ne finit jamais : c'est au corps de le
  borner, par une date portée dans le travail par exemple. Un délai nul ou négatif est
  refusé à la construction, puisque rejouer tout de suite, c'est échouer.
- **`retryWhen`**, une `RetryWait` donnée à `..retryWhen`, choisit l'attente avant de rejouer selon l'erreur et
  la tentative, pour suivre un `Retry-After` ou faire revenir un dépassement de délai plus
  tôt qu'un refus ; `null` garde l'attente doublée. Elle ne change pas le nombre de
  tentatives.

Dans une file en lot, l'exception vaut pour tout le lot. Un résultat rendu par le corps,
un `Done` ou un `Snooze`, est écarté : il obligerait chaque corps à rendre une valeur,
alors que presque tous n'ont que le cas nominal.

## Le contrat : au moins une fois

Un message peut être livré deux fois : une instance meurt entre la fin du corps et
l'acquittement, un corps dépasse sa durée et continue de tourner pendant qu'une autre
tentative démarre. **Un corps doit pouvoir tourner deux fois** pour le même
`QueueMessage.id`, qui reste le même d'une tentative à l'autre.

Il n'y a pas de requête quand un corps tourne, donc pas d'appelant : le message porte
l'identifiant du compte, et le corps écrit en base avec `unscoped(message.system)`. Un
travail qui compte pour le métier est aussi écrit en base : la file transporte le signal,
la base garde le fait.

## Comment les files s'ouvrent

scribe n'a pas de cycle de vie partagé : ses services démarrent et s'arrêtent par des
appels explicites, que `ScribeServer` fait dans cet ordre. Valkey, le limiteur de débit
(`RateLimiter.open()`), le cache et Postgres s'ouvrent d'abord, puis le courriel, les SMS et
`init` ; ensuite `QueueCapability.open` reçoit `SmtpCapability.queue` quand `MAIL_URL` est
donnée, `SmsCapability.queue` quand `SMS_URL` l'est, et les files du projet, sur `QUEUE_URL`.
Viennent après `DatabaseCapability.migrate()`, qui crée `__queue_outbox__` et
`__queue_delayed__`, `DatabaseCapability.start()`, puis `QueueCapability.start()`, qui démarre
les boucles. `QUEUE_URL` n'est lu que quand l'une de ces files existe ; sans aucune, rien ne
s'ouvre.

`QueueCapability.open` déclare chaque file et sa file morte chez le broker, ce qui vérifie
qu'il répond avant d'accepter quoi que ce soit : un broker qui ne répond pas arrête le
démarrage par une `StateError`. Il inscrit aussi le propriétaire `queue` (`registerTables`),
une fois par processus. Les files n'enregistrent pas de sonde de santé : une file en panne ne
doit pas sortir les instances du service, les routes marchent encore, et la boucle
journalise le début et la fin de chaque série d'échecs (`PollingLoop`).

À l'arrêt, `closeServices` (`lib/src/server/shutdown.dart`) appelle
`QueueCapability.close()` après les tâches périodiques et avant `smtp`, le stockage,
Postgres et Valkey, qu'un travail en cours peut encore employer.

Un serveur de production tourne sur plusieurs isolats, un par cœur sauf si `ISOLATES` dit
autrement, et chaque isolat ouvre ses services pour lui : il a ses propres boucles de
consommation, son relais de la boîte d'envoi et sa boucle des travaux différés, comme une
instance de plus. Ce que ce document dit d'une instance vaut donc pour un isolat. Le
serveur de développement tourne sur un isolat et garde ses services ouverts d'un
rechargement à l'autre : les réglages d'une file sont lus une fois, à l'ouverture, et un
réglage modifié prend effet au redémarrage, pas au rechargement à chaud.

**Les files ouvertes tiennent dans une valeur.** `QueueCapability` ne garde que deux
champs, la `QueueRuntime` et les travaux de `fake()`, et transmet le reste. La
`QueueRuntime` porte ce qu'une ouverture construit ensemble : le broker, les travaux
différés, la boîte d'envoi, le départ partagé, les files par nom et un consommateur par
file. Elle se remplace, démarre et s'arrête d'un bloc, si bien que `close` et `reset`
partagent un seul arrêt, et qu'une ouverture qui échoue laisse en place les files ouvertes
avant elle.

## La structure du code

Cinq choix tiennent la forme :

- **Le corps est polymorphe.** `QueueHandler` est scellée, et chaque sorte dit combien de
  messages elle prend d'un coup (`size`, un ou la taille du lot), combien de ses appels
  tournent à la fois par défaut (dix travaux, ou un lot) et comment elle les fait tourner
  (`run`). La boucle ne demande jamais si la file est en lot : elle découpe ce qu'elle
  reçoit en groupes de `size`, et règle chaque groupe par le même chemin.
- **Chaque fin de message est un `Settlement`**, une classe scellée à trois cas :
  `Acknowledged`, `Parked(tentative, délai)` et `Buried(raison)`, chacun s'appliquant par
  les `MessageActions` de la file. La réussite, la nouvelle tentative, le report, la
  limite de débit, l'abandon et le message illisible se ramènent à ces trois-là. Une
  quatrième fin serait une décision, et le compilateur montrerait chaque endroit qu'elle
  touche.
- **`JobJudge` décide, `Worker` applique.** Le juge d'une file lit un message (ou répond
  `null` pour un message illisible), dit s'il dépasse la limite de débit, et choisit la
  fin d'un corps qui a levé ; la boucle remplit ses places, tient les baux et applique ce
  qu'il répond. Les décisions se lisent comme une table et s'essaient sans broker.
- **Un travail part par un seul `Departure`**, partagé par `push` hors transaction, le
  relais de la boîte d'envoi et les gardes : un délai va aux travaux différés, le reste
  au broker, quel que soit l'endroit d'où le travail est parti.
- **`PollingLoop` est la boucle commune** de la consommation, des travaux différés et de
  la boîte d'envoi : elle fait un tour, attend ce que le tour répond, et après un échec
  attend une demi-seconde doublée à chaque échec suivant jusqu'à trente secondes
  (`PollingLoop.pause`, `PollingLoop.maxPause`). Elle journalise le premier échec d'une
  série et le premier succès qui suit, en `INFO` : un broker en panne pendant une heure
  écrit deux lignes, pas sept mille. Elle rend la main à la boucle d'événements entre deux
  tours, même quand un tour ne demande aucune attente. `stop` laisse finir le tour en
  cours mais coupe l'attente qui le suit : une boucle qui recule de trente secondes
  pendant une panne retiendrait sinon l'arrêt du serveur aussi longtemps, et la boîte
  d'envoi puis les travaux différés s'arrêtent l'un après l'autre, au-delà du délai de
  grâce qu'une plateforme laisse avant de tuer le conteneur.

**Un échec qui ne doit pas arrêter le travail s'écrit d'une seule façon**, par
l'extension `FailureLog` de `Logger` : une `Exception`, panne du moment, en avertissement
avec sa raison, et le reste, une faute, en erreur avec sa trace. Les actions sur un
message et le tour d'une boucle s'en servent, comme les verrous, l'état et les
observateurs des tâches périodiques (`backend/capabilities/primitives/cron.md`).

**`JobRetry`** et **`JobRateLimit`** sortent de la déclaration ce que la boucle lit après
elle. `JobRetry` porte le nombre de nouvelles tentatives, la première attente et son
plafond, et la `RetryWait` de `..retryWhen` quand la file en donne une. Son nom la
distingue de la politique d'une tâche périodique, qui abandonne à l'occurrence suivante
au lieu d'envoyer en file morte (`backend/capabilities/primitives/cron.md`).

## Ce que fait la boucle

Une boucle par file et par isolat démarre avec `QueueCapability.start()`, après les
migrations. Elle demande au broker autant de messages qu'elle a de places libres, dix au
plus par appel, en attendant au plus cinq secondes (`Worker.wait`), et règle chaque
message quand son corps a fini. Un tour dont toutes les places sont prises ne demande rien
au broker et répond zéro tout de suite, pour que jamais plus de corps ne tournent que la
concurrence de la file ; la boucle attend alors qu'un groupe finisse.

Chaque message se règle selon son issue :

| Issue | Ce qui se passe |
| --- | --- |
| réussite | acquitté |
| échec, tentatives restantes | garé parmi les travaux différés pour son délai avec la tentative suivante, puis acquitté |
| échec à la dernière tentative | publié dans `<nom>-dead`, journalisé en `ERROR`, puis acquitté |
| `JobDiscarded` | publié dans `<nom>-dead` tout de suite, journalisé en `ERROR` avec sa raison, puis acquitté |
| `JobSnoozed` | garé parmi les travaux différés pour son délai à la même tentative, puis acquitté |
| au-delà de `..rateLimit` | garé à la même tentative pour le temps que la limite met à revenir, puis acquitté |
| limite de débit illisible | garé à la même tentative pour dix secondes (`JobJudge.limitUnreadable`), avec un avertissement, puis acquitté |
| message illisible | publié dans `<nom>-dead` tout de suite, sans tentative |
| scellé sous une clé que l'instance ne tient pas (`UnknownSealKey`) | garé à la tentative suivante, une minute au moins (`JobJudge.sealKeyAwaited`), puis acquitté ; enterré une fois les tentatives épuisées |

Garer ou enterrer passe avant l'acquittement : un arrêt entre les deux laisse un doublon,
jamais une perte. Un message qui ne peut pas être réglé du tout, la base, Valkey ou le
broker injoignable, est laissé au broker, qui le redonne quand sa visibilité expire. Aucune
action sur un message ne lève.

**Le code du projet qui tourne sur la boucle ne la fait pas tomber.** Le corps, le
`fromJson` du modèle et le seau de `..rateLimit` sont déjà rattrapés. Une `RetryWait` de
`..retryWhen` qui lève est journalisée `retry wait failed, the doubled wait is kept` en
`ERROR`, et l'attente doublée s'applique : sans cela, l'erreur sortait du groupe, que
personne n'attend, et une erreur non rattrapée termine l'isolat, donc le serveur. Une
erreur du corps dont le `toString` lève est journalisée par son type
(`backend/process/logging.md`, « Une ligne »), et le travail épuisé part en file
morte comme un autre (test « buries a job out of attempts whose error cannot be
printed »). Ce qui échapperait encore au règlement d'un groupe, une faute de scribe, est
journalisé `queue work failed, its messages are left to the broker` en `ERROR`
(`Worker._guarded`) : les messages du groupe reviennent à la fin de leur location, une
livraison de plus au compteur. Aucun chemin connu n'y mène plus, et le filet n'a pas de
test de bout en bout : une faute qui revient à chaque essai ferait revenir ses messages
sans fin, puisque leur mise en file morte passe par le même règlement.

**Les messages d'un groupe se règlent ensemble.** Une fois le corps fini, le consommateur
acquitte, gare ou enterre tous les messages du groupe d'un coup (`Future.wait`) au lieu de
l'un après l'autre : chaque règlement est indépendant et ne lève jamais, et un lot de dix
n'attend pas dix fois le broker.

**Le numéro de tentative compte deux choses** : les tentatives que les files ont
programmées, écrites dans l'enveloppe du message, et les livraisons que le broker a
refaites sans acquittement (`ReceivedMessage.redeliveries`). Un message qui fait tomber
l'instance à chaque fois finit donc en file morte au lieu de tourner sans fin.

**Un message tenu est loué une minute à la fois** (`Worker.defaultLease`). La lecture le
cache pour une minute, et tant que son corps tourne, `Leases` prolonge cette minute tous
les tiers de minute (`Broker.extend`) : un long travail n'est jamais donné à une seconde
instance, et le travail d'une instance morte revient au bout d'une minute, au lieu
d'attendre toute la durée du corps. Une prolongation qui échoue est journalisée et
laissée : les deux suivantes arrivent avant la fin du bail. Une prolongation ne compte pas
comme une livraison. La minute est assez courte pour qu'un travail perdu revienne vite, et
Pub/Sub refuse un délai sous dix secondes.

**Rejouer, c'est publier à nouveau**, avec la tentative suivante, plutôt que changer la
visibilité du message chez le fournisseur. Le mécanisme est le même sur les trois
brokers, et c'est ce qui rend les délais identiques.

**Le travail lancé sans être attendu se compte dans un `InFlight`**, un ensemble de
futurs qui s'oublie à mesure qu'ils finissent : ce sont les groupes de messages d'un
consommateur, que `settled()` attend.

À l'arrêt, la boucle cesse de demander, attend huit secondes au plus les corps en cours,
et republie aussitôt ce qu'elle a reçu après l'arrêt (`MessageActions.release`), à la
tentative que cette livraison était, celle de l'enveloppe plus les livraisons que le broker
a refaites sans acquittement : republié tel qu'il est arrivé, un travail qui fait tomber
chaque instance où il tourne, reçu de nouveau pendant un déploiement, oublierait ces
livraisons et n'atteindrait jamais la file morte. Une lecture encore en attente au moment
de l'arrêt, celle d'une boucle qui patiente cinq secondes chez le broker, peut ainsi
recevoir après la fin de `stop` le message d'un corps abandonné, et le republie de cette
façon. Un corps encore en cours après ce délai est abandonné : sa location cesse d'être
prolongée, et son message revient au bout d'une minute.

`QueueCapability.status()` rend le nombre de messages par file, `null` là où le broker ne
sait pas le dire, et `QueueCapability.drain()` fait tourner chaque file jusqu'à ce
qu'elle soit vide, travaux différés échus compris, sans démarrer les boucles, et s'arrête
au bout de mille tours pour qu'un corps qui pousse sans fin ne bloque pas un test. Il ne
relaie la boîte d'envoi que si ce processus y a écrit : un test qui n'ouvre jamais de
transaction n'a pas besoin de base.

## Unicité, debounce et limite de débit

```json
{
  "reminders": {
    "model": "Reminder",
    "handle": "remind",
    "unique": { "key": "reminderAccount", "within": "1h" }
  },
  "searchIndex": {
    "model": "SearchIndex",
    "handle": "rebuild",
    "debounce": { "key": "indexedDocument", "quiet": "5s" }
  },
  "alerts": {
    "model": "Alert",
    "handle": "send",
    "rateLimit": { "jobs": 100, "per": "1m" }
  }
}
```

```dart
String reminderAccount(Reminder job) => job.accountId;

String indexedDocument(SearchIndex job) => job.documentId;
```

**Une garde par file**, l'unicité ou le debounce : une règle de `<queue>` refuse les deux
sur une même file, et le builder lève une `DuplicateDeclarationError` pour une seconde garde.
La déclaration garde un `GateSetting`, qui fabrique la
`JobGate` de chaque travail. La clé est ce que le projet donne pour chaque travail, de 1 à
200 caractères (`JobGate.maxKeyLength`), pour qu'aucun travail ne fasse grossir les clés
de Valkey à volonté, et sans caractère NUL : Postgres n'en garde aucun, ni dans la garde
`jsonb` d'une ligne de la boîte d'envoi ni dans le `debounce_key` d'un travail différé, et
une clé qui en porterait un échouerait dans la base, dans une transaction et à chaque
debounce, alors que la même poussée hors transaction passerait. `JobGate.checked` la
refuse par une `ArgumentError`, pareil sur tous les chemins.

**La garde s'applique quand le travail part**, pas quand il est poussé : tout de suite
hors transaction, et au relais dans une transaction, une fois validée. Une transaction
annulée ne prend donc jamais une clé pour un travail qui n'a pas existé, ce qui jetterait
en silence le vrai travail suivant. La garde voyage avec le travail dans la boîte d'envoi,
dans la colonne `gate` (`JobGate.toJson`).

- **`..unique`** prend la clé `<préfixe>q:unique:<file>:<clé>` pour `within`. Cette clé
  est un verrou du store Valkey du cache : `UniqueGate` la prend par
  `ValkeyCacheStore.claimOrKeep`, un script qui pose la clé par `SET NX PX` sous
  l'identifiant du travail et répond oui aussi quand la clé porte déjà cet identifiant, et
  la rend par `release`, le script qui compare le jeton, sur le client de `Valkey`
  (`backend/capabilities/storage/cache.md`). Le même travail passe donc deux fois sa
  propre garde : le relais de la boîte d'envoi renvoie un travail déjà parti quand le tour
  qui l'a envoyé est annulé ensuite, et ce travail n'est pas jeté comme son propre
  doublon, alors qu'un autre travail de la même clé l'est toujours. Un jeton tiré au
  hasard à chaque passage est écarté pour cette raison : la clé prise par un tour annulé
  jetterait le travail au tour suivant, et la ligne aurait disparu de la boîte d'envoi.
  Le verrou que prennent les tâches périodiques n'est pas employé : il passe par le store
  que `CacheCapability.open` choisit, alors que les clés des files vivent toujours dans le
  Valkey de scribe, sous le préfixe de `QUEUE_URL`. Un travail qui trouve la clé prise par
  un autre est jeté, avec une ligne de journal en `INFO`. Une fois le travail parti, la clé
  expire seule et n'est jamais rendue plus tôt : un travail qui échoue dans son corps ou
  part en file morte n'ouvre pas la garde avant la fin de `within`, et une clé rendue « à
  la fin du travail » ne reste jamais prise pour un travail qui ne finira pas. Le prix est
  qu'une clé reste prise jusqu'au bout même quand le travail a réussi en une seconde. Un
  départ qui lève, broker ou Valkey injoignable, rend la clé avant que l'erreur remonte,
  par le script qui ne l'efface que si elle porte encore l'identifiant du travail : la
  poussée qu'on retente, sous un identifiant neuf, n'est pas jetée comme le doublon d'un
  travail qui n'est jamais parti, et une clé reprise entre-temps par un autre travail
  reste à celui-ci. Une restitution qui échoue est journalisée en `WARNING`, et la clé
  attend son expiration.
- **`..debounce`** gare chaque poussée pour `quiet`, et retire du même coup le travail de
  la même clé encore garé : une rafale de poussées tourne une fois, quand elle cesse, avec
  les données de la dernière. Dans `__queue_delayed__`, la ligne du travail garé porte
  la clé dans `debounce_key`, unique par file, et la poussée suivante remplace sa charge
  et son échéance en une instruction (`INSERT ... ON CONFLICT DO UPDATE`), quelle que
  soit l'instance qui pousse. Sans base, un pointeur
  `{<préfixe>q:delayed}:debounce:<file>:<clé>` nomme le travail garé dans Valkey ;
  l'étiquette entre accolades le met dans le slot de `<préfixe>q:delayed`, donc le script
  reste valable sur un Valkey en cluster. Un travail déjà en train d'être publié quand la
  poussée suivante arrive tourne aussi : le debounce regroupe une rafale, il ne promet pas
  une seule exécution. Une poussée avec un délai sur
  une file à debounce lève une `ArgumentError`, puisque `quiet` en est un.
- **`..rateLimit`** compte chaque travail avant son corps par `RateLimiter.port`, la
  même GCRA que les routes, dans Valkey, donc pour toute la flotte (`backend/http/rate_limit.md`). La
  file compte dans `<prefix>rl:queue:<nom>:<seau>`, sous le `prefix` de `VALKEY_URL`, le seau valant `all` sans `by`. Un travail
  au-delà de la limite n'échoue pas : il est garé à la même tentative pour le temps que la
  limite met à revenir, plus une moitié au hasard, pour que les travaux refusés ensemble
  ne reviennent pas ensemble. La punition vaut une fenêtre et ne double pas, donc le débit
  moyen reste sous `n` par `per`. Une limite qui ne se lit pas, Valkey injoignable par
  exemple, gare le travail à la même tentative pour dix secondes, avec un avertissement :
  le travail n'a pas tourné, donc une panne du limiteur ne consomme pas ses tentatives et
  ne l'envoie pas en file morte, et elle ne le laisse pas non plus passer une limite que
  personne n'a pu compter. Une limite par instance est écartée : avec dix instances, la
  limite réelle serait dix fois celle écrite. Quand tous les travaux de la file comptent
  dans un seul seau (sans `by`), ou quand la limite ne se lit pas, la boucle de la file
  cesse aussi de recevoir pour l'attente du travail garé (`Throttle.holdsQueue`) : chaque
  travail reçu entre-temps serait garé à son tour, et un arriéré de dix mille travaux
  derrière une limite de cent par minute s'écrirait en entier parmi les travaux différés,
  puis encore à chaque fenêtre. Seuls les travaux déjà reçus avec lui, dix au plus, sont
  garés. Avec `by`, un seau plein ne dit rien des autres, et la boucle continue.

## Pousser dans une transaction

```dart
await Database.transaction(() async {
  await Database.orders.insert(order);
  await Queue.receipts.push(Receipt(orderId: order.id));
});
```

Un travail poussé au broker depuis une transaction part avant qu'elle finisse : si elle
est annulée, il tourne quand même, sur des lignes qui n'existent pas, et s'il tourne avant
la validation, il ne les voit pas encore. **Un `push` fait dans une transaction s'écrit
donc dans `__queue_outbox__`, dans la même transaction** : le travail existe exactement
quand les lignes dont il parle existent. Hors transaction, `push` publie tout de suite.
Le choix se fait seul, par `Postgres.inTransaction`, que lit aussi
`Database.inTransaction` : aucun appel ne peut l'oublier.

- **Un relais par isolat** prend les lignes validées, cent à la fois
  (`QueueOutbox.turnSize`), par `FOR UPDATE SKIP LOCKED` dans une transaction, publie
  chaque travail ou le gare parmi les travaux différés pour ce qui reste de son délai,
  puis supprime les lignes des travaux partis, dans la même transaction. Un travail garé
  dans `__queue_delayed__` y est écrit par cette même transaction : il passe d'une table
  à l'autre exactement une fois. Une panne de la base annule tout et laisse les lignes
  au tour suivant, qui peut republier ce qui était parti : un doublon, jamais une perte.
  Deux instances relaient des lignes différentes ; sans le verrou, quatre relais publient
  400 fois 250 travaux, et le test le vérifie.
- **Un travail qui ne part pas ne retient pas les autres.** Les lignes parties sont
  supprimées quand même, et la ligne refusée compte un échec de plus dans `failures` et
  attend `retry_at`, une seconde après le premier échec, doublée à chaque suivant jusqu'à
  cinq minutes (`QueueOutbox.retryWait`), avant qu'un tour la reprenne. Une ligne que le
  broker refuse pour de bon, celle d'une file retirée chez le fournisseur par exemple,
  ne bloque donc ni la boîte d'envoi ni les poussées en transaction, et n'est pas renvoyée
  toutes les demi-secondes. Une ligne qui a déjà échoué dix fois
  (`QueueOutbox.maxFailures`) et échoue encore, treize minutes environ après le premier
  échec, part dans `<nom>-dead`, avec une erreur au journal, et sa ligne est supprimée.
  Un broker injoignable refuse aussi la file morte : une panne garde les lignes au lieu
  de les enterrer, et le premier tour qui suit les publie comme d'habitude. Un tour où
  aucun travail n'est parti et où un a échoué lève la première erreur une fois ses
  échecs écrits, pour que la boucle recule et ne journalise la panne qu'une fois ; un tour
  qui en a fait partir d'autres journalise ses échecs en un avertissement, avec leur
  nombre. Annuler tout le tour au premier échec est écarté : une seule ligne refusée en
  tête de la table bloquerait toutes les autres, sans fin.
- **Aucune instruction ne lit le corps d'une ligne comme du JSON.** `jsonb` et `json`
  refusent tous deux l'échappement `\u0000`, que porte tout travail dont les données
  tiennent un caractère NUL, un texte reçu d'un client par exemple : un `body::jsonb`
  dans la lecture d'un tour la ferait échouer en entier, à chaque tour, pour toutes les
  files. Le relais lit donc l'identifiant du travail dans le corps en Dart, ligne par
  ligne (`QueueOutbox._send`), et un corps qui n'est pas un travail, écrit à la main ou
  abîmé, compte comme l'échec de sa seule ligne, puis part en file morte après ses dix
  échecs. Le test « relays a job whose data holds a NUL character, and the jobs after
  it » le vérifie.
- **Un tour publie seize travaux à la fois** (`QueueOutbox.sendConcurrency`), si bien
  qu'un tour de cent lignes attend sept fois le broker au lieu de cent. Un tour a trente
  secondes (`QueueOutbox.defaultTurnTimeout`) : passé ce délai, il n'envoie plus de
  groupe, les travaux du groupe encore en chemin comptent comme des échecs, et ceux
  qu'il n'a pas envoyés restent tels quels pour le tour suivant. Une publication
  abandonnée ainsi peut encore atteindre le broker après coup, ce qui fait un doublon de
  plus.
- **Il enchaîne les tours pleins, et attend une demi-seconde après un tour partiel**
  (`QueueOutbox.idle`) : un travail poussé dans une transaction part au plus une
  demi-seconde après la validation. Un échec recule comme toute boucle des files.
- **`pushAll(travaux)`** écrit tous les travaux d'une transaction en une instruction, dans
  leur ordre, au lieu d'un aller-retour chacun ; hors transaction, il les publie seize à
  la fois.
- **Une ligne garde le délai par son échéance**, `due_at`, calculée par l'horloge de
  Postgres au moment du `push`, `clock_timestamp()` : un délai compte depuis la poussée,
  ni depuis le début de la transaction, que donnerait `now()`, ni depuis la validation.
  Une ligne de `__queue_delayed__` écrite dans une transaction, celle d'un tour du relais
  par exemple, prend son échéance de la même horloge.

Les deux tables ne sont pas des migrations : `QueueCapability.open` inscrit le propriétaire
`queue` (`registerTables`), et `DatabaseCapability.migrate()` les crée à chaque démarrage
par les instructions du kit, qui laissent telle quelle une base qui les tient
(`backend/clients/postgres.md`, « Les migrations »).

`NOTIFY` pour réveiller le relais à la validation est écarté : il prend un verrou global
qui sérialise toutes les transactions qui notifient. Garder la poussée en mémoire et
publier après la validation est écarté aussi : un arrêt entre la validation et la
publication perdrait le travail, alors que la ligne, elle, survit à l'arrêt.

## Les travaux différés

Un `push` avec un délai, chaque nouvelle tentative, chaque report, chaque travail garé par
la limite de débit et chaque debounce attendent leur heure hors du broker, et une boucle
par isolat publie ceux qui sont échus toutes les demi-secondes (`DelayedJobs.idle`), cent
au plus par tour (`DelayedJobs.turnSize`), seize à la fois
(`DelayedJobs.publishConcurrency`), en enchaînant les tours pleins. C'est la même
mécanique sur les trois brokers, parce que Pub/Sub n'a pas de délai et que celui de SQS
s'arrête à quinze minutes. Le broker ne porte donc jamais qu'un travail dû.

`DelayedJobs` (`sending/delayed/delayed_jobs.dart`) est le port, à deux
implémentations : `PostgresDelayedJobs`, celle d'un serveur, et `ValkeyDelayedJobs`, celle
de files ouvertes sans base. `QueueCapability.open`, que seul le serveur généré appelle,
prend toujours la première, puisqu'un serveur scribe a toujours une base (`DATABASE_URL` est
obligatoire). `QueueCapability.openWith(broker, queues:, durable:)` laisse un test
choisir : `durable: true` après `DatabaseCapability.migrate()`, rien sans base.

### Dans Postgres, `__queue_delayed__`

Un travail qui attend trente jours, une nouvelle tentative dans dix minutes ou un debounce
sont des travaux promis, qui comptent pour le métier : dans Valkey, un redémarrage sans
persistance ou un déménagement par dump les perdrait. Ils vivent donc dans la base, une
ligne par travail :

| Colonne | Type | Ce qu'elle porte |
| --- | --- | --- |
| `id` | `bigint`, identité, clé primaire | la ligne |
| `queue` | `text` | la file, sans le préfixe de `QUEUE_URL`, que le broker ajoute en publiant |
| `job_id` | `text` | l'identifiant du travail, lu dans `body`, indexé (`__queue_delayed_job__`) pour `cancel` |
| `body` | `text` | l'enveloppe, telle que le broker la portera |
| `debounce_key` | `text`, nul hors debounce | la clé du debounce, unique par file (`__queue_delayed_debounce__`, partiel) |
| `due_at` | `timestamptz` | l'échéance, par l'horloge de Postgres, indexée (`__queue_delayed_due__`) |
| `failures` | `integer`, 0 par défaut | les publications du travail qui ont échoué |
| `created_at` | `timestamptz` | l'écriture de la ligne |

- **Une ligne s'écrit dans la transaction de l'appelant** quand il y en a une : le relais
  de la boîte d'envoi la fait passer d'une table à l'autre en une transaction, et un
  `push` dans une transaction n'atteint la table qu'à la validation.
- **Un tour loue ses lignes en une instruction** : un `UPDATE` sur les lignes dues prises
  par `FOR UPDATE SKIP LOCKED`, qui recule leur `due_at` de trente secondes
  (`DelayedJobs.lease`) et les rend. Deux instances ne publient jamais la même ligne en
  même temps, et aucune ligne ne reste verrouillée pendant que le broker répond, ce qui
  laisserait un debounce attendre la fin d'un tour.
- **Une ligne publiée est supprimée tant qu'elle porte encore le travail publié**
  (`id` et `job_id`), d'une seule instruction pour le tour : un debounce qui l'a remplacée
  pendant la publication garde la sienne, et les deux travaux tournent.
- **Une instance qui meurt entre la publication et la suppression** laisse la ligne
  republiée à la fin de la location : un doublon, jamais une perte. Une remise exactement
  une fois au broker demanderait une validation en deux phases que ni SQS, ni Pub/Sub, ni
  Valkey n'offrent, et le contrat des files est déjà d'au moins une fois.
- **Un échec de publication n'arrête pas les autres lignes.** La ligne compte un échec de
  plus dans `failures` et attend, trente secondes après le premier échec, doublées à
  chaque suivant jusqu'à une heure (`PostgresDelayedJobs.retryWait`) : un broker qui la
  refuse n'est pas redemandé toutes les trente secondes sans fin. Une ligne qui a déjà
  échoué dix fois (`PostgresDelayedJobs.maxFailures`) et échoue encore, quatre heures
  environ après le premier échec, part dans `<nom>-dead` (`DelayedJobs.buryAll`), avec une
  erreur au journal, et sa ligne est supprimée ; un broker injoignable refuse aussi la
  file morte, donc une panne garde la ligne. Un debounce qui remplace la ligne remet son
  compte à zéro. Un tour journalise ses publications manquées en une ligne, avec leur
  nombre dans `count` : un broker en panne devant cent travaux échus écrit une ligne, pas
  cent.
- **Une base restaurée n'a rien à réarmer** : la table est la source, et la boucle du
  nouveau serveur publie à son premier tour ce qui est dû, en retard s'il le faut, puis le
  reste à son heure. Une ligne louée au moment du dump repart avec une échéance reculée de
  trente secondes au plus.

Le prix est une écriture en base par délai, par nouvelle tentative et par report, et une
lecture indexée toutes les demi-secondes par isolat. Un ensemble trié de Valkey, plus
rapide, est écarté pour un serveur, parce qu'il ne part pas avec les données : c'est la
règle « la file transporte le signal, la base garde le fait » (`scribe/principles.md`).

### Dans Valkey, sans base

Des files ouvertes sans base, par `openWith` sans `durable`, gardent leurs travaux
différés dans un ensemble trié du Valkey de scribe (`VALKEY_URL`, `backend/clients/valkey.md`),
`<préfixe>q:delayed`, rangé par échéance, avec la même location, la même publication par
tour et le même journal. Un tel travail se perd avec le Valkey qui le porte, ce qui ne
gêne qu'un test. Une instance ne lit que l'ensemble de son préfixe : un autre
environnement sur le même Valkey ne publie jamais ses travaux dans son propre broker.

- **La file est écrite dans le membre**, donc n'importe quelle instance le publie, même
  une qui ne déclare pas cette file.
- **Un membre échu est loué trente secondes**, publié, puis retiré, par des scripts Lua qui
  lisent l'heure de Valkey (`ValkeyDelayedSet` des services de `scribe/core`) ; un script
  retire du tour entier les membres publiés et illisibles, avec leurs entrées de l'index, au
  lieu d'un aller-retour par membre.
- **Un membre illisible est retiré**, avec son entrée dans `{<préfixe>q:delayed}:ids`,
  sinon il reviendrait à chaque tour, et le tour le journalise avec leur nombre.
- **Un membre que le broker refuse revient à la fin de chaque location**, sans compte
  d'échecs ni file morte : ces travaux ne servent qu'aux tests, et compter les échecs
  demanderait un champ de plus dans chaque membre et dans chaque script.
- **Un index `{<préfixe>q:delayed}:ids`** mène de l'identifiant d'un travail garé à son
  membre, tenu par les scripts qui garent, remplacent et publient. Son étiquette le met
  dans le slot de `<préfixe>q:delayed`. Une publication ne retire l'identifiant que s'il
  nomme encore le membre publié : une nouvelle tentative garée entre-temps sous le même
  identifiant garde le sien.

## Annuler un travail qui attend

`cancel(id)` retire un travail qui n'est pas encore parti, et répond s'il en a retiré un :

- **dans la boîte d'envoi**, une ligne pas encore relayée, que la transaction soit en
  cours ou validée. La recherche reconnaît le début du corps de chaque ligne de la file,
  `{"id":"<identifiant>",` (`Envelope.startOf`), puisque `Envelope.encode` écrit
  l'identifiant en premier, sans lire le corps comme du JSON, qu'une ligne portant un
  caractère NUL ferait échouer pour toute la file ; et sans index : la boîte d'envoi ne
  garde que ce que le relais n'a pas encore pris, une demi-seconde au plus en temps
  normal ;
- **parmi les travaux différés**, par l'index `job_id` de `__queue_delayed__` (ou celui
  de `<préfixe>q:delayed` sans base), un travail qui attend son délai, son debounce ou
  **sa nouvelle tentative** : annuler un travail qui échoue arrête ses tentatives.

Un travail déjà remis au broker n'est pas atteint, et un travail publié au moment même de
l'annulation peut encore tourner. Un corps qui ne doit plus tourner après une annulation
lit la base, où vit la raison de l'annulation : l'annulation est une économie, pas une
garantie. Une annulation coopérative du corps en cours est écartée : un corps qui tourne
sur une autre instance ne reçoit rien, et le contrat d'au moins une fois laisserait passer
une relivraison de toute façon.

## La file morte

```dart
final dead = Queue.welcomeEmails.deadLetters;
for (final job in await dead.take()) {
  if (job.data case final email? when email.accountId == fixed) {
    await job.retry();
  }
}
await dead.retryAll();
await dead.purge();
```

- **`take(max:, hold:)`** remet jusqu'à dix travaux morts (`DeadLetters.maxTake`), cachés
  aux autres lecteurs pendant `hold` (une minute par défaut). Chacun porte son
  identifiant, son modèle relu (`null` quand il ne se relit plus), la tentative où il est
  mort, et `body`, le message tel que le broker le porte. Un travail qu'on ne règle pas
  revient de lui-même à la fin de `hold`. Les trois brokers ne savent pas tous lister une
  file sans la recevoir, SQS et Pub/Sub en particulier : lire, c'est recevoir, de la même
  façon partout.
- **`retry()`** republie le travail dans sa file, à sa première tentative et avec son
  identifiant, puis le retire de la file morte. Un travail qu'on ne relit plus est refusé
  par une `StateError`, puisqu'il mourrait aussitôt. **`discard()`** le retire pour de bon.
- **`retryAll()` et `purge()`** le font pour tous, et répondent combien. `retryAll` laisse
  les travaux illisibles dans la file morte. Un appel traite chaque travail mort une fois
  au plus : il s'arrête au premier qu'il a déjà pris, reconnu par son identifiant (ou son
  corps quand ce n'est pas une enveloppe), qu'il soit mort de nouveau dès sa relance ou
  revenu à la fin de son `hold`. Sans cela, un travail qui meurt aussitôt rejoué, ou plus
  de travaux illisibles qu'un appel n'en parcourt en une minute, le feraient tourner sans
  fin. Pub/Sub peut répondre un tirage vide alors
  qu'il reste des messages, donc un appel qui répond un nombre peut être suivi d'un autre,
  jusqu'à zéro.
- **`count()`** donne ce qui attend, `null` sur Pub/Sub.

Sur Valkey, deux lecteurs de la même file morte peuvent se reprendre un message (« Le
broker Valkey », plus bas) ; un projet règle sa file morte d'un seul endroit à la fois.

scribe n'expose pas de route pour la file morte ni pour `status` et `drain` : un projet qui
en veut une l'écrit, derrière un accès de service. `drain` fait tourner les corps pendant
la requête, que Cloud Run et l'équilibreur de charge d'ECS coupent au bout de leur délai,
donc il n'est pas exposé par défaut.

## Les brokers

| `QUEUE_URL` | Broker | Cible |
| --- | --- | --- |
| `valkey://:mot-de-passe@hôte:6379` | `ValkeyBroker` | VPS |
| `pubsub://<projet>` | `PubSubBroker` | Google Cloud |
| `sqs://<région>` | `SqsBroker` | AWS |

`QueueUrl` (`addressing/queue_url.dart`) lit l'adresse en l'un de ses trois cas, et
`QueueCapability.brokerFor` construit le broker de chacun ; une adresse inutilisable
arrête le démarrage par une `ConfigurationError` qui nomme `QUEUE_URL` sans citer
l'adresse, qui peut porter un mot de passe. Une adresse Valkey s'écrit aussi
`valkeys://` pour TLS, et `redis://` ou `rediss://` se lisent comme leurs équivalents,
parce qu'ElastiCache et Memorystore affichent leurs adresses avec ce schéma ; chacun prend
aussi `+sentinel` ou `+cluster`. C'est `ValkeyUrl` qui la lit tout entière, préfixe
compris (`backend/clients/valkey.md`), puisque la liste d'hôtes d'un Sentinel ou d'un cluster
n'est pas une URI. Les adresses de Pub/Sub et de SQS sont lues par le kit
(`readQueueAddress`, `scribe/core/kit.md`, « Les adresses des services »), pour qu'un
langage à venir accepte et refuse les mêmes. Un projet change donc de cible sans changer
de code.

Les trois adresses prennent `prefix`, seize minuscules, chiffres ou tirets au plus, pour
qu'un nom préfixé reste sous les 80 caractères de SQS. Le préfixe précède le nom de
chaque file chez le broker et chaque clé des files dans Valkey, pour que deux
environnements partagent un projet, un compte ou un Valkey (« Les clés dans Valkey »,
plus bas). Pub/Sub et SQS prennent deux paramètres de plus : `create=true` crée une file
absente, pour le développement et les émulateurs, alors qu'en production la file vient du
déploiement et une file absente arrête le démarrage en la nommant ; `emulator=hôte:port`
(Pub/Sub) et `endpoint=http://...` (SQS) visent un émulateur.

SQS et Pub/Sub passent par les appels signés de `lib/src/clients/cloud/` (`backend/clients/cloud.md`),
qui décrit les appels qu'ils emploient. En résumé :

- **`SqsBroker`** parle le protocole JSON de SQS ; chaque file est une file standard
  `<préfixe><nom>`, les relivraisons viennent de `ApproximateReceiveCount`, une lecture
  attend au plus vingt secondes, et la visibilité, en secondes entières arrondies vers le
  haut, se prolonge par `ChangeMessageVisibility`.
- **`PubSubBroker`** fait de chaque file un sujet et un abonnement du même nom ; un
  message est caché en reculant son délai d'acquittement après le tirage, d'une seconde à
  dix minutes. Les relivraisons viennent de `deliveryAttempt`, que Pub/Sub ne remplit
  qu'avec une politique de file morte : un abonnement que le broker crée en porte une, à
  cent livraisons, et `declare` avertit quand un abonnement créé par le déploiement n'en a
  pas. Chaque tirage répond tout de suite, avec une seconde d'attente entre deux tirages
  vides, parce qu'un tirage tenu qu'on abandonne garde son message caché pour tout le
  délai de l'abonnement. `waiting` répond `null`, compter demandant Cloud Monitoring.
- **Un message Pub/Sub dont les octets ne sont pas de l'UTF-8 se lit quand même.**
  Quiconque peut publier sur le sujet choisit ces octets ; `PubSubBroker` les décode avec
  des caractères de remplacement (et une donnée qui n'est pas du base64 donne un texte
  vide), si bien que le consommateur enterre ce message comme illisible. Une erreur de
  décodage ferait échouer tout le tirage : chaque message du lot reviendrait à la fin de
  son délai avec une livraison de plus, et le mauvais message ne partirait jamais. Le test
  « hands out a message that is not UTF-8 with the others » le vérifie contre l'émulateur.

### Le broker Valkey

`ValkeyBroker` (`brokers/valkey_broker.dart`) remplit le port `Broker` sur le VPS, quand
`QUEUE_URL` est une adresse Valkey. Ses commandes partent d'`engine-services`
(`ValkeyBrokerHandle`, `scribe/core/services.md`, « Les files sur Valkey ») ; il n'écrit en
Dart que le nom du worker et les avertissements du journal.

Une file est un flux Valkey, `<préfixe>q:<nom>`, lu par un groupe de consommateurs,
`workers`, où chaque processus se nomme par son hôte, son numéro de processus et un
identifiant unique. Un message lu et pas acquitté reste en attente dans le groupe ; quand
il y est depuis plus longtemps que sa visibilité, le prochain lecteur le réclame
(`XPENDING`, puis `XCLAIM`), et le compteur de livraisons du groupe donne les
relivraisons. Une réclamation remet le temps d'attente à zéro, donc un seul lecteur
l'obtient. Prolonger un message, c'est le réclamer à nouveau pour soi, sans délai minimal
et avec `JUSTID`, qui remet son temps d'attente à zéro sans toucher au compteur de
livraisons. Un message acquitté est retiré du flux (`XACK` puis `XDEL`) : le flux ne porte
que ce qui attend ou est en cours, et `waiting`, qui lit `XLEN`, compte donc les deux, là
où SQS ne compte que ce qui attend.

Un Valkey qui redémarre sans persistance, bascule sur un réplica qui n'avait pas encore
le groupe, ou qu'on vide (`FLUSHALL`) perd le flux et son groupe, et chaque lecture
lève alors `NOGROUP`. Une lecture qui le rencontre redéclare la file (`XGROUP CREATE ...
MKSTREAM`), journalise un avertissement et lit une seconde fois : la file repart sans
redémarrer le serveur. Ce que le flux portait est perdu avec lui ; la boîte d'envoi et les
travaux différés, qui vivent dans Postgres, ne le sont pas. Un groupe créé à la déclaration
seulement est écarté : la file resterait muette jusqu'au prochain démarrage.

Une entrée sans champ `body`, que seul un autre écrivain du flux peut laisser, est
acquittée et retirée à la lecture, avec un avertissement qui donne la file et le nombre,
au lieu d'être réclamée à chaque lecture. Une entrée effacée pendant qu'elle est en cours
ne demande rien : `XCLAIM` la retire lui-même de la liste des messages en cours.

Une lecture qui attend des messages (`XREADGROUP ... BLOCK`) tient sa connexion jusqu'à
ce qu'elle revienne, et tout ce qui serait envoyé derrière elle sur la même connexion
attendrait aussi. Chaque file lit donc sur une connexion à elle, ouverte par
`ValkeyUrl.dedicated` à sa première lecture ; publier, acquitter et réclamer partagent un
petit pool. Une lecture sans attente, celle de `QueueCapability.drain`, n'envoie pas de
`BLOCK` du tout : `BLOCK 0` veut dire attendre indéfiniment.

Un flux de file morte garde ses 10 000 dernières entrées (`MAXLEN ~`,
`ValkeyBroker.deadLetterCap`) : Valkey garde tout en mémoire, et un défaut qui enterrerait
chaque travail la remplirait. Chaque travail enterré est aussi journalisé.

Sur Valkey, la visibilité de la file morte est celle du lecteur : une lecture qui demande
un `hold` plus court que le temps depuis lequel un message est déjà tenu le reprend. Deux
personnes qui règlent la même file morte en même temps peuvent donc se reprendre un
message sur Valkey, pas sur SQS ni sur Pub/Sub.

**Les flux Valkey et leurs groupes de consommateurs portent le broker du VPS, et NATS
JetStream est écarté.** Valkey tourne déjà pour le cache et le limiteur, et ses flux
portent l'acquittement, la réclamation et le compteur de livraisons dont les files ont
besoin. NATS ajouterait un conteneur à faire tourner et à sauvegarder, pour des fonctions
que les files appliquent elles-mêmes de toute façon : les délais, les nouvelles tentatives
et la file morte se décident au-dessus du port, pareil sur les trois brokers.

## Les clés dans Valkey

Les gardes d'unicité vivent dans le Valkey de scribe (`VALKEY_URL`) quel que soit le broker,
comme les travaux différés de files ouvertes sans base, et les flux du broker Valkey dans
celui de `QUEUE_URL`, qui peut être le même. `QueueKeys` (`addressing/queue_keys.dart`)
donne chaque nom, tel que les services de `scribe/core` l'écrivent (`ValkeyQueueKeys`,
`.claude/scribe/core/services.md`, « Les files »), et chacun commence par le `prefix` de `QUEUE_URL`, que
`QueueCapability.open` passe :

| Clé | Ce qu'elle porte |
| --- | --- |
| `<préfixe>q:delayed` | sans base, l'ensemble trié des travaux garés, rangés par échéance |
| `{<préfixe>q:delayed}:ids` | sans base, l'index de l'identifiant d'un travail garé vers son membre |
| `{<préfixe>q:delayed}:debounce:<file>:<clé>` | sans base, le pointeur du debounce vers le travail garé |
| `<préfixe>q:unique:<file>:<clé>` | la clé d'unicité, jusqu'à la fin de `within` |
| `<préfixe>q:<file>` | le flux de la file, sur le broker Valkey |

Sans préfixe, deux environnements sur un même Valkey partageraient l'ensemble des travaux
différés, et la boucle de chacun publierait dans son propre broker les travaux échus de
l'autre ; ils partageraient aussi les clés d'unicité, et un travail de l'un serait jeté
comme le doublon d'un travail de l'autre. Le préfixe qui sépare déjà les noms chez
Pub/Sub ou SQS sépare donc aussi les clés : un seul réglage sépare un environnement
partout. Un préfixe vide donne les noms sans rien devant, `q:delayed` par exemple. Les
compteurs de `..rateLimit` (`<prefix>rl:queue:<nom>:<seau>`) appartiennent au limiteur et ne
prennent pas ce préfixe.

Un membre de `<préfixe>q:delayed` porte le nom de la file sans préfixe, et le broker
ajoute le sien en publiant : le préfixe sépare les ensembles, pas les membres.

Les clés qu'un même script Lua touche ensemble partagent l'étiquette
`{<préfixe>q:delayed}`, et `<préfixe>q:delayed`, sans accolades, se hache en entier sur le
même texte : Valkey Cluster les range dans un seul slot, et les scripts y restent
valables. Une clé d'unicité et un flux sont touchés seuls, sans étiquette.

Le préfixe ne sépare pas les lignes de `__queue_delayed__` : la base est celle d'un
environnement, comme `__queue_outbox__` et les tables du projet, et deux environnements ne
partagent jamais une base.

Changer le préfixe d'un environnement revient, pour les files, à changer de Valkey : les
clés d'unicité de l'ancien préfixe, et sans base ses travaux garés, ne sont plus lus par
personne. Les travaux différés de `__queue_delayed__`, eux, restent dans la base, et le
broker du nouveau préfixe les reçoit à leur heure.

## La conformité des brokers

`brokerConformity` (`testing/broker_conformity.dart`, publiée par
`package:fiber_scribe_backend/testing.dart`) vérifie, contre chaque broker, en onze tests : ce qui est
publié est rendu, jamais livré avant ; une seconde déclaration ne casse rien ; une lecture
sur une file vide rend une liste vide une fois l'attente passée, et tout de suite quand on
lui demande de ne pas attendre ; une lecture ne rend pas plus que demandé ; un message
tenu est caché aux autres lecteurs, même tenu ou prolongé pour moins d'une seconde, ce qui
vérifie l'arrondi de SQS et de Pub/Sub ; un message acquitté ne revient jamais ; un
message non acquitté revient quand sa visibilité expire, compté une fois de plus ; un
message prolongé compte sa visibilité depuis la prolongation, et la prolongation ne compte
pas comme une livraison ; le nombre de messages en attente est juste quand le broker sait
le dire. Un nouveau broker la passe avant de servir.

## Les doubles des files

```dart
late PushedJobs pushed;
setUp(() => pushed = QueueTesting.fake());
tearDown(QueueTesting.reset);

test('welcomes a new account', () async {
  await signUp(account);
  final job = pushed.of(Queue.welcomeEmails).single;
  expect(job.data.accountId, account.id);
  await job.run();
});
```

`QueueCapability.fake()` garde chaque travail poussé au lieu de l'envoyer, dans un
`PushedJobs`, typé par le modèle de sa file (`PushedJobs.of`), avec son identifiant et son
délai. Les files n'ont pas besoin d'être ouvertes, et ni broker, ni Valkey, ni base ne
sont appelés. `PushedJob.run()` appelle le corps de sa file sur le travail, à sa première
tentative, pour le test qui veut aller un pas plus loin ; `cancel` retire le travail
gardé. Les gardes, les transactions et la limite de débit ne s'appliquent pas : le test
voit ce que le code a demandé, et `QueueCapability.reset()` éteint le faux, arrête les
boucles et oublie les files. Un projet y arrive par la classe `QueueTesting` que
`scribe_cli` écrit dans `test/gen/capabilities/queue.dart`, qui porte aussi `drain()`. Une
assertion par chaîne (`assertPushed('welcome-emails')`) est écartée, puisque la file et
son modèle sont des valeurs typées.

Un test qui veut faire tourner les files ouvre un broker qu'il construit,
`QueueCapability.openWith(MemoryBroker(), queues: [...])`, puis appelle `drain()` ; avec
`durable: true`, après `DatabaseCapability.migrate()`, ses travaux différés attendent
dans `__queue_delayed__` comme ceux d'un serveur.
`MemoryBroker` (`testing/memory_broker.dart`) est le broker en mémoire sur lequel
tournent les tests de la boucle et de la file morte.

## Ce qui part avec les données

Le broker, rien, et c'est une règle : la file se vide avant une bascule, et tout ce qui
compte est en base. Deux tables partent avec le dump :

- **`__queue_outbox__`**, les travaux validés que le relais n'a pas encore publiés : la
  nouvelle cible les publie à son premier tour, en passant leur garde à ce moment-là ;
- **`__queue_delayed__`**, les travaux qui attendent leur délai, leur nouvelle tentative,
  leur report ou la fin de leur debounce : la nouvelle cible publie à son premier tour
  ceux qui sont échus, et les autres à leur heure. Un travail poussé avec trente jours de
  délai tourne donc le trentième jour sur la nouvelle cible, sans rien à rejouer.

Les clés d'unicité et les compteurs de la limite de débit restent dans Valkey, qui ne part
pas : sur la nouvelle cible, une clé d'unicité en cours est libre une fois de plus. Les
files mortes se regardent avant de partir, puisqu'elles portent des travaux qu'un humain
doit traiter et vivent chez le broker : `deadLetters.retryAll()` les rejoue avant la
bascule, ou `take()` les lit pour les garder ailleurs.

## Ce qui n'est pas là

- **Les routes de la file morte, de `status` et de `drain`**, que chaque projet écrit
  s'il en veut (« La file morte », plus haut).
- **Un corps de plus d'une heure.** Au-delà, un travail se coupe en plusieurs.
- **L'ordre des travaux est écarté.** Chaque broker en offre un à sa façon : SQS par une
  file FIFO à part (un nom en `.fifo`, un `MessageGroupId` par message, un délai par file
  et non par message, 300 appels par seconde sans lots), Pub/Sub par une clé d'ordre sur
  un abonnement qui l'active et un point d'accès régional, Valkey par un flux lu par un
  seul consommateur à la fois. Aucun ne survivrait aux files de scribe : une nouvelle
  tentative, un report, une limite de débit et un délai republient le travail plus tard,
  derrière ceux qui le suivaient, si bien que l'ordre tomberait au premier échec. Le tenir
  pour de vrai demanderait de retenir chaque travail suivant d'une clé tant que le
  précédent n'a ni réussi ni fini en file morte, sur toute la flotte : une autre file,
  qu'aucun des trois brokers ne porte telle quelle. Un ordre qui ne tient que sans échec
  serait une demi-promesse, donc il n'est pas offert, même sur le seul broker qui
  saurait le simuler. Un projet qui a besoin d'un ordre l'écrit en base, où il vaut : un
  numéro de séquence sur la ligne, que le corps du travail `n` compare à celui que la base
  a déjà appliqué, en se reportant par `JobSnoozed` tant que `n - 1` manque.
- **Les priorités dans une file sont écartées.** Ni SQS, ni Pub/Sub, ni les flux de
  Valkey n'en ont, et les simuler dans une file demanderait de lire plus de messages qu'on
  n'en traite pour choisir les plus urgents, en tenant les autres loués sans les faire
  tourner. Une priorité se déclare par deux files, `orders-urgent` et `orders` par
  exemple, chacune avec sa `..concurrency` : la file urgente garde ses propres places,
  et un retard de l'autre ne la ralentit jamais, ce qui est la promesse qu'on attend
  d'une priorité, sur les trois brokers.
- **Une lecture de la file morte qui ne la consomme pas** : SQS et Pub/Sub ne savent pas
  lister une file sans recevoir ses messages. `deadLetters` offre ce que les trois savent
  faire pareil (« La file morte ») : lire en cachant pour un temps (`take`), compter
  (`count`, sauf sur Pub/Sub), rejouer (`retry`, `retryAll`) et retirer (`discard`,
  `purge`), au niveau de la capacité, sans route.

## Les tests

Ils sont sous `test/src/capabilities/primitives/queue/`, rangés comme les
dossiers des files, `brokers/` faisant passer `brokerConformity` à chaque broker et `support/`
portant leurs aides. Ils lisent `DATABASE_TEST_URL`, `VALKEY_TEST_URL`, `SQS_TEST_URL` et
`PUBSUB_TEST_URL`, et échouent quand une variable manque. Plusieurs fichiers partagent les
clés Valkey des travaux différés, celles du préfixe vide, donc
`dart_test.yaml` fait tourner les fichiers l'un après l'autre
(`concurrency: 1`), pour toute la suite de scribe.

Relevé du 2026-10-24 sur le VPS : `dart test test/src/capabilities/primitives/queue`,
lancé depuis `` avec les quatre variables, passe 194 tests en une
minute et vingt secondes.

Les tests qui tiennent une décision : `postgres_delayed_jobs_test.dart` échoue quand les files
gardent leurs travaux différés dans Valkey ; `worker_test.dart` porte le contrat d'au moins une
fois (l'acquittement perdu, le travail encore en cours à la fin du délai de grâce) ;
`job_gate_test.dart` vérifie qu'un travail `..unique` différé, poussé dans une transaction,
est garé de nouveau après un tour du relais annulé. Les tests des appels signés vers AWS et
Google sont sous `test/src/clients/cloud/` (`backend/clients/cloud.md`). `job_judge.dart`,
`queue_handler.dart`, `job_retry.dart` et les valeurs de `job/` n'ont pas de test à leur nom :
les tests de la boucle et de la file les exercent.
