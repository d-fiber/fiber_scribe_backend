# Les routes, la famille `http/endpoints/`

`lib/src/http/endpoints/` porte les bases d'une route en classes, `Endpoints`, qui réunit
celles d'un fichier, l'admission d'une requête et le décodage de son corps. Les webhooks
(`webhook/`) sont dans `backend/http/endpoints/webhook.md`, les routes en temps réel
(`subscription/`) dans `backend/http/endpoints/subscription.md`, et les envois d'un
fichier en parties (`upload/`) dans `backend/http/endpoints/upload.md`.

## Les routes en classes

Une route de `routes/` déclare une classe par méthode qu'elle sert, chacune héritant de
la base de sa méthode (`Get`, `Post`, `Put`, `Patch`, `Delete`, `Head`, `Options`) et
redéfinissant `call(RequestContext<T> context)`, abstraite dans `Endpoint<T>`. Le
compilateur refuse donc une classe qui oublie `call`. `call` ne prend qu'un paramètre :
chaque sorte de route reçoit le contexte qui porte ce qu'elle ajoute, plutôt qu'un
paramètre de plus par chose reçue. Pour les sept méthodes, c'est `RequestContext<T>`,
dont `body` est le corps décodé en `T` ; un middleware ou un handler écrit
`RequestContext` sans type, et y lire `body` lève une `StateError`, puisqu'aucune route
ne l'a décodé (il lit `request.body()`). Le paramètre de type est borné par `Object?`,
si bien que `RequestContext` sans argument vaut `RequestContext<Object?>` et passe
`strict-raw-types`. L'endpoint enveloppe le contexte de la requête dans un contexte qui
y renvoie tout et porte le corps (`_DecodedContext`, `context/decoded_context.dart`)
plutôt que de le recopier, ce qui marche aussi autour d'un double de test, qui n'a pas
d'état à recopier ; `provide` sur ce contexte garde le corps. Le code de chaque méthode reste à
part, avec son propre nom dans une trace d'appel, plutôt que dans un `switch` commun. Les
réglages d'une route sont des membres de sa classe : `caller` (« Qui peut appeler une
route »), `maxBodyBytes` et `bodyTimeout` (« Les corps typés »), `deadline`, `rateLimit`
(« La limite de débit ») et `sdk`.

`call` rend un `Result<T>`, une classe scellée à trois cas. Une route qui écrit son type,
`Future<Result<Todo>> call(...)`, ne peut rendre qu'un `Ok` d'un `Todo`, un `Failure` ou
une `Response` (les deux derniers sont des `Result<Never>`), et le SDK généré lit ce
type pour décoder la réponse (`scribe_cli/sdk.md`) ; `Result` sans type
vaut `Result<Object?>`, dont la réponse reste du JSON côté SDK. Les trois cas :

- **`Ok(valeur, {status, headers})`** : une valeur nulle part sans corps (sans
  `Content-Length` du tout pour un 1xx, un 204 ou un 304, que la RFC 9110 interdit sur
  eux, avec un `Content-Length` de zéro sinon), une chaîne en
  texte, tout le reste en JSON, qui appelle le `toJson` d'un objet, écrit directement en
  octets UTF-8 par un `JsonUtf8Encoder` (55 µs au lieu de 100 µs pour une page de cent
  éléments, relevé du 2026-10-07) ; un `Response.json` dont les en-têtes posent leur propre
  type de contenu passe par une chaîne, pour que `_framed` y ajoute son charset ; le statut
  vaut 200 par défaut ;
- **`Failure(Refusal)`** : le statut de la sorte de refus (`unauthenticated` 401,
  `missing` 404, `denied` 403, `conflict` 409, `invalid` 400, `tooLarge` 413,
  `tooManyRequests` 429, `unavailable` 503) et le corps
  `{"error": {"kind", "message", "field"?}}`, la forme de tout refus de scribe ; un
  `Refusal.tooManyRequests` ou un `Refusal.unavailable` qui porte un `retryAfter` ajoute
  l'en-tête `Retry-After` en secondes entières, arrondi vers le haut, que lit la reprise
  du SDK généré ;
