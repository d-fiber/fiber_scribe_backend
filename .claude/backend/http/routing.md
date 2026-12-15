# Le routage

Un serveur de scribe n'a qu'une façon de router : la table du moteur. Le serveur généré
comme un serveur écrit à la main déclare des `ScribeRoute` et les sert par une
`RouteTable` (« La table des routes »).

`Router` et `Cascade` ont été retirés. `Router` compilait ses motifs en `RegExp` de Dart,
qui n'est pas le moteur d'expressions de Rust : un `(?=…)` ou un `\p{…}` y changeait de
sens ou de validité, si bien qu'une route d'un `Router` pouvait répondre en Dart sur un
chemin que le moteur, ou un autre langage, refuse ou lit autrement. La table, elle, matche
par les motifs compilés du moteur, la même règle pour une requête du moteur, une requête
construite en mémoire et le client d'un autre langage. `Cascade` ne servait plus que la
réserve d'alchemy et des tests ; un handler qui en essaie un autre après un 404 l'écrit en
trois lignes.

Une route GET répond aussi à HEAD, avec un corps vide : la réponse garde le
`content-length` que GET enverrait, et une réponse en flux n'en reçoit aucun, ni de
`Transfer-Encoding` (`_headOf`, `Endpoints`, `backend/http/global.md`, « Les
messages »). La RFC 9110 (§ 8.6) interdit à un HEAD d'annoncer une autre longueur que celle
de GET : un `content-length` mis à zéro tromperait les caches et les outils qui mesurent
une ressource par HEAD. Les mesures par route sont celles du moteur
(`backend/process/metrics.md`).

`RouteTable.routeNotFound` et `RouteTable.methodNotAllowed` sont des `_FixedResponse`, qui
refabriquent leur corps à chaque lecture, puisqu'un corps ne se lit qu'une fois ; le statut
et les en-têtes sont ceux construits une fois. Le corps du premier est celui du 404 du
moteur, `{"error":{"kind":"missing","message":"Route not found."}}`, en JSON, et celui du
second celui de son 405 : `missingAnswer` et `methodNotAllowedAnswer` (internes,
`messages/response.dart`) donnent les mêmes corps, en une seule instance, aux sondes, à la
lecture des mesures et à la réserve d'alchemy, si bien qu'un client lit le même refus quel
que soit celui qui l'écrit. Un handler qui rend `RouteTable.routeNotFound` lui-même reçoit
le 404 du moteur (`EngineDispatch`).

