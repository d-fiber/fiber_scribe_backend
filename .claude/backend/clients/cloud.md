# Les appels vers AWS et Google

`lib/src/clients/cloud/` porte les appels signés vers AWS et Google
Cloud : le client HTTP que tous partagent, la signature Signature Version 4 d'AWS et la
chaîne qui trouve ses identifiants, le jeton du compte de service Google et la signature
des adresses de Cloud Storage. Les formes canoniques, les HMAC et le hash des corps sont
calculés par le kit du moteur (`engine-kit`, module `signing`, `.claude/scribe/core/kit.md`),
pour que ce calcul, sans I/O, s'écrive une fois en Rust ; ce
dossier garde ce qui fait des I/O : les identifiants, le jeton et le client. Le broker SQS
et le broker Pub/Sub des files (`backend/capabilities/primitives/queue.md`), les
pilotes S3 et Cloud Storage du stockage (`backend/capabilities/storage/bucket.md`), les
pilotes de SMS et les appels de `auth` à ses fournisseurs (`IdTokenVerifier`,
`backend/capabilities/security/auth/credential/provider/verification.md`) passent par
lui, si bien qu'aucun d'eux ne vit chez l'autre pour une signature ou un délai.

Aucune bibliothèque publique de scribe n'exporte les clients de ce dossier :
`package:fiber_scribe_backend/fiber_scribe_backend.dart` dit que les clients des services restent dans scribe, et un
projet ne les atteint que par ses capacités. `package:fiber_scribe_backend/capabilities.dart` en publie
deux brokers, `SqsBroker` et `PubSubBroker`, et trois exceptions, `CloudException`,
`CloudUnavailable` et `CloudRefusal` : un pilote de SMS ou un magasin d'objets écrit
dans un projet (`SmsSender`, `ObjectStore`) lève l'une ou l'autre pour dire si l'échec
passera ou non, comme les pilotes de scribe. `CloudTimeout` reste interne : un pilote de
projet qui abandonne un appel lève une `CloudUnavailable`. Les tests de scribe atteignent le dossier par
`test/src/support/clients.dart`.

## L'arborescence

```
lib/src/clients/cloud/
  http/
    cloud_client.dart            CloudClient : send, poll, close ; CloudResponse : ensureSuccess
    cloud_exception.dart         CloudException, CloudUnavailable, CloudTimeout, CloudRefusal
  signing/
    payload_hash.dart            sha256Hex, offLoopHashBytes
  aws/
    aws_credentials.dart         AwsCredentials : la clé, le secret, le jeton de session
    aws_credential_chain.dart    AwsCredentialChain : current, close
    aws_signer.dart              AwsSigner : sign, presign, hash
    aws_api.dart                 AwsApi, AwsApi.s3 : send, close
  google/
    google_service_account.dart  GoogleServiceAccount : token, email, close
    google_api.dart              GoogleApi : at, send, close
```

`http/` ne dépend de rien d'autre que `types/values/` pour l'horloge ; `signing/` sert
`aws/` et le stockage ; `aws/` et `google/` lisent `package:engine/kit.dart` ; `aws/` lit `types/errors/` pour la `ConfigurationError`.
Rien ne fait dépendre ce dossier des files ou du stockage qui s'en servent.

## Le client

`CloudClient.send` envoie un appel et rend la réponse finale quel que soit son statut. Les
connexions, les délais, la lecture bornée, la décompression et les relances sont ceux du
client HTTP d'`engine-services` (`CloudHttpClient` de `package:engine/services.dart`,
`.claude/scribe/core/services.md`, « Le client HTTP des clouds »), que `CloudClient` habille
de ses exceptions et du `traceparent` de la requête. Il ne lève que quand aucune réponse
utilisable n'est venue : connexion refusée, échange coupé, TLS raté, et c'est une
`CloudUnavailable` ; délai dépassé (trente secondes par défaut pour la réponse entière, cinq
pour se connecter, et chaque appel peut passer le sien), et c'est une `CloudTimeout`, sorte
de `CloudUnavailable`, levée après que la requête a été abandonnée pour que sa connexion ne
reste pas à attendre ; réponse plus grande que l'appel ne l'accepte, et c'est une
`CloudRefusal`. Il ne suit pas les redirections.

Un appel part trois fois au plus, seulement quand le renvoyer ne peut pas faire son travail
deux fois : sa connexion ne s'est pas ouverte, le fournisseur a répondu 429, ou la méthode a
le même effet à chaque fois (`GET`, `HEAD`, `PUT`, `DELETE`, `OPTIONS`) et l'échange a cassé
ou répondu 500, 502, 503 ou 504. Un `POST` qui a pu arriver n'est jamais renvoyé, et la
boucle des files rejoue au tour suivant. Le détail des attentes est dans
`.claude/scribe/core/services.md`, « Le client HTTP des clouds ».