- **`Response`**, qui est un `Result`, pour une route qui a besoin des en-têtes, d'un
  flux ou d'une montée en WebSocket.

Un `Refusal` levé n'importe où sous `call` répond comme son `Failure`, si bien qu'une
fonction du métier peut refuser sans faire remonter un résultat ; toute autre exception
reste une 500.

`Endpoints` réunit les classes d'un fichier en un seul `Handler`, celui que le serveur
généré ajoute au routeur : la requête va à la classe de sa méthode, un `HEAD` sans classe
`Head` va au `Get` et part sans corps (`_headOf`, voir `backend/http/routing.md`), tout le reste reçoit 405 avec un en-tête `Allow`
qui liste les méthodes du fichier. Deux classes de la même méthode lèvent une
`ArgumentError` à la construction.

`context.param(name)` lit un paramètre du chemin : ceux de la route et ceux des dossiers
au-dessus (`mountedParams`). Le nom du fichier dit quels
paramètres existent, donc un autre nom est une erreur de la route : il lève une
`StateError` qui le nomme, plutôt que de rendre null.

Dans `package:fiber_scribe_backend/testing.dart`, les matchers acceptent n'importe quel `Result`, et
`TestRequestContext` construit le contexte de chaque sorte de route (`backend/testing.md`) :

```dart
final context = TestRequestContext(path: '/todos/1', params: {'id': '1'})
  ..provide<TodoList>(todos);
final result = await TodoGet().call(context.route(null));
expect(result, isOk);
```

## Les corps typés

L'argument de type d'une base est le corps que reçoit `call`, décodé avant qu'il ne
tourne (`_decodeBody` dans `http/endpoints/body_decoding.dart`) :

| Type | Ce que reçoit `call` |
| --- | --- |
| `void` | rien, null ; un corps envoyé est ignoré |
| `String` | le texte tel quel |
| un type que JSON donne seul (`Map<String, Object?>`, `List<Object?>`, `int`, `double`, `num`, `bool`) | le JSON décodé, un `int` devenant `double` pour un `double` |
| un `JsonModel` du projet | le modèle relu par `Models.read`, donc par son `fromJson` |
| `T?` | null pour un corps vide, le reste comme `T` |

**Le corps est lu dans une limite**, `maxBodyBytes`, un mébioctet sauf si la route le
redéfinit (`int get maxBodyBytes => 20 << 20;` pour une route qui reçoit des fichiers) :
un `Content-Length` déclaré au-delà est refusé en 413 avant qu'un octet soit lu, et un
corps envoyé par morceaux est coupé dès qu'il la passe, si bien qu'un corps démesuré ne
tient jamais en mémoire. `Endpoints` pose la borne sur la requête elle-même
(`Request._maxBodyBytes`) avant l'admission, et non un middleware, qui ne remplace pas la
requête, si bien qu'elle tient pour toute lecture : le corps typé, le `verify` d'un webhook,
et `request.body()`, `json()`, `formData()` ou `bytes()` qu'une route `void` appelle
elle-même, comme celle qui reçoit un formulaire avec des fichiers. La lecture lève alors le
`Refusal.tooLarge`, qui répond 413 comme tout refus. Sans cette borne, une seule requête
anonyme de 512 Mio monterait le serveur à environ 1 Gio. Le `provide` d'un contexte partage
la même `Request`, et `copyWith` garde la borne tant que le corps ne change pas. Le texte se
décode avec le charset du `Content-Type`, en UTF-8 quand il n'en nomme pas ou que l'en-tête
est illisible, plutôt que d'échouer sur une erreur du client ; des octets qui ne sont pas
du texte dans ce charset donnent un 400 `invalid`, et non une 500. Le texte, ou le refus,
est gardé comme celui de `Request.body()`.

