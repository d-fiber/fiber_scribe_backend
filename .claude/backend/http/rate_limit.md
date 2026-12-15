# La limite de débit

`lib/src/http/rate_limit/` porte le quota d'appels de chaque route,
compté dans Valkey, avec une punition qui double à chaque récidive : la déclaration
d'une limite (`RateLimit`), la décision rendue (`RateDecision`, `Allowed`, `Limited`),
le nom des seaux (`RateBucket`), les trois ports que les routes, les files et `auth`
lisent (`RateLimiter.port`, `RateLimiter.peekPort`, `RateLimiter.refundPort`), les trois
pilotes qui les remplissent, et le quota des preuves ratées (`UnprovenQuota`). Une route nomme sa
limite dans son getter `rateLimit`, une file par `rateLimit` sur son builder
(`backend/capabilities/primitives/queue.md`), et `auth` compte ses connexions, ses inscriptions et ses codes par les
ports (`backend/capabilities/security/auth/limits.md`).

Le limiteur vit dans la famille `http/` et non dans `capabilities/`, puisque ce sont les
routes qui le comptent d'abord, et il n'est pas une capacité qu'un projet déclare : le
serveur l'ouvre toujours. Il passe par le client Valkey de scribe (`backend/clients/valkey.md`), donc il
n'a pas de pilote par cible et fonctionne à l'identique sur un VPS, Google Cloud et AWS.
Il n'a aucune variable d'environnement à lui.

`package:fiber_scribe_backend/http.dart` publie `RateLimit`, `RateDecision`, `Allowed`, `Limited`,
`RateBucket`, `RateLimiter`, `RateLimiterPort` et `RateRefundPort`, et
`package:fiber_scribe_backend/testing.dart` publie `MemoryRateLimiter` ; le reste n'est pas publié.

## Le rangement

```
http/rate_limit/
  rate_limit.dart             RateLimit : la limite et ses bornes
  rate_decision.dart          RateDecision, Allowed, Limited
  rate_bucket.dart            RateBucket : account, address
  rate_limiter.dart           RateLimiter : les ports ; RateLimiterPort, RateRefundPort
  unproven_quota.dart         UnprovenQuota : le quota des preuves ratées d'une adresse
  drivers/
    rate_limit_driver.dart    RateLimitDriver : hit, peek et refund
    valkey_rate_limiter.dart  ValkeyRateLimiter : le limiteur du serveur, sur Valkey
    block_cache.dart          BlockCache : les seaux que l'instance sait bloqués
    local_rate_limiter.dart   LocalRateLimiter : le compte dans la mémoire du processus,
                              par RateBuckets du kit de scribe/core
    memory_rate_limiter.dart  MemoryRateLimiter : le limiteur des tests, sans recharge
```

## La limite d'une route

La déclaration d'une limite sur une route et sa valeur par défaut, 300 appels par minute et
par appelant nommés d'après la classe, sont dans `backend/http/endpoints/global.md`,
« La limite de débit ».

Toutes les routes sont limitées par défaut, pour qu'une route à laquelle personne n'a
pensé ne soit pas ouverte à une rafale. Laisser une route sans limite tant qu'elle n'en
déclare pas est écarté pour cette raison : l'oubli est le cas courant, et il ne se voit
qu'une fois la route martelée. Le plafond de quinze minutes est bas parce qu'un appelant
anonyme compte sur son adresse, qu'un bureau ou une école partage. La limite par défaut
d'un endpoint se construit à son premier appel et se garde (un `Expando` par endpoint),
puisque `rateLimit` est lu à chaque appel et que le nom de la classe coûte plus à écrire
que le reste de la limite à vérifier.

### Deux classes du même nom

Deux fichiers de `routes/` peuvent déclarer chacun une classe `Live` : nommées par leur
seul nom, leurs limites partageraient un compte, et un appelant dépenserait sur l'une le
quota de l'autre. La deuxième classe d'un même nom compte donc
sous `Live#2`, la troisième sous `Live#3` (`Endpoint._keyOf`), et une classe dont le nom
n'est pas partagé garde son nom seul. Les classes se départagent par l'ordre où leur
limite est construite pour la première fois : le serveur généré construit tous ses
endpoints au démarrage, dans l'ordre de sa source, si bien que toutes les instances d'un
même build donnent la même clé à chaque classe. Une version qui ajoute une classe
homonyme plus haut dans la source peut décaler les clés des suivantes, dont les comptes
repartent alors de zéro.

