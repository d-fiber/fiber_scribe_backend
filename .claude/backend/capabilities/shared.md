# Ce que les capacités partagent, `capabilities/shared/`

`lib/src/capabilities/shared/` porte ce que plusieurs capacités partagent. `realtime/`
y porte le bus du temps réel, ses transports, `RealtimeEvent`, `Topic` et `Presence`, les
seuls que `package:fiber_scribe_backend/capabilities.dart` exporte, parce que les familles temps réel et
les tables publiées en temps réel s'en servent (`backend/capabilities/realtime.md`).
Le reste n'est pas exporté : `DeclarationSeal` et la règle des noms déclarés, que décrit
`backend/capabilities/global.md`, « Déclarer ce qu'un projet utilise », `InFlight`,
`Logger.failure`, `Duration.wholeSeconds`, `Callbacks`, la liste des rappels, et
`JobSeal`, le sceau des travaux du courriel et des SMS, qui suivent.

## Les rappels des tâches et du courriel

```dart
// dans init, depuis main.dart
CronCapability.onFailed((event) async {
  await alerts.send('${event.cron} failed (${event.error})');
});
SmtpCapability.onRefused((event) async => metrics.count('mail.refused'));
```

scribe n'a pas de capacité d'événements. Un projet qui veut réagir à ce que font ses tâches,
son courriel et ses comptes, une alerte quand une tâche échoue, un compte des courriels
refusés, un courriel de bienvenue, donne un rappel à la classe de la capacité :
`CronCapability.onStarted`, `onSucceeded`, `onFailed` et `onSkipped`, qui reçoivent un
`CronEvent`, `SmtpCapability.onSent`, `onRefused` et `onFailed`, qui reçoivent un
`MailEvent`, et `AuthCapability.onAccountCreated`, `onSignedIn`, `onPasswordChanged`,
`onBanned`, `onContactChanged`, `onAccountDeleted` et `onRoleChanged`, qui reçoivent un `AccountEvent` (`backend/capabilities/security/auth/account/global.md`, « Les rappels, à la place des
événements »). Ce qu'un projet fait de ses
propres écritures, il l'appelle lui-même, dans sa fonction (l'exemple le montre avec
`createTodo`, `backend/example.md`). Les SMS n'ont pas de rappels.

Un rappel tourne dans le processus qui a lancé la tentative ou livré le courriel, juste
après lui, sans file :

- **l'ordre** : il passe après le journal et l'état de la tentative chez les tâches
  (`Scheduler` met `CallbackObserver` en dernier de sa chaîne, après `LogObserver` et
  `StateObserver`), après la marque contre les doublons, le journal et la liste de
  suppression chez le courriel (`DeliveryCallbacks.heard`, dernier observateur de la
  livraison), si bien qu'un rappel qui lit l'état d'une tâche y trouve la tentative qu'il
  entend ; chez les tâches, les rappels de `onFailed` passent avant la réaction propre à la
  tâche, `CronClientBuilder.onFailure` ;
- **plusieurs rappels** : chaque `on...` ajoute le sien, et ils tournent l'un après
  l'autre, dans l'ordre où ils ont été donnés, chacun attendu ;
- **un rappel qui lève** est journalisé sous `callback failed`, avec le nom de la liste
  (`callback: failed`) et les champs de la tentative ou l'identifiant du courriel, en
  avertissement pour une `Exception` et en erreur avec sa trace sinon
  (`Logger.failure`), et le suivant tourne quand même : un rappel ne fait jamais échouer
  une tâche ni une livraison, et ne fait pas retenter un courriel ;
- **sans rappel**, rien n'est construit ;
- **les tests** : `CronCapability.reset()`, `SmtpCapability.reset()` et
  `AuthCapability.reset()` oublient les rappels, `SmtpCapability.openWith` et
  `AuthCapability.open` les gardent d'une ouverture à l'autre.

`CronEvent`, `MailEvent` et `AccountEvent` restent des `JsonModel`, enregistrés auprès de
`Models` par `CronCapability.open`, `SmtpCapability.openWith` et `AuthCapability.open` : un rappel dont le travail doit
survivre à un redémarrage ou être retenté pousse l'événement tel quel dans une file du
projet, que la file retente. La liste des rappels est la même classe des
trois côtés, `Callbacks<T>` (`capabilities/shared/callbacks.dart`).

Ce qui a été écarté, avec la raison :

