# Les mesures, `Metrics`

`lib/src/process/metrics/` porte la façade Dart des mesures du
processus, que tient le kit de `scribe/core` ;
`lib/src/http/metrics/` porte la route qui expose les mesures ; le
moteur de `scribe/core/` mesure lui-même chaque requête. `package:fiber_scribe_backend/process.dart`
publie `Metrics`, `Metric`, `Counter`, `Gauge` et `Histogram`, pour qu'un projet déclare
ses propres mesures ; le reste est interne.

```
process/metrics/
  metrics.dart            Metrics, Metric, Counter, Gauge, Histogram
http/metrics/
  metrics_endpoint.dart   withMetrics, metricsPath, minMetricsTokenLength
```

## Le format

Les mesures s'écrivent dans le format texte de Prometheus, version 0.0.4, que lisent un
Prometheus à soi, Google Managed Prometheus et Amazon Managed Prometheus : un projet qui
change d'hébergeur garde ses tableaux de bord et ses alertes. OpenTelemetry et son
protocole OTLP sont écartés : ils demandent un collecteur ou un client qui pousse vers
une adresse propre à chaque hébergeur, et un paquet de plus sur le chemin de chaque
requête, là où le format texte se lit par une simple requête `GET`. Les nombres et la page
sont tenus par le kit de `scribe/core` (`.claude/scribe/core/kit.md`, « La page des
mesures » et « Le registre du processus »), avec son échappement et sa façon d'écrire un
nombre, si bien qu'un langage à venir servirait la même page pour les mêmes nombres et
qu'un projet qui changerait de langage garderait ses tableaux de bord. Une observation
coûte un appel au kit, environ 0,45 µs, contre 0,03 µs pour l'addition en Dart d'avant :
le prix d'un registre unique pour tous les isolates, sur un chemin où le moteur compte
déjà lui-même chaque requête.

## Le registre du processus

`Metrics.counter`, `Metrics.gauge` et `Metrics.histogram` déclarent une mesure par son
nom, son aide et les noms de ses étiquettes ; un second appel avec la même forme rend la
même mesure, le même objet dans un isolate, une autre forme lève une `ArgumentError`. Le kit
vérifie la forme et la déclaration, et rend un numéro que l'objet Dart garde. Le serveur de développement
reconstruit ses middlewares à chaque rechargement, et retrouve ainsi ses mesures. Un nom
suit la règle de Prometheus (une lettre, `_` ou `:`, puis des lettres, des chiffres, `_`
et `:`), une étiquette aussi sans `:` et sans le préfixe `__`, et un histogramme refuse
l'étiquette `le` et des bornes vides, non croissantes ou infinies.

| Sorte | Ce qu'elle mesure | Écriture |
| --- | --- | --- |
| `Counter` | un compte qui ne fait que monter ; un montant négatif lève une `ArgumentError`, puisqu'un compteur qui baisse se lit comme un redémarrage | `add([valeurs], montant)` |
| `Gauge` | une valeur qui monte et descend | `set(valeur, [valeurs])`, `add(écart, [valeurs])` |
| `Histogram` | des observations comptées par tranche, avec leur somme et leur nombre | `observe(valeur, [valeurs])` |

Les tranches par défaut d'un histogramme (`Metrics.defaultBuckets`) sont celles des
clients de Prometheus, de 5 millisecondes à 10 secondes. Une série d'histogramme garde
un compte par tranche, celui au-delà de la dernière, la somme et le nombre : sa taille ne
grandit pas avec les observations.

```dart
final sent = Metrics.counter(
  'app_emails_sent_total',
  help: 'Emails handed to the mail provider.',
  labels: ['template'],
);
sent.add(['welcome']);
```

Chaque jeu de valeurs d'étiquettes est une série gardée pour la vie du processus. Une
étiquette prend donc ses valeurs dans un petit ensemble, un modèle de route ou une
classe de statut, jamais un chemin brut, un identifiant ou une adresse. Une mesure garde
au plus 1000 séries (`Metrics.maxSeries`) : au-delà, un jeu nouveau compte dans la série
dont chaque étiquette vaut `other`, et une ligne `warning` du scope `metrics` le dit une
fois. Une étiquette nourrie par erreur d'une entrée du client coûte de la mémoire une
fois, puis plus rien.

Une série garde les valeurs de ses étiquettes, que la page échappe en l'écrivant : une
barre oblique inverse, un guillemet ou un saut de ligne dans une valeur ne coupe pas la
ligne et ne forge pas une autre étiquette.

## Plusieurs isolates

Un serveur de production sert sur un isolate par cœur, et le moteur donne chaque requête à
l'un d'eux. Si chaque isolate répondait avec ses propres mesures, chaque lecture de
Prometheus tomberait sur un isolate différent, et les compteurs monteraient et
descendraient comme si le serveur redémarrait entre deux lectures. Une étiquette `isolate`
sur chaque série ne résout rien : une lecture n'atteint toujours qu'un isolate. Tous les
isolates comptent donc dans le même registre, celui du kit, que la bibliothèque native
partage dans tout le processus : une lecture tombée sur n'importe quel isolate lit le
processus entier, sans attendre les autres. Une jauge est une seule valeur du processus :
`set` dans un isolate remplace la valeur qu'un autre avait posée, `add` s'ajoute.

Le point de rencontre par des ports d'avant (`MetricsHub`) est retiré : il faisait
attendre chaque lecture sur chaque isolate, jusqu'à une seconde, répondait 503 quand l'un
d'eux tardait, et additionnait les jauges isolate par isolate.

## Les mesures du temps réel d'une table

