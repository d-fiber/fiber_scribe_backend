# Le client Valkey

`lib/src/clients/valkey/` porte le client Valkey du serveur : l'adresse
`ValkeyUrl`, le client, l'abonné Pub/Sub, leurs exceptions, et `Valkey`, qui ouvre le
client une fois par isolate. Le client lui-même tourne en Rust, dans
`scribe/core/services/src/clients/valkey/` (`../../../core/services.md`), que scribe joint par
`package:engine/services.dart` : le protocole RESP2, les connexions et leur pool, TLS,
Sentinel, le cluster et l'abonnement s'y écrivent une fois, pour tout langage qu'une liaison sert, et
chaque commande attend en Rust pendant que l'isolate sert d'autres requêtes, sa réponse
revenant par la boîte aux lettres de l'isolate. Un seul pilote, puisque
le protocole est le même sur un conteneur, sur Memorystore et sur ElastiCache : seule
`VALKEY_URL` change d'une cible à l'autre. Le limiteur de débit et le cache se construisent
sur lui (`backend/http/rate_limit.md`, `backend/capabilities/storage/cache.md`), le broker Valkey des files l'emploie pour ses flux
(`backend/capabilities/primitives/queue.md`), le temps réel publie par lui et s'abonne par lui (`backend/capabilities/realtime.md`), et le registre des livraisons de webhook y pose ses marques (`backend/http/endpoints/webhook.md`).

Le client reste à l'intérieur de scribe : ni `scribe.dart` ni aucune autre bibliothèque
publique n'exporte `Valkey`, `ValkeyClient` ou ses exceptions, et un projet n'atteint Valkey
qu'à travers ses capacités. `capabilities.dart` publie seulement `ValkeyQueueUrl`, l'adresse
d'un broker de files sur Valkey.

## Le rangement

```
clients/valkey/
  valkey.dart                  Valkey : open, client, subscribe, close
  valkey_exception.dart        ValkeyException, ValkeyUnavailable, ValkeyCommandFailure,
                               reprises telles quelles de package:engine
  connection/
    valkey_url.dart            ValkeyUrl, un extension type sur l'adresse d'engine dont
                               parse lève la ConfigurationError de scribe ; ValkeyTopology,
                               ValkeyNode
    valkey_client.dart         ValkeyClient, celui d'engine
  pubsub/
    valkey_subscriber.dart     ValkeySubscriber, l'abonné d'engine et son journal
```

Le protocole, la connexion, le pool, Sentinel, le cluster et ses slots vivent dans
`scribe/core/services/src/clients/valkey/`, rangé comme ce dossier : `protocol/`,
`connection.rs` et `connection/`, `cluster.rs` et `cluster/`, `pubsub/subscriber.rs`,
`url.rs` et `url/` ; TLS est partagé avec Postgres dans `clients/tls.rs`.
`valkeyKeySlot` et `valkeyCommandSlot` de `package:engine/services.dart` donnent les slots
aux tests du cluster.

`ValkeyUrl` se lit en Rust (`engine-services`), et son refus est le `Refusal` du kit que
partagent toutes les adresses ; les adresses de Postgres, du stockage, du courriel, des SMS
et des files sont lues par le kit (`scribe/core/kit.md`, « Les adresses des services »), une
file sur Valkey par le lecteur de Valkey sous la variable `QUEUE_URL`. Côté Dart, une seule
famille de types, celle du binding (`readDatabaseAddress`, `MailAddress`, `BucketAddress`,
`QueueAddress`, `ValkeyUrl`…) ; les noms de scribe (`MailUrl`, `BucketUrl`, `QueueUrl` et
leurs cas, `ValkeyUrl`) en sont des extension types qui n'ajoutent que la `ConfigurationError`
et ce qui est propre à scribe (`bucketOf`, `credentials`). `DatabaseUrl` reste une classe,
qui garde le nom de l'application et la PEM, mais reçoit de Rust les réglages de session
(`onOpen`, `localSettings`) et vérifie `DATABASE_CA_CERT` par `isPostgresAuthority`, la
lecture même du pool. La `ConfigurationError` nomme la variable, avec la même phrase, sans jamais
citer l'adresse. Le dossier n'importe aucun des sujets construits sur lui.

## Le nom

Le service s'appelle Valkey partout dans scribe : les classes (`Valkey`, `ValkeyClient`,
`ValkeyUrl`, `ValkeySubscriber`, `ValkeyQueueUrl`, `ValkeyCacheStore`, `ValkeyRateLimiter`),
les fichiers, les variables (`VALKEY_URL`, et `VALKEY_TEST_URL` pour les tests) et les
schémas d'adresse, `valkey://` et `valkeys://`. `ValkeyUrl` et `QueueUrl` lisent aussi
`redis://` et `rediss://` comme leurs équivalents, parce qu'ElastiCache et Memorystore
affichent leurs adresses avec le schéma du protocole, et qu'une adresse recopiée de leur
console doit marcher telle quelle. Seuls les scripts Lua gardent l'ancien nom, parce que
c'est celui de l'interface que Valkey leur donne : ils appellent `redis.call`
(`capabilities/storage/cache/drivers/valkey_cache_store.dart`, et sous
`scribe/core/services/src/` `capabilities/primitives/queue/delayed/scripts.rs`,
`http/rate_limit/scripts.rs` et `capabilities/shared/realtime/events.rs`).

