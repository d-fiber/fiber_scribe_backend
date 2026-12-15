# Les clients des services, la famille `clients/`

`lib/src/clients/` porte les clients de Postgres, de Valkey et des API d'AWS et de
Google. Aucune bibliothèque publique ne les exporte (`backend/global.md`, « Le
rangement ») : un projet ne les atteint que par ses capacités, et les tests de scribe par
`test/src/support/clients.dart`. Chaque client a son fichier ; ce qui suit dit comment un
projet scribe s'en sert sans les voir.

## Postgres

Le serveur généré ouvre et migre Postgres par `DatabaseCapability`. Comment un projet s'en
sert est dans `backend/capabilities/storage/database.md`, et le client en entier dans
`backend/clients/postgres.md`.

## Valkey

**Valkey est ouvert par le serveur généré**, avec la clé fixe `VALKEY_URL` et l'autorité
de `VALKEY_CA_CERT` quand elle est posée, avant Postgres et avant `init`. `Valkey.open`
vérifie par un `PING`, et une variable absente ou un Valkey muet arrêtent le démarrage. Un
projet scribe a donc toujours Valkey, et `Valkey.client` est utilisable dès `init` par les
capacités qui s'en servent.

`VALKEY_URL` désigne un serveur (`valkey://`), un maître que des Sentinels surveillent
(`valkey+sentinel://`), dont le client suit la bascule, ou un cluster (`valkey+cluster://`),
dont le client envoie chaque commande au nœud de ses clés. Le client en entier est dans
`backend/clients/valkey.md`.

## Les appels vers AWS et Google

`lib/src/clients/cloud/` porte les appels signés vers AWS et Google Cloud, que les brokers
SQS et Pub/Sub, les pilotes S3 et Cloud Storage, les pilotes de SMS et `auth` partagent :
`CloudClient`, qui borne le délai, la taille d'une réponse et les connexions vers un hôte ;
`AwsSigner`, `AwsCredentialChain` et `AwsApi` pour la signature Signature Version 4 avec le
rôle du conteneur ; `GoogleServiceAccount` et `GoogleApi` pour le jeton du compte de
service. Le transport, la signature, les identifiants et leur renouvellement tournent en
Rust dans `engine-services` (`.claude/scribe/core/services.md`, « Le client HTTP des clouds »
et « Les appels signés aux clouds »). Un projet ne pose que des URL et les variables du
conteneur. Le sujet entier, et pourquoi la signature est écrite dans scribe, sont dans
`backend/clients/cloud.md`.
