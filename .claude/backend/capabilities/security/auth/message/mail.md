# Les courriels

`message/mail/` porte `AuthMail`, `AuthNotice` et `AuthNoticeKind`, les gabarits des codes
et des liens (`auth_emails.dart`, avec `scribeEmailOf`) et ceux des avis
(`notice_emails.dart`, avec `scribeNoticeOf`).

Les codes et les liens partent par la capacité `smtp` : un courriel rendu, mis dans la
file `mail` et livré par n'importe quelle instance (`backend/capabilities/global.md`, « Le courriel »), si bien
qu'un serveur de courriel lent ne retient jamais la requête. Chaque but a son gabarit, un
`SmtpClient<AuthMail>` :

| But | Gabarit de scribe | Ce que porte `AuthMail` |
| --- | --- | --- |
| code de connexion | `auth-sign-in-code`, « Your sign-in code » | `secret`, les six chiffres |
| code d'inscription | `auth-sign-up-code`, « Confirm your email » | `secret`, les six chiffres ; `accountId` est null |
| code de connexion sans mot de passe | `auth-email-code`, « Your sign-in code » | `secret`, les six chiffres |
| code de réauthentification | `auth-reauthentication-code`, « Confirm it is you » | `secret`, les six chiffres |
| code d'une nouvelle adresse | `auth-email-change-code`, « Confirm your new email » | `secret`, envoyé à la nouvelle adresse |
| réinitialisation | `auth-password-reset`, « Reset your password » | `link`, `<PUBLIC_URL>/reset-password#token=...` |
| preuve d'adresse | `auth-email-verification`, « Confirm your email » | `link`, `<PUBLIC_URL>/verify-email#token=...` |

Les gabarits de scribe sont écrits en anglais simple, texte et HTML échappé. Un projet les
reformule par rôle : il déclare ses propres courriels de modèle `AuthMail` dans `<email>`
de son dossier `*.alchemy`, et `<emails>` du rôle les associe aux créneaux du rôle, que le générateur
écrit en `..emails(passwordReset: Smtp.passwordReset)`. Un courriel de `text` « Ouvre ce lien
dans les {{lifetime.inMinutes}} minutes : {{link}} » reçoit les champs d'`AuthMail`.

Un avis au titulaire d'un compte, qu'il n'a pas demandé, a son propre gabarit par sorte, un
`SmtpClient<AuthNotice>`. Un rôle remplace les cinq premiers de cette table par `notices`
(`<notices>` du rôle, vers un courriel de modèle `AuthNotice`) ; les cinq derniers n'ont pas
de créneau et gardent le gabarit de scribe :

| Sorte | Gabarit de scribe | Quand |
| --- | --- | --- |
| `accountExists` | `auth-account-exists`, « You already have an account » | une inscription avec son adresse, dans un rôle qui prouve l'adresse d'abord |
| `emailChanged` | `auth-email-changed`, « Your email was changed » | l'adresse remplacée, envoyé à l'ancienne |
| `phoneChanged` | `auth-phone-changed`, « Your phone number was changed » | le téléphone remplacé, envoyé à l'adresse du compte |
| `newDevice` | `auth-new-device`, « New sign-in to your account » | une session ouverte sans code sur un appareil inconnu |
| `passwordChanged` | `auth-password-changed`, « Your password was changed » | un mot de passe remplacé, par lien, par changement ou posé sur une session récente |
| `mfaEnabled` | `auth-mfa-enabled`, « Two-step sign-in is on » | une application d'authentification confirmée |
| `mfaDisabled` | `auth-mfa-disabled`, « Two-step sign-in is off » | l'application retirée |
| `recoveryCodeUsed` | `auth-recovery-code-used`, « A recovery code was used » | un code de secours dépensé pour se connecter |
| `passkeyAdded` | `auth-passkey-added`, « A passkey was added to your account » | une passkey ajoutée |
| `passkeyRemoved` | `auth-passkey-removed`, « A passkey was removed from your account » | une passkey retirée |

`AuthNotice` porte la sorte, le compte, le rôle, l'adresse, et l'adresse IP et le
`User-Agent` de la requête qui l'a causé, jamais un secret ; les gabarits de scribe écrivent
les deux derniers entre parenthèses quand ils sont connus. Un rôle fait taire une sorte par
`<mutedNotices>` du rôle, que le générateur écrit en
`..muteNotice(AuthNoticeKind.newDevice)`, pour des gens qui l'apprennent autrement, un
rôle qui se connecte depuis des appareils partagés toute la journée par exemple ; tous les
avis partent par défaut, puisque c'est par eux qu'un vol se remarque.

`AuthMail` porte le but, le compte, le rôle, l'adresse, le secret et le lien ; un gabarit
qui construit son propre lien, vers une application mobile par exemple, lit `secret`. Le
lien porte le jeton dans le fragment (`#token=`), qu'un navigateur n'envoie jamais à un
serveur : le jeton reste hors des journaux d'accès et des en-têtes `Referer`, et la page
le lit puis appelle la route qui le dépense.

**Sans courriel, rien ne part et rien n'est promis.** `auth` ne crée un code ou un lien
que si `SmtpCapability` envoie (le courriel est ouvert, ou un test a appelé `fake()`) et,
pour un lien, si `PUBLIC_URL` est posée : sans cela, aucun appareil n'est mis au défi,
aucun lien de réinitialisation ne part et `requestEmailVerification` rend false, puisque
rien ne pourrait joindre le propriétaire du compte. Un seul gabarit qui choisirait ses mots selon le but est écarté : chacun se reformule seul,
et un projet qui ne change que le lien de réinitialisation ne réécrit pas les autres.
Une fonction d'envoi donnée à l'ouverture (`deliver`) est écartée : elle demanderait à
chaque projet de recopier le routage vers ses gabarits, que scribe fait une fois.
