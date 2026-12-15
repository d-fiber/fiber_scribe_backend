# Les passkeys

Une passkey connecte par une empreinte, un visage ou un code de l'appareil, sans mot de
passe à voler ni code à hameçonner : le navigateur écrit l'origine de la page dans ce que
la passkey signe, et l'authentificateur l'empreinte du domaine pour lequel il l'a faite,
si bien qu'une page qui imite le site obtient une signature qui nomme la mauvaise origine.
scribe vérifie WebAuthn par le kit de `scribe/core` (`core/kit.md`), sans dépendance de
plus, pour que la vérification s'écrive une fois, en Rust, et qu'un langage à venir la
reprenne :

- la clé COSE d'une passkey est dans `encoding/`
  (`backend/capabilities/security/auth/credential/passkey/encoding.md`) ;
- la vérification WebAuthn et le domaine des passkeys sont dans `webauthn/`
  (`backend/capabilities/security/auth/credential/passkey/webauthn.md`) ;
- `PasskeyStore` garde les passkeys d'un compte, `RolePasskeys` (`Auth.user.passkeys`) les
  ajoute, les liste et les retire, et `passkey_sign_in.dart` connecte par l'une d'elles.

`Auth.user.passkeys.creationOptions(caller)` rend `PasskeyCreation`, les options de
`navigator.credentials.create` : un défi de cinq minutes lié à la session, une passkey
découvrable qui vérifie son utilisateur, ES256 et RS256, et les passkeys du compte
exclues. `register(caller, credential, name:)` vérifie la réponse et garde la passkey,
vingt au plus par compte, puis envoie l'avis `passkeyAdded`. Ajouter ou retirer une passkey
demande une session à la preuve récente.

**La connexion se fait sans identifiant** : `signIn.passkeyOptions(device:)` rend
`PasskeyChallenge` sans lister de passkey, la plateforme propose celles qu'elle tient pour
le domaine, et le serveur n'apprend rien de qui en a une avant la signature.
`signIn.passkey(credential:, device:)` dépense le défi (une réponse d'un autre appareil ne
le dépense pas, comme pour un code), retrouve la passkey par son identifiant, vérifie la
signature sur les données de l'authentificateur et l'empreinte des données client, et le
compteur : une passkey qui compte doit compter au-delà de son dernier usage, sinon une
copie est à l'œuvre, la connexion est refusée et écrite au journal. La plupart des
passkeys synchronisées signent zéro à chaque fois, ce qui est accepté. Une passkey ayant
vérifié son utilisateur vaut les deux facteurs : la connexion ne demande pas
d'application d'authentification, même dans un rôle `requireMfa`.
