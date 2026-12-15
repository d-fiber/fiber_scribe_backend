# Les tables

`tables/` porte la déclaration des tables de `auth`, leur code généré et leur migration ; son chemin ne bouge pas, puisque le générateur de `scribe_cli` y lit `accounts` par son adresse `package:` et que son test doré le lit aussi.

Les neuf tables sont déclarées dans `tables/scribe.yaml`, sous
`capabilities.database.tables`, dans la même forme qu'une table d'un projet, et
`scribe_cli` en écrit `tables/gen/database.dart` : les modèles, les clés, les brouillons,
les colonnes typées et les tables (`accountTable`, `credentialTable`, `deviceTable`,
`sessionTable`, `banTable`, `pendingTokenTable`, `accountTotpTable`, `recoveryCodeTable`,
`passkeyTable`), chacune nommant la clé qui la déclare (« declared by `accounts` in
`scribe.yaml` »).
scribe ne peut pas lancer `scribe_cli`, qui dépend de lui : le fichier est commité, et
`model_golden_test.dart` de `scribe_cli` copie ce `scribe.yaml` dans un projet temporaire,
avec un `lib/header.dart` qui ne porte que l'en-tête de licence du fichier attendu, le
régénère et le compare octet pour octet, comme l'index du stockage
(`backend/capabilities/storage/database.md`, « Les tables de scribe »). Un changement de
`scribe.yaml` se suit donc de ce test, qui nomme le fichier à recopier, et des instructions
du kit qui créent ce que le fichier décrit (`scribe/core/kit/src/clients/postgres/evolution/own_tables/auth.rs`). Le YAML ne porte aucun
commentaire : ce qui suit dit pourquoi chaque table a la forme qu'elle a.

| Table | Clé de `scribe.yaml` | Ce qu'elle porte |
| --- | --- | --- |
| `__accounts__` | `accounts` | une ligne par compte, quel que soit son rôle : l'adresse, réduite et en minuscules, comparée octet par octet (`collation: C`) et unique dans le rôle parmi les comptes qui en ont une, le téléphone en E.164 sous la même règle, et la date de la preuve de chacun ; un compte ouvert par un fournisseur qui n'a pas donné d'adresse n'en a pas |
| `__credentials__` | `credentials` | les entrées d'un compte : un mot de passe, ou une identité chez Google, Apple ou un fournisseur OpenID Connect, rangée `openid:<nom>` sous le nom que le rôle lui donne (`check: { matches: ... }` sur `provider`) ; le condensat du mot de passe ou le jeton de rafraîchissement d'Apple, scellé sous `TOKEN_SECRET` pour son compte, dans `secret` ; le rôle du compte recopié ; un identifiant par fournisseur et par compte, une identité de fournisseur par rôle |
| `__account_devices__` | `devices` | les appareils depuis lesquels un compte s'est connecté et la confiance que chacun a gagnée : un appareil par compte et par identifiant que le client lui donne, rangé `device_key`, avec le SHA-256 de son jeton de confiance (secrète) |
| `__sessions__` | `sessions` | une ligne par session ouverte, avec le SHA-256 de son secret de rafraîchissement courant (secrète) ; `authenticatedAt`, la dernière fois que la personne a prouvé qui elle est sur cette session, à la connexion ; `ip` et `userAgent`, ceux de la requête qui l'a ouverte, montrés à la personne pour qu'elle reconnaisse ses sessions, jamais une preuve ; supprimer l'appareil d'une session supprime la session |
| `__account_bans__` | `bans` | le bannissement en vigueur sur un compte, un au plus, avec son motif et sa fin ; `until` s'écrit même nul, pour qu'un bannissement définitif remplace un bannissement qui finissait |
| `__pending_tokens__` | `pendingTokens` | les codes et liens qui attendent d'être dépensés, avec le HMAC de leur secret (secrète), leur rôle, leur `purpose` (`of: TokenPurpose`), et leur compte quand il existe |
| `__account_totp__` | `accountTotp` | l'application d'authentification d'un compte, une au plus : son secret scellé, sa confirmation et le dernier pas accepté |
| `__recovery_codes__` | `recoveryCodes` | les codes qui remplacent une application d'authentification perdue, chacun dépensé une fois, rangés en HMAC sous le secret des jetons (secrète) |
| `__passkeys__` | `passkeys` | les passkeys d'un compte, vingt au plus, chacune faite sur un appareil ou synchronisée par le nuage de son fabricant : l'identifiant choisi par l'authentificateur, la clé publique COSE, son algorithme, son compteur, son nom et si elle est sauvegardée |

