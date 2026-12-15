# Le cache, la capacité `cache`

`lib/src/capabilities/storage/cache/` porte le cache partagé à durée de vie
(`CacheClient`), le verrou que toutes les instances partagent (`DistributedLock`), le
port `CacheStore` sous les deux, et ses deux implémentations : `ValkeyCacheStore`, que
`CacheCapability.open()` construit sur le client Valkey, et `MemoryCacheStore` pour les
tests. Un projet déclare un cache pour garder ce qu'il sait reconstruire et que la source
paie cher à recalculer : une requête qui compte toutes les lignes d'une table, un appel à
un service tiers. Le cache ne porte que du reconstructible, et il repart vide sur une
nouvelle cible sans que rien ne casse.

Le magasin sert aussi à d'autres capacités. Les tâches périodiques y prennent leur verrou
d'occurrence et leur bail d'exécution par `DistributedLock`, et y gardent leur état
(`backend/capabilities/primitives/cron.md`) ; le courriel y marque un message envoyé (`backend/capabilities/messages/smtp.md`). Le portier des travaux
uniques d'une file (`queue/sending/gate/job_gate.dart`) construit son propre
`ValkeyCacheStore` sur `Valkey.client` au lieu de lire `CacheStore.current`, donc un
`MemoryCacheStore` posé par un test ne le remplace pas (`backend/capabilities/primitives/queue.md`).

## Le rangement

```
cache/
  cache_capability.dart   CacheCapability : open, defaultTtl, lockHold
  cache_client.dart       CacheClient et CacheClientBuilder
  cache_entry.dart        CacheEntry : la valeur, son expiration, le coût du calcul
  cache_store.dart        CacheStore, le port, et CacheWrite
  distributed_lock.dart   DistributedLock
  stampede/               le verrou de la flotte et l'attente (cache_fill.dart, une
                          partie de cache_client.dart), refreshesEarly, LocalFlight
  drivers/                ValkeyCacheStore
  testing/                MemoryCacheStore et cacheStoreConformity
```

`package:fiber_scribe_backend/capabilities.dart` publie `CacheCapability`, `CacheClient`,
`CacheClientBuilder`, `CacheStore`, `CacheWrite` et `DistributedLock`, et
`package:fiber_scribe_backend/testing.dart` `MemoryCacheStore` et `cacheStoreConformity`, rangés dans
`testing/` à côté du code de production sans s'y mêler ; `storage/bucket/testing/` et
`messages/smtp/testing/` suivent la même règle. `ValkeyCacheStore` n'est publié par aucune
bibliothèque, puisque `CacheCapability.open()` le construit.

## Déclarer un cache

```dart
final stats = await Cache.stats.upsert(statsKey, countTodos);
```

Un cache est un élément `<cache>` du dossier `*.alchemy` du projet, qui nomme le
`model` de ses valeurs (`scribe_cli/manifest.md`, « Les caches »). `scribe_cli` en écrit un
membre statique de `Cache`, dans `lib/gen/capabilities/cache.dart`, construit une fois par
`CacheClientBuilder<TodoStats>('<nom>')` avec la cascade que les réglages représentent. Le
nom du membre, en kebab case, donne l'espace de noms : `stats` donne `stats`,
`userProfiles` donnerait `user-profiles`. Le membre généré est typé `CacheClient<T>`, donc
une route lit et écrit des entrées sans pouvoir toucher aux réglages : une durée de vie
appartient à la déclaration, et une route qui la changerait la changerait pour toutes les
autres.

Deux réglages s'écrivent dans le dossier `*.alchemy`, `lifetime` et `earlyRefresh`, chacun devenant la
méthode de `CacheClientBuilder` qu'il nomme, qui ne l'accepte qu'une fois :

- **`lifetime`** (`..lifetime(ttl)`), la durée de vie d'une entrée, quinze jours sans lui
  (`CacheCapability.defaultTtl`) : un cache est juste à n'importe quelle durée de vie,
  seule sa fraîcheur change, et le défaut est celui qui coûte le moins à la source. Une
  durée sous une seconde est refusée par la règle de `<cache>`, et par le builder par une
  `ArgumentError`.