Un middleware placé au-dessus des endpoints ne sait pas quelle route répondra : il lit
dans `Request.defaultMaxBodyBytes`, 16 Mio, seize fois la limite par défaut d'un
endpoint, assez pour vérifier la signature d'un gros envoi et encore une borne à ce
qu'une requête fait tenir en mémoire. La borne d'un endpoint remplace celle-là dès
qu'`Endpoints` la pose. `requestScope()` répond au `Refusal` qu'un middleware lève, ce
413 compris, avec son statut, comme pour une route, au lieu d'une 500 écrite dans le
journal. Un projet qui fait lire de plus gros envois à un middleware relève la valeur
une fois, au démarrage (`Request.defaultMaxBodyBytes = 64 << 20;`).

**La lecture d'un corps a une échéance**, `bodyTimeout`, trente secondes sauf si la route
la redéfinit (`Request.defaultBodyTimeout` pour les lectures au-dessus des endpoints) :
de la première lecture au dernier octet, temps qu'une route qui lit le corps en flux
passe entre deux morceaux compris. Trente secondes portent un mébioctet, la limite par
défaut, sur un lien de trois cents kilobits par seconde, plus lent qu'une mauvaise
connexion mobile. Passé ce délai, la lecture lève un `Refusal.invalid`. Sans échéance, un
client qui annonce un corps et l'envoie octet par octet tiendrait une requête, sa mémoire
et sa connexion aussi longtemps qu'il voudrait. L'échéance de la route dans le moteur est
au moins ce `bodyTimeout`, et une route la règle elle-même par `Endpoint.deadline`
(`backend/http/global.md`, « Les protections du moteur »). Le moteur borne déjà le
corps d'une route de sa table par les mêmes `maxBodyBytes` et `bodyTimeout` avant que scribe
le lise.

**Un corps que personne ne lit est lu et jeté par le moteur**, dans ses propres bornes,
pendant que la réponse part : scribe n'a rien à vider, si bien qu'un client lent ne tient
pas sa connexion quelle que soit la route visée, et qu'un corps annoncé au-delà de la
borne de la route reçoit 413 avant qu'un octet en soit lu
(`.claude/scribe/core/engine.md`, « Le chemin d'une requête »). Le 503 d'un serveur à son
plafond n'attend pas le corps non plus.

Un corps lu en entier passe par `_gathered`, qui compte et attend sur l'abonnement
lui-même ; un corps lu en flux (`bytes()`, un formulaire) par `_within`, un flux qui
relaie le premier et coûte environ quatre microsecondes de plus par `POST` JSON.

Un corps vide pour un type non nullable, un texte qui n'est pas du JSON, un JSON d'une
autre forme ou un modèle que son `fromJson` refuse donnent un 400 `invalid` avant `call`.
Le message d'une `FormatException` que lève `fromJson` est rendu au client, puisque le
modèle l'a écrit pour lui ; toute autre erreur, comme un cast raté, donne « The JSON
object is not a valid User. », pour que la réponse ne montre pas comment le serveur est
écrit. Un modèle qu'aucun lecteur n'a enregistré lève une `UnregisteredModelError`, une
500 qui le nomme. Un corps sur `GET`, `HEAD` ou `DELETE` est permis, même s'il sort de
l'usage HTTP et que des proxys le retirent ; une route de lecture prend `void`.

**Un corps JSON a une forme bornée** : 128 niveaux d'imbrication au plus, et 1000 membres
au plus par objet, sans quoi il reçoit un 400 `invalid` avant que `jsonDecode` n'en
construise rien (`_checkJsonShape`, `messages/json_shape.dart`). La lecture vaut pour tout
JSON qu'un client envoie : le corps typé, celui d'un `Webhook` compris, `request.json()`,
le départ d'un `Upload` (un 400 aussi) et chaque message d'un socket `Subscription`, qui
reçoit alors une trame d'erreur `invalid` sans que le socket ferme. `Response.json()`, qui
relit ce que le serveur a écrit, n'y passe pas, ni la réponse d'une ouverture de socket
refusée que `Subscription` relit, ni la `data` d'un envoi en parties, vérifiée à son
départ et relue de la base. La profondeur protège ce qui lit la valeur ensuite : `jsonDecode` lit toute profondeur sans
récursion, mais `jsonEncode`, `toString` ou un modèle qui la parcourt récursent, et un corps
d'un mébioctet de `[` (un demi-million de niveaux) les fait déborder de leur pile, en plus
d'une trentaine de mébioctets de listes. Le nombre de membres protège la table de hachage :
Dart hache une chaîne de la même façon dans tous les processus, si bien qu'un client calcule
hors ligne des clés qui tombent dans la même case, et chaque membre parcourt alors tous ceux
d'avant. Relevé du 2026-10-24 sur un Mac à puce Apple, en AOT : un corps d'un mébioctet fait
d'objets de 4096 telles clés se décode en 500 ms contre 9 ms pour les mêmes objets aux clés
ordinaires, 93 ms à 1024 membres et 33 ms à 256. À 1000 membres, le pire corps d'un mébioctet
coûte une dizaine de fois un corps ordinaire. Une borne plus basse est écartée : un
dictionnaire de quelques centaines de clés est un corps légitime. Le texte est lu une fois,
ses chaînes sautées, pour de l'ordre du tiers du décodage (même relevé, machine chargée,
donc à refaire au calme).

