# Les comptes

Un compte est une ligne de `__accounts__`, d'un rôle, avec son adresse, son téléphone et
la preuve de chacun (`backend/capabilities/security/auth/tables.md`). `account/` porte ce qui le décrit et ce que le projet en
apprend : `AccountEvent`, les rappels (`AccountCallbacks`), la condition d'entrée d'un rôle
(`Admission`, `Admitted`, `NotAdmitted`) et `callerAccount`, qui retrouve le compte et la
session de l'appelant d'une requête. Il se divise en deux familles : `lifecycle/`, la vie
d'un compte du point de vue du projet (`backend/capabilities/security/auth/account/lifecycle.md`), et `change/`, ce que son
titulaire en change (`backend/capabilities/security/auth/account/change.md`).

## Les rappels, à la place des événements

scribe n'a pas de capacité d'événements (`backend/capabilities/shared.md`, « Les rappels des tâches et du
courriel »). Ce qu'un projet veut apprendre de la vie d'un compte passe par sept
rappels de `AuthCapability`, qui reçoivent un `AccountEvent` :

| Rappel | Quand |
| --- | --- |
| `onAccountCreated` | une inscription, quelle qu'en soit la méthode, une fois le compte et sa première session écrits ; la session qui l'accompagne ne lance pas aussi `onSignedIn` |
| `onSignedIn` | une session ouverte pour un compte existant |
| `onPasswordChanged` | un mot de passe remplacé, par un lien (méthode `reset`) ou par son propriétaire (`password`) |
| `onBanned` | un bannissement, sessions fermées |
| `onContactChanged` | une adresse (`email`) ou un téléphone (`phone`) remplacé par son titulaire |
| `onAccountDeleted` | un compte supprimé (`delete`), ses lignes de `auth` parties ; le projet y retire les siennes |
| `onRoleChanged` | un compte déplacé vers un autre rôle (`role`), ses sessions fermées ; l'événement porte le nouveau rôle et l'ancien (`previousRole`, `previous_role` en JSON) |

```dart
// dans init, depuis main.dart
AuthCapability.onAccountCreated(
  (event) => Queue.welcomeEmails.push(WelcomeEmail(accountId: event.accountId)),
);
```

`AccountEvent` porte l'identifiant du compte, son rôle et la méthode (`password`, `email`,
`phone`, `google`, `apple`, `openid:<nom>`, `passkey`, `reset`, `ban`, `delete`), jamais une adresse ni un secret ; c'est un `JsonModel`, si bien
qu'un rappel dont le travail doit survivre à un redémarrage le pousse tel quel dans une
file. Les rappels suivent la règle commune (`Callbacks<T>`, `capabilities/shared/`) : ils
tournent dans le processus qui a servi la requête, après le travail qu'ils rapportent,
l'un après l'autre ; un rappel qui lève est journalisé sous `callback failed` avec le
compte, et le suivant tourne quand même, si bien qu'une connexion ne dépend jamais d'un
rappel. `AuthCapability.reset()` les oublie, une nouvelle ouverture les garde.

La décision d'admettre un compte n'est pas un rappel : c'est le réglage `admits` du rôle, une fonction qui répond `Admitted`
ou `NotAdmitted`, qui admet tout le monde quand le rôle n'en donne pas, et qui est
interrogée avant l'inscription comme avant chaque connexion.