- **`earlyRefresh`** (`..earlyRefresh(beta)`), l'empressement du rafraîchissement
  anticipé, `1` sans lui, plus pour recalculer plus tôt, `0` pour ne jamais recalculer
  avant l'expiration. Un `beta` négatif est refusé de même.

Sur le builder, un réglage donné deux fois lève une `DuplicateDeclarationError`, et un
réglage écrit après que le cache a servi un appel lève une `StateError`
(`DeclarationSeal`, dans `capabilities/shared/declaration_seal.dart`) : le premier appel
scelle la déclaration.

L'espace de noms n'admet que minuscules, chiffres, `:`, `_` et `-`, commence par une
lettre ou un chiffre et tient en cent caractères ; une autre forme lève une
`ArgumentError` à la construction.

## Les clés et le préfixe du projet

Un cache écrit trois sortes de clés, chacune ouverte par sa lettre : l'entrée
`c:{<espace>/<id>}`, le verrou de son calcul `l:{<espace>/<id>}`, et la génération de
l'espace `g:<espace>`. Jamais `<espace>:<id>`, puisqu'un espace peut lui-même contenir des
deux-points ; un espace ne contient jamais de barre, donc deux espaces ne se rencontrent
jamais, et la lettre tient les trois sortes à part, ainsi que les clés `cron:` et `mail:`
écrites dans le même magasin.

Les accolades sont l'étiquette de hachage d'un Valkey en cluster : seul le texte entre la
première accolade ouvrante et la première fermante qui la suit choisit l'emplacement de la
clé. L'entrée et le verrou d'un même identifiant tombent donc dans le même emplacement, et
le script de `releaseAfter`, qui touche les deux, y est accepté ; deux identifiants
différents, eux, se répartissent sur tout le cluster. Un identifiant qui contient
lui-même des accolades garde ses deux clés ensemble, puisque les deux coupent l'étiquette
à la même première accolade fermante. L'étiquette est par clé et non par espace : une
étiquette `{<espace>}` aurait mis tout un espace, parfois des millions d'entrées, sur un
seul nœud. La génération n'est jamais touchée par un script avec une entrée ; elle n'a pas
d'étiquette, et se lit dans le même pipeline que les entrées. Chaque commande du pilote,
hors ce script, ne touche qu'une clé, si bien qu'un lot réparti sur plusieurs
emplacements n'est jamais refusé.

Le magasin Valkey met devant chaque clé le préfixe du projet que lui donne
`CacheCapability.open(prefix:)`, au plus 16 minuscules, chiffres ou tirets, la forme du
`prefix` de `QUEUE_URL` : deux projets, ou deux environnements d'un projet, partagent une
base Valkey sans partager une entrée, un verrou de tâche périodique ni une marque de
courriel envoyé. Le préfixe vit dans le magasin et pas dans `CacheClient`, pour que le
cache, le cron et le courriel, qui passent tous par `CacheStore.current`, le reçoivent
d'un seul endroit. Un préfixe d'une autre forme lève une `ArgumentError`. Le serveur
généré le lit dans le paramètre `prefix` de `VALKEY_URL` (`ValkeyUrl.prefix`), de la
même forme que celui de `QUEUE_URL`, et le passe à `CacheCapability.open(prefix:)` ; une
variable à part est écartée, puisque le préfixe dit qui partage cette base Valkey et
change avec son adresse.

Déclarer un cache n'ouvre rien. Le cache lit `CacheStore.current` à chaque appel, si bien
qu'un test change de magasin sans toucher aux déclarations.

## Une valeur est un `JsonModel`

`CacheClient<T extends JsonModel>` écrit `toJson()` et relit par `Models.read<T>()`, que
le serveur remplit avec chaque modèle de `lib/` (`registerModels`) : un cache se déclare
sans code d'encodage ni de décodage. `CacheClient<int>` ou `CacheClient<List<Todo>>` ne
compilent pas ; une liste ou un compteur se range dans un modèle qui l'enveloppe, comme
`TodoStats` dans l'exemple.

Deux autres formes sont écartées. Un `CacheClient<T>` avec un codec facultatif ne
refuserait un type oublié qu'à l'exécution, et une seconde classe pour les autres types
ajouterait un nom pour un cas rare.

