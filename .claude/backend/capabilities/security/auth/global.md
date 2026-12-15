# L'authentification, la capacité `auth`

`lib/src/capabilities/security/auth/` porte ce qu'est un compte, de
l'inscription à la confiance d'un appareil. Elle répond à une seule question : **qui
appelle, et a-t-il le droit d'ouvrir une session ?** Tout vit dans le Postgres du projet,
sans service d'identité à côté : les comptes, les condensats de mots de passe et les
sessions partent avec un dump de la base, et rien ne change d'une cible à l'autre.

« Les choix de forme » dit ce qui a été retenu pour la surface de la capacité, et ce qui a
été écarté. Elle ne remplace pas
les trois middlewares d'authentification du runtime (`backend/http/auth.md`) :
`auth` s'appuie sur `bearerAuthentication` pour prouver l'appelant.

Cette doc suit l'arbre du code : ce fichier dit ce qui traverse toute la capacité (son
rangement, ce qu'un projet écrit, son ouverture, l'appelant d'une requête, la
configuration, les tests), et chaque famille a son fichier, ou son dossier quand elle se
divise à son tour.

| Tu travailles sur... | Lis |
| --- | --- |
| les comptes, leurs rappels, leur création, leur suppression, leur rôle, leurs bannissements | `backend/capabilities/security/auth/account/global.md`, puis `backend/capabilities/security/auth/account/lifecycle.md` |
| ce que le titulaire change de son compte, la réauthentification | `backend/capabilities/security/auth/account/change.md` |
| l'adresse qu'un code prouve, courriel ou téléphone | `backend/capabilities/security/auth/contact.md` |
| les mots de passe, les passkeys, le second facteur, Google, Apple et OpenID Connect | `backend/capabilities/security/auth/credential/global.md` |
| la connexion par code, par courriel ou par SMS | `backend/capabilities/security/auth/sign_in.md` |
| l'inscription | `backend/capabilities/security/auth/sign_up.md` |
| les sessions et leurs jetons | `backend/capabilities/security/auth/session.md` |
| les appareils et leur confiance | `backend/capabilities/security/auth/device.md` |
| les jetons à usage unique | `backend/capabilities/security/auth/token.md` |
| les courriels, les SMS et les avis | `backend/capabilities/security/auth/message/global.md` |
| les limiteurs | `backend/capabilities/security/auth/limits.md` |
| les tables et leur migration | `backend/capabilities/security/auth/tables.md` |
| le runtime | `backend/capabilities/security/auth/runtime.md` |
| les primitives cryptographiques | `backend/capabilities/security/auth/crypto/global.md` |

## Le rangement

Le dossier se range par famille, récursivement : chaque dossier porte un sujet, ses types
et les flux qui le servent, et se divise à son tour quand deux fichiers au moins y forment
un sous-sujet. Un flux vit avec la famille dont il parle : la connexion par passkey dans
`credential/passkey/`, celle par Google, Apple ou OpenID Connect dans
`credential/provider/`, le second facteur dans `credential/mfa/`. Les quatre fichiers de
la racine restent à leur place, parce que le serveur de `server/` les importe, et
`tables/` aussi, que le test doré de `scribe_cli` lit.

