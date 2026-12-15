# Les limites

`limits/` porte `AuthLimits`, les limiteurs de chaque flux.

Toutes passent par `RateLimiter.port`, donc par Valkey une fois que le serveur généré a
ouvert le limiteur, et **ferment** quand Valkey ne répond pas : sans mesure, aucun mot de
passe n'est essayé.

**Une limite qui ne compte que les échecs compte chaque essai avant de le vérifier**, et
le rend par `RateLimiter.refundPort` quand il réussit : une connexion, un changement de
mot de passe ou un second facteur justes ne coûtent rien, et des essais envoyés tous à la
fois ne passent la vérification qu'à hauteur du quota, puisque chacun a pris sa place
avant d'être vérifié. Regarder le seau par `peekPort` puis ne compter qu'après un échec est
écarté : toutes les requêtes simultanées liraient la même allocation, et un attaquant
essaierait autant de mots de passe qu'il envoyait de requêtes à la fois. L'essai qui dépasse
le quota lance la punition du seau, comme pour toute autre limite.

Un parcours refusé par une limite rend `SignInRefused.limited(decision)` ou
`ChangeRefused.limited(decision)` : la raison `tooManyAttempts`, l'attente
(`retryAfter`) et `limiterUnavailable`, vrai quand la limite n'a pas pu compter
(`Limited.unavailable`, `backend/http/rate_limit.md`). Une route en fait un 429 avec
`Retry-After` pour un appelant au-delà de sa limite, et un 503 avec `Retry-After`
pendant une panne de Valkey (`Refusal.tooManyRequests` ou `Refusal.unavailable`, chacun
avec `retryAfter`), comme la limite d'une route et le quota des preuves ratées : un
client distingue un serveur qui ne sait plus compter d'un appelant qui essaie trop.
`Passwords.requestReset` rend la `RateDecision` elle-même, que la route lit de la même
façon. Une raison de plus dans `SignInRefusal` et `ChangeRefusal` est écartée : chaque
`switch` exhaustif d'un projet cesserait de compiler, alors qu'un projet qui ignore le
drapeau garde un refus, en 429.

| Limite | Seau | Quota | Punition, plafond |
| --- | --- | --- | --- |
| connexion | l'adresse IP | 10 par minute | 1 min, 15 min |
| connexion | la personne visée, ses échecs seulement | 10 par quart d'heure | 15 min, 1 h |
| inscription | l'adresse IP | 5 par quart d'heure | 15 min, 1 h |
| inscription | la personne visée | 3 par quart d'heure | 15 min, 15 min |
| confirmation d'un code | l'adresse IP, comme une connexion | 10 par minute | 1 min, 15 min |
| codes envoyés | le compte | 5 par heure | 1 h, 6 h |
| connexion par code | l'adresse IP, puis l'adresse visée | 10 par quart d'heure, puis 5 par heure | 15 min, 1 h ; 1 h, 6 h |
| connexion par SMS | l'adresse IP, le numéro, le rôle | 5 par heure, 3 par quart d'heure, `smsPerHour` | `backend/capabilities/security/auth/sign_in.md`, « La connexion par SMS » |
| réinitialisation | l'adresse IP, puis la personne visée | 5, puis 3, par quart d'heure | 15 min |
| changement de mot de passe, réauthentification par mot de passe | l'adresse IP, comme une connexion, puis le compte, ses échecs seulement | 10 par minute, puis 5 par quart d'heure | 1 min, 15 min ; 15 min, 1 h |
| preuve d'adresse | le compte | 3 par quart d'heure | 15 min, 1 h |
| changement d'adresse ou de téléphone | le compte | 3 par heure | 1 h, 6 h |
| second facteur | le compte, ses échecs seulement | 5 par quart d'heure | 15 min, 1 h |
| ajout d'une passkey | le compte | 10 par heure | 1 h, 6 h |

Les clés sont `auth:<rôle>:<flux>:caller` et `auth:<rôle>:<flux>:target`, et
`auth:email-verification:target`. Le seau d'une personne visée avant que le compte soit
connu est le SHA-256 de son adresse ; une fois le compte connu, c'est son identifiant.
Une inscription est plus serrée qu'une connexion : elle envoie un courriel, donc elle
coûte et atteint quelqu'un. Le seau d'une adresse IP garde un plafond bas, parce qu'une
adresse est partagée par un bureau ou une école.

**Deviner un code est borné par le compte, pas par le défi.** Un code de six chiffres a un
million de valeurs ; il est supprimé à sa cinquième erreur, seul le dernier code envoyé
vaut, et un compte reçoit cinq codes par heure au plus. Quelqu'un qui connaît le mot de
passe et change d'adresse IP à chaque essai a donc vingt-cinq essais par heure, une chance
sur quarante mille. Un limiteur par défi, seul, ne suffit pas : redemander un défi en
redonnant le mot de passe en ouvrirait un neuf, avec cinq essais de plus, et inonderait la
boîte du titulaire. La limite des codes envoyés coupe aussi cette inondation.

**Le changement de mot de passe et la réauthentification par mot de passe comptent leurs
échecs sur le compte**, dans le même seau : un jeton d'accès volé ne donne pas le droit
d'essayer le mot de passe actuel sans fin. Ils comptent aussi chaque appel sur l'adresse
IP comme une connexion, pour qu'une adresse qui tient plusieurs sessions volées n'essaie
pas cinq mots de passe par compte sans autre borne. Pendant le blocage, le mot de passe
n'est même pas vérifié, et la réponse est un `ChangeRefused` en `tooManyAttempts`.