## L'ouverture

Tout projet scribe a Valkey : le serveur généré l'ouvre lui-même, avec la clé fixe
`VALKEY_URL`, avant toute autre capacité (`lib/src/server/scribe_server.dart`) :

```dart
await Valkey.open(environment.get<String>('VALKEY_URL'), ...);
RateLimiter.open();
CacheCapability.open(prefix: Valkey.client.url.prefix);
await DatabaseCapability.open(environment.get<String>('DATABASE_URL'), ...);
```

`Valkey.open` n'ouvre que le client : le limiteur et le cache se construisent ensuite sur
`Valkey.client`, pour que le client ne sache rien de ce qu'on bâtit sur lui. Il vérifie que
le nouveau client répond à un `PING` avant d'accepter quoi que ce soit, puis ferme le client
d'un `open` précédent. Une adresse inutilisable lève une `ConfigurationError` qui nomme
`VALKEY_URL` ; un Valkey qui ne répond pas lève une `StateError`, « Valkey did not answer at
start-up: … », qui arrête le démarrage avant que rien n'écoute, et laisse le client
précédent tel qu'il était. Avant `Valkey.open`, `Valkey.client` lève une `StateError`,
« Valkey is not open: call Valkey.open in init. ».

Un serveur de production sert sur plusieurs isolates, et chacun ouvre son propre client.
`Valkey.open(sharedBy:)` et `ValkeyUrl.parse(sharedBy:)` divisent le `pool` de l'adresse
entre eux, arrondi au-dessus et d'au moins une connexion chacun, comme Postgres divise le
sien : le processus tient environ `pool` connexions quel que soit son nombre d'isolates,
et au plus une par isolate quand ils sont plus nombreux que `pool`. Une connexion suffit à
un isolate, puisqu'elle pipeline toutes ses commandes ; une commande lente n'y retarde que
les commandes de cet isolate. La valeur par défaut, 1, garde le `pool` entier, celle d'un
test ou d'un processus d'un seul isolate. Les clients dédiés aux lectures bloquantes
(`ValkeyUrl.dedicated`) et ceux des brokers de files, ouverts sur leur propre adresse, ne
sont pas divisés.

`Valkey.close` ferme le client, et ne fait rien quand aucun n'est ouvert ; `closeServices`
(`server/shutdown.dart`) l'appelle après les tâches périodiques, les files, le
courriel, les SMS, le stockage, `auth` et la base, qui peuvent tous s'en servir jusqu'à leur
propre fermeture. Après la fermeture, chaque commande d'un sujet qui garde l'ancien client
lève la `StateError` « The Valkey client is closed. ».

L'abonné journalise sous la portée `valkey` ; le client, lui, ne journalise rien et rend
chaque échec à la commande qui l'a subi.

## Le client

Il est écrit en Rust plutôt que pris sur pub.dev ou sur crates.io. Le paquet `redis` de
pub.dev (4.1) n'a qu'une connexion, ni pool ni délai d'attente, une API en `dynamic`, et
rend les erreurs du serveur comme des valeurs au lieu de les lever ; le crate `redis` suit
les redirections et les Sentinels vers n'importe quel hôte et renvoie une commande après
une coupure (`../../../core/services.md`, « Le client Valkey »). Les comportements qui
suivent sont ceux du client d'`engine-services`, que scribe joint.

**RESP2**, le protocole de Valkey. `resp.rs` encode une commande en tableau de chaînes
préfixées par leur longueur, donc aucune valeur ne peut être lue comme un morceau de
commande : une clé qui contient `\r\n*1\r\n` reste un seul argument. Un argument est une
`String`, envoyée en UTF-8, un `int`, envoyé en chiffres décimaux, ou des octets ; tout
autre type lève une `ArgumentError` côté Dart, avant l'envoi. `protocol/reader.rs` lit les
réponses par morceaux de socket, sans jamais consommer une moitié de réponse : les
tableaux ouverts et leurs éléments déjà lus restent d'un appel à l'autre, et la recherche
du CRLF d'une ligne repart après les octets déjà parcourus, si bien qu'une grosse réponse
arrivée en mille morceaux, ou une ligne livrée octet par octet, coûte un travail linéaire.
Une fois une réponse lue sans laisser d'octet derrière elle, un tampon qui a dépassé
64 Kio repart à 4 Kio : sans cela, une seule valeur de 100 Mo laisserait 128 Mio à la
connexion pour toute sa vie. Le rétrécir dès que le tampon se vide, sans seuil, est
écarté : chaque grosse réponse paierait de nouveau tous ses doublements.

