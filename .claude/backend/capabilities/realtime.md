# Le temps réel, la capacité `realtime`

`lib/src/capabilities/realtime/` porte les familles de sujets qu'un projet déclare, et
`capabilities/shared/realtime/` le bus qui porte leurs événements entre les instances. Une
famille sert ce qui ne vient pas d'une ligne, une saisie en cours ou la progression d'un
travail : les changements d'une table partent seuls par son réglage `realtime`
(`backend/capabilities/storage/database.md`, « Le temps réel d'une table »), sur le même
bus. Les routes qui ouvrent un WebSocket
sur ces sujets, `Subscription`, sont dans `backend/http/endpoints/subscription.md`.

```dart
// dans une route, après un changement
await Realtime.todo.publish(todo, key: todo.id);

// dans une Subscription
List<Topic> send(SendContext context) => [Realtime.todo.topic(context.param('id'))];
```

Un `RealtimeClient<T>` est une famille de sujets dont chaque événement est un `T` : le projet
déclare ses familles une fois, dans `<family>` de son dossier `*.alchemy`, chacune
avec le `model` de ses événements, un `JsonModel` (`scribe_cli/manifest.md`, « Les familles
temps réel »), et le nom du membre en kebab case nomme la famille. Le membre généré est typé
par ce modèle, et le compilateur refuse de publier sur une famille un événement d'un autre
type, si bien qu'un client reçoit toujours la même forme.
`publish(valeur)` publie sur la famille entière (`todos`), `publish(valeur, key: '7')` sur
l'une de ses clés (`todo:7`) ; `topic()` et `topic(clé)` donnent les `Topic` qu'une
`Subscription` rend, et `events([clé])` les événements, pour un test. Un nom tient en
minuscules, chiffres et tirets (64 caractères), une clé en lettres, chiffres, `_`, `.`,
`@` et `-` (128 caractères), si bien qu'un identifiant se lit sans ambiguïté dans une
adresse, un journal ou un canal Valkey. La valeur part en JSON, encodée une fois pour
tous les clients, 64 Kio au plus (`RealtimeCapability.maxEventBytes`). Les événements ne sont pas
gardés : un client reçoit ce qui est publié pendant qu'il est connecté, et lit l'état
courant par une route ordinaire.

Le type porte sur la famille et non sur un hub unique, parce qu'un même processus
transporte des familles de types différents. Une famille ne se lit pas dans le contexte
(`context.read<RealtimeClient<Todo>>()` demanderait au serveur généré de fournir un `RealtimeClient`
par type, qu'il ne connaît pas) : c'est un membre de `Realtime`, dans `lib/gen/capabilities/realtime.dart`,
que les routes importent.
Toutes les familles passent par un seul `RealtimeBus`, interne à scribe : le projet
n'ouvre rien, et `RealtimeCapability.useMemory()` garde tout dans le processus, pour les
tests. Le bus, ses transports, `RealtimeEvent` et `Topic` vivent dans
`capabilities/shared/realtime/`, et non dans `realtime/`, parce que les familles et les
tables publiées en temps réel (`backend/capabilities/storage/database.md`, « Le temps
réel d'une table ») publient par le même bus ; `realtime/` ne garde que `RealtimeClient`
et `RealtimeCapability`. Le bus garde les clients de l'instance et leurs sujets ; un
`RealtimeTransport` (`shared/realtime/transport/`) porte les messages entre instances,
`ValkeyTransport` en production et `MemoryTransport` en test. Le bus donne au
constructeur du transport un `TransportListener`, ses deux réactions (un message, un
trou), si bien qu'aucun transport n'existe sans quelqu'un à prévenir, et `RealtimeClient`
vérifie son nom par `Topic.checkName` sans construire de sujet.

Le transport est le WebSocket dans les deux sens, y compris pour une route qui ne fait que
`send`, pour qu'il n'y ait qu'un transport à tenir. Server-Sent Events est écarté avec ce choix ; ce qu'il donnerait et que le WebSocket ne
donne pas reste à la charge du client : la reconnexion, qu'`EventSource` fait seul, et
l'en-tête `Authorization`, qu'un navigateur ne peut pas poser sur un WebSocket, si bien
qu'un jeton passe par un cookie ou par l'adresse.

**Entre les instances, les événements passent par Valkey, sur la connexion que le
serveur a déjà ouverte.** `RealtimeBus.current` se construit à sa première lecture sur
`Valkey.client`, le pool que le serveur généré ouvre avec `VALKEY_URL` avant `init` : il
publie par ce pool (`PUBLISH <prefix>scribe:realtime:<base>:<sujet>`), sans se reconnecter ni
relire une adresse. Seul son abonnement prend une connexion à lui, puisque Valkey ne
laisse rien envoyer d'autre à une connexion abonnée : un seul `PSUBSCRIBE
<prefix>scribe:realtime:<base>:*` par instance, d'où il tire les sujets que ses propres clients
suivent. Le canal commence par le `prefix` de `VALKEY_URL` et porte son numéro de base,
parce que la diffusion de Valkey ignore la base que chaque connexion a choisie : sans
eux, deux projets, ou deux environnements d'un projet, qui se partagent un serveur sur
deux bases, ou sur une base sous deux préfixes comme leurs clés le font, recevraient
chacun les événements de l'autre, données comprises. Sur un cluster, qui n'a que la base
0, le préfixe seul les sépare. Un abonnement par sujet est écarté, parce qu'il faudrait
abonner et désabonner Valkey à chaque connexion et tout refaire à chaque reconnexion, pour
un trafic que le motif unique filtre en mémoire.

**Une charge reçue de Valkey n'entre dans une trame que si elle est du JSON.** La trame
d'un événement, `{"type":"event","topic":...,"data":...}`, s'écrit une fois pour tous les
sockets en posant la charge telle quelle après `"data":`. Tout ce que ce processus publie
passe par `jsonEncode`, mais le canal reçoit ce que publie quiconque atteint Valkey : une
charge comme `1,"type":"error"` ajouterait ses propres membres à la trame. Le bus décode
donc chaque charge d'un sujet suivi par un client de l'instance avant de la remettre, et
donc chaque charge d'un sujet suivi par un client de l'instance avant de la remettre, et
écrit au journal puis écarte celle qui ne se lit pas comme une valeur JSON. Réencoder la
charge décodée est écarté : la vérification suffit à garantir la trame, et le texte publié
reste celui que les clients reçoivent.

**Le rejeu.** Une famille déclarée avec une durée de rejeu (`replay_ms` dans la base), que
le générateur écrit en `..replay(const Duration(minutes: 5))`, ou une table avec `realtime_replay_ms`,
 garde ses événements pour un client qui se reconnecte (`RealtimeBus.keepFor`).
Chaque événement d'une telle famille entre dans un
stream de Valkey, `<prefix>scribe:realtime:<base>:kept:<famille>`, et part sur le canal
`~<sujet>` avec sa place, en une seule étape : un script fait le `XADD` et le `PUBLISH`,
si bien qu'aucune instance ne reçoit un événement que le rejeu ne
trouverait pas, ni l'inverse. Le `~` ne commence aucun nom de sujet, donc un événement
gardé ne se lit jamais comme un autre, et une place qui n'a pas la forme `<ms>-<rang>`
de Valkey est écartée. Le stream garde 10 000 événements au plus (`MAXLEN ~`,
`RealtimeBus.maxKept`), la durée se vérifie à la lecture. La trame d'un tel événement
porte sa place, `{"type":"event","topic":"todos","id":"1729150000000-0","data":...}`.
Les noms des canaux, des streams et des hashes, ce script, le rejeu et la lecture d'un
message entendu sont écrits une fois, dans `engine-services` (`ValkeyRealtime` de
`package:engine/services.dart`, `.claude/scribe/core/services.md`, « Le temps réel ») :
`ValkeyTransport` n'y ajoute que l'abonnement et la `Refusal.unavailable` d'une
publication que Valkey ne prend pas.

Le SDK retient la dernière place reçue de chaque famille et la rend quand il se rouvre,
`?since=todos:1729150000000-0,chat:...` (`Subscription.sinceOf`, au plus `maxTopics`
paires, chaque paire vérifiée). Le socket s'abonne d'abord au bus, en gardant de côté ce
qui arrive, puis lit pour chaque famille suivie les événements gardés après sa place
(`XINFO STREAM` et `XRANGE (place + COUNT 1001`, en un pipeline), les envoie dans l'ordre
par la vue de la famille, puis envoie ce qui est arrivé entre-temps et vient après le
dernier rejoué, chacun une fois. Le rejeu n'est pas entier, et le socket envoie
`{"type":"gap","family":"todos"}` pour que le client relise l'état, quand la place
est plus vieille que la durée gardée, ou sa milliseconde ne tient pas en 64 bits, ce
qu'aucun stream n'écrit et que seul un client forge ; des événements après elle ont été
retirés pour tenir les 10 000 (`max-deleted-entry-id`) ; un trou a été marqué depuis
(`RealtimeBus.markGap`, une entrée sans sujet) ; plus de 1000 attendent
(`RealtimeBus.replayLimit`) ; le stream n'existe plus ou Valkey ne répond pas.
Supabase rejoue à un canal privé jusqu'à 25 messages gardés 72 heures, à la demande du
client ; ici la reconnexion rejoue seule, et le `gap` dit quand ce n'est pas possible.
Une famille qui ne vaut que vue en direct ne garde rien et ne coûte rien à Valkey.

**La présence.** Une route rend `Presence(sujet, key: ..., state: ..., tracks: ...)` par
`presence(context)` : son socket est la présence de `key` (le plus souvent le compte de
l'appelant, que la route choisit, jamais le client) sur ce sujet tant qu'il est ouvert.
Le `PresenceBoard` du bus (`shared/realtime/presence_board.dart`) la garde dans un hash
de Valkey par sujet, `<prefix>scribe:realtime:<base>:presence:<sujet>`, un champ par
socket sous sa référence, 16 octets au hasard, avec la clé, l'état et l'échéance, 45
secondes plus loin, `{"key":...,"state":...,"until":...}`, qu'écrit et relit
`engine-kit` comme les changements (`.claude/scribe/core/kit.md`, « Les présences du temps
réel ») ; l'instance la tient à nouveau toutes les 15 secondes, trente-deux sujets à la
fois, une seule tournée à la fois : une instance dont les sockets sont sur des milliers
de sujets peut mettre plus de 15 secondes à les tenir, et un minuteur qui lancerait une
tournée à chaque tic les ferait tourner côte à côte. Le hash expire une minute après la
dernière fois. Une arrivée, un changement d'état et un départ
partent sur le canal `@<sujet>`, que le `@` sépare des sujets ordinaires. Le socket
s'abonne d'abord à ces changements, puis s'inscrit et envoie la liste,
`{"type":"presence","topic":"room:7","state":{"ana":[{"ref":"...","state":{...}}]}}`,
puis chaque changement, `{"type":"presence","topic":...,"joins":{...},"leaves":{...}}`,
en sautant ceux que la liste contient déjà. Il part à sa fermeture. Une instance arrêtée
sans un mot laisse des champs qui dépassent leur échéance : chaque instance dont un
socket est sur le sujet les cherche toutes les 15 secondes, les retire par `HDEL`, et
seule celle dont le retrait a pris annonce le départ, si bien qu'un fantôme dure une
minute au plus et part une fois. L'état tient 1 Kio au plus (`Presence.maxStateBytes`) ;
avec `tracks: true`, le client le remplace par `{"type":"track","state":...}`, que
`receive` ne voit pas, un état plus grand étant répondu par une trame `error` ; sans,
ce message va à `receive` comme un autre, et l'état reste celui de la route, puisque
chaque socket du sujet le voit. Un changement reçu de Valkey qui n'a pas la forme d'un
changement de présence est écarté et journalisé. Une présence que Valkey ne prend pas
ferme le socket en 4503. Supabase garde la sienne dans la mémoire de ses nœuds Elixir
(`presence.ex`) ; ici, Valkey, déjà là pour les événements, la porte entre instances.

**L'ouverture d'une route.** Une route `Subscription` attend `RealtimeBus.ready`,
l'abonnement en place, avant d'ouvrir le WebSocket, si bien qu'un événement publié juste
après la connexion n'est pas perdu ; un abonnement qui échoue d'emblée répond 503
(`Refusal.unavailable`). Elle attend aussi `RealtimeBus.prepare(topics)`, ce que chaque
famille de ses sujets a inscrit par `RealtimeBus.prepareWith` : le temps réel d'une table y
fait suivre la table, pour que sa capture copie chaque changement avant que le client
relise l'état (`backend/capabilities/storage/database.md`, « Quand la table est
suivie »), et une préparation qui échoue répond 503 aussi. Une famille peut aussi inscrire
une vue (`RealtimeBus.viewWith`), par laquelle chaque socket montre un événement à son
appelant : la session la passe à chaque événement de la famille, dans l'ordre, et envoie ce
qu'elle rend, ou rien ; le temps réel d'une table lue par appelant y relit la ligne sous
ses droits (`backend/capabilities/storage/database.md`, « Qui reçoit quoi »).
`follows(nom)` dit si un flux de l'instance suit encore un sujet de la famille, et
`endFollowersOf(nom)` termine les flux de cette seule famille, qui ferment leurs sockets en
4503 comme après une coupure.

**Une coupure de Valkey.** L'abonnement qui casse se rouvre, après 100 ms puis en doublant
jusqu'à 5 s, et un `PING` toutes les trente secondes vérifie qu'il répond. `ready` attend la
première tentative, puis répond aussitôt du résultat de la plus récente, si bien qu'un
démarrage pendant une coupure ne laisse les `Subscription` en 503 que le temps de la
coupure ; un abonné fermé n'est pas prêt. Ce qui est publié pendant une coupure n'atteint
pas cette instance : à la reconnexion, le bus termine donc tous ses flux (`onResubscribed`
de `ValkeySubscriber`, `onGap` du `TransportListener`), si bien que chaque socket ouvert se
ferme en 4503 et que son client, en se reconnectant, relit l'état comme à toute connexion.
Un socket resté ouvert garderait sinon un trou invisible. Un abonné en retard, une instance
qui laisse plus de 16 Mio de messages sans les prendre, rompt son abonnement et le rouvre
de la même façon (`backend/clients/valkey.md`, « L'abonné »), puisque le client en Rust
lit tout ce que Valkey envoie et que la limite `client-output-buffer-limit pubsub` de Valkey
ne le coupe donc jamais. La fermeture vient à la reconnexion plutôt qu'à la coupure, pour
qu'un client qui revient trouve l'abonnement en place au lieu d'un 503. Une rafale peut
mettre toutes les instances en retard à la fois, donc un client se reconnecte après un
délai tiré au hasard (quelques centaines de millisecondes à quelques secondes), pas tous
au même instant. Une publication que Valkey ne prend pas lève `Refusal.unavailable`, qu'une
route traduit en 503.

`RealtimeBus.over(client)` construit un bus sur un autre client et `RealtimeBus.memory()` un
bus en mémoire ; un test le pose dans `RealtimeBus.current`.

Le bus passe par le client de `lib/src/clients/valkey/` : le `ValkeyClient` du serveur
pour `PUBLISH`, un `ValkeySubscriber` pour le motif (`backend/clients/valkey.md`). Une
adresse invalide lève une `ConfigurationError` qui nomme la variable, comme les adresses de
Postgres, du stockage et du courriel, toutes lues en Rust et refusées par le même
`Refusal`. L'abonné écrit un abonnement rompu et un abonné qui
échoue sur un message dans le journal (`Logger('valkey')`), dont le masquage retire un mot
de passe que l'erreur citerait. Une écriture sur un socket que Valkey a déjà fermé
(redémarrage, bascule, `CLIENT KILL`) ferme la connexion du client en Rust et fait échouer
chaque commande en attente en `ValkeyUnavailable`, sans rien laisser remonter jusqu'au
processus, y compris hors de toute requête, dans la boucle d'abonnement du temps réel ;
`test/src/clients/valkey/valkey_test.dart` tue trente fois la connexion pendant qu'elle
écrit.

`test/src/capabilities/realtime/realtime_test.dart` couvre les sujets, les familles, le bus
en mémoire, les routes à travers un vrai serveur et de vrais clients WebSocket et, contre un
vrai Valkey lu dans `VALKEY_TEST_URL`, le passage d'une instance à l'autre, l'isolement de
deux bases et de deux préfixes, la charge qui n'est pas du JSON et la reconnexion après un
`CLIENT KILL TYPE pubsub`. `test/src/capabilities/shared/realtime/presence_board_test.dart`
couvre la présence.
