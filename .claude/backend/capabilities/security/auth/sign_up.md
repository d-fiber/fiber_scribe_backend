# L'inscription

`sign_up/` porte `SignUp` (`Auth.user.signUp`).

Les limiteurs, puis la condition du rôle sur le compte à créer, puis le condensat du mot
de passe, calculé hors de toute transaction pour la garder courte. La suite dépend du
rôle.

**Par défaut, le compte est créé tout de suite.** `createAccount`
(`account/lifecycle/account_creation.dart`) écrit, **dans une seule transaction**
(`DatabaseCapability.transaction`), le compte, l'identifiant, les lignes du projet
(`onSignUp`), la confiance de l'appareil et la session ; un échec à n'importe quelle étape
annule tout. Le lien de preuve de l'adresse part une fois le compte créé, puis
`onAccountCreated` est prévenu. Une adresse déjà prise par un compte du rôle rend
`unavailable` : une inscription qui ouvre une session ne peut pas cacher qu'une adresse est
en service dans son rôle, et ne dit rien des autres rôles. Le limiteur de la personne
visée, trois inscriptions par quart d'heure, rend l'énumération lente.

**Avec `..requireVerifiedEmail()`, l'adresse est prouvée avant que le compte existe.**
`signUp.password` rend alors `ChallengeRequired` que l'adresse soit libre ou prise :

- une adresse libre reçoit un code de six chiffres (`TokenPurpose.signUp`, quinze minutes,
  lié à l'appareil). Le jeton, sans compte, garde dans sa colonne secrète `payload` le
  condensat du mot de passe et les champs de l'inscription (16 Kio de JSON au plus,
  `invalidInput` au-delà ou pour une valeur que JSON n'écrit pas). `signIn.confirm` dépense
  le code, interroge de nouveau `admits`, puis crée le compte par `createAccount`, l'adresse
  prouvée ;
- le titulaire d'une adresse prise reçoit l'avis `AuthNoticeKind.accountExists`
  (« quelqu'un a tenté de créer un compte avec ton adresse »), et le défi rendu, tiré comme
  un vrai (`OneTimeTokens.decoy`), ne nomme aucun code : le confirmer échoue comme un
  mauvais code.

Les deux réponses ne se distinguent pas, le mot de passe est haché dans les deux cas, et
aucun compte ne tient jamais une adresse que son propriétaire n'a pas prouvée : personne ne
peut prendre l'adresse d'un autre en attendant qu'il arrive. Créer le compte non vérifié et
refuser la connexion jusqu'à la preuve est écarté : un tel compte occuperait l'adresse, et
il faudrait décider qui le récupère quand le vrai propriétaire s'inscrit. Le réglage
demande le courriel : sans lui, une inscription du rôle lève une `StateError`, puisque
personne ne pourrait recevoir le code.
