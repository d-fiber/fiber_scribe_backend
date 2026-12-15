# Les WebSockets

`Subscription` ouvre ses sockets par `subscriptionUpgrade`, le cousin interne de
`webSocketHandler` ; une route qui veut le canal brut, sans les trames de `Subscription`,
rend elle-même la `Response` de `webSocketHandler`.

La montée vit dans `lib/src/http/web_socket/upgrade.dart` et s'importe avec
`package:fiber_scribe_backend/fiber_scribe_backend.dart` :
`webSocketHandler(onConnection, {protocols, allowedOrigins, pingInterval, maxMessageBytes})`,
dont `onConnection` reçoit un `RouteSocket` (`route_socket.dart`). Sans `protocols`, le
gestionnaire convient de `scribe` quand le client l'offre, comme `Subscription` : un
navigateur qui porte son jeton comme sous-protocole `bearer.<jeton>` (`backend/http/auth.md`)
offre `scribe` à côté, et refuse une montée dont la réponse ne nomme aucun des
sous-protocoles demandés. Renvoyer `bearer.<jeton>` lui-même est écarté : un en-tête de
réponse peut finir dans le journal d'un mandataire, et le jeton n'en sort jamais.

La vérification des en-têtes, la règle d'origine et le choix du sous-protocole sont ceux du
moteur (`webSocketOpening`, `webSocketOriginAdmitted` et `webSocketProtocol` de
`package:engine/engine.dart`, `.claude/scribe/core/engine.md`, « Les WebSockets ») : un
`webSocketHandler` et une `Subscription` refusent et ouvrent les mêmes montées. Une requête
qui n'est pas une montée reçoit 404 ; une montée fautive, une méthode autre que `GET`, un
`Connection` sans `upgrade` ou une version autre que 13 compris, reçoit 400 ; le
sous-protocole est le premier de `protocols`, dans leur ordre, que le client offre. Ces
refus sont des pages HTML (`_response`, `upgrade.dart`) ; sur une `Subscription`, le moteur
les répond en JSON avant scribe. Une requête construite en mémoire, qu'aucun moteur n'a
reçue, n'a pas de connexion à monter et reçoit 400 (`no connection to upgrade`). Quand le
serveur s'arrête, chaque socket encore ouvert se ferme en 4503,
`Subscription.goingAwayCode` (`backend/http/server.md`, « L'arrêt »).

## Le type d'un socket

`RouteSocket` est une classe finale qui enveloppe le socket que le moteur a accepté
(`EngineSocket`) :

| Membre | Ce qu'il est |
| --- | --- |
| `protocol` | le sous-protocole convenu, ou null |
| `messages` | les messages du client, un `String` pour du texte, un `Uint8List` pour du binaire ; le flux finit à la fermeture |
| `send(message)` | envoie un `String` en texte, une liste d'octets en binaire ; rien après la fermeture |
| `close([code, reason])` | ferme, en 1000 sans code |
| `done` | se termine à la fermeture, quel que soit le côté |

scribe accepte le socket que le moteur a vérifié (`EngineRequest.acceptWebSocket`,
`engineRouteSocket`) avec les bornes du gestionnaire : `pingInterval`, `maxMessageBytes`
et, pour `Subscription`, `maxBufferedBytes` en `maxQueuedBytes`. La montée lève ensuite
une `WebSocketAccepted` (`route_socket.dart`, interne), que `requestScope()`,
`requestLogger()` et `Subscription` laissent passer et que `EngineDispatch` lit comme une
requête qui a répondu d'elle-même ; une `WebSocketAccepted` levée sans socket accepté
reçoit 500. Un membre interne sert `Subscription` : `sendUtf8Text`, qui envoie une trame
déjà encodée et rend faux quand les octets en attente dépasseraient la borne. Une classe
scellée à plusieurs sources est écartée : le moteur est la seule, et une hiérarchie pour
une seule implémentation ne ferait qu'ajouter une indirection.

Un type à soi plutôt que le `WebSocketChannel` de `web_socket_channel` : le moteur donne un
`EngineSocket`, et un canal construit par-dessus garderait la dépendance pour cinq membres. `scribe` ne dépend donc pas de `web_socket_channel` ;
le SDK client généré, lui, garde la sienne (`scribe_cli/sdk.md`). Un `send` qui trouve la
file pleine (1024 messages que le client n'a pas pris) ferme le socket en 4408 au lieu de
laisser tomber le message sans rien dire, et le moteur coupe un client qui ne répond pas à
une trame de fermeture au bout de cinq secondes.

La poignée de main est vérifiée par scribe avant d'accepter. Sur une route que le moteur ne
connaît pas comme route WebSocket (une route `Get` qui rend `webSocketHandler`, ou le repli
de `serve`), le moteur remet l'ouverture à scribe sans en vérifier l'origine, et c'est
`_admits` qui la vérifie, sur l'hôte et le schéma que le moteur a lus,
`X-Forwarded-Proto` et `X-Forwarded-Host` ne comptant que derrière `TRUSTED_PROXY_HOPS`.

## Les défauts

Un socket brut a les défauts d'un socket de `Subscription`, et une route les relâche en
le disant :

| Paramètre | Défaut | Ce qu'il borne |
| --- | --- | --- |
| `allowedOrigins` | `null`, la seule origine de la requête | les pages qui peuvent ouvrir un socket |
| `pingInterval` | 15 s | le temps qu'un client disparu garde son socket |
| `maxMessageBytes` | 64 Kio | la taille d'un message que le serveur accepte de recevoir |

**L'origine.** Un navigateur joint ses cookies à chaque montée en WebSocket, et la
politique de même origine ne protège pas un WebSocket : sans contrôle, une page de
n'importe quel site ouvre un socket au nom de l'utilisateur qui la visite. Avec
`allowedOrigins` à `null`, seules les pages de l'origine à laquelle la requête est
adressée passent, la règle de `Subscription` (`backend/http/endpoints/subscription.md`) ;
une liste remplace le défaut, comparée sans casse, et `*` dans la liste ouvre à toute page.
Une page refusée reçoit 403 ; un client hors navigateur, qui n'envoie pas d'`Origin`, passe.
Un défaut ouvert à toute origine est écarté : un projet dont les pages vivent sur
une autre origine que le serveur reçoit un 403 qui dit l'origine refusée, et ajoute la
sienne à `allowedOrigins`, alors que le défaut ouvert ne se voit qu'une fois exploité.

**Le ping.** Un client qui disparaît sans fermer, un téléphone qui perd le réseau, garde
son socket ouvert côté serveur jusqu'à ce que le système le remarque, ce qui peut prendre
des heures. Le serveur envoie un ping toutes les 15 secondes, la valeur de
`Subscription.heartbeat`, et ferme une connexion qui ne répond plus.

**La taille d'un message.** 64 Kio, la valeur de `Subscription.maxMessageBytes` et de
`RealtimeCapability.maxEventBytes`. Une route qui reçoit plus gros le relève.

## La borne d'un message

La borne passe en `maxMessageBytes` à l'acceptation, et le moteur refuse la trame dès son
en-tête, en 1009 (« message too big »), avant d'en garder les octets
(`.claude/scribe/core/engine.md`, « Les WebSockets ») : un serveur qui assemblerait le
message entier avant de le vérifier se laisserait monter de 15 Mio à 1,3 Gio par une seule
trame de 512 Mio. Aucune compression n'est négociée, si bien qu'une trame fait la taille
qu'elle déclare.

## Les tests

Les tests de `test/src/http/web_socket/upgrade_test.dart` passent par un vrai serveur,
celui de `serve`, dont la route de repli remet chaque ouverture à scribe, et un vrai
client, ou un socket brut pour les refus de la poignée de main et la trame de 100 Mio,
fermée en 1009 sans que la mémoire du processus monte de plus de 64 Mio ; ils couvrent les
trois défauts, sauf l'intervalle de 15 s du ping, que le test du ping remplace par 50 ms.