```
auth/
  auth_capability.dart        AuthCapability : open, close, reset, refresh, signOut, ban,
                              changeRole, la preuve d'une adresse, authentication(),
                              callerOf, sweep, les rappels ; l'administration d'un compte
                              délègue à account/
  auth_client.dart            AuthClient, un rôle, et en part auth_client_builder.dart, son
                              bâtisseur AuthClientBuilder, qui écrit ses champs privés
  auth_settings.dart          AuthSettings, qui assemble ce que chaque famille lit dans
                              l'environnement
  runtime/                    AuthRuntime, ce qu'une ouverture construit ensemble
  tables/                     scribe.yaml (la déclaration des neuf tables),
                              gen/database.dart (écrit par scribe_cli, commité)
  account/                    AccountEvent, AccountCallbacks, Admission, callerAccount
    lifecycle/                la vie d'un compte : createAccount et NewCredential,
                              deleteAccountOf (avec la révocation chez Apple), moveToRole,
                              banAccount, liftBan et banReasonOf
    change/                   ce que son titulaire change : AccountChanges et AccountChange
                              (le résultat scellé), la preuve d'une adresse (email_proof.dart)
  contact/                    Contact, scellée : EmailContact et PhoneContact, l'adresse
                              qu'un code prouve
  credential/                 les façons de prouver qui l'on est
    password/                 PasswordHasher, BreachedPasswords, isAcceptablePassword,
                              Passwords, la connexion par mot de passe
    passkey/                  PasskeyStore, RolePasskeys, la connexion par passkey
      encoding/               CoseKey (ES256 et RS256, lue et vérifiée par le kit,
                              core/kit.md)
      webauthn/               WebAuthn (par le kit), PasskeyResponse, passkey_domain.dart
                              (PASSKEY_RP_ID et PASSKEY_ORIGINS)
    mfa/                      Totp (RFC 6238, par le kit), RecoveryCodes, Factors, RoleMfa, le second
                              facteur d'une connexion
    provider/                 IdentityProvider, scellée (GoogleProvider, AppleProvider,
                              OpenIdProvider), VerifiedIdentity, OpenIdSettings, la
                              connexion par un fournisseur
      verification/           IdTokenVerifier (les revendications d'un jeton),
                              ProviderKeySet (les clés, leur cache et la découverte),
                              la vérification elle-même par le kit (core/kit.md)
      apple/                  AppleSigning (la clé .p8), AppleTokens (l'échange du code et
                              la révocation)
  sign_in/                    SignIn, une façade dont chaque méthode délègue au flux de sa
                              famille, SignInResult et ses cas, code_sign_in.dart (l'envoi
                              et la confirmation des codes par courriel ou par SMS)
  sign_up/                    SignUp
  session/                    Sessions, l'ouverture d'une session, RoleSessions,
                              Reauthentication
    token/                    AccessToken, SessionKeys et SigningKey, SessionTokens
  device/                     DeviceProof, Devices et DeviceStanding, RoleDevices
  token/                      TokenPurpose, OneTimeTokens
  crypto/                     les primitives sans état : digests.dart, SealedBox
                              (AES-256-GCM sous TOKEN_SECRET, par le kit de
                              scribe/core, core/kit.md)
    encoding/                 base32.dart, base64_url.dart
    key/                      Es256PrivateKey (la clé .p8 d'Apple)
  message/                    AuthMessages (runtime.messages), l'envoi des courriels, des
                              SMS et des avis, qui décide en un seul endroit du gabarit du
                              rôle, du lien et de la ligne qui lie un code SMS à son site
    mail/                     AuthMail, AuthNotice et AuthNoticeKind, auth_emails.dart (les
                              gabarits des codes et des liens, scribeEmailOf),
                              notice_emails.dart (ceux des avis, scribeNoticeOf)
    sms/                      AuthSms, ce que reçoivent les mots d'un SMS
  limits/                     AuthLimits, les limiteurs de chaque flux
```

Les tests suivent le même arbre sous `test/src/capabilities/security/auth/`, avec leurs harnais
dans `support/`.

`package:fiber_scribe_backend/capabilities.dart` (donc `scribe.dart`) publie ce qu'un projet nomme : les
surfaces d'un rôle et leurs résultats scellés, `DeviceProof`, `AuthMail`, `AuthNotice`,
`AuthSms`, `AppleSigning`, et du fichier généré `Account`, `AccountId`, `Device`, `DeviceId`,
`Session` et `SessionId`. Le reste, les tables, les jetons, les vérificateurs, reste interne.
Une table du projet nomme les comptes par une référence vers `accounts`, que le générateur
lit dans `tables/scribe.yaml` (`backend/capabilities/security/auth/tables.md`).

Deux liens vont de la capacité vers `http/`, en plus du limiteur que les files lisent
déjà : `authentication()` est un `bearerAuthentication`, et les flux comptent dans
`RateLimiter.port`.

## Ce qu'un projet écrit : des rôles

```dart
static final AuthClient user = AuthClientBuilder('user')..onSignUp(writeProfile);
static final AuthClient admin = AuthClientBuilder('admin')
  ..admits(admitsStaff)
  ..emails(signInCode: Smtp.adminSignInCode);
```

