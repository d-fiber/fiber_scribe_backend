# Le temps réel, les routes `Subscription`

Une route en temps réel garde un WebSocket ouvert avec son client. Elle hérite de
`Subscription` et redéfinit l'une des deux méthodes, ou les deux : `send` pour ce qui va
vers le client, `receive` pour ce qui vient de lui. Les noms disent le sens vu du
serveur, qui envoie au client et reçoit de lui. Une troisième méthode, `presence`, rend la
place que ce socket tient (`backend/capabilities/realtime.md`, « La présence »). Dart ne
sait pas exiger une redéfinition sur
deux, donc `scribe_cli` signale un `Subscription` qui ne redéfinit ni `send` ni `receive`
(`SilentSubscription`) et `scribe build` le refuse.

Chaque méthode porte son propre type, dans son contexte : `send` n'en a pas,
puisque l'ouverture d'un WebSocket est un GET sans corps (il lit le chemin, la requête et
les en-têtes), et `receive` reçoit `ReceiveContext<M>`. La base déclare le paramètre de `receive`
`covariant`, ce qui laisse une route le resserrer en `ReceiveContext<ChatMessage>`. La base
ne peut pas lire ce type, ni Dart le retrouver à l'exécution (une méthode détachée réifie
un paramètre `covariant` en `Object?`) : `Subscription.typed(route, (route) =>
route.receive)` l'infère du type statique de la méthode détachée, et le serveur généré
enveloppe chaque `Subscription` dans cet appel, sans avoir à nommer ni importer le type.
`typed` rend un `Subscription` et non un `S` : rendu en `S`, la liste d'endpoints où il
s'écrit élargirait `S` à la base, dont `receive` ne nomme aucun type. Une route servie à la
main sans `typed` reçoit `ReceiveContext<Object?>`, ce qui fait échouer un `receive` resserré
à son premier message (fermeture en 4500). Les deux méthodes rendent des types précis plutôt qu'un `Result` : le compilateur refuse
un `send` qui rendrait autre chose que des sujets, ou un `receive` qui rendrait une
`Response`, deux erreurs qu'un `Result` ne laisserait voir qu'à l'exécution, et les refus
passent par un `Refusal` levé, comme partout ailleurs. `send` rend une liste plutôt qu'un
sujet seul pour qu'un écran qui suit une tâche et la liste n'ouvre qu'une connexion.
Les types par méthode ont été préférés à des
types sur la classe (`Subscription<F, M>`), plus simples à construire, parce qu'ils se
lisent là où chaque méthode s'écrit ; un type sur une méthode générique (`receive<M>`) ne
convient pas, puisque c'est l'appelant, scribe, qui le choisirait.

- **`List<Topic> send(SendContext context)`** tourne avant l'ouverture : il vérifie que
  le client a le droit de suivre ce qu'il demande et rend la liste des sujets qu'il suit,
  tous sur le même WebSocket. Un `Refusal` levé refuse l'ouverture (« Une ouverture
  refusée », plus bas) ; toute autre exception est une 500. Par défaut, la liste est
  vide.
- **`receive(ReceiveContext<M> context)`** reçoit chaque message du client dans
  `context.message`, décodé en `M`, le type que la route écrit dans sa signature
  (`String`, un type JSON ou un `JsonModel`). Un message qui ne va pas à `M` repart en erreur avant `receive`, et
  le socket reste ouvert ; `ReceiveContext<Object?>` reçoit n'importe quelle valeur JSON. Il
  est traité un à la
  fois dans l'ordre d'arrivée. `receive` rend un `Object?` : la valeur part en réponse à
  ce client seul, null compris, un `Refusal` levé part en erreur, et le socket reste
  ouvert dans tous les cas. Toute autre exception le ferme avec le code
  4500 (`Subscription.internalErrorCode`), dans la plage 3000 à 4999 laissée aux
  applications, comme les autres codes de scribe, chacun un statut HTTP plus 4000, plutôt
  que 1011, le code du protocole pour une erreur du serveur. Par défaut, chaque message est
  refusé.

