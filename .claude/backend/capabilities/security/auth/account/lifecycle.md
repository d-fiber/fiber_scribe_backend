# La vie d'un compte

`account/lifecycle/` porte ce qui crée, déplace, bannit, remet et supprime un compte :
`createAccount` et `NewCredential` (`account_creation.dart`), `moveToRole`
(`role_change.dart`), `banAccount`, `liftBan`, `banReasonOf` et `banHoldsNow`
(`account_bans.dart`), `claimAccount` (`account_claim.dart`), `deleteAccountOf`
(`account_deletion.dart`). Les méthodes
d'`AuthCapability` (`changeRole`, `ban`, `unban`, `deleteAccount`) y délèguent et gardent
leur nom et leur contrat : la classe de la capacité ne porte que son ouverture, et chaque
travail vit avec sa famille.

`createAccount` écrit le compte, son identifiant, les lignes du projet, la confiance de
l'appareil et la session dans une seule transaction (`backend/capabilities/security/auth/sign_up.md`, « L'inscription »).
`deleteAccountOf` ferme d'abord les sessions, lit l'identifiant Apple avant que les lignes
partent, supprime le compte, que la clé étrangère `ON DELETE CASCADE` suit dans toutes les
tables (`backend/capabilities/security/auth/tables.md`), révoque l'autorisation chez Apple (`backend/capabilities/security/auth/credential/provider/apple.md`),
puis prévient `onAccountDeleted`. Un bannissement remplace celui en vigueur, ferme les
sessions et prévient `onBanned` ; `banReasonOf` le relit à chaque ouverture de session,
avant et une fois la session écrite (`completeSession`), si bien qu'une connexion en cours
au moment du bannissement ne garde pas de session.

## Remettre un compte à qui prouve son adresse

Une inscription par mot de passe, dans un rôle sans `requireVerifiedEmail`, crée un compte
dont l'adresse n'est pas prouvée. Rien ne dit que son auteur tient cette adresse : il peut
l'avoir prise à quelqu'un d'autre, puis ajouter une passkey, une application
d'authentification et ses codes de secours, garder ses sessions et ses appareils de
confiance, et attendre que le vrai titulaire arrive. **Quand une adresse jamais prouvée
l'est par un lien de réinitialisation ou par un code de connexion** (`Passwords.reset`,
`_proven` de `sign_in/code_sign_in.dart`), `claimAccount` retire, avant que la preuve
soit écrite, tout ce que le compte a gagné avant elle : ses sessions se ferment, et ses
identifiants (mots de passe et fournisseurs), ses passkeys, son application et ses codes
de secours, ses appareils de confiance et ses jetons en attente partent. La
réinitialisation pose ensuite le nouveau mot de passe ; la connexion par code ouvre sa
session, sans mot de passe, et son titulaire en pose un par `passwords.set` s'il le veut.
Le retrait passe avant l'écriture de la preuve : une panne au milieu laisse l'adresse non
prouvée, et la preuve suivante recommence. Une fois la preuve écrite, les sessions se
ferment une seconde fois, et une connexion relit le compte une fois sa session écrite
(`completeSession`) : une connexion de l'auteur du compte en cours pendant la remise, qui
avait vérifié son mot de passe juste avant que les identifiants partent, voit la preuve
et ferme sa session, ou bien sa session a été écrite avant la seconde fermeture, qui
l'emporte (test « leaves no session to a sign-in of the maker under way while the owner
proves the address »). Sans ces deux pas, une telle connexion garderait une session dans
le compte remis. La relecture rend `invalidCredentials` pour un compte disparu, passé à
un autre rôle, ou dont l'adresse, le téléphone ou leur preuve ont changé depuis que la
connexion l'a lu ; un changement de mot de passe, qui ne touche pas la ligne du compte,
n'y est pas vu (« Ce qui reste ouvert » de `global.md`).

Ce que paie un titulaire légitime qui ne prouve son adresse qu'à ce moment, une passkey ou
une application à refaire, et pour une connexion par code un mot de passe à reposer, est
le prix assumé de cette règle. Le lien de preuve d'adresse
(`AuthCapability.requestEmailVerification`, puis `verifyEmail`), l'étape qui suit
normalement une inscription par mot de passe, ne retire rien : il prouve l'adresse pour le
compte tel qu'il est. Un lien de preuve demandé par l'auteur d'un compte et suivi par le
titulaire de l'adresse donnerait donc le compte prouvé à son auteur ; le titulaire n'a
pourtant demandé aucun lien, et le courriel le lui dit.

Refuser l'ajout d'une passkey ou d'une application tant que l'adresse n'est pas prouvée
est écarté : le mot de passe, les sessions et les appareils de confiance de l'auteur
resteraient en place après une connexion par code du titulaire, et la règle demanderait
une raison de refus de plus dans `ChangeRefusal`, que chaque `switch` exhaustif d'un
projet devrait apprendre. Un fournisseur ne se lie déjà pas à un compte dont l'adresse
n'est pas prouvée (`backend/capabilities/security/auth/credential/provider/global.md`).

## Changer le rôle d'un compte

`AuthCapability.changeRole(accountId, role)` déplace un compte vers un autre rôle déclaré,
un client qui rejoint l'équipe par exemple. C'est une API de la capacité, sans preuve,
comme `ban` : une console d'administration l'appelle derrière ses propres contrôles. Elle
rend un `AccountChange` : `Changed`, `ChangeRefused(invalidInput)` pour un compte inconnu
ou déjà dans ce rôle, `ChangeRefused(unavailable)` quand un compte du rôle visé tient déjà
son adresse, son téléphone ou son identité chez un fournisseur, chacun unique dans un
rôle. Un rôle que `open` n'a pas reçu lève une `ArgumentError`.

Dans une transaction, conditionnée au rôle lu d'abord pour que deux déplacements
simultanés laissent le compte dans l'un ou l'autre : le rôle du compte et celui de ses
identifiants changent, ses codes et liens en attente, faits pour l'ancien rôle, sont
retirés, et **toutes ses sessions se ferment**. Le rôle est écrit dans chaque jeton
d'accès, et une session ouverte dans l'ancien rôle n'a jamais passé le second facteur que
le nouveau peut exiger : la connexion suivante passe par les règles du nouveau rôle, son
`admits`, ses appareils et son `requireMfa`, qui fait ajouter une application à un compte
qui n'en a pas avant toute session. Le compte garde son mot de passe, ses identités, ses
appareils, son application et ses passkeys. Le déplacement est écrit au journal (`role
changed`, avec le compte et les deux rôles) et prévient `onRoleChanged`.

Aucun avis n'est envoyé au titulaire : le déplacement vient de l'équipe du projet, pas
d'un tiers qu'il faudrait remarquer, et le projet le prévient depuis `onRoleChanged` s'il
le veut. Un avis de scribe demanderait un gabarit de plus que chaque projet devrait
reformuler.