Une réponse devient une `String`, un `int`, une `List` ou `null`, une erreur de Valkey
une `ValkeyCommandFailure` levée à la commande qui l'a causée, et une erreur à l'intérieur
d'un tableau une `ValkeyCommandFailure` rendue comme élément. Une chaîne qui n'est pas de
l'UTF-8 reste une valeur bien formée, écrite par un autre client ou par un bogue : ses
octets fautifs se lisent comme U+FFFD et la lecture continue. La lever fermerait la
connexion et ferait échouer la même commande à chaque lecture, si bien qu'une seule entrée
de ce genre dans le flux d'une file arrêterait la file pour de bon ; lue avec
remplacement, son corps ne se décode plus en travail, et le consommateur l'enterre comme
illisible, comme le fait `PubSubBroker` pour un message Pub/Sub. Échouer la seule commande
est écarté pour la même raison : `XREADGROUP` puis `XCLAIM` échoueraient à chaque tour.
Tout ce que scribe écrit est de l'UTF-8, donc seule une valeur écrite hors de scribe peut
perdre des octets ainsi.

**Le pipelining.** Une commande part dès qu'elle est envoyée, sans attendre les réponses
des précédentes, et les réponses reviennent dans l'ordre. La tâche qui écrit sur la socket
prend d'un coup toutes les commandes rangées depuis sa dernière écriture, si bien qu'une
rafale part en un seul appel système, et la socket est ouverte sans l'algorithme de
Nagle. `pipeline` envoie une liste de commandes sur une même connexion en un aller-retour ;
une commande qui échoue fait échouer le résultat avec le premier échec de la liste, les
autres ont quand même tourné.

**Un petit pool** (`pool` connexions, 4 par défaut), où les commandes passent à tour de
rôle. Une connexion s'ouvre à sa première commande, et une connexion tombée est remplacée
par la commande suivante qui tombe dessus : un redémarrage de Valkey coûte les commandes en
vol, et rien après. Les commandes qui tombent sur une connexion en train de s'ouvrir
partagent son ouverture. Une commande dont la connexion se ferme avant sa réponse échoue
en `ValkeyUnavailable`, sans être renvoyée : rien ne dit si Valkey l'a exécutée avant de
fermer, et un second `INCR` ou `XADD` compterait deux fois. Le nombre de tentatives est
borné : au-delà d'une par connexion du pool, le client lève une `StateError`, « No Valkey
connection stayed open. ». Chaque connexion envoie une sonde TCP après une minute de silence
(`clients/keepalive.rs`), pour qu'un équilibreur ne la lâche pas sans rien dire.

**Un délai par commande** (`timeout_ms`, deux secondes). Une réponse qui tarde laisse la
connexion dans un état inconnu, donc elle est fermée, ses commandes en attente échouent en
`ValkeyUnavailable`, et une nouvelle s'ouvre à la commande suivante.

**Les octets de Valkey sont ceux d'un pair qu'on ne contrôle pas**, un Valkey derrière un
mandataire cassé, ou n'importe quoi qui répond à son adresse. Le lecteur lit chaque
longueur et chaque entier directement dans les octets, sous la seule forme décimale
stricte qui tient en 64 bits, dix-neuf chiffres au plus : un `+`, une espace, un `0x`, une
longueur vide, un nombre de plus de dix-neuf chiffres, même fait de zéros, une longueur
négative autre que `-1`, un `\r` sans son `\n`, un type inconnu ou une valeur qui ne finit
pas par CRLF ferment la connexion en `ValkeyUnavailable`. Sans la borne des chiffres, une
longueur faite de zéros ne déborderait jamais : elle grandirait jusqu'aux 512 Mio d'une
réponse, relue depuis son début à chaque morceau de socket. Chaque réponse est bornée :
512 Mio en tout (la plus grande valeur que Valkey accepte lui-même, `proto-max-bulk-len`),
refusés dès la longueur annoncée sans attendre les octets, 64 Kio par ligne simple ou par
erreur, et 32 niveaux de tableaux imbriqués, quand la réponse la plus profonde que lit
scribe, `XREADGROUP`, en a quatre. Une réponse illisible fait échouer d'un coup toutes les
commandes en attente de sa connexion, au lieu de les laisser attendre leur délai.

**Une écriture sur une socket que Valkey a déjà fermée** (un redémarrage, une bascule ou un
`CLIENT KILL`) ferme la connexion et fait échouer ses commandes en attente en
`ValkeyUnavailable`.