Une entrée que son modèle ne sait plus lire, écrite avant un déploiement qui a changé le
modèle, est journalisée en `WARNING` (`cache entry unreadable, answering as a miss`) et
traitée comme une absence : `get` rend null, `upsert` recalcule et réécrit. La
`FormatException` du modèle ne remonte jamais à l'appelant.

## Lire et écrire

```dart
await Cache.stats.get(id);
await Cache.stats.getMany(ids);
await Cache.stats.set(id, stats);
await Cache.stats.setMany({id: stats});
await Cache.stats.upsert(id, () => countTodos());
await Cache.stats.delete(id);
await Cache.stats.deleteMany(ids);
await Cache.stats.clear();
```

- **Une lecture qui échoue est une absence, une invalidation qui échoue remonte.** Quand
  le magasin échoue une lecture (`get`, `getMany`, la lecture et le verrou de `upsert`),
  l'erreur est journalisée en `WARNING` sous la portée `cache` (`cache store failed,
  answering as a miss`, avec la clé et l'opération) et l'appel se comporte comme une
  absence : la source répond à la place du cache, qui n'est qu'une optimisation. Une
  écriture ou une invalidation demandée par l'appelant (`set`, `setMany`, `delete`,
  `deleteMany`, `clear`) lève au contraire l'erreur du magasin, sans la journaliser :
  une route efface les entrées qu'une écriture en base vient de rendre fausses, et un
  effacement perdu en silence laisserait servir la valeur périmée jusqu'à son
  expiration, quinze jours avec la durée de vie par défaut. Levée, l'erreur fait
  répondre la route en erreur, et son client réessaie. Le cache ne réessaie pas
  lui-même : le client Valkey remplace déjà une connexion cassée à la commande suivante,
  et un nouvel essai dans le cache doublerait l'attente d'une route pendant une panne
  sans rien garantir de plus. L'écriture d'une valeur que `upsert` vient de calculer
  reste journalisée sans lever, puisque rien de périmé ne reste derrière elle. Un échec
  du calcul confié à `upsert`, lui, remonte, et rien n'est écrit.
- **`get` et `getMany` tiennent en un aller-retour** (un pipeline de `GET` sur Valkey,
  plutôt qu'un `MGET` qu'un cluster refuse sur plusieurs emplacements), qui lit la
  génération de l'espace avec les entrées ; `getMany` rend les valeurs dans l'ordre des
  identifiants. **`set` et `setMany` en coûtent deux**, quel que soit le nombre de
  valeurs : la suppression des verrous des clés écrites et la lecture de la génération
  ensemble, puis un pipeline de `SET` (« Un calcul ne réécrit pas une valeur effacée »).
- **0 à 10 % s'ajoutent à chaque durée de vie**, tirés au hasard, pour que les entrées
  écrites dans la même seconde n'expirent pas toutes dans la même seconde.
- **Chaque valeur voyage dans une enveloppe** (`CacheEntry`) avec son expiration, le
  temps qu'a pris son calcul, zéro pour une valeur écrite par `set`, et la génération de
  l'espace dans laquelle elle a été écrite. `CacheEntry.servedAt` dit si l'entrée se sert
  encore : une enveloppe d'une autre génération, ou d'un espace qui n'en a pas encore, ou
  qui se dit expirée n'est rien, quoi que le magasin garde encore, et une enveloppe qui
  annonce plus de vie que la durée de vie et son
  dixième d'écart n'en permettent est ramenée à la durée de vie du cache. Une entrée écrite
  par un déploiement plus ancien, avec une durée plus longue, ne survit donc pas à la durée
  que le cache a aujourd'hui. Le texte de l'enveloppe, `{"v":...,"e":...,"c":...,"g":...}`,
  et la règle de `servedAt` sont écrits par le kit de `scribe/core` (`CacheText`,
  `cacheServedUntil`, `.claude/scribe/core/kit.md`, « Le cache »), les mêmes pour chaque
  instance qui lit le même magasin.
- **`clear()` vide l'espace de noms en une écriture**, quelle que soit sa taille : il tire
  une nouvelle génération (`Identifier.next()`) sous `g:<espace>`, et chaque entrée écrite
  dans une génération plus ancienne se lit dès lors comme une absence, y compris la valeur
  d'un `upsert` qui calculait pendant le vidage. Rien n'est parcouru, rien hors de
  l'espace et du projet n'est touché ; les anciennes entrées restent en mémoire, jamais
  lues, jusqu'à la fin de leur durée de vie. La génération vit dix ans : lue avec chaque
  entrée, elle reste parmi les clés les plus utilisées et une éviction par ancienneté ou
  par fréquence atteint les entrées avant elle. Une génération perdue malgré tout rend
  chaque entrée de l'espace absente, jamais périmée : un espace sans génération ne sert
  rien, et le premier remplissage en tire une, posée par `claim` pour que deux instances
  qui la tirent ensemble gardent la même. Le vidage par motif (`clear('user:*')`) est
  écarté : il demandait un `SCAN` de toute l'instance Valkey, dont le coût suit la taille
  de la base et pas celle de l'espace, et un parcours ne protège pas d'un remplissage en
  cours aussi simplement qu'une génération.

## Un seul calcul par clé

`upsert(id, compute)` rend la valeur sous `id`, et la calcule puis l'écrit en cas
d'absence. Sans protection, toutes les requêtes qui manquent la même clé au même instant
lanceraient chacune le calcul, sur chaque instance, et la source recevrait autant de
requêtes que le cache devait en éviter. Trois mécanismes l'empêchent.

**Dans le processus**, `LocalFlight` (`stampede/local_flight.dart`) regroupe les appelants
d'une même clé arrivés à moins de 50 ms du premier : un seul calcul tourne et tous
reçoivent son résultat. Un appelant plus tardif est un appelant à part, pour qu'un calcul
qui ne répond jamais ne tienne pas une clé hors service longtemps après le retour de sa
source.

**Sur la flotte**, `_fill` (`stampede/cache_fill.dart`, une extension privée de
`CacheClient` qui garde ses membres privés à portée) prend un `DistributedLock` sur
`l:{<espace>/<id>}`, tenu `CacheCapability.lockHold` (cinq secondes). L'essai du verrou
rend un `_Claim` (`held`, `taken`, `storeDown`) plutôt qu'un booléen nullable. Un appelant
qui n'a pas le verrou relit l'entrée toutes les 50 ms et retente le verrou à chaque fois ;
quand le verrou se libère sans valeur, parce que le détenteur a fini sans écrire ou est
mort, il le prend et calcule à son tour. Quand `lockHold` est passé sans valeur, ou quand
le magasin échoue, il calcule sans verrou et rend sa valeur sans l'écrire. Un calcul plus
court que `lockHold` tourne donc une fois sur toute la flotte. Le détenteur prolonge son
verrou toutes les deux secondes et demie (la moitié de `lockHold`) tant que son calcul
court, une minute au plus sur l'horloge du cache (`_Fill._longestHold`), si bien qu'un
calcul plus long que `lockHold` garde son verrou et écrit sa valeur. Au-delà, le verrou
expire dans les cinq secondes : un calcul qui pend, une source qui ne répond jamais,
tiendrait sinon le verrou aussi longtemps que le processus, chaque autre appelant
calculerait sans verrou au bout de `lockHold` sans rien écrire, et la clé ne serait plus
jamais en cache. L'appelant suivant reprend le verrou, et la valeur que le détenteur en
retard finit par rendre n'est pas écrite, puisque le verrou n'est plus le sien. Un calcul
qui échoue rend le verrou avant de remonter son erreur.

**Avant l'expiration**, le rafraîchissement anticipé (`refreshesEarly`,
`stampede/early_refresh.dart`, dont le tirage et la règle sont ceux du kit,
`cacheRefreshesEarly`) évite que tous les lecteurs d'une clé populaire manquent au
même instant. À chaque lecture réussie de `upsert`, un lecteur tire
`coût × beta × -ln(hasard)` et recalcule quand cette durée, comptée depuis la lecture,
atteint l'expiration. C'est la règle de *Optimal Probabilistic Cache Stampede Prevention*
(Vattani, Chierichetti et Lowenstein, 2015) : les lecteurs se portent volontaires au
hasard, plus souvent à mesure que l'expiration approche, et la fenêtre grandit avec le
coût du calcul. Un `beta` de zéro l'éteint, et une entrée de coût nul, écrite par `set`,
n'est jamais rafraîchie en avance. Le recalcul tourne en arrière-plan, une fois par
processus (`LocalFlight` sous la clé `<clé>#refresh`), et seulement s'il prend le verrou
de la clé : un verrou tenu par un autre veut dire que la clé est déjà en calcul, et le
rafraîchissement ne fait rien. L'ancienne valeur continue d'être servie pendant le
recalcul ; un rafraîchissement qui échoue est journalisé en `WARNING`, et l'ancienne
valeur reste servie.