Chaque trame est un objet JSON avec un `type` : `{"type":"open"}`, la première, une
fois les sujets de `send` suivis, `{"type":"event","topic":"todo:7","data":...}` pour un
événement, avec `"id"` pour une famille qui garde ses événements, `{"type":"gap","family":
"todos"}` quand le rejeu d'une famille depuis le `since` de l'ouverture n'est pas entier
(`backend/capabilities/realtime.md`, « Le rejeu »), `{"type":"presence",...}` pour la liste
des présences du sujet de la route puis chacun de ses changements (« La présence »), `{"type":"reply","data":...}` pour une réponse, `data` nul compris, et
`{"type":"error","error":{"kind","message","field"?}}` pour un refus, de la forme des
refus HTTP. Chaque message reçoit exactement une trame `reply` ou `error`, dans l'ordre
des messages : un client associe chaque réponse à son message sans identifiant, ce que
fait `send` dans le SDK. Un `null` qui n'envoyait rien laisserait le client sans savoir
à quel message va la réponse suivante ; un identifiant par message a été écarté, puisque
l'ordre suffit et qu'il alourdirait chaque trame. Un message qui n'est pas du texte JSON
reçoit une erreur sans atteindre `receive`.

**Une ouverture refusée** par l'admission (`caller`, limite de débit, quota des preuves
ratées), par `send`, par `maxTopics`, par `maxSocketsPerCaller` ou par un bus qui n'est
pas prêt répond son `Refusal` en JSON, avec son statut. Le moteur connaît une
`Subscription` comme route WebSocket (`engineRoutesOf`) : une requête ordinaire reçoit son
404 en JSON sans que `send` tourne, et une page d'une origine refusée son 403, la
vérification de la poignée de main se faisant avant scribe avec les mêmes `allowedOrigins`,
`heartbeat` et `maxMessageBytes`. À une demande d'upgrade (`Upgrade: websocket`), elle ouvre le socket puis le ferme aussitôt,
avant la trame `open`, avec le code `Subscription.refusedCodeBase` (4000) plus le statut,
4401, 4403, 4404, 4429, 4503, et le message du refus en raison, coupé aux 123 octets
qu'une trame de fermeture tient (`Endpoints._refusedOpening`, `Subscription._refuseOpening`).
Un navigateur ne laisse aucune page lire le statut d'un upgrade refusé, et
`web_socket_channel`, que le SDK client emploie, ne donne qu'une exception sans statut : sans ça, un client ne
distinguerait pas une tâche absente d'un appelant non prouvé. Les codes reprennent les
statuts HTTP, comme 4429 et 4503 plus loin ; un client distingue un refus d'ouverture
d'une fermeture plus tardive par la trame `open`, qu'un refus n'envoie jamais. Le
`Retry-After` d'un 429 se perd dans la fermeture. Les contrôles de la poignée de main
elle-même, une origine refusée (403) ou une requête qui n'est pas un upgrade valide,
répondent avant toute ouverture, en JSON par le moteur.

Un refus rendu plus haut, par un middleware comme le 401 de `bearerAuthentication`, ne
passe pas par `Endpoints` : `refusedSocketOpenings()`, que le serveur généré pose juste à
l'intérieur de `requestScope()`, change de même en fermeture tout refus en JSON, rendu
ou levé, qui répond à un upgrade. Il ne connaît pas l'`allowedOrigins` de la route, si
bien qu'il n'ouvre que pour les pages de la même origine : une page d'une autre origine
reçoit le 403 de la poignée de main et ne lit jamais la sorte du refus.

La poignée de main choisit le sous-protocole `scribe` quand le client l'offre, et aucun
autre : un client qui porte son jeton en `bearer.<jeton>` (`backend/http/auth.md`) l'offre à
côté de `scribe`, et le serveur ne le renvoie jamais. Un client qui n'offre rien s'ouvre
de même. Un message qui dépasse `maxMessageBytes`, un getter qui vaut 64 Kio sauf si la
route le redéfinit (`int get maxMessageBytes => 256 * 1024;` pour un chat qui reçoit de
longs textes), ferme le socket en 1009 avant que le serveur ne le garde (`backend/http/web_socket.md`) ; c'est la seule limite de taille d'un message, et chaque socket d'une
route qui la relève peut tenir un tel message le temps de sa réponse.