## Qui peut appeler une route

```dart
class Stats extends Get<void> {
  @override
  AllowedCaller get caller => AllowedCaller.authenticated;
  ...
}
```

Chaque base (`Get`, `Post`…, `Pagination`, `Subscription`) a un getter `caller`, un
`AllowedCaller` qui vaut `anonymous` par défaut et qu'une route redéfinit pour se fermer.
`Endpoints` le vérifie avant tout le reste : le corps n'est pas lu, et `call`, `send` ou
`receive` ne sont pas atteints, pour un appel qui ne le prouve pas, qui reçoit un 401
(`Refusal.unauthenticated`, `{"error":{"kind":"unauthenticated",...}}`).

Ce qui précède l'endpoint vit dans `_Admission` (`http/endpoints/admission.dart`), que
`Endpoints` construit pour chaque appel, dans cet ordre, les deux premiers seulement pour
une route qui n'est pas `anonymous` : le quota des preuves ratées de l'adresse (« Le quota
des preuves ratées »), la preuve de l'appelant, puis la limite de débit de la route. Le quota passe en premier pour qu'une adresse qui l'a épuisé ne fasse
vérifier aucun secret ; la preuve passe avant la limite pour qu'un appelant prouvé soit
compté sur son compte plutôt que sur son adresse.

| `AllowedCaller` | Prouvé par | Appelant enregistré |
| --- | --- | --- |
| `anonymous` | rien | aucun |
| `authenticated` | un `AuthenticatedCaller` qu'un middleware a déjà inscrit dans le `RequestScope`, comme `bearerAuthentication<AuthenticatedCaller>` | celui du middleware |
| `service` | l'en-tête `x-internal-secret`, comparé en temps constant (`sameSecret`) à la variable `INTERNAL_SECRET` ; sans la variable, avec une valeur vide ou sans `Environment` ouvert, rien ne le prouve | `Caller.service` |
| `webhook` | `verify(context)`, que la route redéfinit pour vérifier la signature de l'expéditeur, `false` par défaut | `Caller.webhook` |

La valeur s'appelle `AllowedCaller`. Une route n'en déclare qu'une, ce qui la lit d'un
coup d'œil, au prix d'une seconde classe pour une route ouverte à deux sortes. Elle a une
valeur par défaut, `anonymous` : une route sans `caller` compile et elle est publique,
donc c'est à la relecture de vérifier `caller` sur chaque route qui ne doit pas l'être. La preuve
d'un compte vient d'un middleware d'authentification : celui de la capacité `auth`, que
le serveur généré pose dès qu'un projet déclare un rôle (`backend/capabilities/security/auth/global.md`), ou un middleware du
projet. Être administrateur n'est pas une sorte d'appelant
mais le rôle d'un compte, vérifié dans la route.

## À quel SDK appartient une route

