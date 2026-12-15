# La double authentification

`credential/mfa/` porte `Totp` (RFC 6238), `RecoveryCodes`, `Factors` (l'application
d'un compte, son secret scellé et ses codes de secours), `RoleMfa` (`Auth.user.mfa`) et le
second facteur d'une connexion (`second_factor.dart`).

Un mot de passe volé, ou un code hameçonné, n'ouvre rien quand le compte demande aussi le
code d'une application d'authentification, qui ne vit que sur le téléphone de son
titulaire. Les codes sont ceux de la RFC 6238 : six chiffres, trente secondes, HMAC-SHA1,
les paramètres que toutes les applications lisent dans un QR code sans rien demander
(Google Authenticator, Authy, 1Password) ; un code plus long ou un autre hachage ne serait
pas lu par toutes. Un code est accepté pour son pas et les pas voisins, si bien qu'une
horloge décalée de trente secondes passe.

`Totp.codeAt` et `Totp.matchingStep` demandent le code et le pas au kit de `scribe/core`
(`totpCode`, `totpMatchingStep`, `core/kit.md`, « Les codes d'authentification »), qui
compare chaque candidat en temps constant, si bien que la vérification ne s'écrit qu'une
fois, en Rust. Le tirage du secret (`Totp.newSecret`) et l'adresse
`otpauth://` (`Totp.uri`) restent en Dart : l'un est un tirage aléatoire, l'autre une mise
en forme, et ni l'un ni l'autre ne doit s'accorder d'un langage à l'autre.

- **Le secret se scelle, il ne se hache pas** : chaque code en est calculé, il faut donc
  le relire. `SealedBox` le chiffre en AES-256-GCM sous une clé dérivée de `TOKEN_SECRET`,
  avec un nonce aléatoire et le compte pour données associées : un secret recopié sur la
  ligne d'un autre compte ne s'ouvre pas, et une copie de la table sans `TOKEN_SECRET` ne
  donne rien. La clé venant d'un secret qui part déjà avec les données, aucune variable ne
  s'ajoute. Le chiffrement des colonnes de scribe (`DATABASE_ENCRYPTION_KEYS`) est écarté
  ici : il ne lie pas un chiffré à sa ligne, et il demanderait à chaque projet une clé de
  plus pour une fonction de `auth`.
- **Un code ne sert qu'une fois** : le pas du dernier code accepté est gardé
  (`lastStep`), et l'écriture du pas suivant est conditionnée au précédent, si bien que
  deux présentations simultanées du même code n'en ouvrent qu'une.
- **Dix codes de secours**, de dix caractères base32 (50 bits), écrits `ABCDE-FGHIJ`,
  rendus une fois à la confirmation de l'application, gardés en HMAC sous `TOKEN_SECRET`
  et dépensés chacun une fois. Sans eux, un téléphone perdu enferme son titulaire dehors,
  et le seul retour serait un support à qui un attaquant peut aussi parler.

`Auth.user.mfa.enrollTotp(caller)` rend `TotpStarted` (le secret en base32 et l'adresse
`otpauth://` du QR code, nommée par `totpIssuer`, l'hôte de `PUBLIC_URL` ou le nom du
rôle), et `confirmTotp(caller, code)` confirme l'application par un premier code et rend
`RecoveryCodesIssued`. Ajouter ou retirer une application, et refaire les codes de
secours, demande une session à la preuve récente ; un compte qui a déjà une application
la retire d'abord, pour qu'une session volée ne puisse pas la remplacer par la sienne.

**À la connexion**, une fois l'application confirmée, chaque entrée, mot de passe, code
par courriel ou SMS, Google ou Apple, s'arrête après le bannissement et `admits` sur
`MfaRequired`, un ticket de cinq minutes lié à l'appareil, sans défi par courriel : le
second facteur est une preuve plus forte. `signIn.secondFactor(challenge:, code:,
device:)` prend le code de l'application ou un code de secours, laisse le ticket en place
tant que le code est faux, compte cinq échecs par quart d'heure et par compte, puis
redemande le bannissement et `admits` et ouvre la session ; un appareil inconnu reçoit la
confiance et son titulaire l'avis `newDevice`. Un code de secours dépensé envoie l'avis
`recoveryCodeUsed`.

**Avec `..requireMfa()`**, un compte sans application ne reçoit pas de session : sa
connexion rend `MfaEnrollmentRequired`, avec le secret d'une nouvelle application, et
`signIn.secondFactor` ouvre la session une fois un premier code reçu, avec les codes de
secours dans `SignedIn.recoveryCodes`. Une inscription dans un tel rôle crée le compte
sans session et rend la même réponse. Le réglage sert un rôle dont les gens tiennent les
clés du projet, une console d'administration par exemple.
