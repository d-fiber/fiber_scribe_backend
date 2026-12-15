# Le HTTP, la famille `http/`

`lib/src/http/` porte ce qui sert une requête, publié par `package:fiber_scribe_backend/http.dart` :
`runtime.dart`, une seule bibliothèque dont les `part` vivent dans ses sous-dossiers,
puis les bibliothèques à part que `backend/global.md` énumère (« Le rangement »). Chaque
sous-dossier qui a de quoi remplir un fichier a le sien :

| Dossier | Fichier |
| --- | --- |
| `messages/` | pas de fichier à lui : la structure des messages est ci-dessous (« La structure du runtime » et « Les messages »), la lecture d'un corps dans `backend/http/endpoints/global.md`, « Les corps typés » |
| `context/` | `backend/http/context.md` |
| `endpoints/` | `backend/http/endpoints/global.md`, puis `webhook.md`, `subscription.md` et `upload.md` à côté de lui |
| `routing/` | `backend/http/routing.md` |
| `middleware/` | pas de fichier à lui : `requestScope()` est dans `backend/http/context.md`, le corps qu'il vide dans `backend/http/endpoints/global.md`, « Les corps typés », `requestLogger` et la clé de `provide` ci-dessous (« Les choix du runtime »), `trusted_origins.dart`, que `cookieAuthentication` lit, dans « Les protections du moteur » |
| `engine/` (et `lib/src/server/`) | `backend/http/server.md` |
| `health/` | `backend/http/health.md` |
| `metrics/` | `backend/process/metrics.md`, avec le registre qu'il lit |
| `auth/` | `backend/http/auth.md` |
| `rate_limit/` | `backend/http/rate_limit.md` |
| `web_socket/` | `backend/http/web_socket.md` |
| `alchemy/` | `alchemy.md` |

## La structure du runtime

Deux familles portent la structure, privées, si bien que la surface publique n'en montre
rien :

- **`_MessageBody`**, un mixin que `Request` et `Response` partagent : `bytes()`,
  `body()` (lu une fois et gardé), `formData()` et `json()`. Chaque classe ne fournit
  que l'accès à son corps et l'endroit où garder le texte lu, un champ à elle
  (`_keptText`) : celui de la `Response`, qu'une copie au même corps reprend, celui de
  la `Request`, que reprennent les requêtes qu'en tire un routeur.
  `_FixedResponse` redéfinit `body()` et `bytes()`, et son corps, pour le refabriquer
  à chaque lecture.
- **`_Headers`** (`messages/headers.dart`) : les en-têtes d'un message, par un nom dont
  la casse ne compte pas, chacun avec toutes ses valeurs, et `single`, leurs valeurs
  jointes par des virgules, construit à la première lecture. `_framed` complète les
  en-têtes de ce que le corps dit de lui-même, sa longueur quand ses octets sont connus
  d'avance et le jeu de caractères d'un texte qui n'est pas de l'ASCII pur, si bien
  qu'une route lit, dès qu'elle construit un message, les en-têtes avec lesquels il part ;
  un flux n'ajoute rien, et c'est au moteur de le découper.
  `_changedHeaders` est la copie de `copyWith` : une valeur remplace l'en-tête de son
  nom, nul le retire, quelle que soit la casse du nom.
- **`_Body`** (`messages/body.dart`) : un corps lu une fois, ses octets connus d'avance
  (un texte, des octets, rien) ou un flux, avec sa longueur quand il la connaît et le
  jeu de caractères de son texte. `_Body.unannounced` est le corps vide, sans longueur,
  de la réponse à un `HEAD`. Un texte est de l'ASCII pur quand son encodage
  UTF-8 compte autant d'octets que de caractères, puisque tout autre caractère en prend
  deux ou trois : relire chaque octet en plus coûterait le quart de l'encodage (1,0 à 1,9 ms
  sur 5,4 à 6,2 ms pour un texte d'un mébioctet, relevé du 2026-10-24, binaire AOT).