```dart
class Stats extends Get<void> {
  @override
  String? get sdk => 'admin';
  ...
}
```

Chaque base hérite d'`Endpoint` un getter `sdk`, un `String?` qui vaut null par défaut. Il nomme le SDK client
auquel la route appartient : `scribe build` écrit un paquet par nom sous `build/sdk/`, avec les
méthodes de ses routes et les modèles qu'elles emploient, si bien que l'application des
utilisateurs n'emporte ni les méthodes ni les types de la console d'administration. Une
route sans nom va dans le SDK par défaut. Le serveur ne lit jamais ce getter : il ne
change rien à la réponse d'une requête, et `caller` reste ce qui ferme une route. Le nom
est lu dans le source, sans compiler, donc il s'écrit en littéral sur la classe de la
route ; ses règles, la disposition de `build/sdk/` et ce qui a été écarté sont dans
`scribe_cli/sdk.md`. Un `Webhook` ou un `Service` n'a de méthode dans aucun SDK, et le nom
qu'il donnerait ne crée pas de paquet.

## La limite de débit

```dart
class TodoAdd extends Post<NewTodo> {
  @override
  RateLimit? get rateLimit => const RateLimit(
    key: 'todos:write',
    limit: 20,
    window: Duration(minutes: 1),
  );
}
```

Chaque base a un getter `rateLimit`, qui vaut par défaut `Endpoint.defaultRateLimit` : 300
appels par minute et par appelant, nommés d'après la classe de la route (`Live#2` pour une
deuxième classe du même nom), un blocage d'une minute qui double à chaque récidive jusqu'à
quinze minutes, et des appels qui passent quand Valkey ne répond pas. Une route la relève,
la baisse, la partage avec une autre par un `key` commun, ou la retire avec `null`.
`Endpoints` compte l'appel après la preuve de l'appelant et avant la lecture du corps, et
répond 429 avec `Retry-After` au-delà.

`backend/http/rate_limit.md` décrit le limiteur en entier : le seau d'une adresse, les
ports et les pilotes, le mécanisme dans Valkey, la panne, et les tests.

### Le quota des preuves ratées

Une adresse qui rate des preuves est comptée sur `unproven:<adresse>` : 20 échecs par
minute, puis un blocage qui reçoit un 429 **avant** que sa preuve soit lue ; une requête sans
identifiants ne dépense rien. `backend/http/rate_limit.md`, « Le quota des preuves
ratées », dit qui interroge le quota, ce qui compte et ce qui ne compte pas.

## Une lecture qui n'a pas changé

La réponse `200` en JSON d'un `GET`, la valeur d'un `Ok`, porte un `ETag`, le SHA-256 de
son corps entre guillemets (`Endpoints._conditional`). Un `GET` qui présente le même dans
`If-None-Match`, faible ou non (ou `*`), reçoit un `304` sans corps, avec le même `ETag` : une page de
liste relue à chaque retour sur un écran coûte un statut au lieu de tout le corps, que le
client garde. Le corps est quand même calculé, puisque l'empreinte en dépend : le gain
est sur le réseau, pas sur le serveur. Deux instances donnent le même `ETag`, puisqu'il
ne dépend que des octets. Une `Response` écrite par la route, un texte, un fichier ou un
flux comme des événements serveur, n'en reçoit pas : un flux ne se lit pas en entier
pour être haché. Un `ETag` faible ou une date de dernière modification ont été écartés,
puisque scribe ne sait pas quand la donnée d'une route a changé, seulement ce qu'elle
répond. La réponse étiquetée garde chaque valeur de chaque en-tête : deux `Set-Cookie`
d'un `Ok` restent deux cookies, alors que leurs valeurs jointes par une virgule n'en
feraient qu'un, illisible.

Le corps à hacher, comme celui qu'une clé d'idempotence garde et la réponse que le relais
d'alchemy recopie, se rassemble dans un `BytesBuilder(copy: false)`, qui garde chaque
morceau sans le recopier : 0,17 ms pour un corps d'un mégaoctet, contre 10,9 ms pour une
liste d'entiers allongée morceau par morceau (relevé du 2026-10-17, Mac à puce Apple, en
natif).

