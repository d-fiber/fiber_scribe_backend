# L'authentification

L'authentification d'une requête s'importe avec `package:fiber_scribe_backend/fiber_scribe_backend.dart` : trois
middlewares, `basicAuthentication`, `bearerAuthentication` et `cookieAuthentication`, qui lisent les
identifiants d'une requête, demandent l'utilisateur au projet (`authenticator`), et
répondent 401 quand il n'y en a pas, en comptant l'échec contre l'adresse quand des
identifiants ont été présentés (`backend/http/rate_limit.md`, « Le quota des preuves
ratées ») ; `basicAuthentication` compte l'essai avant de vérifier le mot de passe et le
rend quand il tient, pour qu'une rafale envoyée d'un coup ne vérifie pas plus d'essais que
le quota. Le 401 porte le JSON d'un `Refusal.unauthenticated`,
`{"error":{"kind":"unauthenticated","message":"..."}}`, comme le refus d'une route : un
client lit la même sorte de refus, que ce soit la route ou le middleware devant elle
qui ait refusé. `bearerAuthentication` lit le jeton dans `Authorization: Bearer`, ou,
pour une demande d'upgrade WebSocket qui n'a pas cet en-tête, dans le sous-protocole
`bearer.<jeton>` de `Sec-WebSocket-Protocol` (`BearerToken.of`, qui lit ces en-têtes
par `engine-kit`, `.claude/scribe/core/kit.md`, « Les preuves d'une requête ») : un navigateur ne
laisse poser aucun en-tête sur un WebSocket, mais il envoie les sous-protocoles que la
page demande. Le jeton reste ainsi hors de l'adresse, donc des journaux d'accès du
serveur et de chaque proxy ; la poignée de main d'une `Subscription` ne répond que le
sous-protocole `scribe`, jamais le jeton (`subscriptionProtocol`), et `Redaction` masque
`bearer.<jeton>` comme `Bearer <jeton>`. Un jeton dans la query, plus simple, a été
écarté pour cette raison, et un jeton envoyé dans le premier message aussi : il
demanderait d'ouvrir le socket avant de prouver l'appelant. Sinon l'utilisateur est fourni par
`context.provide<T>`, et une route le lit avec `context.read<T>()`. Le paramètre
`applies` laisse passer sans identifiants les requêtes pour lesquelles il rend false.
Les formes `userFromCredentials` et `userFromToken`, qui ne reçoivent pas le contexte,
sont marquées dépréciées au profit d'`authenticator`.

Les comptes eux-mêmes, l'inscription, la connexion, les sessions et les appareils, sont la
capacité `auth`, décrite dans `backend/capabilities/security/auth/global.md` : elle prouve l'appelant par
`bearerAuthentication`, que le serveur généré pose autour des routes dès qu'un projet
déclare un rôle.

## Le rangement

| Fichier | Ce qu'il porte |
| --- | --- |
| `lib/src/http/auth/credentials.dart` | `Credentials`, classe scellée, et ses trois sortes `BasicCredentials`, `BearerToken` et `RequestCookies`, lues par `engine-kit` ; non exporté |
| `lib/src/http/auth/authentication.dart` | les trois middlewares, `_authenticate`, le middleware générique qu'ils sont tous, et le contrôle des requêtes d'un autre site de `cookieAuthentication` |
| `lib/src/http/auth/same_secret.dart` | `sameSecret`, la comparaison en temps constant que `Endpoints` applique au secret interne d'un service et `/_metrics` à son jeton (une signature de webhook passe par le kit du moteur) ; publiée par `package:fiber_scribe_backend/http.dart`, pour qu'un projet compare lui aussi un jeton en temps constant |

Chaque sorte de `Credentials` se lit elle-même dans une requête (`of`) et rend null
quand la requête ne la porte pas, ou la porte sous une forme illisible : toute la
lecture des en-têtes vit là. `_authenticate<T, C extends Credentials>` porte une seule
fois ce que les trois middlewares font pareil : demander à `applies`, laisser `screen`
refuser la requête avant toute lecture, lire les identifiants de la sorte `C`, demander
l'utilisateur au projet, répondre 401 ou fournir l'utilisateur. Un middleware public ne
dit que la sorte qu'il lit, la façon d'appeler l'`authenticator` du projet et, pour
`cookieAuthentication` seul, le contrôle que « Les requêtes d'un autre site » décrit. Les classes d'identifiants ne sont pas exportées : `scribe.dart`
n'exporte de l'authentification que les trois fonctions et `Applies`.

Le code vit dans `scribe` plutôt que dans un paquet à part parce qu'il ne dépend que du
runtime : un paquet de plus à déclarer, versionner et tester n'apporterait rien.

## La lecture des identifiants

Des identifiants mal formés reçoivent le 401 que la requête mérite, jamais une erreur
500, et des identifiants valides ne sont pas refusés pour leur forme :

- **un mot de passe Basic peut contenir `:`** : seul le premier sépare l'utilisateur,
  et le reste appartient au mot de passe ;
- **des identifiants Basic qui ne se décodent pas donnent 401** ;
- **les identifiants Basic se décodent en UTF-8**, comme le recommande la RFC 7617 :
  une lecture octet par octet (`String.fromCharCodes`) casserait un mot de passe
  accentué ;
- **le 401 porte le JSON d'un refus `unauthenticated`**, que le SDK généré lit comme
  tout autre refus, alors qu'un corps vide ne se lirait que par son statut ;
- **l'en-tête `Cookie` se lit comme la RFC 6265 l'écrit et comme les clients
  l'envoient** : les cookies se séparent par `;`, avec ou sans l'espace qu'écrit un
  navigateur (`a=1;b=2` donne deux cookies, et non un cookie `a` valant `1;b=2`), les espaces autour du nom et de la valeur tombent, seul
  le premier `=` sépare le nom, et une valeur entre guillemets les perd. Un morceau sans
  nom, dont le nom n'est pas un jeton (une espace, une virgule, une parenthèse) ou dont
  la valeur porte un caractère de contrôle est ignoré plutôt que deviné, et un en-tête
  dont aucun cookie ne se lit vaut une requête sans cookie, donc un 401. De deux cookies
  de même nom, le premier est gardé : un navigateur envoie d'abord celui du chemin le
  plus précis et le plus ancien, et un sous-domaine voisin qui pose un cookie de même
  nom sur le domaine parent, pour glisser sa propre session, arrive après.

## Les requêtes d'un autre site

Un navigateur joint les cookies d'un site à chaque requête vers lui, quelle que soit la
page qui la lance : un formulaire ou un script de n'importe quel site peut poster vers
une route et agir au nom de l'utilisateur que le cookie prouve. Un jeton Bearer, qu'une
page doit poser elle-même, n'a pas ce défaut, d'où un contrôle propre à
`cookieAuthentication`. Une requête qui peut changer quelque chose, toute méthode sauf
`GET`, `HEAD` et `OPTIONS`, ainsi qu'une montée en WebSocket, qu'une page de n'importe
quel site peut ouvrir, reçoit 403 avant que ses cookies soient lus quand un navigateur
dit qu'elle vient d'une autre origine :

- un `Sec-Fetch-Site` autre que `same-origin` ou `none` (une page ne peut pas poser cet
  en-tête), sauf si son `Origin` est l'une de celles que liste `CORS_ORIGINS` ;
- sans `Sec-Fetch-Site`, venant d'un navigateur trop ancien pour l'envoyer, un `Origin`
  qui n'est ni listé ni l'hôte de la requête (`Host`).

Une requête sans aucun des deux en-têtes vient d'un programme, pas d'une page, et ne
porte pas de cookie qu'un navigateur aurait joint de lui-même : elle passe. Une méthode
hors de `HttpMethod` compte comme une méthode qui change quelque chose. Toute la décision
se prend dans `engine-kit` (`isCrossSite`, `CREDENTIALS_CROSS_SITE`, voir
`scribe/core/kit.md`, « Les preuves d'une requête ») ; un `Origin` dont le port ne se lit
pas en `int` n'est pas l'hôte de la requête. La liste se lit
une fois, à la construction du middleware (`TrustedOrigins`,
`middleware/trusted_origins.dart`, qui lit `CORS_ORIGINS` par la règle même du moteur, voir
`backend/http/global.md`, « Les protections du moteur »), et une requête qu'`applies` laisse passer n'est pas
contrôlée non plus. Le refus porte le JSON d'un `Refusal.denied` et ne compte pas contre
le quota des preuves ratées : rien n'a été deviné.

Le contrôle complète `SameSite` sans le remplacer. Un projet pose le cookie d'une
session `HttpOnly; Secure; SameSite=Lax; Path=/`, sous un nom qui commence par
`__Host-` : aucun script ne le lit, aucune requête en HTTP clair ne le porte, aucun
formulaire d'un autre site ne le poste, et aucun sous-domaine voisin n'en pose un de même
nom. `SameSite=Strict` le retire aussi d'un lien venu d'un autre site, au prix d'une
première page déconnectée ; `SameSite=None` ne sert qu'à un front servi depuis un autre
site, que `CORS_ORIGINS` liste alors. `SameSite` ne couvre pas une page d'un sous-domaine
voisin, qui est du même site, et c'est pour elle que le contrôle lit l'origine. Un jeton
anti-CSRF dans un champ caché est écarté : il demande à chaque formulaire d'un projet de
le porter, quand les en-têtes que le navigateur écrit lui-même suffisent à tous les
navigateurs encore servis.

Les tests de `test/src/http/auth/` passent par un vrai serveur pour les middlewares, et
lisent des requêtes construites en mémoire pour les identifiants.