### Un calcul ne réécrit pas une valeur effacée

Un calcul lit la source, et la source peut changer avant que sa valeur n'arrive dans le
magasin : `upsert` lit l'ancienne ligne, une route écrit la nouvelle puis efface l'entrée,
et l'écriture de `upsert` qui arrive après remettrait l'ancienne valeur pour toute sa durée
de vie. Le verrou de la clé sert de version : seul son détenteur écrit une valeur calculée,
et seulement s'il le tient encore au moment d'écrire, vérifié dans la même étape que
l'écriture (`CacheStore.releaseAfter`). `delete` et `deleteMany` suppriment le verrou de
chaque clé avec son entrée, avant elle ; `set` et `setMany` le suppriment avant d'écrire.
Un calcul commencé avant l'une de ces opérations perd donc son verrou, rend sa valeur à
son appelant et n'écrit rien. `clear` ne touche pas aux verrous : la valeur d'un calcul
commencé avant lui s'écrit dans l'ancienne génération, et se lit comme une absence. Un appelant qui calcule sans verrou, après
`lockHold` ou quand le magasin échoue, n'écrit jamais, pour la même raison.

Deux autres formes sont écartées. Un compteur de version par clé, lu avant le calcul et
comparé à l'écriture, coûterait une clé et un aller-retour de plus alors que le verrou
existe déjà et porte un jeton unique. Une écriture sans condition suivie d'une seconde
suppression plus tard laisserait une fenêtre où la valeur périmée est servie.

