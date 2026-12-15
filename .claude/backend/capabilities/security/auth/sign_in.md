# La connexion par code

`sign_in/` porte `SignIn` (`Auth.user.signIn`), une façade : chaque méthode délègue au flux
de sa famille, le mot de passe à `credential/password/`, la passkey à
`credential/passkey/`, Google, Apple et OpenID Connect à `credential/provider/`, le second
facteur à `credential/mfa/`. Reste ici ce qui n'appartient qu'à la connexion : le
résultat scellé `SignInResult` et ses cas, et la connexion par un code envoyé à une adresse
(`code_sign_in.dart`), que `Contact` rend la même par courriel et par SMS (`backend/capabilities/security/auth/contact.md`).

## La connexion par code, sans mot de passe

`signIn.emailCode(email:, device:, fields:)` envoie un code de six chiffres à l'adresse et
rend `ChallengeRequired`, qu'un compte du rôle tienne l'adresse ou non :

- le titulaire d'un compte reçoit un code de connexion (`TokenPurpose.emailSignIn`, dix
  minutes, gabarit `auth-email-code`) ;
- une adresse nouvelle reçoit le code d'une inscription (`TokenPurpose.signUp`, gabarit
  `auth-sign-up-code`), qui garde les `fields` jusqu'à la confirmation, comme une
  inscription qui prouve l'adresse d'abord (`backend/capabilities/security/auth/sign_up.md`, « L'inscription »).

`signIn.confirm` dépense l'un ou l'autre depuis l'appareil pour lequel il est parti. Le
code prouve l'adresse, comptée comme vérifiée dès lors, et l'appareil, qui reçoit la
confiance sans second code ; une adresse prouvée là pour la première fois remet d'abord le
compte à son titulaire, sans rien de ce qu'il avait gagné avant, mot de passe compris
(`backend/capabilities/security/auth/account/lifecycle.md`, « Remettre un compte à qui
prouve son adresse ») ; la session passe par le bannissement et `admits` comme toute
autre, et la méthode de son `AccountEvent` est `email`. Un compte créé par code n'a pas de
mot de passe : une connexion par mot de passe le refuse comme une adresse inconnue, et
`passwords.requestReset` lui en donne un.

Une seule réponse pour les deux cas est le seul moyen de ne pas dire qui a un compte ; le
courriel, lui, dit au titulaire de l'adresse ce qui se passe. Ouvrir la connexion par code
à chaque rôle par défaut n'affaiblit rien : qui lit la boîte d'une adresse peut déjà
réinitialiser le mot de passe du compte qu'elle tient. Le code demande le courriel : sans
lui, l'appel lève une `StateError`.

## La connexion par SMS

`signIn.phoneCode(phone:, device:, fields:)` fait par SMS ce que `emailCode` fait par
courriel (`sign_in/code_sign_in.dart`, avec `Contact.phone`) : un code de connexion
(`TokenPurpose.phoneSignIn`) au téléphone d'un compte, le code d'une inscription
(`TokenPurpose.phoneSignUp`) à un numéro nouveau, la même réponse `ChallengeRequired`
dans les deux cas, et `signIn.confirm` qui dépense l'un ou l'autre. Le code prouve le
téléphone (`phoneVerifiedAt`) et l'appareil, et la méthode de l'`AccountEvent` est
`phone`. Un compte créé par SMS n'a ni adresse ni mot de passe.

Le numéro est lu en forme internationale (`normalizePhone` de la capacité `sms`) et doit
commencer par un préfixe que le rôle nomme avec `..phonePrefix('+33')` ; sans préfixe, le
rôle n'envoie aucun SMS, et un numéro hors des préfixes rend `invalidInput` avant tout
envoi. Un SMS coûte, et des numéros de quelques pays sont loués par des fraudeurs qui font
écrire un serveur en boucle pour une part de ce que l'opérateur facture : quatre barrières
s'empilent, dans l'ordre, et la suivante ne compte rien quand la précédente refuse :

| Barrière | Seau | Quota |
| --- | --- | --- |
| les préfixes du rôle | le numéro | ce que le rôle nomme |
| l'appelant | l'adresse IP | 5 par heure |
| le numéro | le SHA-256 du numéro | 3 par quart d'heure, une heure de punition |
| le budget du rôle | tout le rôle | `smsPerHour`, 300 par défaut |

Le budget est la dernière garde contre une fraude qui fait tourner à la fois ses numéros
et ses adresses : une fois épuisé, les SMS du rôle rendent `tooManyAttempts` jusqu'à ce que
l'heure se recharge.
