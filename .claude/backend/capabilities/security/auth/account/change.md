# Ce que le titulaire change de son compte

`account/change/` porte `AccountChanges` (`Auth.user.account`), son résultat scellé
`AccountChange` (`Changed`, `CodeSent`, `TotpStarted`, `RecoveryCodesIssued`,
`PasskeyCreation`, `ChangeRefused` et `ChangeRefusal`), et la preuve d'une adresse par lien
(`email_proof.dart`, le travail d'`AuthCapability.requestEmailVerification` et
`verifyEmail`). La preuve récente d'une session, que chaque changement demande, vit dans
`session/` (`Reauthentication`, `backend/capabilities/security/auth/session.md`).

## La réauthentification et les changements d'un compte

Une session vit des semaines, sur un téléphone qu'on laisse déverrouillé ou qu'on se fait
voler. Remplacer l'adresse ou le téléphone, poser un mot de passe ou supprimer le compte
remet le compte à quelqu'un ou le termine : ces changements demandent que le titulaire
ait prouvé qui il est **sur cette session depuis dix minutes au plus**
(`Sessions.recentProof`, d'après `authenticatedAt` de la session), à la connexion ou par
`Auth.user.reauthenticate` :

- `.password(caller, password)`, qui compte chaque appel sur l'adresse IP comme une
  connexion, et ses échecs sur le même budget que le changement de mot de passe, cinq par
  quart d'heure et par compte ;
- `.sendCode(caller)` puis `.confirm(caller, challenge, code)`, un code envoyé à l'adresse
  du compte, ou par SMS à son téléphone quand il n'a pas d'adresse, lié à la session. Il
  compte sur les mêmes limites que tout code envoyé à cette adresse : les codes demandés
  par l'adresse IP pour ce contact, ceux envoyés à l'adresse ou au numéro et, par SMS, le
  budget horaire du rôle (`Contact.callerLimit`, `Contact.limitsOf`), plus les cinq codes
  par heure et par compte. Une session volée n'envoie donc pas plus de SMS, ni à un numéro
  ni au total du rôle, qu'une connexion par SMS.

Sinon, le changement rend `ChangeRefused(ChangeRefusal.reauthenticationRequired)` et le
client demande la preuve avant de réessayer. Chaque appel prend l'`AuthenticatedCaller` de
la requête (`context.caller.account!`), et `callerAccount` refuse un appelant d'un autre
rôle, prouvé autrement que par une session, ou dont la session a été fermée depuis.

`Auth.user.account` porte les changements, qui rendent `AccountChange` : `Changed`,
`CodeSent(challenge)` ou `ChangeRefused(reason)`.

- **Une nouvelle adresse ou un nouveau téléphone est prouvé avant de remplacer l'ancien** :
  `requestEmailChange` envoie un code à la nouvelle adresse (`requestPhoneChange`, par SMS
  au nouveau numéro, dans les préfixes et le budget du rôle), lié à la session, et
  `confirmEmailChange` (ou `confirmPhoneChange`) l'écrit, comptée comme prouvée. Personne ne
  déplace un compte vers une adresse qu'il ne tient pas. Une adresse qu'un autre compte du
  rôle tient rend `unavailable` dès la demande : l'appelant est authentifié depuis peu et
  limité à trois changements par heure, et lui envoyer un code pour rien serait pire.
- **Une fois le changement fait**, les autres sessions du compte se ferment, l'ancienne
  adresse reçoit l'avis `emailChanged` (le changement de téléphone envoie `phoneChanged` à
  l'adresse du compte), les codes et liens envoyés à l'ancienne adresse sont supprimés, et
  `onContactChanged` est prévenu.
- **`delete(caller)`** supprime le compte et tout ce qui en pend, par
  `AuthCapability.deleteAccount`, qui ferme d'abord ses sessions puis prévient
  `onAccountDeleted`, où le projet retire ses propres lignes du compte.
  `AuthCapability.deleteAccount` se passe de preuve, pour une console d'administration qui
  fait ses propres contrôles.
- **`Auth.user.passwords.set(caller, password)`** donne un mot de passe à un compte créé par
  code ou par Google, qui n'en a pas à rendre à `change`, ou le remplace sans l'ancien, sur
  une session à la preuve récente ; les autres sessions se ferment.
