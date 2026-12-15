# Les SMS, la capacité `sms`

`lib/src/capabilities/messages/sms/` envoie des SMS par le fournisseur que nomme
`SMS_URL` : Twilio, Amazon SNS, Vonage, Brevo ou OVHcloud. Un projet déclare chacun de ses
SMS par un élément `<sms>` de son dossier `*.alchemy`, comme un courriel dans
`<email>`, et `auth` envoie ses codes par téléphone par la même file.

## Le rangement

```
sms/
  sms_capability.dart   SmsCapability : open, openWith, la file sms, push, deliver,
                        limit, sentLifetime, outbox, fake, close, reset, et send,
                        l'envoi interne d'auth
  sms_client.dart       SmsClient, le gabarit qu'un projet envoie, et SmsClientBuilder,
                        ses réglages en cascade
  address/              phone_number.dart : normalizePhone (E.164) et maskPhone
  message/              SmsMessage, un JsonModel : un numéro, un texte, un gabarit
  transport/            SmsSender (l'interface d'un pilote), providerTimeout, SmsUrl
                        (lit SMS_URL)
  drivers/              TwilioSender, SnsSender, VonageSender, BrevoSender, OvhSender,
                        des enveloppes des pilotes de scribe/core/services
  testing/              SmsOutbox et SentSms, la boîte de fake()
```

`package:fiber_scribe_backend/capabilities.dart` publie `SmsClient`,
`SmsClientBuilder`, `SmsCapability`, `SmsMessage`, `SmsSender` et `normalizePhone` ;
`package:fiber_scribe_backend/testing.dart` publie `SmsOutbox` et `SentSms`, comme `MailOutbox`. Les
pilotes et `SmsUrl` restent internes.

## La déclaration

```json
{ "loginAlert": { "model": "Account", "to": "{{phone}}", "text": "New sign-in on your account." } }
```

```dart
await Sms.loginAlert.send(account);
```

Le générateur de `scribe_cli` écrit `Sms.loginAlert` dans `lib/gen/capabilities/sms.dart`,
nommé `login-alert` d'après le membre, et `SmsTesting.fake()` et `SmsTesting.reset()`
dans `test/gen/capabilities/sms.dart`. Un SMS porte deux gabarits, son numéro `to` et son
`text`, que le générateur écrit en `..to` et `..text` de `SmsClientBuilder`
(`scribe_cli/manifest.md`, « Les courriels et les SMS »). Le builder tient les deux
réglages pour obligatoires, chacun donné une seule fois et refusé après le premier envoi
(`DeclarationSeal`). L'appel ne passe que la donnée : ni le numéro ni le texte ne s'écrivent
dans une route, si bien qu'une route ne peut ni écrire à un numéro tapé à la main ni changer
le texte pour elle seule.

Le numéro vient de la donnée plutôt que d'un `to:` à l'envoi, à la différence d'un
courriel : c'est le choix de l'auteur. Un gabarit vise donc toujours le même champ de sa
donnée, et un SMS qui doit partir vers deux numéros d'une même donnée demande deux gabarits
ou une donnée par destinataire. Les traductions, l'exemple d'`alchemy` et l'étiquette d'un
courriel sont écartés tant qu'aucun projet ne les demande : un SMS est un numéro et un
texte.

`SmsCapability.send(to:, text:)` est `@internal` : seul `auth` s'en sert, parce que le
texte d'un code dépend du rôle et du site, qu'aucune déclaration d'un projet ne connaît
(`backend/capabilities/security/auth/message/sms.md`). Un projet n'a qu'une façon
d'envoyer un SMS, sa déclaration.

Le numéro est normalisé à l'envoi en E.164 (`normalizePhone`) : espaces, points, tirets
et parenthèses retirés, puis `+` et 7 à 15 chiffres dont le premier n'est pas zéro. Un
numéro national sans indicatif est refusé plutôt que deviné, et l'erreur ne le cite que
masqué. Le texte a 640 caractères au plus (`SmsMessage.maxLength`), cinq segments GSM
de 153 caractères une fois le texte découpé, ou dix segments Unicode de 67, assez pour un
code et trop peu pour faire monter une facture ; au-delà, ou vide, `send`
lève une `ArgumentError`. Un gabarit sans `..to` ou sans `..text` lève une `StateError`
au premier envoi.

## La livraison

`send` met le message dans la file `sms` (`SmsCapability.queue`), que n'importe quelle
instance livre, comme le courriel : un fournisseur lent ne retient jamais la requête qui
demande un code. Le message y part scellé, puisque `SmsMessage.toJson` le scelle : le broker, la file
morte et `__queue_outbox__` n'en voient ni le numéro ni le texte, et un message altéré est
enterré sans envoi (`backend/capabilities/shared.md`, « Les travaux scellés du courriel et
des SMS »). La file a quatre envois à la fois par instance, trente secondes par
envoi, et trois nouvelles tentatives, de cinq secondes à une minute : au-delà, un code
expirerait avant d'arriver.