**Une connexion sans abonnement se ferme dès que Valkey envoie des octets qu'aucune
commande n'attend** : gardés, ils s'empileraient dans le lecteur sans aucun délai pour les
borner, ou répondraient à la commande suivante à la place de sa propre réponse.

**TLS** pour `valkeys://`, que demande ElastiCache, par `tokio-rustls` et les autorités du
système (`rustls-native-certs`) ou la seule de `VALKEY_CA_CERT`, **l'authentification**
(`AUTH`, avec utilisateur pour les listes d'accès) et **la base** (`SELECT` quand elle n'est
pas 0), à l'ouverture de chaque connexion. Des identifiants refusés lèvent une
`ValkeyCommandFailure`, un Valkey injoignable ou une poignée de main TLS ratée une
`ValkeyUnavailable`.

```dart
final value = await Valkey.client.command(['GET', 'key']);
final replies = await Valkey.client.pipeline([
  ['INCR', 'visits'],
  ['EXPIRE', 'visits', 60],
]);
```

## L'adresse

`ValkeyUrl.parse` lit, en Rust, `valkey://` et `valkeys://`, qui ouvre TLS, ainsi que `redis://` et
`rediss://` (« Le nom »). Le port vaut 6379 quand l'adresse n'en donne pas. Chacun de ces
quatre schémas prend aussi le suffixe `+sentinel` (« Sentinel ») ou `+cluster`
(« Cluster ») ; une adresse sans
suffixe ne nomme qu'un hôte, et plusieurs hôtes séparés par des virgules y lèvent une
`ConfigurationError`. `ValkeyUrl.topology` dit lequel des cas l'adresse décrit
(`ValkeyTopology.server`, `sentinel` ou `cluster`), et `ValkeyUrl.nodes` liste ses hôtes dans
l'ordre de l'adresse.

| Paramètre de `VALKEY_URL` | Défaut | Effet |
| --- | --- | --- |
| `pool` | `4` | connexions tenues par le processus, de 1 à 64, divisées entre ses isolates |
| `timeout_ms` | `2000` | attente maximale d'une réponse, de 50 à 60000 |
| `connect_timeout_ms` | `5000` | durée maximale d'ouverture d'une connexion, de 100 à 60000 |
| chemin `/n` | `0` | numéro de la base, de 0 à 15 ; un cluster n'a que la base 0 et refuse tout autre |
| `master` | aucun | le nom du maître que surveillent les Sentinels, exigé par `+sentinel` |
| `sentinel_user`, `sentinel_password` | aucun | les identifiants que demandent les Sentinels, quand ils en demandent |
| `prefix` | vide | ce par quoi commencent les clés du cache, des verrous, des files, des limites de débit, des clés d'idempotence et des livraisons de webhook, et les canaux du temps réel, seize minuscules, chiffres ou tirets au plus |

Le client ne lit pas `prefix` lui-même : il le porte (`ValkeyUrl.prefix`, gardé par
`dedicated`, `at` et le reste des adresses dérivées) pour les capacités construites sur
lui. Le serveur le passe à `CacheCapability.open(prefix:)`, et `QueueUrl` le reprend pour
les files quand `QUEUE_URL` est une adresse Valkey. `ValkeyRateLimiter` et le transport
Valkey du temps réel le lisent sur l'adresse de leur client : un seau s'écrit
Valkey du temps réel le lisent sur l'adresse de leur client : un seau s'écrit
`<prefix>rl:<clé>:<seau>`, un canal `<prefix>scribe:realtime:<base>:<sujet>`. Le registre
des clés d'idempotence et celui des livraisons de webhook le lisent sur `Valkey.client` :
`<prefix>scribe:idempotency:<sha256>` et `<prefix>scribe:webhook:<secret>:<sha256>`,
si bien que deux environnements qui partagent une base ne rejouent pas la réponse l'un
de l'autre et ne prennent pas les livraisons l'un de l'autre. Le Pub/Sub de
Valkey ignore la base choisie par une connexion, et un cluster n'a que la base 0 : sans le
préfixe dans le canal, deux environnements qui partagent une base sous deux préfixes
recevraient les événements l'un de l'autre. La règle est celle du `prefix` de
`QUEUE_URL`, si bien qu'une même valeur convient aux deux. `ValkeyUrl.speaks` dit si un
schéma est l'un de ceux de Valkey, suffixes `+sentinel` et `+cluster` compris : `QueueUrl`
s'en sert pour passer à `ValkeyUrl.parse` toute adresse Valkey, dont la liste d'hôtes
n'est pas une URI.

Un schéma inconnu lève `ConfigurationError.unsupportedScheme`, qui nomme les schémas
acceptés et jamais celui de l'adresse ; une valeur hors bornes lève une
`ConfigurationError` qui nomme `VALKEY_URL` et le paramètre. Un port au-delà de 65535, ou
un hôte qui porte une espace ou un caractère hors ASCII, est refusé de même
(`../../../core/services.md`, « Ce qui diffère de la version en Dart »).

