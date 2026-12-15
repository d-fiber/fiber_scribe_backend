# Le stockage, la famille `storage/`

`lib/src/capabilities/storage/` porte ce qui garde une donnée au-delà d'une requête, en
trois capacités qu'un projet déclare chacune dans son dossier `*.alchemy` :

| Capacité | Ce qu'elle garde | Fichier |
| --- | --- | --- |
| `database/` | les tables de Postgres | `backend/capabilities/storage/database.md` |
| `cache/` | des valeurs dans Valkey, pour un temps | `backend/capabilities/storage/cache.md` |
| `bucket/` | des fichiers dans un stockage objet, sur l'API de S3 ou Cloud Storage | `backend/capabilities/storage/bucket.md` |

Elles partagent la règle de portabilité du dépôt : une donnée gardée part avec un dump de
la base, une copie des fichiers et un changement d'adresse (`scribe/principles.md`).
