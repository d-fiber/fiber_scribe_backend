# Apple

`credential/provider/apple/` porte `AppleSigning`, la clé `.p8` et ses deux identifiants,
lus par `AppleSigning.fromEnvironment`, et `AppleTokens`, qui échange le code
d'autorisation et révoque.

## La révocation chez Apple

L'App Store demande qu'une application qui se connecte par Apple et laisse supprimer un
compte révoque, à la suppression, l'autorisation de la personne chez Apple. Apple ne
révoque qu'un jeton qu'il a remis au serveur, et le jeton d'identité n'en est pas un :
le serveur échange le code d'autorisation de la même connexion contre un jeton de
rafraîchissement, dans les cinq minutes que vit le code, et le garde.

Dès que le projet pose `APPLE_TEAM_ID`, `APPLE_KEY_ID` et `APPLE_PRIVATE_KEY` (le PEM de
la clé `.p8`, lu au démarrage pour qu'une clé abîmée arrête le serveur plutôt qu'une
connexion), `signIn.apple` demande `code:`, et `redirectUri:` pour une connexion sur le
web, qui l'a donné à Apple :

- sans code, la connexion rend `invalidInput` ; un code qu'Apple refuse, ou émis pour une
  autre personne que celle du jeton d'identité, rend `invalidCredentials` ; Apple
  injoignable rend `providerUnavailable` ;
- l'échange part vers `https://appleid.apple.com/auth/token` avec l'identifiant client du
  jeton d'identité et un secret client signé en ES256 par la clé du projet, valable cinq
  minutes : Apple en accepte six mois, mais un secret qui fuit dans un journal n'ouvre
  alors rien longtemps. La signature est déterministe (RFC 6979), faite par le
  kit de `scribe/core` (`Es256Signer`, crate `p256`) ;
- le jeton de rafraîchissement est scellé en AES-256-GCM sous une clé dérivée de
  `TOKEN_SECRET`, lié au compte, dans la colonne secrète de l'identifiant Apple ; chaque
  connexion remplace le précédent, qui n'est pas révoqué, puisque révoquer un jeton
  révoque toute l'autorisation de la personne, y compris le jeton neuf ;
- une connexion refusée après l'échange (compte au courriel non prouvé, admission
  refusée, inscription refusée) révoque le jeton qu'elle a reçu, pour qu'aucun jeton
  remis par Apple ne reste hors de portée ;
- `AuthCapability.deleteAccount` révoque, une fois les lignes supprimées, par
  `https://appleid.apple.com/auth/revoke`. Un échec n'empêche pas la suppression : il est
  écrit au journal (`Apple revocation failed`, avec le client et la raison, jamais le
  jeton), comme un compte lié avant que le projet pose la clé (`Apple authorization not
  revoked`), pour qu'on révoque à la main.

Une révocation qui bloquerait la suppression est écartée : la demande d'une personne de
voir ses données effacées passe avant, et Apple répond de la même façon à une deuxième
révocation, donc la reprendre à la main ne coûte rien. Sans la clé, rien ne change : la
connexion par Apple ne demande pas de code, et aucune révocation n'a lieu.
`AuthCapability.appleBase`, réservé aux tests, pointe les deux appels vers un faux Apple
local.