- **une capacité d'événements** (un client d'événements, des abonnés en ligne et
  différés, une file `hooks`, des portes et leurs verdicts) : des abonnés différés
  demandent une file à eux, donc `QUEUE_URL` à un projet qui n'a pas d'autre file, et un serveur qui
  lit chaque événement avant d'ouvrir les files pour que chaque instance connaisse
  chaque abonné ; des portes ne serviraient à aucune capacité de scribe, et la seule décision
  d'admission qu'ait `auth` est le réglage `admits` de chaque rôle. Un projet qui veut
  différer pousse un travail dans sa propre file, et un appel direct dit mieux que
  l'émission d'un événement ce que sa fonction déclenche ;
- **un rappel unique par sorte**, remplacé au second appel : deux réactions sans rapport,
  une métrique et une alerte, s'écraseraient ;
- **un rappel qui fait échouer la tâche ou la livraison** : une alerte en panne
  arrêterait le travail dont elle parle.

## Les travaux scellés du courriel et des SMS

Un courriel ou un SMS porte souvent un secret : le code de connexion de `auth`, le lien qui
remet un mot de passe à zéro. Ils attendent dans une file avant de partir, donc dans
Valkey, SQS ou Pub/Sub, dans la file morte pendant des jours, et, poussés dans une
transaction, dans `__queue_outbox__`, donc dans chaque dump de la base. Chacun de ces
endroits est lisible par d'autres que le serveur : l'opérateur du broker, une sauvegarde,
quiconque reçoit un dump. Les files `mail` et `sms` ne portent donc que des travaux
scellés, et seule une instance qui tient les clés les relit.

- **Le sceau** est `JobSeal` (`capabilities/shared/job_seal.dart`), qui traduit le
  `JobCipher` du kit de `scribe/core` (`core/kit.md`) : AES-256-GCM, un
  nonce aléatoire de 12 octets, une étiquette de 128 bits, et le nom de la file (`mail`
  ou `sms`) en données associées, si bien qu'un travail recopié d'une file à l'autre ne
  s'ouvre pas. Un travail scellé s'écrit `<clé>.<nonce, chiffré et étiquette en
  base64url>`.
- **Le JSON d'un `Email` et d'un `SmsMessage` est scellé** : leur `toJson` rend
  `{"sealed": "k1...."}` par `JobSeal.sealJson`, où rien ne reste en clair, ni
  destinataire, ni sujet, ni texte, ni pièce jointe, ni nom de gabarit, ni numéro, et leur
  `fromJson` l'ouvre par `JobSeal.openJson`. Les deux modèles ne sont des `JsonModel` que
  pour attendre dans leur file, donc leur seule forme JSON est la forme scellée. Un JSON
  en clair, altéré ou venu de l'autre file lève une `FormatException`, et la file enterre
  aussitôt le travail dans sa file morte comme illisible (`JobJudge.read`,
  `backend/capabilities/primitives/queue.md`), sans nouvel essai ni envoi. Un travail
  scellé sous une clé que l'instance ne tient pas lève une `UnknownSealKey`, qui n'est pas
  une `FormatException` : pendant un déploiement progressif qui ajoute une clé en tête, les
  nouvelles instances scellent sous elle pendant que les anciennes consomment encore, et
  ces dernières enterreraient chaque courriel et chaque SMS des nouvelles. La file le
  rejoue donc à la tentative suivante, une minute au moins plus tard
  (`JobJudge.unopened`), et ne l'enterre qu'une fois ses tentatives épuisées, quand la clé
  ne viendra plus. `UnknownSealKey` implémente `NotReadableYet`, que `Models.read` laisse
  passer telle quelle au lieu d'en faire une `FormatException` (`backend/types.md`). Un
  travail enterré reste dans la file morte pour un opérateur qui remettrait une clé
  retirée trop tôt et rejouerait la file morte. Le sceau vient de la capacité, `SmtpCapability.seal` et
  `SmsCapability.seal`, internes, qui lèvent une `BindingError` avant l'ouverture : un
  test qui écrit un courriel en JSON ouvre d'abord le courriel par `openWith`.
- **Les clés** sont celles de `DATABASE_ENCRYPTION_KEYS`, qui chiffrent déjà les colonnes
  `encrypted` (`backend/clients/postgres.md`) : elles n'atteignent jamais ni la base ni le
  broker, chaque instance les tient, et elles se recopient déjà lors d'un changement
  d'hébergement. Chaque clé de la variable donne la sienne par HKDF-SHA256 (sel
  `scribe-job-seal`, étiquette `sealed job v1`), si bien qu'un travail et une colonne ne
  partagent jamais une clé. La variable se lit dans la même forme, `id:base64,...` de 32
  octets, relue par `JobSeal.parse`.