`CloudResponse.ensureSuccess(operation)` lit le statut de la façon commune : un `429` ou
un `5xx` est une `CloudUnavailable`, que le même appel peut passer plus tard ; tout autre
échec est une `CloudRefusal` qui porte son statut, et que le même appel rencontrera
encore. Le message garde les 300 premiers caractères du corps, où les fournisseurs
mettent un code et une phrase, jamais la requête.

Le client borne trois choses que chaque appel partage.

**Les connexions vers un hôte.** `send` en ouvre au plus 32
(`defaultMaxConnectionsPerHost`, réglable par `maxConnectionsPerHost`), et les appels
au-delà attendent qu'une se libère. Sans plafond, une rafale de mille appels ouvrirait
mille connexions, chacune une poignée de main TLS chez le fournisseur et un socket dans
le processus.

**Les appels tenus ouverts.** `CloudClient.poll` passe par un second pool, sans plafond,
comme la réception SQS qui attend ses messages (`WaitTimeSeconds`) dans le broker SQS
d'`engine-services`. Une vingtaine de lecteurs qui attendent vingt secondes ne font donc
jamais attendre un envoi derrière eux, et leur nombre est borné par les lecteurs que le code
déclare, pas par le trafic. Pub/Sub n'en a pas besoin : chaque tirage répond aussitôt
(`returnImmediately`).

**La taille d'une réponse.** 16 Mio par défaut (`defaultMaxResponseBytes`), de quoi
lire dix messages de 256 Kio même échappés deux fois en JSON ou encodés en base64, une
page de liste ou un jeton, et chaque appel peut passer la sienne (`maxBytes`). Une
réponse annoncée plus grande est refusée avant d'être lue, et sa connexion jetée ; une
réponse plus grande que celle annoncée est coupée dès qu'elle dépasse, comptée au fil de la
décompression, pour qu'un corps gzip de quelques dizaines de Kio ne gonfle pas en dizaines
de Mio. Les deux lèvent une `CloudRefusal` qui porte le statut de la réponse. Un pair réseau
hostile, un faux point de métadonnées ou un mandataire, ne remplit donc pas la mémoire du
processus. Un téléchargement du stockage passe la taille que sa déclaration accepte
(`BucketClient.read`, `backend/capabilities/storage/bucket.md`).

Le stockage ouvre son client avec un délai de deux minutes, les clés des fournisseurs de
`auth` et les pilotes de SMS avec dix secondes ; les brokers gardent les trente secondes par
défaut.

**La trace de la requête.** Un appel parti pendant une requête porte le `traceparent` de
son `TraceContext`, et son `tracestate` quand il en a un, pour que Cloud Trace ou X-Ray
rattache l'appel à la trace de la requête (`backend/process/logging.md`). Un appelant
qui pose l'un des deux en-têtes garde le sien. Les en-têtes s'ajoutent après ceux que
l'appelant a signés : AWS ne vérifie que les en-têtes que sa signature nomme, et Google
signe par un jeton porteur. Hors d'une requête, l'appel n'en porte aucun.

## Les valeurs qui expirent

Les identifiants temporaires d'AWS et le jeton de Google valent un temps. Les redemander
à chaque appel ajouterait un aller-retour à chacun et inonderait le point d'accès ; les
garder au-delà de leur expiration ferait signer des appels que le fournisseur refuse.
Le Rust d'`engine-services` (`clients/cloud/renewing.rs`, `.claude/scribe/core/services.md`,
« Les appels signés aux clouds ») garde la valeur et la redemande un délai (`renewal`) avant son
expiration : cinq minutes pour AWS (`AwsCredentialChain.renewal`), une minute pour
Google (`GoogleServiceAccount.renewal`). Les appelants arrivés pendant un renouvellement
attendent celui-là, si bien qu'une rafale ne demande qu'une fois.

Quand le renouvellement échoue, parce que le point d'accès du conteneur ou le serveur de
métadonnées ne répond pas un instant, `current` rend la valeur gardée tant qu'elle n'a
pas expiré, au lieu de faire échouer l'appel qui l'a demandée ; l'appel suivant retente
le renouvellement. Une fois la valeur expirée, l'échec remonte. L'hôte donne l'heure de
chaque appel (`Clock.now()`), si bien que les tests de scribe pilotent encore l'horloge du
renouvellement et de la signature.

## AWS

### `AwsSigner`