### Trois allers-retours par défaut de cache

Un défaut de cache coûte trois allers-retours vers Valkey, pas quatre : la lecture, la
prise du verrou, puis l'écriture de la valeur et la libération du verrou ensemble.
`DistributedLock.releaseAfter` passe par `CacheStore.releaseAfter`, qui sur un
`ValkeyCacheStore` est un seul script Lua : il compare le jeton du verrou, écrit la valeur
et supprime le verrou, ou ne fait rien. La comparaison et l'écriture ne peuvent pas partir
en deux commandes, puisqu'une suppression glissée entre elles laisserait passer la valeur
périmée. Le script touche deux clés, l'entrée et son verrou, qui partagent leur
emplacement sur un cluster par leur étiquette de hachage (« Les clés et le préfixe du
projet »).

## Le magasin, `CacheStore`

`CacheStore` (`cache_store.dart`) est l'interface sous le cache et le verrou : lire, seul
et par lot, écrire avec une durée de vie, seul et par lot, supprimer, réclamer, prolonger
et rendre un verrou, écrire puis rendre un verrou tant qu'on le tient (`releaseAfter`).
C'est une interface parce qu'elle porte neuf opérations, et le cache et le verrou
s'écrivent contre elle sans rien savoir du service qui les tient. `releaseAfter`
est sur le port, et non une affaire du seul pilote Valkey, parce que la garde du
remplissage n'est juste que si chaque magasin fait la comparaison et l'écriture en une
étape : un magasin écrit par un projet l'implémente, ou le cache resterait ouvert à la
course qu'elle ferme.