- **La rotation** suit celle des colonnes : la première clé scelle, toutes ouvrent, et
  chaque travail nomme sa clé. Une nouvelle clé se pose en tête ; l'ancienne reste tant
  que les files et leurs files mortes portent un travail qu'elle a scellé, soit quelques
  minutes pour les files vivantes et la rétention de la file morte au plus.
- **Sans la variable, le serveur ne démarre pas** : `SmtpCapability.open` et
  `SmsCapability.open`, que le serveur généré appelle dès que `MAIL_URL` ou `SMS_URL` est
  posée, lisent les clés par `JobSeal.fromEnvironment` et lèvent une
  `ConfigurationError` qui nomme `DATABASE_ENCRYPTION_KEYS`, comme pour une variable mal
  écrite. Un projet qui envoie des courriels ou des SMS pose donc cette variable, même
  sans colonne chiffrée. `openWith`, l'ouverture des tests, prend un `JobSeal` en
  paramètre, et à défaut un `JobSeal.ephemeral()`, une clé tirée au hasard que ce seul
  processus tient : un travail qu'il scelle ne s'ouvre sur aucune autre instance, ce qui
  convient à un test et à rien d'autre.
- **`fake()`** garde le contenu en clair dans sa boîte, sans passer par la file : un test
  vérifie toujours ses données typées.

Le message chiffré passe deux fois par le base64, celui des octets d'une pièce jointe dans
le courriel et celui du travail scellé, et pèse donc environ 4/3 de plus que le courriel
en clair : le plafond des octets portés dans la file descend à 120 Kio
(`backend/capabilities/messages/smtp.md`, « Les pièces jointes ») pour tenir sous les 256 Kio d'un
message SQS.

Ce qui a été écarté, avec la raison :

- **une variable de plus**, comme `QUEUE_SECRET` : un secret de plus à poser et à
  recopier, alors que `DATABASE_ENCRYPTION_KEYS` a déjà le rôle, la forme et la rotation
  voulus ;
- **`TOKEN_SECRET` ou `SESSION_SECRET`**, qui n'existent qu'avec `auth`, alors qu'un
  projet sans comptes envoie aussi des courriels, et n'ont pas de rotation par
  identifiant ;
- **`pgEncrypt` tel quel**, sur les clés des colonnes elles-mêmes : les données associées
  sépareraient déjà les usages, mais une clé dérivée garde les deux usages indépendants,
  et le message d'erreur de `pgEncrypt` parle d'une colonne ;
- **un crochet de codage dans la file**, que `QueueClient` n'offre pas : les deux
  modèles scellent dans leur propre `toJson`, et la file n'a rien à savoir ;
- **une enveloppe générique `SealedJob<T>`** autour du courriel ou du SMS : elle
  changerait le type public des files, `QueueClient<Email>` et `QueueClient<SmsMessage>`,
  que les tests d'un projet lisent par `QueueTesting.fake()` (`pushed.of(
  SmtpCapability.queue).single.data.template` dans l'exemple), pour aucun gain, puisque le
  JSON de ces deux modèles ne sert qu'à la file ;
- **la compression avant le chiffrement** : la taille d'un message compressé dépend de
  son contenu, et un attaquant qui choisit une partie du texte (un nom) et lit la taille
  dans le broker pourrait deviner le reste, le code compris ;
- **lier le sceau à l'identifiant du travail** : l'identifiant est tiré par la file après
  le `toJson`, que le sceau ne voit pas. Un travail scellé recopié tel quel dans un
  nouveau message de la même file s'ouvre donc, et renverrait le même courriel ou le même
  SMS au même destinataire ; il faut pour cela écrire dans le broker, et la marque
  d'envoi du courriel arrête déjà le rejeu d'un même courriel.

`test/src/capabilities/shared/job_seal_test.dart` vérifie le sceau seul. `smtp/mail_test.dart`
et `sms/sms_capability_test.dart` lisent le message brut dans le broker et n'y trouvent ni
code, ni adresse, ni numéro, ni texte, enterrent un message altéré sans l'envoyer, et
refusent d'ouvrir sans la variable ; le second lit aussi la ligne de `__queue_outbox__`
d'une transaction, et le premier livre un courriel scellé à Mailpit par la file. Les
rappels ont leurs tests dans `cron/report/callback_observer_test.dart` et
`smtp/delivery/delivery_callbacks_test.dart`.