`AwsSigner` signe un appel pour un service dans une région, par ses en-têtes (`sign`) ou
par les paramètres d'une adresse que n'importe qui peut ensuite suivre sans identifiants
(`presign`), ce qui sert aux adresses signées de S3. Chaque en-tête passé à `sign` est
signé, donc un en-tête ajouté après la signature fait refuser l'appel. `host` est signé
tel que le client l'envoie, avec le port quand il n'est pas celui du schéma.
`encodePathTwice: false` est pour S3, qui encode chaque segment du chemin une fois là où
les autres services l'encodent deux fois. `presign` ne signe que `host` et pas le corps
(`UNSIGNED-PAYLOAD`), pour que l'adresse marche depuis un navigateur.

Le calcul est celui du kit (`AwsRequestSigner` de `package:engine/kit.dart`) : `AwsSigner`
lui passe la méthode, le schéma, l'hôte, le port, les segments décodés du chemin
(`Uri.pathSegments`) et les paires décodées de la requête (`Uri.queryParametersAll`),
les en-têtes, le hash du corps, les identifiants du moment et l'instant, et reçoit les
en-têtes dans l'ordre de leurs noms, `authorization` en dernier. Le kit dérive la clé de
signature à chaque appel : quatre HMAC sur quelques octets coûtent environ une
microseconde en Rust, moins qu'une table de clés à garder sous verrou, et aucun secret ne
reste dans le kit entre deux appels. `presign` rend l'adresse dont le kit a écrit la
requête ; une durée hors des bornes revient du kit comme une issue, que la liaison lève
en `ArgumentError`.

La signature est écrite dans scribe plutôt que prise sur pub.dev. `aws_signature_v4`
(0.6.13) tire `aws_common` et six autres dépendances directes pour un calcul qui tient en
un fichier, et le client SQS généré, `aws_sqs_api`, n'a pas bougé depuis sa version
2.0.0, publiée il y a environ trois ans (pub.dev, relevé du 2026-10-10). Ce qui prouve la
signature, ce sont quatre cas publiés par AWS, que les tests rejouent à l'octet près :
`get-vanilla` de la suite de tests Signature Version 4, l'exemple IAM `ListUsers`, et les
exemples S3 d'une lecture partielle et d'une adresse présignée.

### `AwsCredentialChain`

La chaîne trouve les identifiants dans cet ordre :

1. `AWS_ACCESS_KEY_ID` et `AWS_SECRET_ACCESS_KEY`, avec `AWS_SESSION_TOKEN` quand ils
   sont temporaires ;
2. le point d'accès du conteneur, annoncé par `AWS_CONTAINER_CREDENTIALS_RELATIVE_URI`
   (ECS, Fargate, App Runner) ou `AWS_CONTAINER_CREDENTIALS_FULL_URI`, avec le jeton de
   `AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE` ou `AWS_CONTAINER_AUTHORIZATION_TOKEN`.

Une variable vide compte comme absente. Le second cas est celui de la production : le
rôle du conteneur, et aucune clé écrite nulle part. Le point d'accès est appelé avec un
délai de cinq secondes. Quand aucune source ne tient d'identifiants, `current` lève une
`ConfigurationError` qui nomme les variables à poser. Le service de métadonnées d'EC2
n'est pas lu, parce que scribe ne vise pas une machine EC2 nue.

Les deux adresses du conteneur sont vérifiées, parce qu'une variable d'environnement ne
doit pas suffire à envoyer le jeton du conteneur en clair vers un autre hôte.
`AWS_CONTAINER_CREDENTIALS_RELATIVE_URI` n'est lu que comme un chemin qui commence par
`/` : la valeur est collée derrière `http://169.254.170.2`, si bien qu'un `@hôte/...` ou
un `:1@hôte/...` enverrait la demande ailleurs ; une autre forme lève une
`ConfigurationError` qui nomme la variable. `AWS_CONTAINER_CREDENTIALS_FULL_URI` doit
être en `https`, ou en `http` vers la machine elle-même : une adresse de bouclage,
`localhost`, ou les adresses locales des points d'accès d'ECS et d'EKS
(`169.254.170.2`, `169.254.170.23`, `fd00:ec2::23`). C'est la règle des SDK d'AWS.

Le pilote S3 du stockage passe à la chaîne la clé et le secret de son URL quand elle en
porte (`backend/capabilities/storage/bucket.md`), et la laisse lire l'environnement sinon.

### `AwsApi`

