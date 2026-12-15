# La vérification d'un jeton d'identité

`credential/provider/verification/` porte `IdTokenVerifier`, qui fait vérifier un jeton,
et `ProviderKeySet`, qui va chercher les clés d'un fournisseur et décide combien de temps
les garder. La lecture des clés et toute la vérification, en-tête, signature et
revendications, sont faites par le kit de `scribe/core` (`ProviderKeys` et `verifyIdToken`
de `package:engine/kit.dart`, `core/kit.md`).
`verifyIdToken` répond qu'il lui manque la clé quand l'en-tête tient mais que la clé nommée
n'est pas dans le jeu donné : `IdTokenVerifier` demande alors à `ProviderKeySet.refresh` de
relire les clés, dans ses bornes, et vérifie une seconde fois.

Le jeton d'identité que le fournisseur donne au client est vérifié par `IdTokenVerifier` :
signature par la clé courante du fournisseur, dans un algorithme qu'il permet (RS256 pour
Google et Apple, RS256 ou ES256 pour un fournisseur OpenID Connect), émetteur, audience
parmi `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS` ou les identifiants du fournisseur, nonce,
date d'émission et expiration à une minute près. `none`, les algorithmes HMAC et un
en-tête qui nomme une extension critique (`crit`) sont refusés avant toute recherche de
clé, et une clé ne vérifie que l'algorithme pour lequel elle est faite : une clé RSA ne
vérifie jamais une signature ES256, ni une clé dont `use` n'est pas `sig` ou dont `alg`
nomme un autre algorithme. Une clé RSA de moins de 2048 bits et un point hors de P-256
sont écartés à la lecture. Les clés sont lues sur la page du fournisseur par le `CloudClient` de scribe
(dix secondes au plus), gardées le temps que dit son `Cache-Control`, et relues quand un
jeton nomme une clé inconnue, au plus une fois par minute, pour qu'un flot de faux
identifiants de clé ne fasse pas marteler le fournisseur. Les requêtes qui ont besoin des
clés au même instant attendent un seul chargement. Un fournisseur dont les clés ne se
chargent pas rend `providerUnavailable`, plutôt qu'une 500, et le rend encore à chaque
jeton qui a besoin des clés dans la minute qui suit l'échec, où aucun chargement n'est
retenté : sans cela, ces connexions recevraient `invalidCredentials`, comme un jeton faux,
et leur client dirait à la personne de vérifier ce qu'elle n'a pas tapé (test
« answers out of reach again within the minute after the keys failed to come »).

**L'audience peut être une liste**, comme OpenID Connect le permet : elle doit contenir un
identifiant du projet, et quand elle en contient plusieurs, la partie autorisée (`azp`)
doit en être un aussi. Un jeton émis dans le futur (`iat`), au-delà de la minute d'écart,
est refusé. Le kit vérifie RS256 par `ring` et ES256 par `p256`, et ses tests relisent une
signature RS256 faite par OpenSSL.

Les clés se trouvent par le document de découverte de l'émetteur
(`<émetteur>/.well-known/openid-configuration`, la barre finale de l'émetteur retirée),
relu avec les clés à chaque chargement : son `issuer` doit être l'émetteur configuré à
l'octet près, son `jwks_uri` en https, et parmi ses
`id_token_signing_alg_values_supported` seuls RS256 et ES256 sont retenus. Un document qui
ne tient pas est écrit au journal (`identity provider discovery refused`, avec le
fournisseur) et rend `providerUnavailable`, comme une page qui répond 404 ou qui dépasse
256 Kio. Le cache des clés est celui de Google : le temps du `Cache-Control`, et une clé
inconnue relue au plus une fois par minute, si bien qu'une clé que le fournisseur fait
tourner est trouvée dans la minute. L'émetteur doit être celui d'un locataire : l'émetteur
commun de Microsoft (`/common/v2.0`), dont les jetons nomment chacun leur locataire, n'est
pas accepté, puisqu'il laisserait entrer n'importe quel locataire.