Le chemin de la route ferait une meilleure clé, mais un endpoint ne connaît pas le chemin
où il est monté, et le serveur généré (`scribe_cli`) ne le lui donne pas ; la bibliothèque
d'une classe ne se lit pas à l'exécution dans un serveur compilé. Un serveur compilé avec
`--obfuscate` perdrait aussi les noms de classe, que ces clés supposent lisibles.

### Le compte d'un appel

`Endpoints` compte l'appel dans son admission (`http/endpoints/admission.dart`), après le
quota des preuves ratées et la preuve de l'appelant, avant la lecture du corps. Un
appelant est prouvé avant d'être compté pour que l'appel compte sur son compte plutôt que
sur son adresse : un compte prouvé compte sur `account:<id>` (`RateBucket.account`), tout
autre appelant sur le seau de son adresse (`RateBucket.address`). Un appel au-delà reçoit
un 429 (`Refusal.tooManyRequests`, `{"error":{"kind":"tooManyRequests",...}}`) avec un
en-tête `Retry-After` en secondes entières, arrondi vers le haut, que `Failure` écrit
d'après le `retryAfter` du refus. Une `Subscription` compte ses ouvertures de socket ; les messages d'un socket ouvert restent bornés par
`Subscription.maxPendingMessages`.

Un banc de charge sur un serveur scribe retire la limite de ses routes (`null`), sans quoi
il mesure des 429.

## La limite

| Champ de `RateLimit` | Défaut | Ce qu'il décide |
| --- | --- | --- |
| `key` | aucun | le nom de la limite, au milieu de la clé de chaque seau |
| `limit` | aucun | la rafale, et ce qui revient sur une fenêtre |
| `window` | aucun | le temps que met toute l'allocation à revenir |
| `penalty` | une minute | la durée du premier blocage |
| `maxPenalty` | un jour | le plafond du doublement |
| `strikeMemory` | 24 h | combien de temps un blocage compte contre le suivant |
| `failOpen` | `true` | si un appel passe quand Valkey ne répond pas |

Une limite se nomme plutôt que de prendre le chemin de la route, pour que `/orders/1` et
`/orders/2` partagent une limite au lieu d'en avoir une chacun. Une limite constante de
moins d'un appel ne compile pas (une assertion du constructeur). Une limite construite à
l'exécution, depuis un réglage, passe par `RateLimit.check`, puisque les assertions sont
éteintes dans un build de production : `check` lève une `ArgumentError` pour moins d'un
appel, une fenêtre ou une pénalité sous la milliseconde que compte Valkey, une pénalité
maximale sous la pénalité, ou une mémoire des récidives négative. Une fenêtre nulle
donnerait un intervalle nul, donc des appels sans limite, sans que rien ne le signale.
`Endpoints` appelle `check` sur la limite de chaque route à sa construction, au démarrage
du serveur, et `ValkeyRateLimiter` sur chaque limite qu'il compte, celle d'une file
comprise, si bien que la règle n'est écrite qu'une fois.

## Le seau d'une limite

`RateBucket.account(id)` nomme le seau d'un compte, `account:<id>`, et
`RateBucket.address(ip)` celui d'une adresse. Une adresse IPv4 est son propre seau,
`ip:203.0.113.7`. Une adresse IPv6 compte dans le seau de son préfixe /64,
`ip:2001:db8:aa:bb::/64` : un abonné reçoit un /64 entier et tirerait sinon un seau neuf
à chaque appel, ce qui rendrait toute limite par adresse sans effet. Une adresse IPv4
écrite en IPv6 (`::ffff:203.0.113.7`) compte comme l'adresse IPv4 qu'elle porte, la zone
d'une adresse de lien (`%eth0`) est retirée, et une adresse absente ou illisible tombe
dans `ip:unknown`, pour qu'une valeur mal formée ne puisse ni échapper à la limite ni
faire grossir une clé.