**Un mot de passe ne part en clair que dans le réseau du serveur.** Valkey le lit dans la
commande `AUTH`, qu'une adresse `valkey://` envoie sans chiffrement : qui se trouve sur le
chemin le lit, puis lit et écrit chaque clé. `ValkeyUrl.parse` refuse donc un mot de passe
sur `valkey://` ou `redis://` vers un autre hôte qu'une adresse de bouclage, privée
(`10/8`, `172.16/12`, `192.168/16`, `fc00::/7`) ou de lien local, ou qu'un nom d'un seul
segment comme `valkey` ou `cache`, celui d'un service Docker, que seul le résolveur du
conteneur ou du réseau compose répond. Un segment fait de chiffres, ou de `0x` suivi de
chiffres hexadécimaux, n'est pas un nom : le résolveur lit `134744072` et `0x08080808`
comme l'adresse publique `8.8.8.8`, si bien qu'il est refusé. Un nom qui porte un point peut se résoudre
n'importe où, et passe par `valkeys://`, même s'il pointe aujourd'hui sur une adresse
privée. La `ConfigurationError` nomme `VALKEY_URL` et demande `valkeys://`. Passent donc la
règle le nom d'un service Docker comme `valkey` à côté du serveur, une adresse de bouclage
comme `127.0.0.1` en développement, et toute adresse `valkeys://`, celle d'un service géré.
La règle vaut pour chaque hôte d'une adresse qui en liste plusieurs, et pour le mot de
passe des Sentinels comme pour celui du maître. Elle vaut encore à l'exécution pour un
serveur qu'un Sentinel nomme ou qu'un cluster annonce : `ValkeyUrl.exposesPassword` le vérifie avant chaque
ouverture de connexion, et une connexion qui enverrait le mot de passe en clair hors du
réseau échoue en `ValkeyUnavailable` sans s'ouvrir.