`TableRealtime` (`capabilities/storage/database/realtime/table_realtime.dart`) mesure ses
événements, par famille de sujets, le nom de la table en kebab case :

| Mesure | Sorte | Étiquettes |
| --- | --- | --- |
| `scribe_realtime_event_delay_seconds` | histogramme | `family` |
| `scribe_realtime_events_lost_total` | compteur | `family` |

Le délai court du début de la transaction qui a écrit, `RowChange.at`, à la publication
acceptée par Valkey : il compte donc aussi la durée de la transaction. Un événement perdu
est un événement que Valkey a refusé quatre fois de suite, sur un peu plus d'une seconde
(`backend/capabilities/storage/database.md`, « Un événement que Valkey ne prend pas »).

## Les mesures de chaque requête

Le moteur compte chaque requête et mesure sa durée, sous le préfixe `scribe` que lui donne
`ScribeServer` (`.claude/scribe/core/engine.md`, « Les mesures ») :

| Mesure | Sorte | Étiquettes |
| --- | --- | --- |
| `scribe_http_requests_total` | compteur | `method`, `route`, `status` |
| `scribe_http_request_duration_seconds` | histogramme | `method`, `route` |
| `scribe_http_requests_in_flight` | jauge | aucune |
| `scribe_http_connections_open` | jauge | aucune |

`status` est la classe du statut, de `2xx` à `5xx`. `route` est le motif de la route de la
table du moteur qui a reçu la requête (`/todos/<id>`), ou `unmatched` pour le reste : une étiquette ne vient jamais d'un chemin que le
client a choisi, si bien qu'un scanner qui envoie des chemins par milliers ne crée aucune
série. Chaque série est fixée au démarrage, une par route, et une requête ne coûte au
moteur que quelques additions atomiques. Les sondes et la lecture des mesures sont
comptées sous leur route réservée. Compter en Dart, par un middleware qui lirait le motif
écrit par chaque routeur, est écarté : le moteur connaît déjà la route, et deux familles
du même nom feraient refuser la page entière par Prometheus.

## La lecture des mesures

`withMetrics(handler)` (`http/metrics/metrics_endpoint.dart`) répond sur `/_metrics`
(`metricsPath`). Les mesures nomment chaque route, ce qu'elle sert et combien de fois
elle échoue : une carte du serveur et de ses points faibles, que seuls ceux qui
l'exploitent lisent. Elles se protègent donc par un jeton :

- `METRICS_TOKEN` absent, la route `/_metrics` répond 404 à tous ;
- `METRICS_TOKEN` présent, un `GET` ou un `HEAD` qui porte
  `Authorization: Bearer <METRICS_TOKEN>` reçoit 200, `text/plain; version=0.0.4`,
  `Cache-Control: no-store`, et les mesures de tout le processus ; le jeton se compare en
  temps constant (`sameSecret`) ;
- un autre jeton, pas de jeton ou une autre méthode reçoivent le même 404 qu'un chemin
  que le serveur ne sert pas : un refus n'apprend rien à un inconnu, pas même que les
  mesures existent ;
- un `METRICS_TOKEN` de moins de 32 caractères (`minMetricsTokenLength`) arrête le
  démarrage par une `ConfigurationError`, qui ne cite pas sa valeur : à 32 caractères,
  deviner le jeton est hors de portée, et aucune limite de débit n'est nécessaire.

Un port à part pour les mesures est écarté : Cloud Run n'ouvre qu'un port par conteneur,
un second écouteur par isolate compliquerait le partage du port, et un port ouvert par
erreur sur internet n'aurait aucune protection. Prometheus, Google Managed Prometheus et
l'agent de CloudWatch savent tous envoyer un jeton porteur.

## Le montage dans le serveur

`ScribeServer` (`server/scribe_server.dart`) monte la lecture dans les deux modes :

- la table du moteur porte la route réservée `/_metrics`, servie par `withMetrics`, qui lit
  `METRICS_TOKEN` chaque fois que la table se construit ;
- `_start` confie la lecture du texte du moteur (`EngineServer.metrics`) à
  `Metrics.appended`, que `Metrics.render` écrit après les mesures du processus, et
  `_serveIsolate` celle de son worker (`EngineWorker.metrics`), si bien qu'une lecture tombée
  sur n'importe quel isolate porte le texte du moteur ; un moteur déjà arrêté ou un worker
  fermé n'ajoute rien ;
- `closeServices` (`server/shutdown.dart`) l'oublie en dernier.

## Les tests

`test/src/process/metrics/` couvre l'écriture, l'échappement, les refus, le plafond de
séries, un vrai isolate qui compte dans les mêmes mesures et le texte ajouté ; le registre
a ses tests en Rust (`kit/src/process/metrics/registry_tests.rs`).
La page est vérifiée octet pour octet dans le kit (`renders_the_page_scribe_rendered_in_dart`)
et par la liaison Dart (`test/kit/process/metrics_test.dart` d'`engine`). `test/src/http/metrics/metrics_test.dart` couvre la lecture et
ses 404, et `scribe_server_test.dart`, sur quatre isolates, le compte des requêtes réparties
sous le motif de la route, l'absence des sondes et le refus d'un jeton court.

## Ce qui reste ouvert

- **Les pools de Postgres et de Valkey n'ont pas de jauge.** Le pool de Postgres
  d'`engine-services` ne publie ni le nombre de connexions ouvertes ni celui des occupées, et
  `ValkeyClient` garde ses emplacements privés. `DatabasePools` et `ValkeyClient`
  devraient compter eux-mêmes leurs connexions occupées, et poser une jauge à chaque
  prise et chaque rendu.