Le préfixe est un /64 et pas un /56, que d'autres bibliothèques prennent par défaut : un
opérateur mobile donne un /64 à chaque appareil, tiré d'un même bloc, et un /56 mettrait
jusqu'à 256 abonnés sans lien dans un seul seau. Un abonné qui dispose d'un /56 ou d'un
/48 peut donc encore se répartir sur plusieurs seaux ; une limite qu'il faut tenir contre
lui se compte sur son compte, pas sur son adresse.

Une adresse IPv4 écrite comme l'analyseur la réécrit, le cas de presque toutes les
requêtes, se lit sans `InternetAddress.tryParse` : 60 ns au lieu de 270 par appel
(relevé du 2026-10-09, binaire AOT). Toute autre écriture passe par l'analyseur, pour que
le seau d'une adresse ne dépende pas du chemin qu'elle a pris, et le test compare les
deux.

## Les ports et les pilotes

`RateLimiter.port` et `RateLimiter.peekPort` sont deux fonctions de la même signature,
`RateLimiterPort` : `port` compte un appel et rend `Allowed(remaining)` ou
`Limited(retryAfter)`, `peekPort` dit si le prochain appel passerait, sans compter.
`RateLimiter.refundPort` (`RateRefundPort`) rend un appel que `port` a laissé passer,
pour une limite qui ne borne que les échecs (« Compter hors d'une route »). Les routes,
les files, `auth` et `UnprovenQuota` les lisent à chaque appel plutôt que de garder le
limiteur, pour qu'un test compte en mémoire sans Valkey. Ce sont des fonctions plutôt
qu'une interface à trois méthodes, pour qu'un test pose l'une d'une seule fonction.

Trois pilotes implémentent `RateLimitDriver` (`hit`, `peek` et `refund`) :

- `ValkeyRateLimiter`, le limiteur du serveur, sur le Valkey que partagent toutes les
  instances ;
- `LocalRateLimiter`, le même algorithme dans la mémoire du processus ;
- `MemoryRateLimiter`, un compte des tests qui ne recharge jamais.

`RateLimiter.open()` et `RateLimiter.useMemory()` remplissent les trois ports depuis un seul
pilote, si bien que le port qui compte, celui qui regarde et celui qui rend lisent toujours
les mêmes comptes : un test qui compte en mémoire ne regarde jamais dans Valkey. Un test peut
encore poser un port à la main, et poser `null` l'oublie.

Le serveur généré appelle `RateLimiter.open()` dans `ScribeServer._open`, juste après
`Valkey.open` et avant le cache, la base et l'`init` du projet, si bien que rien ne peut
l'oublier. Avant `open`, les ports ne lèvent pas : ils comptent dans la
mémoire du processus (`LocalRateLimiter`), pour qu'un test ou un serveur monté à la main
garde ses limites sans Valkey. Comme sur Valkey, chaque limite y compte ses seaux à part
(`<clé de la limite>:<seau>`) : un appelant qui épuise le quota d'une route garde celui
des autres.

`RateLimiter.current` donne le `ValkeyRateLimiter` du dernier `open` au code qui veut le
limiteur lui-même, et lève une `BindingError.byServer` avant `open`, qui dit que le
serveur généré l'ouvre avant `init` et qu'un test appelle `RateLimiter.open`.

### Compter hors d'une route

Le code qui compte lui-même passe par les ports. La connexion de `auth` en est l'exemple
(`AuthLimits`, `capabilities/security/auth/limits/auth_limits.dart`) : elle compte l'adresse de
l'appelant, puis la tentative sur le seau de la personne visée, avant de vérifier le mot
de passe, et rend cette tentative quand elle réussit, si bien que seuls les échecs restent
comptés.

```dart
final target = RateLimit(
  key: 'auth:user:sign-in:target',
  limit: 10,
  window: const Duration(minutes: 15),
  penalty: const Duration(minutes: 15),
  maxPenalty: const Duration(hours: 1),
  failOpen: false,
);

if (await RateLimiter.port(target, digest) case Limited(:final retryAfter)) {
  // 429, Retry-After: retryAfter
}
// ... la tentative réussit :
await RateLimiter.refundPort(target, digest);
```

- **Compter avant de vérifier, puis rendre**, plutôt que regarder par `peekPort` puis
  compter l'échec : des requêtes envoyées à la fois liraient toutes la même allocation
  avant que la première ne compte, et une limite de dix échecs laisserait vérifier autant
  de mots de passe que de requêtes simultanées. Le script Lua de `refund` retire un
  intervalle d'émission à l'heure d'arrivée théorique du seau, et efface ce champ une fois
  passé, ce qui laisse le seau comme si l'appel n'était pas venu ; il ne touche jamais à un
  blocage. Quand Valkey ne répond pas, une limite fermée garde l'appel compté : perdre un
  remboursement coûte un appel à l'appelant, perdre un compte en donnerait un à
  l'attaquant.
- **`peek` refuse un seau bloqué, et aussi un seau dont l'allocation est épuisée**,
  puisque le prochain `hit` serait refusé. Le script Lua de `peek` lit l'état qu'écrit
  celui de `hit`, sans rien écrire. Il dit ce qu'un appel rencontrerait, sans rien
  garantir à des appels simultanés.
- **Le seau est ce que l'appelant donne** : un compte, une adresse, un condensat. Le
  limiteur ne cherche jamais qui appelle. Un seau de plus de 200 caractères
  (`ValkeyRateLimiter.maxBucketLength`) lève une `ArgumentError`, pour qu'aucun appelant
  ne fasse grossir les clés à volonté.

Une file qui déclare `rateLimit(jobs, per: ...)` compte sous la clé `queue:<nom>`, sur le
seau que rend son `by`, `all` sans lui ; un travail au-delà attend que la limite revienne
au lieu d'échouer (`backend/capabilities/primitives/queue.md`).

## Le mécanisme

Chaque compte est un seul script Lua, que Valkey joue d'un bloc : deux appels simultanés ne
peuvent pas lire tous les deux un compte sous la limite et passer ensemble. Les trois
scripts (`hit`, `peek`, `refund`), la clé d'un seau et la lecture de leur réponse sont
écrits une fois en Rust par `engine-services` (`ValkeyRateLimits`,
`.claude/scribe/core/services.md`, « Les limites de débit »), les mêmes pour chaque
instance de la flotte. Le limiteur de scribe garde ce qui est à lui : les blocages qu'il retient, la
pause après une panne, le compte dans sa mémoire pendant ce temps et son journal.

- **L'algorithme est le GCRA** (Generic Cell Rate Algorithm). Un seul nombre par seau,
  l'heure d'arrivée théorique, avancée de `window / limit` à chaque appel accepté ; un
  appel passe tant que cette heure reste à moins d'une fenêtre. L'allocation revient en
  continu, au lieu de revenir d'un coup à la seconde où tous les refusés reviendraient
  ensemble. Une fenêtre glissante est écartée, parce qu'elle garde un membre par appel et
  grossit précisément sous l'attaque qu'elle doit arrêter.
- **L'horloge est celle de Valkey**, lue par `TIME` à la microseconde, pour que deux
  instances dont les horloges divergent s'accordent sur la fenêtre.
- **Une seule clé par seau**, `<prefix>rl:<clé>:<seau>`, après le `prefix` de
  `VALKEY_URL` que `ValkeyRateLimiter` lit sur l'adresse de son client, pour que deux
  projets ou deux environnements qui partagent une base ne comptent pas les appels l'un
  de l'autre ; un hash de quatre champs en
  millisecondes sur l'horloge de Valkey : `t` l'heure d'arrivée, `b` la fin du blocage,
  `s` les récidives et `e` l'heure où elles sont oubliées. La clé expire avec le plus
  long des délais : une fenêtre pour l'heure d'arrivée, la punition pour le blocage,
  `strikeMemory` pour les récidives, qui vivent plus longtemps que le blocage, sinon
  l'escalade serait effacée par le blocage qu'elle vient de causer. Un script qui ne
  touche qu'une clé tourne aussi sur un Valkey en cluster, où toutes les clés d'un script
  doivent tomber dans le même slot : ElastiCache Serverless n'existe qu'en mode cluster,
  et Memorystore for Valkey le propose.
- **Les heures s'écrivent avec `%.17g`**, jamais `tostring`. Le Lua de Valkey garde
  quatorze chiffres avec `tostring`, soit le dixième de milliseconde sur une heure
  actuelle (vérifié sur Valkey 8.1.10 : `tostring(1759400000000.0333)` rend
  `1759400000000`). Chaque appel perdrait alors jusqu'à un vingtième de milliseconde de
  dette, et un seau appelé mille fois par seconde passerait plus souvent que sa limite.
- **Un refus bloque le seau** pour `penalty × 2^(récidives − 1)`, plafonné à
  `maxPenalty`, et efface l'heure d'arrivée : à la fin du blocage, la rafale entière est
  rendue.
- **Un appel fait pendant un blocage n'est pas compté** : insister ne repousse pas sa
  propre libération.
- **L'intervalle tombe rarement sur une milliseconde entière**, donc les comparaisons
  tolèrent une microseconde d'arrondi ; sans elle, le dernier appel d'une rafale faite
  dans la même milliseconde serait parfois refusé.
- **Un seau bloqué est refusé par l'instance elle-même** (`BlockCache`), sans
  aller-retour, jusqu'à la fin de son blocage. Un appel fait pendant un blocage n'est pas
  compté, donc la réponse de Valkey est connue d'avance, et quelqu'un qui martèle un seau
  bloqué ne coûte rien à Valkey. La fin est lue sur une horloge monotone partie quand
  Valkey a répondu : elle tombe quelques millisecondes après celle de Valkey, jamais
  avant. `BlockCache` garde au plus dix mille seaux et oublie le plus ancien, pour qu'un
  flot d'appelants distincts ne le fasse pas grossir.
- **Le script part par son empreinte** (`EVALSHA`), et en entier seulement quand Valkey
  ne le connaît pas (`NOSCRIPT`, après un redémarrage ou un `SCRIPT FLUSH`) : un appel
  coûte quelques dizaines d'octets.

## Quand Valkey ne répond pas

Tout échec d'un appel à Valkey met Valkey en pause pour une seconde
(`ValkeyRateLimiter.outagePause`) : qu'il soit injoignable, trop lent, qu'il réponde par
une erreur, qu'il rende autre chose que les trois entiers du script, ou que le client
lève une `StateError` parce qu'il est fermé ou qu'aucune connexion de son pool ne reste
ouverte. Le limiteur attrape tout, pour qu'un appel reçoive toujours une réponse et que la
sonde qui suit une panne se termine toujours : une sonde restée ouverte empêcherait tout
appel suivant de redemander Valkey. Pendant la pause, aucun appel ne l'attend. La pause
finie, un seul appel le sonde pendant que les autres continuent sans lui ; s'il échoue, de
quelque façon que ce soit, la pause repart, et la sonde suivante reste possible. Seule la
sonde lève la marque de sonde en cours : un appel parti avant la panne, qui échoue pendant
que la sonde attend encore, relance la pause sans lever la marque, sans quoi une seconde
sonde partirait à côté de la première. Sans la pause, chaque requête attendrait le délai de connexion du client, cinq secondes par défaut
(`connect_timeout_ms`, `backend/clients/valkey.md`), pendant toute la panne. Le début de la panne est
journalisé une fois en `WARNING` sous la portée `rate_limit`, avec la raison et sans le
seau, et son retour une fois en `INFO`, au lieu d'une ligne par appel.

Pendant la panne, la réponse suit `failOpen` :

- `true`, le défaut : l'appel est compté par `LocalRateLimiter`, en mémoire, avec le même
  algorithme, la même punition et le même doublement, sur une horloge monotone. Le calcul
  et les seaux sont ceux de `RateBuckets`, dans le kit de `scribe/core`
  (`.claude/scribe/core/kit.md`, « La limite de débit en mémoire ») ; `LocalRateLimiter` ne fait que lire son
  `Stopwatch` et traduire une `RateLimit` et les verdicts. Chaque
  instance compte de son côté, donc la limite qu'un appelant rencontre est multipliée par
  le nombre d'instances, ce qui reste une limite là où laisser tout passer n'en serait
  aucune. Le compteur garde au plus dix mille seaux, en oubliant le moins récemment
  servi, et se vide quand Valkey répond de nouveau. Une panne de Valkey ne coupe donc pas
  le service, et ne lève pas non plus toutes les limites ;
- `false` : l'appel est refusé pour `penalty`. C'est ce que passent les limites qui
  protègent contre la devinette, comme celles de `auth` et le quota des preuves ratées
  (plus bas) : sans mesure partagée, rien ne passe.

Le défaut ouvert tient pour la limite générale des routes et des files, parce qu'elle
protège le serveur d'une rafale et non un secret : la multiplier par le nombre
d'instances pendant une panne laisse passer plus d'appels, sans rien laisser deviner, alors
que la fermer couperait tout le service avec Valkey. Une limite qui protège contre la
devinette ferme, parce que c'est pendant la panne que le compte par instance donnerait à
celui qui devine le quota de toutes les instances à la fois.

## Le limiteur des tests

`MemoryRateLimiter` (`drivers/memory_rate_limiter.dart`, publié par
`package:fiber_scribe_backend/testing.dart`) compte en mémoire et ne recharge jamais : il ne sert qu'à
vérifier qu'une route compte ses appels et répond 429. Un appel au-delà de la limite est
refusé pour la punition de la limite, et chaque appel suivant aussi ; son `peek` ne
compte rien et refuse une allocation épuisée, et son `refund` retire un appel compté,
jamais au-delà d'un refus. `counts` donne les appels comptés par
`<clé de la limite>:<seau>`. Un test l'obtient par `RateLimiter.useMemory()`, ou le pose
lui-même sur les trois ports.

```dart
final limiter = RateLimiter.useMemory();
// ... trois appels de TodoAdd depuis 127.0.0.1 ...
limiter.counts; // {TodoAdd:ip:127.0.0.1: 3}
```

## Le quota des preuves ratées

Une adresse qui rate des preuves, un jeton, un mot de passe ou un cookie refusés par un
middleware d'authentification, un mauvais `x-internal-secret` ou une signature de webhook
fausse, est comptée sur `unproven:<adresse>` (`UnprovenQuota`, une adresse IPv6 par son
/64) : 20 échecs par minute, puis un blocage d'une minute qui double à chaque récidive dans
l'heure, jusqu'à quinze minutes. Une adresse bloquée reçoit un 429 avec `Retry-After`
**avant** que sa preuve soit lue, si bien qu'un essai juste ne se distingue pas d'un essai
faux tant que le blocage dure, pour tous ceux qui partagent l'adresse, jetons valides
compris ; d'où un blocage court et plafonné. Sans ce quota, deviner un jeton ou un secret ne
coûterait que de la bande passante.

Un jeton, un secret ou une signature se compte après coup : `UnprovenQuota.blockOf` regarde
l'adresse par `peekPort`, sans compter, et `UnprovenQuota.charge` compte un échec par `port`.
Un mot de passe, celui que lit `basicAuthentication`, se compte avant : `UnprovenQuota.reserve`
compte l'essai par `port` avant la vérification, et `UnprovenQuota.release` le rend par
`refundPort` quand il tient. La différence tient aux requêtes envoyées ensemble : toutes
passent la lecture avant que le premier échec ne compte, si bien qu'une rafale vérifie
autant d'essais qu'elle en envoie. Ce n'est rien pour un jeton signé ou un secret de 32
octets, qu'aucune rafale ne devine, alors qu'un mot de passe choisi par une personne se
devine par rafales. Compter avant pour tous est écarté : chaque appelant prouvé paierait un
second appel à Valkey, et une adresse partagée qui envoie plus de vingt requêtes prouvées à
la fois se verrait refuser les suivantes le temps des remboursements ; Basic, réservé aux
consoles et aux outils, paie ce prix seul. Les middlewares d'authentification
(`http/auth/authentication.dart`) interrogent le quota quand une requête doit être
authentifiée (`applies`), et `Endpoints` pour une route `service`, `webhook` ou
`authenticated` dont l'appelant n'est pas encore prouvé ; un appelant prouvé et une route
ouverte à tous ne le lisent jamais, ce qui épargne un appel au limiteur. Ils passent par
`unprovenRefusal` et `unprovenReservation` (`http/endpoints/admission.dart`), qui rendent le
429 d'une adresse bloquée, si bien qu'ils refusent de la même façon. Une requête Basic dont
l'en-tête ne se lit pas ne compte rien : elle ne porte aucun essai, et reçoit son 401. Le
compte passe par les ports de `RateLimiter`, donc par Valkey une fois le limiteur ouvert. Un
refus d'une autre sorte, comme le corps trop gros d'un webhook, ne compte pas.

**Le quota ferme quand Valkey ne répond pas** (`failOpen: false`). Compté par instance,
il vaudrait vingt échecs par minute sur chaque instance et sur chaque isolate de chacune
(`backend/http/server.md`, « Plusieurs isolates en production ») : huit isolates sur trois
instances donneraient 480 essais par minute à une adresse, et la panne de Valkey serait
le moment de deviner. Pendant la panne, toute requête dont une preuve doit être vérifiée,
par un middleware d'authentification ou par `Endpoints` pour une route `service`,
`webhook` ou `authenticated`, reçoit donc le 503 de `unprovenRefusal` avec
`Retry-After: 60`, la pénalité du quota, une preuve juste comme une fausse ; une route
ouverte à tous continue de servir, et dès que la sonde de `ValkeyRateLimiter` retrouve
Valkey (une par seconde au plus), les preuves sont de nouveau vérifiées. Garder le compte
par instance est écarté pour la raison ci-dessus. Le refus est un 503
(`Refusal.unavailable`) et non un 429 : `ValkeyRateLimiter` rend pendant la panne un
`Limited.unavailable`, une décision `Limited` dont `unavailable` vaut vrai, et
`unprovenRefusal` comme la limite d'une route (`_refusalOf`,
`http/endpoints/admission.dart`) en font un 503, si bien qu'un client et un tableau de
bord distinguent un serveur qui ne sait plus compter d'un appelant qui appelle trop. Les
parcours de `auth` font de même à leur niveau : ils rendent un `SignInRefused.limited` ou
un `ChangeRefused.limited`, toujours `tooManyAttempts` avec l'attente, dont
`limiterUnavailable` recopie `unavailable`, et une route du projet en fait un 503 au lieu
d'un 429 (`backend/capabilities/security/auth/limits.md`). Une
nouvelle classe de décision à côté de `Limited` est écartée : chaque `case Limited(...)`
des appelants, ceux de `auth` compris, aurait cessé de refuser pendant la panne au lieu
de continuer à le faire. Le `Retry-After` de 60 s surestime une panne
courte, mais un client qui réessaie plus tôt n'est pas refusé plus longtemps : chaque
requête redemande le quota.