`RequestContext` porte son propre état (`_ContextState`, `context_state.dart`) : les
paramètres de la route, ceux de son dossier, et les valeurs fournies par `provide`, dans
une chaîne liée dont la clé est le type lui-même. Une route ou un `provide` font un nouvel
état qui pointe vers l'ancien, sans rien copier, et aucun ne construit de requête neuve :
la nouvelle `Request` lit la même source (`_RequestSource`, `backend/http/global.md`,
« Les messages »). Le dossier d'une route note seulement dans la `Request` le chemin qu'il
a pris (`_handlerPath`, qui finit par une barre sauf s'il est le chemin entier), et la
table lit son chemin dans le chemin demandé (`_routingPath`) ; `Request.url` se calcule à
la première lecture. Un paramètre `a:b` arrive donc `a:b` à tout niveau. Un `provide`
partage la même `Request`, si bien qu'un corps lu par un middleware reste lisible pour la
route.

alchemy sert ses pages sous `/_alchemy` par `mountedAt` (interne, `route_table.dart`), qui
retire le préfixe de `Request.url` comme le dossier d'une route, puis passe au projet ce
qu'elle ne sert pas (un 404 ou un 405).

## La table des routes

Le serveur généré sert une liste plate de
`ScribeRoute` (`routing/route_table.dart`), une par fichier de `routes/` et deux pour
l'`index.dart` d'un dossier (`/users` et `/users/`), par une `RouteTable`
(`scribe_cli/templates.md`, « Le serveur généré »). C'est la forme dont le moteur route,
un motif par route et rien d'imbriqué : la même liste est passée au moteur, une
`EngineRoute` par méthode de chaque route, et le moteur rend à chaque requête le numéro de sa route et ses
paramètres (`backend/http/server.md`, « Le serveur sur le moteur »). La `RouteTable`
matche la même liste par les motifs compilés du moteur (`RoutePaths` de
`package:engine/engine.dart`, `.claude/scribe/core/services.md`, « Le routage d'un
chemin »), pour une requête construite en mémoire, celle d'un test, ou servie par la route
de repli d'un serveur écrit à la main.

Une `ScribeRoute` porte son motif entier, le chemin de son dossier (`folder`), ses
middlewares, le plus extérieur d'abord, et l'`Endpoints` de son fichier. Le motif suit la
syntaxe du moteur, qui le lit lui-même (`routePatternNames`, sur `scribe/core/engine/src/routing/pattern.rs` et `syntax.rs`) :
`<nom>` prend un segment non vide sans `/`, `<nom|expression>` ce que prend l'expression,
`<reste|.*>` la fin du chemin, vide comprise ; un nom est une lettre ASCII ou `_` suivie de
lettres, de chiffres et de `_`, et ne sert qu'une fois ; une expression ne capture aucun
groupe, et peut porter des `<` et `>` équilibrés. Un motif que le moteur refuserait lève
une `ArgumentError` à la construction de la route, si bien que le serveur s'arrête avant
d'écouter, comme le moteur ; un dossier nommé `[user-id]` est donc refusé. Une expression
s'exécute en Rust dans les deux cas, si bien qu'une requête du moteur et une requête
construite en mémoire trouvent la même route.

La table cherche d'abord le chemin parmi les routes sans paramètre, puis essaie les
routes à paramètres dans l'ordre de la liste, que `scribe` écrit de la plus précise à la
moins précise : c'est l'ordre du moteur (`engine/src/routing/paths.rs`), sans la méthode,
puisque chaque route répond à toutes et que son `Endpoints` répond 405 avec `Allow` aux
autres. Deux routes au même motif sont refusées, comme par le moteur. Une méthode hors de
`HttpMethod` reçoit `RouteTable.methodNotAllowed`, un chemin qu'aucune route ne sert
`RouteTable.routeNotFound`.

La route qui répond reçoit la requête déplacée sous son dossier : `Request.url` commence après le dossier, les paramètres du dossier sont dans
`RequestContext.mountedParams` et ceux du fichier dans `Request.params`, et
`context.param` lit les deux. La part du chemin que prend le dossier est faite d'autant de
segments qu'il en a, chaque paramètre d'un dossier ne prenant qu'un segment. Le motif de
la route est celui sous lequel le moteur la compte : `/users` et `/users/` sont deux
séries pour l'index d'un dossier.

Les middlewares d'une route s'exécutent une fois par requête, pour la route qui répond
seulement, le global compris : ni une requête qui finit dans un dossier plus profond ni
un chemin qu'aucune route ne sert ne passent par le middleware d'un dossier, si bien
qu'un `_middleware.dart` qui authentifie ne répond pas 401 à un chemin qui n'existe pas,
qui reçoit le 404. Les
tests de `test/src/http/routing/route_table_test.dart` couvrent l'ordre, le déplacement
sous le dossier, les middlewares, les motifs du moteur et leurs refus, et
`test/src/server/generated_shape_test.dart` la forme qu'écrit `scribe`.

## Les mesures du chemin d'une requête

Sur une machine partagée, le débit du banc (`bench/`, `bench.md`) varie du simple au double
d'un passage à l'autre. Le travail propre à scribe se mesure donc en processus : un serveur
compilé en natif reçoit des requêtes construites en mémoire, une à la fois, et le temps par
requête est le minimum de onze passages de 5 000 requêtes, versions alternées. Les relevés
de cette méthode datent du 2026-10-09, sur un Mac à puce Apple, Dart 3.12.2, sur un serveur
bâti d'un routeur à montages retiré depuis, et sont à refaire sur la table du moteur. Trois choix en
restent, chacun sans copie ni travail par requête : un `Endpoint.defaultRateLimit` gardé dans
un `Expando` et une `_Admission` qui va droit à la limite pour une route `anonymous`
(0,9 µs de moins par requête), le texte d'un corps gardé dans la `Request` et un
`Content-Type` sans `;` qui n'est pas analysé à la recherche d'un charset (1,4 µs de moins
sur un `POST` JSON typé de 15,6 µs), et la chaîne liée de `_ContextState`.