- **`_RequestSource`** (`messages/request_source.dart`), classe scellée de ce qu'une
  `Request` lit du message du client : la méthode, l'adresse demandée, les en-têtes, la
  longueur déclarée, si un corps vient, le corps lu une fois, la connexion du client, et
  `changed`, la copie aux en-têtes ou au corps changés. `_MemorySource` est celle d'une
  requête construite en mémoire, par un test, `TestRequestContext` ou `copyWith` ; elle
  vérifie ce qu'un serveur aurait lu (une méthode non vide, une adresse absolue sans
  fragment, qui s'analyse). `_EngineSource`
  (`engine/engine_bridge.dart`) donne les mêmes membres depuis la tête et le corps
  d'une `EngineRequest` : l'adresse refaite du schéma, de l'hôte et du chemin que le
  moteur a lus, encodés en pourcentage, les en-têtes dans leur ordre, les cookies qu'un
  client envoie en HTTP/2 dans plusieurs champs joints par `; ` en un seul (RFC 9113,
  § 8.2.3), comme un seul champ les porterait, la connexion lue dans l'adresse du pair,
  et le corps lu une fois par `EngineRequest.body()`, dont un échec du moteur devient le
  refus de scribe : 413 pour un corps trop gros, 400 pour un corps en retard ou coupé.
  Une requête HTTP/2 sans `Content-Length` est tenue pour porter un corps, que le
  moteur peut lui avoir remis avec la tête sans le dire. Ce que le routage ajoute, les
  paramètres, la part du chemin que les montages ont prise, la borne et l'échéance du
  corps, reste dans la `Request`.

Le moteur écrit une `Response` par `_answerOnEngine` : un corps dont les octets sont
connus part en un appel (`_Body.takeBytes`), un flux par un `EngineBodySink`, chaque
morceau attendant la place, et rompu s'il échoue : un événement envoyé par le serveur part
donc tout de suite, si bien que `Response.stream` n'a pas de réglage de tampon. La longueur
que `_framed` a calculée est retirée, puisque le moteur découpe chaque réponse lui-même et
refuse d'un 500 un en-tête de découpage posé par l'hôte, sauf sur la réponse à un `HEAD`.
Une réponse qui ne nomme pas de type part en `text/plain; charset=utf-8`. Un en-tête que le
moteur refuserait, un statut hors de 200 à 599, ou un corps lu avant par du code qui n'en a
pas gardé le texte, répondent 500 avec la raison au journal.

La réponse à un `HEAD` (`_headOf`) garde tous les en-têtes de celle du `GET`, sa longueur
comprise quand elle en a une, et n'ajoute aucun en-tête de découpage : un
`Transfer-Encoding` posé par scribe ferait tomber chaque `HEAD` d'une route en flux. Le test
`sets no framing header itself on a streamed answer`
(`test/src/http/messages/framing_test.dart`) le vérifie, par `Endpoints` et par le routeur.

## Les protections du moteur

Ce qu'un navigateur demande à un serveur, le moteur de `scribe/core/` le donne à chaque
route avant que Dart ne la voie (`.claude/scribe/core/engine.md`), réglé par
l'environnement ou pas du tout, pour qu'un projet ne change que des adresses en changeant
d'hébergeur. `ScribeServer` lit ces réglages au démarrage (`ServerBoot._engineSettings`,
`server/scribe_server.dart`) et les passe au moteur ; aucune de ces protections n'a de
middleware en Dart. Écrites une fois en Rust, elles vaudraient telles quelles pour le runtime
d'un autre langage.