Une colonne `secret: true` n'est jamais dans le JSON de sa ligne, dans aucune des neuf
tables. Les condensats et les HMAC des colonnes secrètes ne sont pas chiffrés : ils ne se
relisent pas, et les chiffrer ne protégerait rien de plus. Ce qui doit se relire, le
secret d'une application d'authentification et le jeton de rafraîchissement d'Apple, est
scellé sous `TOKEN_SECRET`.

**Un jeton en attente ne prouve que l'adresse où il est parti.** `target` est l'adresse à
laquelle le jeton a été envoyé, comparée octet par octet, et le jeton est refusé dès que le
compte en tient une autre. Un jeton appartient à un rôle, et à un compte une fois qu'il en
existe un : le code d'une inscription dont l'adresse attend sa preuve n'a pas encore de
compte, et porte dans `payload`, une colonne secrète, ce dont le compte sera fait.
`attempts` compte les secrets faux présentés, et le jeton est retiré au cinquième, si
bien qu'un code ne se devine pas au-delà de son propre budget, quoi que dise le limiteur.

**Le secret d'une application d'authentification est scellé et lié à son compte.** Il est
scellé en AES-256-GCM sous une clé tirée du secret des jetons, lié à son compte
(`SealedBox`), et absent du JSON de sa ligne. `confirmedAt` reste nul tant qu'un premier
code n'a pas prouvé que l'application tient le secret, et le facteur ne demande rien à la
connexion avant. `lastStep` est le pas du dernier code accepté : un code ne se dépense
qu'une fois, si bien qu'un code lu par-dessus une épaule ne se rejoue pas dans ses trente
secondes.

**Le compteur d'une passkey ne fait que croître.** `credentialId` est unique parmi toutes
les passkeys ; `publicKey` porte les octets COSE de la clé publique, rien de secret ;
`signCount` est le dernier compte qu'elle a signé, qui ne fait que croître pour une passkey
qui compte, si bien qu'une copie d'une clé d'appareil qui signe derrière l'original se
remarque.

Tout pend à `__accounts__` par une clé étrangère `onDelete: cascade` : supprimer un compte
emporte ses identifiants, appareils, sessions, bannissements, jetons, application
d'authentification, codes de secours et passkeys. Aucune table n'a de propriétaire ni de
sécurité au niveau ligne : seul `auth` les lit, pour le compte que sert un flux, jamais une
route du projet.

**Une table du projet pend pourtant à un compte.** Dans le dossier `*.alchemy` du projet, une
colonne propriétaire de type `uuid` qui référence `accounts`, en `onDelete: cascade`, prend le
type `AccountId` et une clé étrangère vers `__accounts__`, si bien que supprimer un compte
emporte aussi les lignes du projet qui lui appartiennent. Le générateur de `scribe_cli` lit
`accounts` dans `tables/scribe.yaml` du scribe que le projet résout, sans rien générer
des comptes, et une table du projet nommée `accounts` l'emporte sur celle de scribe
(`scribe_cli/models.md`, « Une référence vers une table de scribe ») ; le serveur
enregistre les migrations du projet après celles de `auth`, pour que `REFERENCES
__accounts__` trouve la table sur une base neuve.

Les tables sont enregistrées sous le propriétaire `auth` (`AuthCapability.registerTables`)
et ne sont pas des migrations : le serveur les crée à chaque démarrage par les instructions
du kit, qui laissent telle quelle une base qui les tient (`.claude/scribe/core/kit.md`,
« Les tables de scribe »). Aucun projet scribe n'est encore déployé, si bien que chaque
table s'écrit dans sa forme actuelle ; une colonne ajoutée plus tard sera une instruction
`ADD COLUMN IF NOT EXISTS` de plus. Le serveur compare ensuite chaque table à sa
déclaration.

**Une adresse est unique dans un rôle, pas entre les rôles.** L'index unique porte sur
`(role, email)`, et une identité Google ou Apple sur `(role, provider, subject)`, le rôle
étant recopié dans `__credentials__` pour que l'index le voie. Une même personne peut donc
tenir un compte `user` et un compte `admin`, distincts, avec leurs mots de passe à eux, et
chaque flux cherche le compte dans son propre rôle (`Contact.holder`). Une
adresse unique sur tous les rôles est écartée : une inscription dans un rôle apprendrait
alors qu'un autre rôle, une console d'administration par exemple, tient l'adresse, et une
même personne ne pourrait pas être cliente et membre de l'équipe.

`AuthCapability.sweep`, la tâche `auth-sweep`, retire chaque heure les jetons, sessions et
bannissements échus ; aucune n'est nécessaire à la correction, puisqu'une ligne échue est
refusée sur sa date.