Seule une preuve présentée puis refusée compte : une requête sans identifiants (sans
`Authorization`, sans cookie, sans `x-internal-secret`), ou avec des identifiants
illisibles, reçoit son 401 sans rien dépenser, et une route `authenticated` atteinte sans
compte non plus, puisque `Endpoints` ne lit aucun identifiant et que le middleware qui les
lit a déjà compté ceux qu'il a refusés. Rien n'a été deviné, et une page déconnectée qui
interroge une route en boucle bloquerait sinon, en une minute, tous ceux qui partagent son
adresse. Une adresse déjà bloquée reste refusée en 429, avec ou sans identifiants. Un
webhook compte toujours son échec, puisque seul `verify` sait où son expéditeur pose la
signature. Un cookie reste compté dès que l'`authenticator` refuse les cookies reçus, même
quand aucun n'est celui de la session : scribe ne sait pas lequel la porte.

## Ce qui part avec les données

Rien. Les seaux vivent dans Valkey et repartent vides sur une nouvelle cible, ce qui remet
tous les compteurs à zéro : une bascule est rare et courte, et c'est acceptable.

## Les tests

Ils sont sous `test/src/http/rate_limit/`, un fichier par fichier du dossier et par pilote,
plus `endpoint_rate_limit_test.dart` pour le compte des routes, et contre un vrai Valkey
(`VALKEY_TEST_URL`). Chaque test de `valkey_rate_limiter_test.dart` prend une clé de limite
neuve (`test:<identifiant>`), pour qu'aucun ne lise les seaux d'un autre. Une panne de Valkey se simule par un client qui vise le port 1, un Valkey qui ne répond plus par un
serveur TCP local qui accepte les connexions et ne répond jamais, et une réponse
inattendue (nulle, vide, de mauvais types) par un serveur local qui rend des réponses
écrites d'avance.

Les scripts et leurs empreintes sont testés dans `engine-services`, et contre un vrai Valkey
par les tests des liaisons.