```dart
Future<void> writeProfile(Account account, Map<String, Object?> fields) async {
  await Database.profiles.insert(
    ProfileDraft(firstName: fields['first_name']! as String),
  );
}

Future<Admission> admitsStaff(Account account) async =>
    account.email!.endsWith('@example.com')
        ? const Admitted()
        : const NotAdmitted('not_staff');
```

Un rôle est une déclaration comme les autres capacités (`backend/capabilities/global.md`,
« Déclarer ce qu'un projet utilise ») : un élément `<role>` du dossier `*.alchemy`, avec
ses réglages et ses listes dans `<phonePrefixes>`, `<openIds>`, `<mutedNotices>`, `<emails>` et `<notices>`
(`scribe/scribe_cli/manifest.md`, « Les rôles »). Le code ci-dessus est ce que le générateur
en écrit. Le code qu'un réglage porte, `onSignUp`, `admits` ou `smsText`, est une fonction
publique de premier niveau de `lib/` que le rôle nomme, vérifiée contre le paramètre de la
méthode d'`AuthClientBuilder` qui la reçoit, et un courriel de `emails` ou de `notices` est
un élément `<email>` du modèle `AuthMail` ou `AuthNotice`. Le nom du rôle est celui du
membre en kebab case (`backOffice` donne `back-office`), de 2 à 32 minuscules, chiffres ou
tirets ; il est écrit dans chaque jeton d'accès et dans chaque compte du rôle, si bien qu'un
rôle renommé perd ses comptes. `scribe_cli` écrit `lib/gen/capabilities/auth.dart`, la
classe `Auth` avec un membre par rôle (`Auth.user`) et les membres que le code appelle en
service (`Auth.refresh`, `Auth.signOut`, `Auth.signOutEverywhere`, `Auth.ban`, `Auth.unban`,
`Auth.changeRole`, `Auth.onRoleChanged`, `Auth.deleteAccount`,
`Auth.requestEmailVerification`, `Auth.verifyEmail`), qui transmettent à `AuthCapability`.
`auth` n'a rien que seul un test appelle, donc pas de `test/gen/capabilities/auth.dart`.

| Réglage | Par défaut | Effet |
| --- | --- | --- |
| `onSignUp` | n'écrit rien | écrit les lignes du projet pour un nouveau compte |
| `admits` | admet tout le monde | dit si une session peut s'ouvrir |
| `trustNewDevices` | défi | ouvre une session sur un appareil nouveau sans code |
| `requireVerifiedEmail` | session tout de suite | une inscription par mot de passe prouve son adresse avant que le compte existe |
| `emails` | les gabarits de scribe, en anglais | les courriels des codes et des liens, par créneau |
| `notices` | les gabarits de scribe, en anglais | les avis au titulaire d'un compte, par créneau |
| `muteNotices` | tous les avis partent | fait taire les sortes d'avis qu'il nomme, comme `AuthNoticeKind`, chacune un `..muteNotice` du builder |
| `rejectBreachedPasswords` | accepté | refuse un nouveau mot de passe présent dans une fuite (`backend/capabilities/security/auth/credential/password.md`, « Les mots de passe ») |
| `requireMfa` | un second facteur quand le compte en a un | demande un second facteur à chaque session (`backend/capabilities/security/auth/credential/mfa.md`, « La double authentification ») |
| `totpIssuer` | l'hôte de `PUBLIC_URL`, sinon le nom du rôle | le nom que montrent les applications d'authentification |
| `phonePrefix` | aucun SMS | connecte par SMS les numéros qui commencent par ce préfixe, un préfixe ou une liste, chacun un `..phonePrefix` du builder |
| `smsPerHour` | 300 | les SMS du rôle en une heure, tous numéros confondus, de 1 à 100 000 |
| `smsText` | les mots de scribe, en anglais | les mots des SMS, une fonction qui reçoit un `AuthSms` et rend le texte |
| `openId` | Google et Apple seulement | connecte par les fournisseurs OpenID Connect qu'il nomme, un nom ou une liste, chacun un `..openId` du builder (`backend/capabilities/security/auth/credential/provider/global.md`, « OpenID Connect ») |

`trustNewDevices`, `requireVerifiedEmail`, `rejectBreachedPasswords` et `requireMfa` sont
des booléens de `<role>`. `AuthClientBuilder` prend chaque réglage une fois
(`DuplicateDeclarationError` sinon) et le refuse une fois `AuthCapability.open` passé, qui
scelle les rôles (`StateError`).

- **`onSignUp`** tourne dans la transaction qui crée le compte, au nom du nouveau compte :
  une table possédée du projet en reçoit le compte pour propriétaire, comme pour toute
  requête du compte. S'il lève, le compte n'existe pas, et l'inscription relance l'erreur.
- **`admits`** est interrogé avant chaque ouverture de session, après le bannissement, et
  avant la création d'un compte ; un `NotAdmitted` rend son motif dans
  `SignInRefused.detail`. Il ne tourne pas au rafraîchissement : une session ouverte vit
  sa durée, c'est la révocation qui la raccourcit.
- **`trustNewDevices`** éteint le défi des appareils nouveaux, pour un rôle dont les gens
  se connectent depuis des appareils partagés. Le builder le prend par une méthode sans
  paramètre plutôt que par un booléen, qu'un appel `true` ne fait pas lire.
- **`requireVerifiedEmail`** fait prouver l'adresse avant de créer le compte, si bien
  qu'une inscription ne dit jamais qu'une adresse est en service (`backend/capabilities/security/auth/sign_up.md`, « L'inscription »).
- **`emails`** et **`notices`** remplacent un ou plusieurs gabarits de scribe par ceux du
  projet (`backend/capabilities/security/auth/message/mail.md`, « Les courriels »).

La capacité **ne monte aucune route**. Un rôle expose `signIn`, `signUp`, `passwords`,
`devices` et `sessions`, `AuthCapability` le reste, et le projet décide où chacun répond :

| Surface | Ce qu'elle fait |
| --- | --- |
| `Auth.user.signUp.password(email:, password:, device:, fields:)` | crée le compte et ouvre une session |
| `Auth.user.signIn.password(email:, password:, device:)` | ouvre une session, ou demande un code |
| `Auth.user.signIn.emailCode(email:, device:, fields:)` | envoie un code qui connecte sans mot de passe, ou qui crée le compte d'une adresse nouvelle |
| `Auth.user.signIn.phoneCode(phone:, device:, fields:)` | la même chose par SMS |
| `Auth.user.signIn.confirm(challenge:, code:, device:)` | confirme le code envoyé : celui d'un appareil nouveau, d'une connexion sans mot de passe ou d'une inscription |
| `Auth.user.signIn.secondFactor(challenge:, code:, device:)` | donne le code de l'application d'authentification, ou un code de secours |
| `Auth.user.signIn.passkeyOptions(device:)`, `.passkey(credential:, device:)` | connecte par une passkey, sans adresse ni mot de passe |
| `Auth.user.passkeys.creationOptions(caller)`, `.register(caller, credential, name:)`, `.of(id)`, `.remove(caller, id)` | ajoute, liste et retire les passkeys d'un compte |
| `Auth.user.mfa.enrollTotp(caller)`, `.confirmTotp(caller, code)`, `.disable(caller)`, `.newRecoveryCodes(caller)`, `.enabled(id)`, `.recoveryCodesLeft(id)` | ajoute, confirme et retire l'application d'authentification d'un compte |
| `Auth.user.signIn.nonce(device:)` | rend le nonce d'une connexion par un fournisseur, tiré par le serveur |
| `Auth.user.signIn.google(idToken, nonce:, device:)`, `.apple(...)`, `.openId(provider, idToken, nonce:, device:)` | ouvre une session, crée le compte d'une personne nouvelle |
| `Auth.user.passwords.requestReset(email)`, `.reset(link, password)`, `.change(caller, current:, next:)` | réinitialise ou change un mot de passe, et rend un `AccountChange` |
| `Auth.user.passwords.set(caller, password)` | donne un mot de passe, ou le remplace, sur une session à la preuve récente |
| `Auth.user.reauthenticate.password(caller, password)`, `.sendCode(caller)`, `.confirm(caller, challenge, code)` | prouve de nouveau le titulaire d'une session |
| `Auth.user.account.requestEmailChange(caller, email)`, `.confirmEmailChange(...)`, `.requestPhoneChange(...)`, `.confirmPhoneChange(...)`, `.delete(caller)` | change l'adresse ou le téléphone d'un compte, ou le supprime |
| `Auth.user.devices.of(accountId)`, `.remove(accountId, deviceId)` | liste et éjecte les appareils |
| `Auth.user.sessions.of(accountId)`, `.revoke(accountId, sessionId)` | liste les sessions et en ferme une |
| `Auth.refresh(token)`, `Auth.signOut(session)`, `Auth.signOutEverywhere(account)` | fait vivre et ferme les sessions |
| `Auth.ban(account, reason:, until:)`, `Auth.unban(account)` | bannit et lève |
| `Auth.deleteAccount(account)` | supprime un compte sans preuve, pour une console d'administration |
| `Auth.changeRole(account, Auth.admin)` | déplace un compte vers un autre rôle déclaré et ferme ses sessions (`backend/capabilities/security/auth/account/lifecycle.md`, « Changer le rôle d'un compte ») |
| `Auth.requestEmailVerification(account)`, `Auth.verifyEmail(link)` | prouve une adresse |

Une connexion, une inscription ou une confirmation rend une classe scellée : `SignedIn`
(les jetons, si le compte vient d'être créé, et les codes de secours d'une application qu'il
vient de confirmer), `ChallengeRequired` (l'identifiant du défi d'un code), `MfaRequired`
(le ticket du second facteur), `MfaEnrollmentRequired` (le ticket, le secret et l'adresse
`otpauth://` d'une application à ajouter), `PasskeyChallenge` (les options d'une connexion
par passkey), `NonceIssued` (le nonce d'une connexion par un fournisseur), ou `SignInRefused` avec sa raison : `invalidCredentials`, `tooManyAttempts` (avec
l'attente, et `limiterUnavailable` quand la limite n'a pas pu compter, qu'une route
répond en 503 plutôt qu'en 429, `backend/capabilities/security/auth/limits.md`), `banned` et `notAdmitted` (avec le motif), `unavailable` (une adresse déjà
prise à l'inscription), `invalidInput`, `breachedPassword` (un mot de passe d'une fuite, dans
un rôle qui les refuse), `providerUnavailable` (Google, Apple ou un fournisseur OpenID
Connect n'a pas répondu quand ses clés ont été demandées, ou son document de découverte ne
tient pas). Une route traduit le résultat en `Ok` ou en
`Failure` ; `SessionTokens` a son `toJson`, si bien qu'`Ok(result.session)` répond les
jetons.

```dart
class SignInPost extends Post<Credentials> {
  @override
  Future<Result> call(RequestContext<Credentials> context) async {
    final body = context.body;
    return switch (await Auth.user.signIn.password(
      email: body.email,
      password: body.password,
      device: DeviceProof(body.deviceId, token: body.deviceToken),
    )) {
      SignedIn(:final session) => Ok(session),
      ChallengeRequired(:final challenge) => Ok({'challenge': challenge}, status: 202),
      SignInRefused(:final reason) => Failure(Refusal.unauthenticated(reason.name)),
    };
  }
}
```

Les identifiants ont leur type, des extension types sur un `String` que le générateur
déclare pour la clé de chaque table : `AccountId`, `DeviceId` et `SessionId`, publiés,
`CredentialId` et `PendingTokenId`, internes. `Auth.ban` ou `Auth.signOut` refusent à la
compilation un identifiant d'une autre sorte. Une valeur lue dans l'appelant se nomme à
l'entrée : `AccountId(context.caller.account!.id)`.

## Comment `auth` s'ouvre

Un projet n'écrit aucune ouverture. **Dès qu'il déclare un rôle**, le serveur généré lui
donne les membres de `Auth` (`List<AuthClient> get roles`, que `scribe_cli` écrit dans
`App` comme les files et les tâches) et `ScribeServer` :

1. lit `AuthSettings.from(Environment.current)` et appelle `AuthCapability.open(settings,
   roles: roles)` après le courriel et le stockage, avant `init`, si bien qu'`init` peut
   donner les rappels de `AuthCapability` avant la première requête ;
2. ajoute `AuthCapability.sweep` aux tâches du projet, ce qui ouvre la boucle des tâches
   même sans tâche à lui ;
3. sert les routes derrière `AuthCapability.authentication()`, posée juste après
   `requestScope()`, avant le middleware global du projet ;
4. ferme les clients HTTP de Google et d'Apple dans `closeServices`.

`open` scelle les rôles, refuse deux rôles d'un nom (`DuplicateDeclarationError`),
enregistre sous le propriétaire `auth` les neuf tables, que `DatabaseCapability.migrate()`
crée puis compare chacune à la base, celles du second facteur et des passkeys comprises
(test « registers the nine tables of auth once, without a migration »), et enregistre
`AccountEvent` auprès de `Models`. Sans rôle, rien ne s'ouvre et aucune variable de `auth`
n'est lue.

Ce choix suit les files et les tâches, que le serveur trouve seul par leurs
déclarations. Deux autres formes sont écartées : **l'ouverture dans `init`**, par un
appel comme `Auth.open(settings, roles: appRoles)`, demanderait au projet une liste de
rôles tenue à la main, où un rôle oublié ne se connecte jamais sans que rien ne le
signale ; **une ouverture sur la seule présence de `SESSION_SECRET`**, comme `MAIL_URL`
ouvre le courriel, laisserait les rôles sans déclaration, alors qu'ils portent des
fonctions du projet et que le jeton d'un rôle non déclaré doit être refusé dès la
première requête.

## L'appelant de chaque requête

`AuthCapability.authentication()` est un `bearerAuthentication<AuthenticatedCaller>` dont
l'`applies` ne retient que les requêtes qui portent un jeton porteur, `Authorization:
Bearer` ou, pour ouvrir un WebSocket, le sous-protocole `bearer.<jeton>`
(`BearerToken.of`, `backend/http/auth.md`). Une requête
sans jeton passe telle quelle, anonyme : une route ouverte à tous lui répond, une route
`AllowedCaller.authenticated` la refuse en 401 (`backend/http/endpoints/global.md`, « Qui peut appeler une
route »). Un jeton que `callerOf` refuse reçoit un 401 et compte un échec sur le quota des
preuves ratées de l'adresse (`backend/http/endpoints/global.md`, « Le quota des preuves ratées »). Un jeton accepté
inscrit son `AuthenticatedCaller` (le compte, le rôle, la session, l'expiration) dans le
`RequestScope`, où le filtre par propriétaire des tables, la sécurité au niveau ligne et
`context.caller` le lisent.

`callerOf(token)` vérifie la signature et l'expiration du jeton d'accès, que son rôle est
déclaré, puis que sa session existe encore. Tout échec rend null sans dire pourquoi. La
session est lue en base au plus une fois toutes les dix secondes par session et par
instance : une révocation est vue partout en dix secondes au plus, au prix d'une requête
par session et par instance toutes les dix secondes plutôt qu'une par appel.

L'en-tête `Authorization: Bearer` appartient à `auth` dès qu'un rôle est déclaré : un
middleware du projet qui lirait un autre jeton porteur ne le verrait jamais, puisque le
jeton refusé reçoit son 401 avant lui. Laisser passer anonyme un jeton refusé est
écarté : rien ne compterait alors les jetons forgés contre l'adresse, puisque
`Endpoints` ne lit aucun identifiant.

## La configuration

| Variable | Obligatoire | Effet |
| --- | --- | --- |
| `SESSION_SECRET` | oui, 32 caractères au moins | signe les jetons d'accès, dérive les jetons de rafraîchissement |
| `SESSION_SECRET_PREVIOUS` | non, 32 caractères au moins, autre que les deux secrets | le secret que `SESSION_SECRET` remplace, dont les jetons d'accès restent acceptés |
| `TOKEN_SECRET` | oui, 32 caractères au moins, autre que le précédent | clé des HMAC des jetons à usage unique |
| `PUBLIC_URL` | avec `MAIL_URL` | l'adresse de l'application que les liens ouvrent |
| `GOOGLE_CLIENT_IDS` | non | identifiants clients chez Google, séparés par des virgules |
| `APPLE_CLIENT_IDS` | non | identifiants clients chez Apple (le *Services ID* ou le *bundle ID*) |
| `APPLE_TEAM_ID` | avec les deux suivantes | l'identifiant de l'équipe chez Apple |
| `APPLE_KEY_ID` | avec les deux autres | l'identifiant de la clé de Sign in with Apple |
| `APPLE_PRIVATE_KEY` | avec les deux précédentes | le PEM de la clé `.p8`, ses retours à la ligne réels ou écrits `\n` ; sa présence fait demander le code d'autorisation à `signIn.apple` |
| `PASSKEY_RP_ID` | non, l'hôte de `PUBLIC_URL` par défaut | le domaine pour lequel les passkeys sont faites |
| `PASSKEY_ORIGINS` | non, l'origine de `PUBLIC_URL` par défaut | les origines https du domaine ou de ses sous-domaines, et les `android:apk-key-hash:...` des applications, séparées par des virgules |
| `OPENID_<NOM>_ISSUER` | pour chaque fournisseur qu'un rôle nomme | l'émetteur, tel que ses jetons l'écrivent, en https |
| `OPENID_<NOM>_CLIENT_IDS` | avec l'émetteur | les identifiants clients chez ce fournisseur, séparés par des virgules |

Toutes ne sont lues que si le projet déclare un rôle. Une variable absente ou invalide
arrête le démarrage avec une `ConfigurationError` qui la nomme sans jamais citer sa valeur.

## Ce qui part avec les données

- les neuf tables, dans le dump, condensats et secrets scellés compris ;
- `SESSION_SECRET` et `TOKEN_SECRET`, recopiés sur la nouvelle cible, sans quoi chaque
  session et chaque lien en cours deviennent invalides, et, pour `TOKEN_SECRET`, chaque
  application d'authentification et chaque code de secours cessent de s'ouvrir : leurs
  titulaires ne pourraient plus se connecter sans les refaire ; les jetons d'Apple ne
  s'ouvriraient plus non plus, et un compte supprimé ne serait plus révoqué chez Apple ;
- `APPLE_TEAM_ID`, `APPLE_KEY_ID` et `APPLE_PRIVATE_KEY`, quand le projet se connecte par
  Apple ;
- les `OPENID_<NOM>_ISSUER` et `OPENID_<NOM>_CLIENT_IDS`, inchangés : une identité est
  gardée par son identifiant chez l'émetteur, et un autre émetteur pour le même nom ne
  retrouverait aucun compte.

## Les choix de forme

| Retenu | Écarté | Pourquoi |
| --- | --- | --- |
| un rôle par élément `<role>` | une liste de rôles tenue à la main, comme un `lib/roles.dart` | la forme de toutes les capacités ; aucune liste à tenir en dehors du dossier `*.alchemy`, qu'alchemy édite |
| l'ouverture par le serveur généré dès qu'un rôle est déclaré | un `Auth.open(settings, roles:, deliver:)` dans `init` | « Comment `auth` s'ouvre » |
| `authentication()`, un `bearerAuthentication` posé par le serveur, 401 sur un jeton refusé | un résolveur qui rendrait un appelant anonyme sur tout échec | un jeton forgé compte contre l'adresse |
| sept rappels, `onAccountCreated`, `onSignedIn`, `onPasswordChanged`, `onBanned`, `onContactChanged`, `onAccountDeleted`, `onRoleChanged` | des événements avec des abonnés en ligne ou différés | scribe n'a pas de capacité d'événements |
| un `SmtpClient<AuthMail>` par but, remplaçable par rôle | une fonction `deliver(AuthMessage)` donnée par le projet | `backend/capabilities/security/auth/message/mail.md`, « Les courriels » |
| neuf tables dans `tables/scribe.yaml`, et `gen/database.dart`, vérifié par le test doré | des modèles annotés et des `.g.dart` de `build_runner` ; des fonctions `@database` Dart | la forme des tables d'un projet, lue par le seul lecteur des tables, qui ne connaît aucun langage |
| `RateLimiter.port` et `refundPort` | un limiteur global qu'il faudrait ouvrir avant | compte en mémoire sans Valkey, ce qui sert les tests et un serveur monté à la main |
| `emailVerifiedAt != null`, `banHoldsNow` | des méthodes écrites sur les modèles (`emailVerified`, `holdsAt`) | un modèle généré ne porte pas de méthode écrite à la main |
| un nom de rôle de 2 à 32 minuscules, chiffres ou tirets | un nom qui accepte `_` | un nom de rôle est un nom de membre en kebab case |
| `onSignUp` facultatif | `onSignUp` obligatoire | un rôle qui ne fait que se connecter, une console d'administration, n'écrit rien à l'inscription |

## Les tests

`test/src/capabilities/security/auth/` reprend l'arbre de `lib/src/capabilities/security/auth/`.
Sans service tournent le jeton d'accès, le hacheur, les primitives (vecteurs de la RFC 6238 et
de la RFC 4648), les clés COSE, les contrôles WebAuthn et la vérification OpenID Connect
(`credential/provider/verification/open_id_verifier_test.dart`, `none`, HS256 signé avec le
module RSA, `crit` et les autres refus). Les flux tournent contre Postgres et Valkey
(`DATABASE_TEST_URL`, `VALKEY_TEST_URL`), chacun dans une portée de requête avec une adresse
IP à lui (`support/auth_harness.dart`), pour que les limiteurs ne se mélangent pas d'un test à
l'autre ; un test qui touche à un budget partagé (celui des SMS d'un rôle) tire un nom de rôle
neuf, puisque Valkey garde les compteurs d'un passage à l'autre.

Les fournisseurs tournent contre de faux services locaux, `support/fake_open_id.dart` et
`support/fake_apple.dart`, et les fuites contre une page de plages locale. Les passkeys sont
faites et signées par `support/virtual_authenticator.dart`, un authentificateur en mémoire
sur P-256 qui écrit l'attestation `none` en CBOR et signe en ECDSA déterministe (RFC 6979).
Les courriels partent dans la boîte de `SmtpCapability.fake()`, que `sentMails()` et
`sentNotices()` lisent, groupés par gabarit ; un test qui veut le dernier courriel d'un but le
cherche par son but. Les SMS partent dans celle de `SmsCapability.fake()` (`sentSms()`,
`lastSmsCode`). Un test livre les courriels pour de vrai, par la file `mail` sur un broker en
mémoire, à Mailpit (`SMTP_TEST_URL`, `MAILPIT_TEST_URL`).

`scribe_server_test.dart` démarre un serveur de projet avec un rôle (ouverture, balayage, 401
sur un jeton forgé), sans rôle, et sans `SESSION_SECRET`, où il s'arrête en la nommant. Côté
`scribe_cli`, `model_codegen_test.dart` génère et analyse un rôle, `server_source_test.dart`
vérifie les `roles` d'`App`, et `model_golden_test.dart` le fichier des tables.

## Ce qui reste ouvert

- **Aucun SMS, aucune passkey, aucun échange avec Apple et aucun fournisseur OpenID
  Connect réels n'ont été essayés de bout en bout** : les pilotes SMS sont vérifiés contre
  un faux fournisseur, les passkeys contre un authentificateur virtuel, l'échange et la
  révocation d'Apple contre un faux Apple local qui suit la documentation d'Apple, et
  OpenID Connect contre un faux émetteur local. Le premier projet qui les ouvre les
  vérifie avec un vrai téléphone, un vrai navigateur, une vraie clé `.p8` et un vrai
  Keycloak ou Entra ID.
- **Un compte créé dans un rôle `requireMfa` par Google ou Apple** reçoit aussi
  `MfaEnrollmentRequired` : le client doit savoir l'afficher après une connexion par un
  fournisseur.
- **Une connexion par l'ancien mot de passe en cours pendant un changement de mot de
  passe** garde sa session : le changement ferme les autres sessions puis la connexion,
  qui avait vérifié l'ancien mot de passe juste avant, écrit la sienne. La relecture du
  compte après l'écriture de la session (`completeSession`) ne le voit pas, puisque le mot
  de passe vit dans `__credentials__`. Le fermer demanderait de relire aussi l'identifiant
  qui a servi, ce que `completeSession` ne reçoit pas ; de même, `changeRole` écrit dans
  une transaction, si bien qu'une connexion qui relit le compte avant sa validation garde
  sa session, d'un rôle que le compte n'a plus. Les deux demandent qu'une connexion soit
  en vol au moment exact du changement.
- **Un en-tête d'appareil à chaque requête**, écarté : `DeviceProof`, l'identifiant et le
  jeton de confiance, passe dans les seules routes d'authentification, là où il sert.