Un envoi finit avant que la file ne cesse de l'attendre : passé ses trente secondes, elle
compterait l'essai comme raté et renverrait le message pendant que le premier appel
continue. `SmsCapability.deliver` attend le fournisseur vingt-cinq secondes au plus
(`SmsCapability.limit`) et rend sinon une `CloudTimeout`, que la file réessaie. Les
pilotes tiennent chaque appel bien en deçà, puisque l'attente de `deliver` n'arrête pas
un appel en cours : chacun attend sa réponse dix secondes (`providerTimeout`, dans
`transport/sms_sender.dart`) après une connexion de cinq secondes au plus, soit quinze
secondes par appel, et la lecture de l'horloge d'OVHcloud avant son premier message en a
quatre, si bien que ses deux appels tiennent en vingt-trois secondes. Un test ouvre les
SMS avec une attente plus courte (`openWith(maxWait:)`).

Un message que le fournisseur a pris est marqué `sms:sent:<id>` dans le magasin du cache
(`CacheStore.current`, Valkey en service) pour un jour (`SmsCapability.sentLifetime`),
comme un courriel l'est par `mail:sent:<id>` : un rejeu qui trouve la marque n'envoie
rien et l'écrit au journal (`already sent, not sent again`). Aucun des cinq fournisseurs
ne prend de clé d'idempotence pour cet appel (relevé du 2026-10-11 dans leur
documentation), d'où cette marque. Une marque illisible compte comme « pas envoyé », et
une marque qui ne s'écrit pas est journalisée sans lever, car lever ferait rejouer : un
code reçu deux fois vaut mieux qu'un code perdu. Un refus définitif n'est pas marqué.

Chaque pilote rend la fin d'un envoi sous les deux formes que la file comprend :

- une `CloudUnavailable` (429, 5xx, réseau, un étranglement que le fournisseur dit
  autrement) remonte, et la file réessaie ;
- une `CloudRefusal` (numéro injoignable, identifiants refusés, crédit épuisé) est écrite
  au journal sous `refused` et abandonnée, puisque la même requête serait refusée encore.

Un pilote écrit dans un projet, qui implémente `SmsSender`, lève les mêmes deux
exceptions, que `package:fiber_scribe_backend/capabilities.dart` publie.

Un message peut encore arriver deux fois quand une instance meurt entre la réponse du
fournisseur et la marque, ou quand un appel qui a dépassé son délai avait en fait atteint
le fournisseur.

Le journal (portée `sms`) écrit l'identifiant du message et le nom de son gabarit, jamais
le texte, qui porte souvent un code, ni le numéro entier : `+33*******78` (`maskPhone`). Le motif d'un refus vient du fournisseur, qui recopie
parfois le numéro refusé, et chaque numéro y est masqué avant d'être écrit.

Sur un serveur de recette, `SMS_ALLOW` donne les préfixes autorisés (`+33612,+33698`) : un
numéro hors de ces préfixes est retenu et écrit au journal sous `held back, outside
SMS_ALLOW`, si bien qu'un test n'écrit jamais à un inconnu.

## Les fournisseurs

Le schéma de `SMS_URL` choisit le pilote, l'utilisateur et le mot de passe de l'adresse
portent les identifiants, la requête les réglages. Un numéro s'écrit avec son `+`, ou
`%2B` ; le `+` qu'une requête lit comme une espace est rétabli.

| Adresse | Appel |
| --- | --- |
| `twilio://SK...:SECRET@api.twilio.com?account=AC...&from=+15005550006` | `POST /2010-04-01/Accounts/<account>/Messages.json`, un formulaire `To`, `Body`, `From` (ou `messaging_service=MG...`, `MessagingServiceSid`), en Basic avec une clé d'API, que Twilio conseille plutôt que le jeton du compte puisqu'une clé se révoque seule |
| `sns://eu-west-3?sender_id=Scribe` | l'action `Publish` (version `2010-03-31`) avec `PhoneNumber`, `Message`, `AWS.SNS.SMS.SMSType=Transactional`, `SenderID` et `origination=+...` facultatifs, signée en SigV4 par les clés de l'adresse (`sns://KEY:SECRET@eu-west-3`) ou la chaîne du conteneur ; un 400 dont le code dit `Throttling` se réessaie |
| `vonage://KEY:SECRET@rest.nexmo.com?from=Scribe` | `POST /sms/json`, un formulaire `from`, `to` sans `+`, `text`, `type=unicode` dès qu'un caractère dépasse l'ASCII, si bien qu'un texte accentué, que
l'alphabet GSM porterait, part en segments Unicode de 67 caractères et coûte jusqu'à dix
segments, en Basic plutôt que le secret dans le corps ; Vonage répond 200 et un statut par message : `0` est pris, `1` et `5` se réessaient, tout autre est un refus |
| `brevo://API_KEY@api.brevo.com?sender=Scribe` | `POST /v3/transactionalSMS/send`, du JSON `sender`, `recipient` sans `+`, `content`, `type: transactional`, la clé dans `api-key` |
| `ovh://APP_KEY:APP_SECRET@eu.api.ovh.com?consumer=CK&service=sms-ab12345-1&sender=Scribe` | `POST /1.0/sms/<service>/jobs`, du JSON `message`, `receivers`, `sender`, `noStopClause: true` puisqu'un code n'est pas commercial, `priority: high` ; signé par `$1$` et le SHA-1 de `AS+CK+METHODE+ADRESSE+CORPS+HORODATAGE`, l'horodatage étant celui d'OVHcloud, dont le décalage est lu une fois sur `/1.0/auth/time` ; une réponse 200 qui liste le numéro dans `invalidReceivers` est un refus. `ca.api.ovh.com` pour le Canada |