**CORS.** `CORS_ORIGINS` liste les origines dont les pages appellent les routes avec les
cookies de leur utilisateur, et aucune autre. La liste est une adresse du déploiement,
comme celle de la base : elle se lit dans l'environnement, une fois, au démarrage. Une
entrée qui n'est pas une origine, `*`, `null`, une adresse avec un chemin ou un autre
schéma que `http` et `https`, arrête le démarrage : un joker donnerait les cookies de
chaque utilisateur à n'importe quel site. Le moteur ramène chaque entrée à la forme
qu'écrit un navigateur et la compare exactement à `Origin`. Un préflight d'une origine
listée reçoit 204 sans atteindre Dart ; il n'est accordé que pour une méthode qu'une route
sert sur ce chemin avec CORS, si bien qu'un chemin qu'aucune route ne sert, une méthode
qu'elle ne sert pas ou une route réservée (`/_health`, `/_metrics`, `/_alchemy`) reçoivent
403, comme une autre origine. La réponse d'une route à une origine listée porte
l'origine, les cookies permis et les en-têtes lisibles, et toutes portent `Vary: Origin`.
Sans la variable, CORS est éteint. CORS décide de ce qu'une page lit, pas de ce que le
serveur fait : un formulaire d'un autre site envoie toujours son `POST`, et c'est
`cookieAuthentication`, qui lit la même liste par `TrustedOrigins`
(`middleware/trusted_origins.dart`, chaque entrée lue par la règle du moteur,
`trustedOrigin`), qui le refuse quand un cookie prouverait l'utilisateur
(`backend/http/auth.md`, « Les requêtes d'un autre site »).

**Les en-têtes de sécurité.** Chaque réponse d'une route porte
`X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY`
et une `Content-Security-Policy` qui n'autorise rien,
`default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'`, plus
`Strict-Transport-Security: max-age=31536000` quand la requête est arrivée en HTTPS, par
TLS ou derrière les mandataires que compte `TRUSTED_PROXY_HOPS`. Une réponse qui pose
l'un de ces en-têtes garde le sien : une route qui sert une page pose sa propre politique.
Les routes réservées n'ont pas la politique de contenu, que
les pages d'alchemy et celles d'un projet, qui chargent des scripts, ne supporteraient
pas ; toute réponse porte `X-Content-Type-Options`, `X-Frame-Options: SAMEORIGIN` quand
elle n'en a pas, et `X-XSS-Protection: 0`, qui éteint un filtre disparu des navigateurs
actuels et qu'une page tierce sait détourner là où il reste. `includeSubDomains` est
écarté : il imposerait HTTPS à tous les autres sites du domaine.

**L'échéance d'une route.** Le moteur répond 503 à une requête que sa route n'a pas
rendue dans son échéance, et le journalise : une route qui attend un service bloqué
tiendrait sinon sa connexion et sa mémoire aussi longtemps que le service le voudrait.
L'échéance d'une route est le `Endpoint.deadline` de sa classe, ou
`defaultRequestDeadline` (`endpoints/endpoint.dart`), trente secondes, relevé au
`bodyTimeout` de la route quand il est plus long (`engineRoutesOf`,
`engine/engine_serve.dart`), si bien qu'une route qui attend un gros envoi cinq minutes
n'est pas coupée à trente secondes. Trente secondes valent `Request.defaultBodyTimeout` et
restent sous la minute après laquelle nginx et les équilibreurs d'AWS abandonnent, si
bien que le client lit le refus de scribe plutôt que le leur. L'échéance compte depuis
l'arrivée, lecture du corps comprise, et se fixe par route au démarrage : un dossier ne la
change pas pour ses routes. Un délai nul ou négatif fait lever `Endpoints` à sa
construction. Le travail d'une route en retard n'est pas arrêté, Dart n'arrêtant pas un
futur de l'extérieur, et garde sa place sous le plafond jusqu'à ce qu'il se règle.

**Le plafond.** Au-delà de `MAX_CONCURRENT_REQUESTS` requêtes en cours par isolate, 1024
par défaut, le moteur répond 503 avec `Retry-After: 1` sans attendre le corps ni toucher
Dart (`backend/http/server.md`, « Ce que le serveur lit »). Il lit et jette lui-même,
dans ses bornes, le corps qu'une route n'a pas lu.

Ce qui reste en Dart autour de chaque route, posé par `ScribeServer` (`ServerBoot.protection`) :
`requestScope()`, `refusedSocketOpenings()`, puis l'authentification de `auth` quand un
rôle est déclaré, et `requestLogger()` quand le projet le monte. Un chemin qu'aucune route
ne sert et une méthode qu'une route ne sert pas reçoivent le corps JSON du moteur,
`{"error":{"kind":"missing","message":"Route not found."}}` ou
`{"error":{"kind":"methodNotAllowed",...}}` ; `RouteTable.routeNotFound`,
`RouteTable.methodNotAllowed`, le 405 d'`Endpoints`, les sondes de `/_health` et la lecture
de `/_metrics` répondent les mêmes corps, si bien que le client et le SDK lisent un seul
refus quel que soit celui qui l'écrit.

## Les choix du runtime

Chacun ferme un cas qui échouerait sans rien dire, et aucun ne change ce que voit une
route qui marche.

- **`copyWith` avec un autre corps oublie le corps déjà lu.** Sans cela, un
  middleware qui lit le corps d'une réponse puis le remplace par `copyWith(body: ...)`
  laisserait le texte lu dans la copie, et le middleware suivant relirait l'ancien
  texte. Une copie au même corps partage ce corps, qui ne se lit qu'une fois entre les
  deux, et garde le texte lu.
- **`Response.json` garde un `Content-Type` fourni quelle que soit sa casse.** Un
  `Content-type` ou un `CONTENT-TYPE` posé par la route n'est pas remplacé par
  `application/json`.
- **`mountedParams` ne contient pas `__path`**, le paramètre interne par lequel `mount`
  capture la fin du chemin.
- **Un formulaire se lit dans le kit de `scribe/core`** (`.claude/scribe/core/kit.md`,
  « Les formulaires ») : `parseFormData` (`messages/forms.dart`) demande au kit si le
  type de contenu est un formulaire et où est sa limite, lit un corps URL-encodé par lui,
  et lui passe un corps multipart morceau par morceau. Chaque partie est bornée là-bas, son en-tête à 16 Kio,
  un champ texte à 1 Mio, un formulaire à 1000 parties, un formulaire URL-encodé à 1000
  noms, et un dépassement donne une `Refusal.tooLarge`, un 413. Un multipart sans
  `boundary`, une partie sans `name`, un corps hors du format ou coupé avant sa limite de
  fin lèvent une `FormatException` qui le dit.
  Les octets d'un fichier restent les morceaux qui les ont portés, gardés jusqu'à ce que
  la route les lise, dans la borne de corps de la route : `formData()` ne rend le
  formulaire qu'une fois le corps lu, champs et fichiers compris.
- **Le moteur n'écrit pas d'en-tête `X-Powered-By` par défaut.** Il dirait à un scanner
  quel framework viser, et n'apprend rien d'utile à un client ; `poweredByHeader` le
  pose pour qui le veut.
- **Une réponse dont le moteur refuserait un en-tête répond 500 tout de suite, son nom
  au journal.** Le moteur refuse un nom vide ou hors des caractères d'un jeton, une valeur
  qui porte un octet hors de l'ASCII visible, de l'espace et de la tabulation (un saut de
  ligne, qui couperait la réponse en deux, un NUL, un DEL, ou une lettre comme `é` dans un
  nom de fichier ou une redirection), et les en-têtes qui découpent le message ou gèrent la
  connexion (`Transfer-Encoding`, `Connection`, `Keep-Alive`, `Upgrade`, `TE`, `Trailer`,
  `Proxy-Connection`, `_framing`), qu'il écrit lui-même. Il répondrait 500 sans rien dire au
  journal de scribe, et la liaison lève sur une valeur qui porte un DEL, si bien que la
  requête resterait sans réponse jusqu'à son échéance (test `names in the log every header
  the engine refuses`, `serve_test.dart`). `_answerOnEngine` lit donc chaque en-tête une
  fois avant (`_unsendableHeader`, `engine/serve.dart`), répond 500 sans rien dire de
  l'en-tête au client, et journalise son nom, si bien qu'une route qui recopie un paramètre
  dans un en-tête se trouve au journal. La lecture coûte 0,3 µs pour une réponse de trois
  en-têtes (relevé du 2026-10-09, en natif).
- **`requestLogger` masque les secrets d'une requête**, qui porte souvent un secret qu'un
  client ne peut pas mettre dans un en-tête, comme le jeton d'un WebSocket ouvert par un
  navigateur. Sans `logger`, la ligne part dans le journal de scribe, en JSON comme toute
  autre ligne : une ligne de texte au milieu du journal serait illisible pour une plateforme
  qui le lit en JSON (`backend/process/logging.md`, « Ce qui n'est jamais écrit »). Le
  journal d'accès du moteur reste éteint (`accessLog: false`), puisque celui de scribe porte
  l'identifiant et la trace de la requête.
- **`hotReload` recharge `routes/`** (`backend/http/server.md`, « Le rechargement à chaud »).
- **Deux types de même nom, venus de deux bibliothèques, ne se masquent pas dans
  `provide`.** Une clé faite du nom du type (`'$T'`) laisserait un `provider<Token>`
  d'un paquet cacher celui d'un autre ; scribe prend le type lui-même pour
  clé ; le test `two types of the same name from two libraries stay apart` le couvre.

`Request.json()` et `Response.json()` rendent `Future<dynamic>`, et non
`Future<Object?>` : une route qui indexe directement le résultat,
`(await request.json())['name']`, ne compilerait pas.