`AwsApi` tient un signataire, une chaîne et un client pour un service dans une région :
il hache le corps, signe les en-têtes avec les identifiants du moment et envoie, si bien
qu'un pilote ne construit que ses requêtes. `AwsApi.s3` règle les deux différences de
S3 : le chemin encodé une fois, et le hash du corps dans un en-tête signé
`x-amz-content-sha256`. `send` prend le hash du corps quand l'appelant l'a déjà
(`payloadHash`) : le stockage, qui hache chaque fichier pour son index, évite ainsi une
seconde passe, 5,5 ms pour 10 Mio. Un hash qui n'est pas celui du corps est refusé par
AWS. Le présignage d'une adresse appartient au pilote S3, et la réception tenue ouverte
de SQS au broker SQS, en Rust (`.claude/scribe/core/services.md`, « Les magasins
d'objets » et « Les files sur un cloud »).

## Google

### `GoogleServiceAccount`

Le compte demande au serveur de métadonnées le jeton OAuth et l'adresse électronique du
compte de service du conteneur, que Cloud Run, GKE et Compute Engine servent tous, avec
un délai de cinq secondes. Aucun fichier de clé n'est écrit. `GCE_METADATA_HOST` le
dirige vers un autre hôte, comme le font les bibliothèques de Google, et
`metadata.google.internal` répond sinon. Le jeton se renouvelle comme plus haut ; l'adresse
est lue une fois, et relue au prochain appel quand sa lecture a échoué. Hors de Google
Cloud, aucun serveur de métadonnées ne répond, et l'appel lève une `CloudUnavailable`.

### `GoogleApi`

`GoogleApi` décide une fois où vont les appels d'un service et s'ils portent un jeton :
vers `https://<hôte><chemin>` avec le jeton du compte en production, vers
`http://<émulateur><chemin>` sans jeton quand l'URL du broker Pub/Sub ou du pilote Cloud
Storage nomme un émulateur. `at` construit l'adresse d'un chemin sous la racine, `send`
envoie avec le type de contenu et le jeton.

### L'adresse signée de Cloud Storage

Le pilote Cloud Storage, en Rust (`.claude/scribe/core/services.md`, « Les magasins
d'objets »), écrit une adresse de lecture d'un objet avec la signature V4 de Google. La
clé privée ne quitte jamais Google : la chaîne à signer part à la méthode `signBlob` de
l'API IAM Credentials, qui la signe avec une clé que Google tient pour le compte. Le
compte a besoin du rôle `roles/iam.serviceAccountTokenCreator` sur lui-même. La requête
canonique et la chaîne à signer viennent du kit (`engine_kit::clients::cloud::signing::google`),
vérifiées contre quatre cas des tests de conformité publiés par Google
(`googleapis/conformance-tests`, `storage/v1/v4_signatures.json`) ; la signature
elle-même ne peut pas l'être sans une clé de Google. Contre un émulateur, rien n'est
signé.

## Ce que partagent les deux signatures

Une URL signée, de S3 comme de Cloud Storage, vit d'une seconde à sept jours, borne que
le kit vérifie (`engine_kit::clients::cloud::signing::lifetime_seconds`), la durée passée en
microsecondes. Elle porte sa durée en secondes entières, arrondies en dessous : une durée
sous la seconde serait signée `0`, que les deux fournisseurs refusent à la lecture, et
l'arrondir à une seconde donnerait une URL valable plus longtemps que demandé, si bien
que la liaison lève une `ArgumentError`. Au-delà d'une seconde, la fraction tombe, et
l'URL expire un peu plus tôt que demandé, jamais plus tard. Le kit écrit l'instant signé
dans la forme ISO 8601 de base que les deux signent, `20261003T142500Z`.

L'empreinte du corps d'un appel signé se calcule en Rust, dans la tâche de l'appel, hors du
fil de l'isolate. Celle d'un fichier que le stockage indexe, d'un Mio ou plus, se calcule
hors de la boucle d'événements (`sha256Hex`, `signing/payload_hash.dart`, par
`Isolate.run`) : le SHA-256 du kit lit environ 1,9 Go
par seconde copie comprise, un Mio tient la boucle 0,7 ms et dix Mio 5,5 ms, quand
`Isolate.run` coûte environ un quart de milliseconde de plus et copie les octets (Mac à
puce Apple, `dart test`, bibliothèque en release, relevé du 2026-10-20). Le stockage
décrit l'usage (`backend/capabilities/storage/bucket.md`).

## Ce qui part avec les données

Rien : ce dossier ne garde aucun état, et les identifiants se relisent sur la nouvelle
cible.

Ils reproduisent le dossier sous `test/src/clients/cloud/`, avec
`support/fake_endpoint.dart`, un serveur HTTP local qui tient le rôle du point d'accès du
conteneur et du serveur de métadonnées, et passent sans service extérieur. L'encodage des
segments et des paramètres se vérifie dans le kit (`clients/cloud/signing/canonical.rs`),
où il vit. Aucun de ces tests ne parle à un vrai compte AWS ou Google Cloud : les brokers et
les pilotes se testent contre ElasticMQ, l'émulateur Pub/Sub, SeaweedFS et l'émulateur
Cloud Storage (`backend/capabilities/primitives/queue.md`,
`backend/capabilities/storage/bucket.md`).