`CacheWrite` nomme les champs d'une écriture de `setMany`, `(String key, String value,
Duration ttl)`. C'est un enregistrement positionnel, si bien qu'un magasin écrit contre
`(String, String, Duration)` implémente toujours le port.

`CacheStore.current` est le magasin de tous les caches. `CacheCapability.open()` y pose
un `ValkeyCacheStore`, un test y pose un `MemoryCacheStore` par `CacheStore.use`, qui rend
le précédent :

```dart
final previous = CacheStore.use(MemoryCacheStore());
addTearDown(() => CacheStore.use(previous));
```

Avant l'un ou l'autre, `current` lève une `BindingError` qui dit que le serveur ouvre le
cache avant `init` et qu'un test appelle `CacheStore.use` avec un `MemoryCacheStore`.
`current` et `use` restent des membres statiques du port : les déplacer dans une classe à
part n'ajouterait qu'un nom, sans rien changer à ce qu'un test appelle. Le fichier
`test/gen/capabilities/cache.dart` qu'écrit `scribe_cli` porte aussi
`CacheTesting.useMemory()`, qui fait la même pose.

## L'ouverture, `CacheCapability.open()`

`ScribeServer` (`server/scribe_server.dart`) ouvre Valkey, puis le limiteur de débit,
puis appelle `CacheCapability.open(prefix:)` avec le préfixe de `VALKEY_URL`, avant
Postgres et avant `init` : un projet n'a rien
à appeler. `open` construit un `ValkeyCacheStore` sur `Valkey.client` et le pose dans
`CacheStore.current`, donc chaque cache, chaque verrou partagé et chaque lecture directe
du magasin passent ensuite par Valkey. `open(prefix: 'staging-')` donne au magasin le
préfixe du projet (« Les clés et le préfixe du projet »). Avant `Valkey.open`, il lève la
`StateError` de `Valkey.client`.

Ce n'est pas `Valkey.open` qui pose le magasin, pour que le client ne sache rien du cache
qu'on construit sur lui (`backend/clients/valkey.md`). Un test qui veut le vrai magasin ouvre Valkey puis
appelle `CacheCapability.open()` ; celui qui n'en veut pas pose un `MemoryCacheStore`.

## Le pilote Valkey

`ValkeyCacheStore` (`drivers/valkey_cache_store.dart`) envoie ses commandes sur le
`ValkeyClient` qu'on lui donne :

- **les durées de vie partent en secondes entières, arrondies au-dessus**, par
  `Duration.wholeSeconds` (`capabilities/shared/whole_seconds.dart`), jamais sous une
  seconde : `SET ... EX` prend des secondes, une durée d'une seconde et demie ferait sinon
  échouer chaque écriture, et `EX 0` est refusé. Les brokers SQS et Pub/Sub des files
  arrondissent leur délai de visibilité par la même fonction ;
- **`UNLINK`, jamais `DEL`**, pour libérer la mémoire sur un fil d'arrière-plan au lieu de
  tenir le fil unique de Valkey sur un gros lot ;
- **une commande par clé** pour `getMany` (`GET`) et `delete` (`UNLINK`), envoyées en un
  pipeline : un aller-retour sur un serveur seul, et rien qu'un cluster refuse ; le
  pipeline garde l'ordre, et le verrou d'une clé part avant son entrée ;
- **le verrou** se prend par `SET NX PX`, se rend par un script Lua qui compare le jeton
  et supprime en une seule étape, et se prolonge par un script de la même forme
  (`PEXPIRE` si le jeton est le sien). `claimOrKeep`, propre à ce magasin et hors du port
  `CacheStore`, prend le verrou par `SET NX PX` ou répond oui quand il porte déjà le
  jeton, en un script : c'est la garde d'unicité des files, qui prend sa clé sous
  l'identifiant du travail (`backend/capabilities/primitives/queue.md`) ;
- **`releaseAfter`** est un script Lua qui écrit la valeur par `SET ... EX` et supprime le
  verrou seulement si le verrou porte encore le jeton, et ne fait rien sinon ;
- **chaque clé** reçoit devant elle le `prefix` du magasin, vide par défaut ; le portier
  des travaux uniques d'une file construit son magasin sans préfixe, ses clés portant
  déjà celui de `QUEUE_URL`.

## Le verrou partagé

```dart
final lock = DistributedLock('cron:cleanup:2026-10-01T03:00Z', hold: hold);
if (await lock.claim()) {
  try { ... } finally { await lock.release(); }
}
```

`DistributedLock` (`distributed_lock.dart`) est un verrou que toutes les instances
partagent, tenu par le magasin de `CacheStore.current`. Chaque instance tire un jeton au
hasard (`Identifier.next()`) ; `claim` le pose si la clé est libre et rend si elle l'était,
`release` le retire seulement s'il est toujours là, donc un détenteur dont le bail a
expiré ne libère pas un verrou qu'un autre a pris entre-temps. `extend` repousse le bail à
`hold` à partir de l'instant présent et rend `false` à un détenteur qui l'a perdu : un bail
court, renouvelé tant que le travail court, libère le verrou peu après la mort de son
détenteur sans le libérer sous un détenteur vivant. `releaseAfter(write)` écrit une valeur
et rend le verrou en une étape, seulement si le détenteur le tient encore, et rend s'il
l'a fait : un verrou perdu n'écrit rien (« Un calcul ne réécrit pas une valeur
effacée »). Les tâches périodiques s'en servent pour leur verrou d'occurrence et leur bail
d'exécution (`backend/capabilities/primitives/cron.md`).

## Les magasins des tests et leur conformité

`MemoryCacheStore` garde ses entrées en mémoire et fait courir leurs durées de vie sur
`Clock` : avec une `FixedClock`, une entrée expire dès que l'horloge passe sa durée de vie,
sans attente réelle.

`cacheStoreConformity(create, elapse:)` est la suite que passe chaque magasin. Le cache et
le verrou ne s'écrivent que contre le port, donc un magasin qui arrondirait une durée de
vie vers le bas, ou laisserait un autre rendre un verrou, ne les casserait que là où il
tourne ; la même suite sur les deux magasins tient aussi le double de test honnête.
`elapse` fait passer une durée de vie, en avançant une horloge fixe pour `MemoryCacheStore`,
en attendant pour Valkey, dont les durées de vie courent sur sa propre horloge. La suite
importe `package:test`, et un magasin écrit par un projet la lance dans un `group`.

## Les tests

Ils sont sous `test/src/capabilities/storage/cache/`, en miroir du code :
`cache_test.dart` couvre le cache sur `MemoryCacheStore`, `CacheCapability.open()` contre un
vrai Valkey et `DistributedLock`, et `testing/memory_cache_store_test.dart` et
`drivers/valkey_cache_store_test.dart` passent `cacheStoreConformity`, le second sur un vrai
Valkey (`VALKEY_TEST_URL`), sans préfixe et avec.

## Ce qui reste ouvert

- **Le cache n'a jamais tourné sur un vrai Valkey en cluster.** Ses clés y sont prêtes
  (étiquettes de hachage, une commande par clé, le script de `releaseAfter` sur deux clés
  d'une même étiquette), et le client sait parler au cluster
  (`backend/clients/valkey.md`, « Cluster »), mais ses tests ne tournent que sur de
  faux nœuds, faute d'un cluster en développement.
- **Une entrée ne porte pas son appelant.** Le calcul d'un `upsert` tourne sous les droits
  de la requête qui manque l'entrée, et une table possédée est bornée à son propriétaire
  sans que la route l'écrive (`backend/clients/postgres.md`) : un cache dont
  l'identifiant ne nomme pas l'appelant, `Cache.lists.upsert(listId, ...)` sur des lignes
  possédées, garde la vue du premier appelant et la sert aux suivants. C'est au projet de
  mettre l'appelant dans l'identifiant d'une valeur qui en dépend ; un cache qui le ferait
  seul, ou qui refuserait un calcul sous un appelant prouvé, reste à décider.
- **Les appelants qui attendent un calcul relisent le magasin toutes les 50 ms.** Passé
  les 50 ms de `LocalFlight`, chaque appelant d'une clé manquante est un appelant à part, et
  chacun relit l'entrée et retente le verrou toutes les 50 ms pendant le calcul : mille
  requêtes sur une clé froide dont le calcul dure trois secondes font environ quarante mille
  commandes par seconde à Valkey. Une attente qui double, ou un regroupement local tenu tant
  qu'un remplissage attend sans calculer, reste à décider.
- **Les scripts du pilote partent par `EVAL`, avec leur texte**, à chaque verrou, chaque
  prolongation et chaque écriture d'un calcul, là où le client en Rust envoie les siens par
  leur empreinte (`Script`, `core/services.md`).