**Un serveur nommé à l'exécution reçoit `AUTH` seulement dans le réseau de l'adresse.** Un
nœud de cluster répond `MOVED`, `ASK` et `CLUSTER SLOTS` avec l'hôte qu'il veut, un
Sentinel nomme le maître qu'il veut, et TLS ne prouve que le nom de l'hôte joint : un seul
nœud menteur enverrait le client, avec son mot de passe, vers un hôte qui a un certificat
pour son propre domaine. `ValkeyUrl.trusts` n'accepte donc qu'un hôte que l'adresse liste,
un hôte du réseau du serveur selon la règle du mot de passe en clair (bouclage, privé, lien
local, nom d'un seul segment), un nom du domaine d'un nom listé (ce qui suit son premier
segment, s'il porte encore un point : `node-2.cache.example.com` pour
`node-1.cache.example.com`, la forme des nœuds d'ElastiCache derrière son point d'entrée
`clustercfg.`), ou une adresse du /24, ou du /64 en IPv6, d'une adresse listée. Une
redirection ailleurs fait échouer sa commande en `ValkeyUnavailable`, une plage de la carte
annoncée ailleurs reste sans propriétaire, et un Sentinel qui nomme un maître ailleurs est
passé pour le suivant. Ne suivre que les nœuds de la carte connue est écarté : la carte
elle-même vient d'un nœud, et la première lecture n'aurait rien pour la juger. Le domaine
s'arrête avant le domaine public : `cache.com` ne donne pas confiance à `attacker.com`,
mais un nom listé directement sous un domaine partagé entre clients d'un hébergeur
(`a.hebergeur.example` sous `hebergeur.example`) fait confiance aux voisins de ce domaine,
faute d'une liste des suffixes publics dans scribe.

**Memorystore signe ses certificats avec une autorité de Google** absente du système.
`Valkey.open(certificateAuthority:)` et `ValkeyUrl.parse(certificateAuthority:)` prennent
son PEM, qui devient la seule autorité de confiance ; il exige `valkeys://`, et un PEM
illisible ou posé sur `valkey://` lève une `ConfigurationError` qui nomme `VALKEY_CA_CERT`.
ElastiCache n'en a pas besoin, ses certificats viennent d'une autorité que le système
connaît. Le serveur généré lit `VALKEY_CA_CERT` quand elle est posée et non vide, et la
passe à `Valkey.open` avec `VALKEY_URL`. Aucun test ne l'exerce contre un Valkey en TLS,
faute d'en avoir un en développement.

`ValkeyUrl.dedicated(timeout)` donne la même adresse avec une seule connexion et un autre
délai, pour un client qui attend sur une commande bloquante : la lecture d'une file tient
sa connexion jusqu'à ce qu'un message arrive, et rien ne doit attendre derrière elle. Le
broker Valkey des files s'en sert pour ses lectures, avec un délai de l'attente demandée
plus cinq secondes (`backend/capabilities/primitives/queue.md`).

```dart
final url = ValkeyUrl.parse('valkey://:secret@127.0.0.1:56379/5?pool=2');
url.database; // 5
url.pool; // 2
ValkeyUrl.parse('valkey://:secret@cache.example.com'); // ConfigurationError
```

## Sentinel

Un Valkey hébergé par le projet qui doit survivre à la perte de son serveur tourne sous
Sentinel, qui promeut un réplica quand le maître tombe. L'adresse liste les Sentinels,
port 26379 par défaut, et nomme le maître qu'ils surveillent :

```
valkey+sentinel://:motdepasse@s1:26379,s2:26379,s3:26379/0?master=main&sentinel_password=garde
valkeys+sentinel://...
```

Les identifiants de l'adresse sont ceux du maître ; ceux des Sentinels passent par
`sentinel_user` et `sentinel_password`, parce qu'un Sentinel a son propre `requirepass`,
souvent différent. TLS, demandé par `valkeys+sentinel://` ou `rediss+sentinel://`, vaut
pour les Sentinels et pour le maître, avec la même autorité (`VALKEY_CA_CERT`) ; le
certificat du maître se vérifie contre l'hôte que le Sentinel annonce, donc des Sentinels
qui annoncent des adresses IP demandent un certificat qui les porte, ou
`announce-hostnames yes`.

Chaque ouverture de connexion (`connection/open.rs`) demande le maître aux Sentinels,
dans l'ordre de l'adresse, par `SENTINEL get-master-addr-by-name` : un Sentinel injoignable,
qui refuse ses identifiants ou qui ne connaît pas le maître cède la place au suivant, et
quand aucun ne le nomme la connexion échoue en `ValkeyUnavailable` avec la raison du
dernier. Le serveur nommé doit ensuite répondre `master` à `ROLE`, sans quoi la connexion
échoue aussi : juste après une bascule, un Sentinel peut encore nommer l'ancien maître.
Le maître n'est pas mis en cache : la question coûte un aller-retour par connexion
ouverte, soit `pool` fois au démarrage et une fois par connexion remplacée, et une
connexion ouverte après une bascule trouve toujours le nouveau maître.

Une bascule atteint le client de deux façons. Sentinel ferme les connexions des clients
de l'ancien maître quand il le reconfigure, et le pool remplace une connexion fermée à la
commande suivante, en redemandant le maître. Une connexion qui atteint encore un serveur
devenu réplica reçoit `READONLY` à sa première écriture : `ValkeyClient` la ferme alors,
puis lève l'erreur comme toute autre, et la connexion suivante redemande le maître. La
même fermeture sert sans Sentinel, derrière l'adresse d'un service géré dont le nom
bascule vers le nouveau primaire pendant que les anciennes connexions restent sur
l'ancien. S'abonner aux annonces `+switch-master` des Sentinels est écarté : il faudrait
une connexion abonnée de plus par client, et les deux signaux précédents suffisent à
quitter l'ancien maître.

L'abonné ouvre sa connexion de la même façon, et la rouvre sur le nouveau maître après la
coupure que la bascule provoque.

```dart
await Valkey.open(
  'valkey+sentinel://:secret@10.0.0.11,10.0.0.12,10.0.0.13/0?master=main',
);
```

## Cluster

Un magasin trop gros pour un serveur tourne en cluster : chaque nœud possède une part des
16 384 slots, et une clé vit sur le nœud de son slot, le CRC16 XMODEM de la clé modulo
16 384 (`slot.rs`, vérifié contre les valeurs que donne Valkey : `123456789` donne 12739,
`foo` 12182, `bar` 5061). Une clé qui porte une étiquette, un `{` suivi plus loin d'un `}`
avec au moins un octet entre les deux, n'est hachée que sur cette étiquette :
`{user:42}:name` et `{user:42}:mail` partagent un slot, et c'est la seule façon de garder
ensemble les clés d'une commande à plusieurs clés ou d'un script.

```
valkey+cluster://:motdepasse@node1:6379,node2:6379
valkeys+cluster://user:motdepasse@clustercfg.exemple.cache.amazonaws.com:6379
```

L'adresse liste quelques nœuds, ou le point d'entrée de configuration d'un service géré,
et `ValkeyClient(url)` est alors le client d'un cluster (`cluster.rs`). Il lit la carte des slots par
`CLUSTER SLOTS` avant la première commande, en demandant aux nœuds connus puis à ceux de
l'adresse, et tient un pool de `pool` connexions par nœud. `CLUSTER SHARDS` est
écarté : Valkey 8 répond encore à `CLUSTER SLOTS`, dont la réponse se lit en un tableau
par plage, là où celle de `SHARDS` est faite de dictionnaires aplatis. Un hôte vide dans
la réponse vaut l'hôte du nœud interrogé ; un hôte `?`, comme un hôte que
`ValkeyUrl.trusts` refuse, laisse sa plage sans propriétaire.

Chaque commande part vers le nœud de son slot (`command_slot`), lu d'après son nom : le
premier argument pour la plupart, tous pour `DEL`, `MGET` ou `UNLINK`, les clés comptées
d'`EVAL`, `EVALSHA` et `FCALL`, les flux de `XREAD` et `XREADGROUP`. Une commande que la
table ne connaît pas suit son premier argument ; si c'est faux, le nœud la redirige. Une
commande sans clé (`PING`, `PUBLISH`, `CLIENT`) part vers un nœud quelconque.

Un nœud qui répond `MOVED` ne l'a pas exécutée : le client la renvoie au nœud nommé, note
le nouveau propriétaire du slot et relit la carte en arrière-plan. Un nœud qui répond `ASK`,
pendant la migration du slot, ne l'a pas exécutée non plus : le client la renvoie au nœud
nommé précédée d'`ASKING`, sur la même connexion, sans toucher à la carte. Au-delà de
cinq redirections (`ValkeyClient.maxRedirects`) pour une commande, l'erreur remonte. Un nœud qui ne
répond plus fait relire la carte, puisqu'il peut s'agir d'une bascule, et la commande
échoue en `ValkeyUnavailable` sans être renvoyée. Le pool d'un nœud qui ne possède plus
aucun slot se ferme quand deux lectures de suite le constatent : le fermer à la première
ferait échouer une commande redirigée vers un nœud que la carte ne liste pas encore.
`TRYAGAIN`, que renvoie
une commande à plusieurs clés pendant une migration, remonte tel quel.

`pipeline` répartit ses commandes par nœud : celles d'un même nœud partent ensemble sur une
connexion, dans l'ordre de la liste, si bien que deux commandes sur la même clé gardent
leur ordre, et les réponses reviennent dans l'ordre de la liste. Chaque commande
redirigée l'est seule. Une commande dont les clés tombent dans plusieurs slots est refusée
avant tout envoi, par une `ValkeyCommandFailure` qui porte le code `CROSSSLOT` que Valkey
lui-même répondrait : l'appelant traite l'erreur de la même façon qu'elle vienne du client
ou du serveur. Sont refusées de même les commandes qui n'agissent que sur le nœud qu'elles
atteignent, `SCAN`, `KEYS`, `RANDOMKEY`, `DBSIZE`, `FLUSHDB`, `FLUSHALL`, `SCRIPT`,
`FUNCTION`, `MULTI`, `EXEC`, `DISCARD`, `WATCH` et `UNWATCH` : un parcours ou un vidage n'y
verrait qu'une part des clés, sans erreur.

Le Pub/Sub reste le Pub/Sub classique. `PUBLISH` part vers un nœud quelconque et le bus du
cluster le diffuse à tous, et l'abonné (l'ouverture d'une connexion sur une adresse
`+cluster`) s'abonne par `PSUBSCRIBE` sur le premier nœud de l'adresse qui répond. Le
Pub/Sub partitionné (`SPUBLISH`, `SSUBSCRIBE`) est écarté : il n'a pas d'abonnement par
motif, et le transport du temps réel s'abonne à `<prefix>scribe:realtime:<base>:*`. Le prix est la
diffusion de chaque message à tous les nœuds, et l'abonné dépend des nœuds de l'adresse,
qu'un point d'entrée de configuration garde joignables.