L'hôte de Twilio, Vonage et Brevo peut être omis. `endpoint=` pointe un pilote ailleurs, un
émulateur ou un test : https partout, http seulement sur cette machine, pour que des
identifiants ne circulent jamais en clair. Une adresse illisible, un schéma inconnu ou un
réglage manquant arrête le démarrage avec une `ConfigurationError` qui nomme `SMS_URL` sans
jamais la citer. Le kit lit l'adresse (`readSmsAddress`, `scribe/core/kit.md`, « Les
adresses des services »), pour qu'un langage à venir accepte et refuse les mêmes ;
`SmsUrl.sender` ne fait que construire le pilote qu'elle nomme.

Chaque pilote de `drivers/` garde son constructeur et enveloppe un `SmsDriverHandle` de la
liaison : la requête, sa signature et la lecture de la réponse vivent en Rust
(`.claude/scribe/core/services.md`, « Les SMS »), si bien que tous les runtimes écrivent le
même appel. Le pilote passe l'heure de `Clock`, les en-têtes de la trace de la requête en
cours (`traceHeaders`) et traduit l'échec par `cloudCall` en `CloudRefusal` ou
`CloudUnavailable`.

Tous ces services se joignent depuis n'importe quel hébergeur : changer de fournisseur ne
change qu'une variable, et changer d'hébergeur n'en change aucune.

## L'ouverture

Le serveur généré ouvre les SMS quand `SMS_URL` est posée, avec `SMS_ALLOW`, avant `init`,
et donne `SmsCapability.queue` à `QueueCapability.open`. `SmsCapability.open` lit aussi le
sceau des messages en file dans `DATABASE_ENCRYPTION_KEYS`, et refuse de démarrer sans elle.
`openWith(sender, allow:, seal:, maxWait:)`, l'ouverture des tests, scelle sans `seal` sous
une clé de ce seul processus ; à l'arrêt, `closeServices` ferme les connexions du pilote
après les files. Sans `SMS_URL`, aucun SMS ne part, `SmsClient.send` lève une `BindingError`,
et `auth` n'envoie aucun code par téléphone.

| Variable | Obligatoire | Effet |
| --- | --- | --- |
| `SMS_URL` | oui, dès que le dossier `*.alchemy` allume `sms` | le fournisseur et ses identifiants |
| `SMS_ALLOW` | non, en recette | les préfixes des numéros qu'un serveur de recette peut joindre, séparés par des virgules |
| `QUEUE_URL` | oui, avec `SMS_URL` | le broker de la file `sms` |
| `DATABASE_ENCRYPTION_KEYS` | oui, avec `SMS_URL` | les clés dont dérive le sceau des messages en file |

`scribe doctor` signale ces variables quand elles manquent, et `scribe create` les écrit
dans le `.env.example` (`ProjectVariable.neededBy`).

## Les tests

`test/src/capabilities/messages/sms/` vérifie la normalisation et le masquage des numéros,
`SMS_URL` pour chaque fournisseur, chaque pilote contre un faux fournisseur local
(`support/fake_provider.dart`) qui enregistre les requêtes et recalcule les signatures
d'OVHcloud et de SNS, la livraison et sa marque, les refus d'un gabarit, et, par la file, le
message scellé dans le broker et dans `__queue_outbox__`. Côté `scribe_cli`,
`model_codegen_test.dart` génère et analyse `Sms` et `SmsTesting`, et
`project_variable_test.dart` vérifie que la capacité `sms` demande `SMS_URL`.
`scribe_server_test.dart` ouvre un serveur avec `SMS_URL` et sa file, et refuse une adresse
illisible sans la citer. Aucun test n'appelle un vrai fournisseur.

## Ce qui reste ouvert

- **Aucun envoi réel n'a été fait** vers les cinq fournisseurs : les pilotes suivent leur
  documentation, et les requêtes sont vérifiées contre un faux fournisseur. Le premier
  projet qui ouvre un compte chez l'un d'eux le vérifie par un vrai SMS.
- **Les accusés de réception** des fournisseurs (webhooks) ne sont pas lus.
- **L'exemple laisse `sms` éteint dans son dossier `*.alchemy`** : ses tâches n'ont pas de
  numéro, et `SMS_URL` deviendrait obligatoire pour lui, donc pour sa CI.
