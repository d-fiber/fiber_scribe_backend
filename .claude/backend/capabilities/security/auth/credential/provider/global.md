# Google, Apple et OpenID Connect

`credential/provider/` porte `IdentityProvider`, `VerifiedIdentity`, `OpenIdSettings`
et la connexion par un fournisseur (`provider_sign_in.dart`). La vérification d'un jeton
d'identité et les clés qui la font sont dans `verification/`
(`backend/capabilities/security/auth/credential/provider/verification.md`), ce qui est propre à Apple dans `apple/`
(`backend/capabilities/security/auth/credential/provider/apple.md`).

`IdentityProvider` est une classe scellée à trois cas, `GoogleProvider`, `AppleProvider` et
`OpenIdProvider` (`credential/provider/identity_provider.dart`). Chacun dit ses émetteurs, ses
algorithmes, où sont ses clés et quels identifiants clients le projet y a
(`clientIdsIn`) : Google et Apple les lisent dans `AuthSettings`, un fournisseur OpenID
Connect les reçoit avec son émetteur, et trouve ses clés par son document de découverte.
La connexion par Apple, seule à échanger un code d'autorisation, se repère par un `switch`
sur `AppleProvider`, que le compilateur garde exhaustif ; un aiguillage sur le nom stocké
(`'google'`, `'apple'`) est écarté, parce qu'une faute de frappe y passerait sans erreur.

**Le nonce est tiré par le serveur et ne sert qu'une fois.** Avant la connexion, le client
demande `Auth.user.signIn.nonce(device:)`, qui rend `NonceIssued` : 32 octets aléatoires en
base64url (43 caractères), gardés dans `__pending_tokens__` comme un défi de passkey
(`TokenPurpose.providerNonce`, dix minutes, lié au rôle et à l'appareil, seul son HMAC écrit,
retrouvé par le début de son SHA-256), et comptés sur le limiteur de connexion de
l'appelant. Le client le donne au fournisseur, tel quel pour Google, en SHA-256
hexadécimal pour Apple, dont la connexion demande l'empreinte, puis l'envoie tel quel avec
le jeton. La revendication `nonce` du jeton doit valoir l'un des deux, puis le nonce est
dépensé par une suppression qu'un seul appel gagne : un nonce que le serveur n'a pas tiré
pour ce rôle et cet appareil, déjà dépensé ou de plus de dix minutes rend
`invalidCredentials`, et deux requêtes qui présentent la même paire en même temps
n'ouvrent qu'une session. Un jeton copié avec son nonce, dans un journal ou par un proxy
compromis, n'ouvre donc rien une fois la connexion faite. Le nonce n'est dépensé qu'une
fois le jeton vérifié, si bien qu'un jeton forgé envoyé avec un nonce vu en route ne le
fait pas perdre à son titulaire ; un fournisseur injoignable le laisse aussi en place. Un
nouveau nonce pour le même appareil remplace le précédent.

Un nonce tiré par le client est écarté : rien côté serveur ne peut dire qu'il a déjà
servi, et un jeton copié avec son nonce ouvrirait une session jusqu'à son expiration.
Valkey est écarté pour le garder : `__pending_tokens__` sait déjà dépenser un secret en une
instruction, borner sa durée et se faire balayer, et un nonce ne mérite pas un second
magasin. Un nonce facultatif est écarté : un rôle oublierait de le demander, et le rejeu
resterait ouvert sans que rien ne le signale.

- Une personne déjà liée à un compte du rôle se connecte ; une identité se lie à un compte
  par rôle.
- Une personne nouvelle dont l'adresse est déjà celle d'un compte du rôle n'y est liée que
  si **le fournisseur et le compte ont tous deux prouvé l'adresse**. Lier un compte dont
  l'adresse n'a jamais été prouvée le donnerait à qui l'a créé avec l'adresse d'un autre,
  en attendant que le vrai propriétaire arrive par Google.
- Sinon, un compte est créé, avec les `fields` donnés à `onSignUp`, dans une transaction.

Un fournisseur sans identifiant client dans l'environnement est fermé.
`AuthCapability.useProviderKeys`, réservé aux tests, pointe un fournisseur vers une page
de clés locale.

## OpenID Connect

Un rôle se connecte par un fournisseur OpenID Connect qu'il nomme, Microsoft Entra ID,
Keycloak, Auth0 ou Okta par exemple, et seuls les rôles qui le nomment l'acceptent :
une console d'administration ne laisse entrer que le fournisseur de son équipe.

```dart
static final AuthClient staff = AuthClientBuilder('staff')..openId('keycloak');
```

```
OPENID_KEYCLOAK_ISSUER=https://sso.example.com/realms/staff
OPENID_KEYCLOAK_CLIENT_IDS=back-office
```

Le nom (2 à 32 minuscules, chiffres ou tirets) vient de `<openIds>` du rôle, une entrée par
fournisseur, que le générateur écrit en `..openId('keycloak')` sur le rôle, l'émetteur et les
identifiants clients de l'environnement, puisqu'ils changent d'un déploiement à l'autre :
`<NOM>` est le nom en majuscules, les tirets en soulignés (`azure-ad` lit
`OPENID_AZURE_AD_ISSUER`). `AuthCapability.open` lit les deux pour chaque fournisseur
qu'un rôle nomme et refuse de démarrer sans émetteur, avec une `ConfigurationError` qui
nomme la variable ; un émetteur qui n'est pas en https (http n'est admis que sur
`localhost` et `127.0.0.1`, pour les tests), qui porte une requête ou un fragment, ou qui
vient sans identifiant client est refusé de même. `AuthSettings.from` garde
l'environnement pour ces lectures, parce que seuls les rôles savent quels fournisseurs
existent ; une liste `OPENID_PROVIDERS` à tenir à côté des rôles est écartée, elle
répéterait la déclaration. Une déclaration complète, l'émetteur et les identifiants clients écrits dans
le dossier `*.alchemy` à côté du nom, puisqu'elle est commitée, est écartée aussi : l'émetteur de recette
et celui de production diffèrent.

`signIn.openId(provider, idToken, nonce:, device:, fields:)` suit le chemin de Google : le
nonce de `signIn.nonce` est dépensé, la personne est liée par son identifiant chez le
fournisseur, ou par son adresse quand le fournisseur dit l'avoir prouvée
(`email_verified`) et le compte aussi. L'identifiant est gardé dans `__credentials__`
sous `openid:<nom>`, préfixe qui empêche un fournisseur de prendre le nom de `google`,
`apple` ou `password`, et c'est aussi la méthode de l'`AccountEvent`. Un fournisseur que
le rôle ne nomme pas rend `invalidCredentials` sans rien appeler.

**Seul le jeton d'identité est reçu, sans échange de code côté serveur.** Le client fait
lui-même le flux du code d'autorisation avec PKCE, par la bibliothèque du fournisseur
(AppAuth, MSAL, auth0-spa), demande le scope `openid` avec le nonce du serveur, et envoie
le jeton d'identité. Un échange du code par le serveur est écarté : il demanderait un
secret client par fournisseur dans l'environnement, une page de retour que `auth` ne monte
pas (la capacité ne monte aucune route), et un vérificateur PKCE gardé entre deux
requêtes, pour n'obtenir de plus qu'un jeton d'accès chez le fournisseur dont `auth` ne se
sert pas ; Apple est l'exception, parce que sa révocation demande un jeton qu'il a remis
au serveur. GitHub n'est pas un fournisseur OpenID Connect pour ses utilisateurs (son
OAuth ne donne pas de jeton d'identité) et n'entre donc pas par ce chemin.