## L'abonné

`Valkey.subscribe(motif, écouteur)` rend un `ValkeySubscriber` : une connexion à lui, hors
du pool puisqu'une connexion abonnée ne porte plus rien d'autre, qui écoute par
`PSUBSCRIBE` les canaux du motif. Le transport Valkey du temps réel construit le sien
directement, pour passer `onResubscribed`. L'abonnement tourne en Rust (`subscriber.rs`) :
sa connexion aiguille les tableaux `message` et `pmessage` vers l'écouteur, quoi qu'il
arrive autour, et les réponses aux commandes vers leurs commandes, et chaque message
revient par la boîte aux lettres de l'isolate, que l'abonné garde en vie tant qu'il
écoute.

L'abonné envoie un `PING` après 30 s sans message (`heartbeat`) pour remarquer une
connexion qu'un équipement réseau a lâchée sans rien dire, et se rouvre après chaque
coupure, après une attente qui double de 100 ms à 5 s à chaque échec qui suit ; chaque
coupure et chaque tentative ratée s'écrivent au journal sous la portée `valkey`. Le Pub/Sub de
Valkey ne garde rien : un message publié pendant la reconnexion est perdu, ce qui convient
au temps réel et à rien qui ait besoin d'une file. `onResubscribed` court après chaque
abonnement qui suit une coupure, pour qu'un écouteur qui tient un état construit sur les
messages apprenne qu'il a un trou. Un isolate qui laisse plus de 16 Mio de messages sans
les prendre, occupé ailleurs pendant que les événements arrivent, rompt l'abonnement de la
même façon, au lieu de les laisser grandir en mémoire sans borne
(`../../../core/services.md`, « Le client Valkey ») : Valkey ne peut plus couper lui-même un
abonné lent, puisque le client en Rust lit tout ce qu'il envoie. Un écouteur qui lève est
journalisé et n'arrête pas l'abonnement. Celui qui s'abonne ferme l'abonné ; fermer le
client ne le fait pas.