## La clé d'idempotence d'une écriture

Un client qui a envoyé une écriture et perdu sa réponse, à une connexion coupée ou un
délai dépassé, ne sait pas si elle a eu lieu, et la renvoyer créerait une seconde
commande. Une écriture (`POST`, `PUT`, `PATCH`, `DELETE`, hors `Webhook`, qui a son
propre registre) qui porte l'en-tête `Idempotency-Key` passe donc par
`_IdempotencyLedger` (`endpoints/idempotency.dart`), après l'admission, si bien que
l'authentification et la limite de débit s'appliquent toujours :

- le premier envoi prend la clé dans Valkey (`SET NX`, cinq minutes), lance la route et
  garde sa réponse un jour, statut, en-têtes sauf `Set-Cookie` et corps ;
- un envoi suivant de la même clé reçoit cette réponse telle quelle, avec
  `Idempotent-Replayed: true`, sans que la route tourne ;
- un envoi pendant que le premier tourne reçoit un 409 (« being handled »), et une clé
  renvoyée avec un autre corps un 409 aussi, le corps comparé par le SHA-256 de ses
  octets quel que soit son type : il est lu en entier dans le `maxBodyBytes` et le
  `bodyTimeout` de la route, puis rendu à la route par la requête elle-même
  (`Request._holdBody`), et non par une copie du contexte, qu'un `TestRequestContext`,
  un double, ne permet pas, si bien qu'un envoi qui porte la clé garde son corps en mémoire,
  jusqu'à cette borne, avant que la route tourne. Ne comparer que les corps de texte
  est écarté : deux fichiers différents envoyés sous la même clé recevraient la réponse
  du premier. Un corps qu'un middleware a déjà lu en texte est haché comme ce texte en
  UTF-8 ;
- une réponse de 500 ou plus, de plus de 1 Mio, ou dont la longueur n'est pas connue
  d'avance, un flux comme des événements serveur ou un export, est oubliée : l'envoi
  suivant relance la route. Un flux part tel qu'il vient, sans être rassemblé : le garder
  demanderait de le tenir entier en mémoire avant le premier octet envoyé, sans borne, et
  un flux qui ne finit pas tiendrait la requête pour toujours ;
- une réponse marquée `Cache-Control: no-store` (la directive lue parmi les autres, sans
  égard à la casse) n'est jamais gardée, et une entrée qui la porterait n'est jamais
  rejouée : elle est oubliée et la route tourne comme pour un premier envoi. Une telle
  réponse porte un secret, les jetons d'un rafraîchissement par exemple : gardée, elle
  dormirait un jour en clair dans Valkey ; rejouée, elle rendrait les jetons d'un jeton
  de rafraîchissement déjà tourné à qui renvoie l'ancien avec sa clé, sans que la route
  voie la réutilisation qui ferme la session (test de l'exemple « closes the session when
  an old refresh token comes back under the Idempotency-Key it was first sent with »). Parmi les réponses que scribe écrit
  lui-même sous `Endpoints`, seule celle du départ d'un `Upload` porte un secret, son
  jeton, et elle pose `no-store` (`endpoints/upload.md`) ; une route qui rend un secret,
  des jetons de session par exemple, le pose elle-même, comme les routes
  d'authentification de l'exemple. Une liste de routes exclues ou un réglage
  par route sont écartés : ils demanderaient au projet de penser à chaque route qui rend
  un secret, alors que `no-store` est déjà ce qu'il pose pour qu'aucun cache ne la garde ;
- la réponse envoyée et celle rejouée gardent chaque valeur de chaque en-tête, si bien que
  deux `Set-Cookie` restent deux cookies au premier envoi, et qu'un en-tête répété, comme
  `Link`, revient avec toutes ses valeurs ;
- une clé vide ou de plus de 255 caractères est refusée en 400.