**Les trames s'écrivent et se lisent dans `engine-kit`** (`.claude/scribe/core/kit.md`,
« Le protocole d'un socket ») : `open`, `event`, `reply`, `presence`, `gap` et `error`, la
lecture d'une trame `track` et celle du `since` d'une ouverture, et la forme d'une place.
La session ne fait qu'encoder la valeur qu'une route rend et choisir quelle trame envoyer,
si bien que les SDK de tous les langages lisent un seul protocole, quel que soit le langage
du serveur. Une valeur que l'hôte a encodée passe telle quelle, et le kit garde l'état d'une
trame `track` tel que le client l'a écrit, valide et compté à la même borne.

**La fin d'une session est la même quel que soit qui y met fin** (`_RealtimeSession`, dans
`http/endpoints/subscription/realtime_session.dart`) :
le client ferme, sa connexion casse, un ping reste sans réponse, la route échoue, le
client inonde, ou le bus se ferme. La session cesse alors aussitôt de suivre ses sujets,
si bien que le bus les oublie, ferme son côté du socket, et n'envoie plus rien : une
réponse encore en cours quand le client est parti n'écrit dans rien. Une application que
le système tue ou une page que le navigateur ferme ferment leur socket d'elles-mêmes ; un
client qui disparaît sans rien dire (réseau coupé, appareil en veille) est déconnecté par
le ping, envoyé toutes les `heartbeat` (quinze secondes, redéfinissable), et le serveur
coupe après un ping sans pong, soit en trente secondes au plus.

- **Codes de fermeture**, dans la plage 3000 à 4999 que le protocole laisse aux
  applications, chacun un statut HTTP plus 4000 :
  `internalErrorCode` 4500 pour un `receive` qui lève autre chose qu'un `Refusal`,
  `tooManyMessagesCode` 4429 pour un client qui envoie plus de `maxPendingMessages` (16)
  messages d'avance sur les réponses, au lieu de les empiler sans limite en mémoire, ou
  plus de `maxMessagesPerSecond`, `goingAwayCode` 4503 pour chaque socket d'un serveur
  dont le bus se ferme, comme à son arrêt, et pour un socket qui atteint `maxSocketAge`,
  sur lequel un client peut se reconnecter, à une autre instance, et `slowReaderCode`
  4408 pour un client qui lit moins vite que les événements n'arrivent.
- **`maxTopics`** (100) : un `send` qui rend plus de sujets refuse l'ouverture en 400,
  ou la ferme en 4400 pour un upgrade ; les doublons sont retirés.
- **`allowedOrigins`** : null par défaut, qui n'ouvre le socket qu'aux pages de
  l'origine où il est ouvert. Un navigateur envoie les cookies du serveur avec un WebSocket
  ouvert par n'importe quelle page, et le WebSocket n'a aucune règle d'origine à lui : ouvert
  à toute origine, un autre site ouvrirait le socket au nom d'un utilisateur connecté et
  suivrait ses sujets. L'origine envoyée est comparée au schéma, à l'hôte et au port que le
  moteur a lus, `X-Forwarded-Proto` et `X-Forwarded-Host` ne comptant que derrière
  `TRUSTED_PROXY_HOPS` ; un port écrit comme le port par défaut de son schéma vaut l'absence
  de port, comme le navigateur l'écrit, et l'origine `null` d'une page isolée ne passe
  jamais. Une page ne peut pas poser ces en-têtes sur la requête d'un WebSocket, et un
  client hors navigateur, qui le peut, envoie de toute façon l'origine qu'il veut : le
  contrôle protège les cookies d'un navigateur, pas autre chose. Une route dont l'application
  vit sur une autre origine (`app.example.com` pour un serveur sur `api.example.com`) la
  liste, et la liste remplace le défaut ; `*` dans la liste ouvre à toute page, pour un
  socket qui ne porte rien de privé. Une page d'une autre origine reçoit un 403 avant
  l'ouverture ; un client hors navigateur n'envoie pas d'origine et passe. `webSocketHandler`
  a la même règle par défaut (`backend/http/web_socket.md`).
- **`maxMessagesPerSecond`** (20) : un seau de vingt messages qui se remplit de vingt
  par seconde, compté dans la session ; au-delà, le socket se ferme en 4429. Chaque
  message fait tourner `receive`, et `maxPendingMessages` ne borne que ce qui attend,
  pas la cadence. Le socket se ferme plutôt que de refuser chaque message en trop,
  parce qu'un refus est une trame que le serveur écrit pour chaque trame reçue : un
  client qui insiste ferait écrire le serveur aussi vite qu'il lit.