`ready` attend la première tentative, puis rend aussitôt l'issue de la dernière : un abonné
dont la première tentative a échoué redevient prêt dès qu'une suivante réussit, et un
abonné dont la connexion est tombée ne l'est plus jusqu'à ce qu'il se reconnecte. Il échoue
avec l'erreur de la tentative, `ValkeyUnavailable` pour un Valkey injoignable,
`ValkeyCommandFailure` pour des identifiants refusés, si bien qu'un appelant l'apprend dans
les délais de l'adresse au lieu d'attendre sans fin. Un `ready` qu'on n'attend pas n'est
jamais rapporté comme erreur non traitée. Fermer l'abonné fait échouer `ready` en
`ValkeyUnavailable`.

```dart
final subscriber = Valkey.subscribe('rt:*', (channel, payload) {
  print('$channel: $payload');
});
await subscriber.ready;
await Valkey.client.command(['PUBLISH', 'rt:orders', '{}']);
await subscriber.close();
```

## Les erreurs

Une erreur renvoyée par Valkey lève une `ValkeyCommandFailure`, une connexion perdue ou une
réponse en retard une `ValkeyUnavailable`, toutes deux des `ValkeyException`, une classe
scellée. Aucune ne cite les arguments de la commande, qui peuvent être des clés et des
valeurs qui appartiennent aux utilisateurs, et aucun refus d'adresse ne cite l'adresse,
qui porte un mot de passe.

## Ce qui reste ouvert

- **Un client qui parcourrait chaque nœud d'un cluster pour `SCAN` n'existe pas.** Aucune
  capacité n'en a besoin : le cache lit par un pipeline de `GET` d'une clé chacun et
  efface un espace en levant sa génération, sous des clés à étiquette de hachage
  (`backend/capabilities/storage/cache.md`), et les scripts des tâches différées et du limiteur, le
  pipeline `XACK`/`XDEL` du broker, l'idempotence et le registre des webhooks ne touchent
  qu'une clé ou des clés d'une même étiquette. Seul le ménage des anciennes clés du cache,
  laissé à l'exploitant, passe par `SCAN`, nœud par nœud.
- **Aucun test n'exerce un vrai cluster** : `cluster/valkey_cluster_test.dart` rejoue
  `MOVED`, `ASK` et la carte sur de faux nœuds, faute d'un cluster en développement.
- **Aucun test n'exerce Sentinel ni le maître en TLS**, faute d'un Valkey en TLS en
  développement : le chemin est celui de `valkeys://`, `tokio-rustls` vers l'hôte nommé.
- **Le client en Rust n'est pas mesuré** face à un Valkey : le débit d'un pool d'une
  connexion sous 64 appelants, boîte aux lettres comprise, reste à relever.

## Les tests

Le protocole, l'adresse et les slots se testent en Rust, sans aucun service
(`cargo test -p engine-services`, `../../../core/services.md`, « Les tests ») : chaque
réponse malformée ou démesurée, la lecture linéaire, le tampon qui rétrécit, l'encodage,
les 67 adresses de `tests/vectors/valkey_urls.txt`, les hôtes suivis, les Sentinels et le
cluster sur de faux serveurs.

`test/src/clients/valkey/` passe le client par la liaison, en deux
parties. Sur de faux serveurs (`fake_valkey.dart`, un serveur RESP2 sur une socket locale
qui répond ce que le test décide) : les Sentinels et les nœuds d'un cluster, leurs
identifiants, la bascule, `MOVED`, `ASK`, `CROSSSLOT`, l'hôte annoncé hors du réseau.
Contre un vrai Valkey (`VALKEY_TEST_URL`) : le pool qui survit à un `CLIENT KILL`, deux mille
commandes envoyées dans le même tour, l'abonné.

`valkey_prefix_test.dart` ouvre Valkey sous un préfixe tiré au hasard, fait écrire le cache,
les limites de débit et le temps réel, puis parcourt par `SCAN` les clés apparues dans la
base et écoute par `PSUBSCRIBE *` les canaux publiés : une clé ou un canal hors du préfixe le
fait tomber, comme la clé du portier des travaux uniques d'une file quand `QUEUE_URL` n'a
pas de `prefix`. Le client est aussi exercé par les tests de ses sujets, le cache, les files,
les limites de débit et le temps réel.
