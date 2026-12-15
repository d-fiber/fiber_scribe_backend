# Ce que porte un contexte

Chaque contexte de route (`RequestContext<T>`, `PaginationContext`, `SendContext`,
`ReceiveContext<M>`) répond, en plus de `request`, `read`, `param` et `provide`, à ce que
la requête et son `RequestScope` portent :

| Membre | Ce qu'il rend |
| --- | --- |
| `caller` | l'appelant que le contrôle de `caller` ou un middleware d'authentification a inscrit, `Caller.anonymous` sinon |
| `account` | l'`AuthenticatedCaller`, ou null |
| `requestId` | l'identifiant de la requête, renvoyé dans l'en-tête `x-request-id` ; une `StateError` hors du scope de `requestScope()` |
| `ip` | l'adresse du client, null hors d'un scope |
| `method`, `path` | la méthode, et le chemin sans la requête, encodé comme envoyé |
| `header(nom)`, `headers` | un en-tête sans égard à la casse, ou tous |
| `query(nom)` | un paramètre de la requête, décodé ; une requête qui ne se décode pas en UTF-8, comme `?sort=%ff`, répond 400 (`_queryOf`) au lieu de la 500 que lèverait `Uri.queryParameters` |
| `param(nom)` | un paramètre du chemin, tel que le client l'a envoyé, encore encodé en pourcentage |
| `requireRole(rôle)` | un `System` d'origine `role:<rôle>` pour un compte de ce rôle, un 403 sinon |
| `requireService()` | un `System` d'origine `service` pour un service, un 403 sinon |

Les règles de `account`, `requireRole` et `requireService` sont des membres de `Caller`
(`types/scope/caller.dart`), que chaque cas redéfinit : `AuthenticatedCaller` rend son
compte et prouve son rôle, `ServiceCaller` prouve le service, et la classe de base refuse
le reste. `RequestContext` et `TestRequestContext` y renvoient tous deux, si bien qu'une
route suit les mêmes règles en test et sur le serveur.
`TestRequestContext` prend un `caller` (anonyme par défaut), un `requestId` et une `ip`.

`param` rend la valeur encodée, telle que le moteur l'a lue, parce qu'un
paramètre est un segment du chemin et doit le rester : décodé, `..%2F` deviendrait
`../` et `%00` un NUL dans une route qui en fait un nom de fichier ou une clé de
stockage. Une route qui veut le texte, un nom avec une espace ou un accent, appelle
`Uri.decodeComponent` et vérifie ce qu'elle obtient. `http/context/context_test.dart`
vérifie la valeur encodée d'un paramètre de route et d'un paramètre de montage. Un
paramètre ne vaut jamais `.` ni `..`, même encodés en `%2e` : une requête dont le chemin
porte un tel segment reçoit 400 avant toute route (`backend/http/server.md`, « Le
serveur sur le moteur »).

Un contexte ne porte ni aides de réponse, puisqu'une route rend `Ok`, `Failure` ou une
page, ni lecture brute du corps, puisque le corps arrive décodé par le type de la route.

`requestScope()` donne à chaque requête un identifiant, renvoyé dans `x-request-id`,
l'adresse du client, et son `User-Agent` coupé à 256 caractères (`RequestScope.userAgent`),
qu'une session de `auth` garde pour que son titulaire la reconnaisse ; le client y écrit
ce qu'il veut, et rien ne le lit comme une preuve. Sur le moteur, l'identifiant et
l'adresse sont ceux que le moteur a lus (`engineIdentityOf`), par les mêmes règles. Un
handler qui lève y reçoit sa 500, le refus JSON de sorte `internal` que le moteur répond
aussi, dans le scope, si bien que la réponse porte aussi `x-request-id` et que l'échec passe par le `Logger` de scribe
(`failedRequest`, `engine/serve.dart`) : l'identifiant de la requête, la méthode, le
chemin sans sa requête, et le texte de l'erreur masqué par `Redaction`. `EngineDispatch`
fait de même, sans identifiant, pour un serveur monté sans `requestScope()`. Un échec
écrit tel quel sur la sortie d'erreur porterait le mot de passe que cite une erreur de
connexion à Postgres, ou un jeton passé en paramètre, d'où le passage par
`failedRequest`. Derrière des proxies, la connexion vient du dernier proxy et
l'adresse du client est dans `X-Forwarded-For`, dont le client écrit lui-même les
premières entrées : avec `TRUSTED_PROXY_HOPS` réglé sur le nombre de proxies devant le
serveur (1 derrière Caddy, Cloud Run ou un équilibreur AWS), l'adresse est l'entrée située
autant de places avant la fin, et ce qui précède est ignoré comme forgeable. Sans la
variable (0 par défaut), ou avec moins d'entrées que de proxies, l'adresse de la connexion
est gardée. La variable se lit une fois, à la
construction du middleware, et une valeur négative arrête le démarrage. Le port qu'un
proxy écrit parfois après l'adresse (`203.0.113.7:51234`, `[2001:db8::7]:443`) est
retiré : une adresse avec son port, illisible pour `RateBucket.address`, tomberait dans le
seau unique `ip:unknown`, où un seul client épuiserait la limite de tous les autres.

La même confiance décide de l'identifiant et de la trace : derrière au moins un proxy
déclaré, un `x-request-id` de 64 caractères sûrs au plus devient l'identifiant de la
requête et un `traceparent` valide fait continuer sa trace ; sinon l'identifiant et la
trace sont neufs. La trace vit dans un `TraceContext` ouvert à côté du `RequestScope`, et
`backend/process/logging.md`, « La corrélation d'une requête », dit les règles de lecture.