La clé Valkey est `<prefix>scribe:idempotency:<SHA-256>`, après le `prefix` de
`VALKEY_URL`, de l'appelant (le compte prouvé, sinon l'adresse, celle de bouclage pour une
requête qu'aucun serveur n'a reçue, comme un `TestRequestContext`), de la méthode, du chemin avec sa query et de la clé envoyée : un client ne
lit jamais la réponse d'un autre, et une clé réutilisée sur une autre route la lance. La
clé, les deux textes de l'entrée et leur lecture sont écrits par `engine-services`
(`IdempotencyKeys`, `.claude/scribe/core/services.md`, « L'idempotence »), les mêmes pour
chaque instance de la flotte, et prendre une clé déjà tenue relit son
entrée dans le même appel.
Sans Valkey (`Valkey.isOpen` faux), l'en-tête n'est pas lu et chaque envoi lance la
route : un projet qui veut cette garantie ouvre Valkey. Un registre en mémoire a été
écarté, puisqu'avec plusieurs isolates ou plusieurs instances deux envois de la même clé
ne le verraient pas. Le SDK envoie une clé tirée pour chaque écriture
(`scribe_cli/sdk.md`).

## Les routes des services

```dart
class TodoPurge extends Service<void> {
  @override
  Future<Result> call(RequestContext<void> context) async { ... }
}
```

Une route `Service<T>` répond à `POST`, avec `caller` fixé à `AllowedCaller.service`
(`@nonVirtual`) : seule une requête qui porte le secret de `INTERNAL_SECRET` dans
`x-internal-secret`, comparé en temps constant, l'atteint ; toute autre reçoit un 401
avant le décodage du corps, et `context.caller` vaut `Caller.service` dans `call`. La
route n'écrit rien pour cela, à la différence d'un `Webhook`, dont chaque expéditeur
signe à sa façon. `AllowedCaller.service` reste disponible sur les autres bases, pour une
lecture qu'un service fait en `GET`.

## Les listes paginées

```dart
// routes/todos/index.dart, GET /todos?size=20&after=...
class TodoList extends Pagination<Todo> {
  @override
  Future<CursorPage<Todo>> call(PaginationContext context) {
    return Database.todos.all.order((t) => t.createdAt).pageAfter(context.page);
  }
}
```

Une route `Pagination<T>` répond à `GET` par une liste lue page par page, par curseur.
scribe lit `?after=` et `?size=` avant `call`, refuse en 400 une taille hors de 1 à
`maxSize`, un curseur trop long pour être l'un des siens ou une requête qui ne se décode pas en UTF-8, et passe la `CursorRequest`
vérifiée dans `PaginationContext.page`. `call` rend une `CursorPage<T>`, le plus souvent
celle de `pageAfter` d'une requête de table, et scribe l'écrit en JSON :
`{"items": [...], "pagination": {"next": "..."}}`, `next` valant null sur la dernière
page. Une route règle ses tailles en redéfinissant `defaultSize` (20) et `maxSize` (100).
Le curseur a été préféré au décalage (`?offset=`) : il reste sur sa ligne quand des lignes
s'ajoutent avant elle, si bien qu'une page ne répète ni ne saute de ligne, et la millième
page coûte autant que la première. `call` rend la page plutôt qu'un `Result` pour que le
type `T` serve et que la forme JSON soit la même sur toutes les listes ; un refus passe
par un `Refusal` levé.

Pour que `Pagination` ait sa propre signature de `call`, `Endpoint<T>` ne fixe que la
méthode HTTP et une méthode privée `_run(RequestContext)` qui construit le contexte de la
base puis appelle la méthode qu'une route redéfinit. Les sept bases de méthode, `Webhook` et
`Service` héritent de `_BodyEndpoint<T>`, qui déclare `call(RequestContext<T>)` et décode le
corps ; `Pagination` lit la page ; `Subscription` ouvre le WebSocket et n'a pas de `call` à
redéfinir ; `Upload` suit son protocole. Une classe ne peut hériter d'`Endpoint` directement, puisqu'elle ne peut pas
implémenter `_run` hors de la bibliothèque : elle passe par l'une des bases.