- **`maxSocketsPerCaller`** (100) : les sockets ouverts à la fois par un appelant, sur
  toutes les routes `Subscription` de l'instance, comptés sur son compte quand il en a
  prouvé un, sur son adresse sinon (un /64 en IPv6, comme une limite de débit) ;
  au-delà, l'ouverture est refusée en 429, ou fermée en 4429 pour un upgrade. Le compte vit dans la
  mémoire de l'isolate (`_OpenSockets`, un champ statique) : un serveur de production sert
  sur un isolate par cœur, et un appelant peut en tenir autant sur chaque isolate de chaque
  instance. Un compte partagé par Valkey a été écarté, puisqu'il
  coûterait un aller-retour à chaque ouverture et chaque fermeture, et laisserait des
  comptes derrière une instance arrêtée. La place est prise avant la poignée de main, si
  bien que deux ouvertures simultanées ne passent pas toutes deux la dernière ; elle est
  rendue quand la session de son socket finit, ou quand l'ouverture est refusée avant
  qu'un socket soit accepté.
- **`maxSocketAge`** (quinze minutes) : `send` ne vérifie l'appelant qu'à l'ouverture,
  si bien qu'une session révoquée suivrait ses sujets aussi longtemps que le client
  reste connecté. Passé cet âge, le socket se ferme en 4503 et le client en rouvre un,
  où `send` revérifie tout. Quinze minutes est la vie d'un jeton d'accès courant ; chaque
  socket se ferme au hasard dans le dernier dixième de l'âge, pour que les sockets
  ouverts ensemble, à un déploiement, ne reviennent pas tous à la fois.
- **`maxBufferedBytes`** (1 Mio, seize événements de la plus grande taille) : une fois
  les tampons du réseau pleins, ce que le serveur envoie attend dans sa mémoire ; sans cette
  limite, un client qui cesse de lire sur un sujet actif ferait garder au serveur chaque
  événement publié. Le `RouteSocket` de la session compte
  ce qui attend (`sendUtf8Text`, qui rend faux au-delà de la borne) : le socket est
  accepté avec `maxQueuedBytes` à cette valeur, et le moteur compte les octets de sa file
  vers le client, sans le message en cours d'écriture ni les tampons du noyau. Au-delà,
  le socket se ferme en 4408, et le moteur coupe la connexion au bout des cinq secondes
  qu'il laisse à la fermeture, puisque la trame de fermeture attend derrière tout ce que
  le client n'a pas lu.
- **`maxPendingEvents`** (1000) : les événements qu'une session tient pendant son rejeu, ou
  qui attendent d'être relus pour l'appelant ; au-delà, le socket se ferme en 4408.
- **La trame d'un événement est encodée une fois** (`RealtimeEvent.frame`, calculée à sa
  première lecture) et ses octets UTF-8 une fois aussi, dans un `Expando` de la session
  (`_frames`), puis partagés par tous les sockets de l'instance qui suivent son sujet et
  remis tels quels à `EngineSocket.sendUtf8Text`, au lieu d'être encodés pour chaque socket.

Les tests vérifient chacun de ces cas avec un vrai serveur, dont un client muet : une vraie
connexion TCP qui fait la poignée de main WebSocket puis ne répond plus, et que le serveur
coupe. `test/src/capabilities/realtime/realtime_test.dart` couvre les trames et les
fermetures d'une ouverture refusée, et
`test/src/http/endpoints/subscription/subscription_limits_test.dart` l'origine et chacune des
limites. `serve` passe par le repli, où chaque ouverture arrive à scribe, qui l'accepte avec
les bornes de la route ; `test/src/http/engine/engine_sockets_test.dart` sert une
`Subscription` depuis la table du moteur.

Les familles de sujets qu'une route rend, `RealtimeClient`, et le bus qui porte leurs
événements d'une instance à l'autre sont dans `backend/capabilities/realtime.md`.

`scribe_cli` compte `Subscription` parmi les bases qui répondent à `GET` : un fichier qui
déclare à la fois un `Get` et un `Subscription` a deux classes pour `GET`, et le second est
écarté (`DuplicateEndpoint`). Une route en temps réel vit donc dans son propre fichier,
par exemple `routes/todos/[id]/live.dart`.
