# Les fichiers, la capacité `bucket`

`lib/src/capabilities/storage/bucket/` porte les fichiers d'un projet :
publics ou privés, rangés sous des clés déclarées, vérifiés à l'entrée, et indexés dans
Postgres. C'est, avec les files (`backend/capabilities/primitives/queue.md`), l'un des deux services dont le fournisseur
change vraiment selon la cible : SeaweedFS sur un VPS, S3 sur AWS, Cloud Storage sur
Google Cloud. La route qui envoie un fichier ne voit jamais la différence, et un projet
déménage avec ses fichiers par une copie des seaux et un dump de la base, sans rien
réécrire.

Un projet déclare chaque sorte de fichier dans son dossier `*.alchemy` et l'appelle par
`Bucket.<nom>`, un `BucketClient` ; une route y prend `UploadResult` et ses trois cas,
`FileType` et `StoredObject`. Le courriel joint un fichier stocké par
`MailAttachment.stored` (`backend/capabilities/messages/smtp.md`).

## Le rangement

```
bucket/
  bucket_capability.dart   BucketCapability : l'ouverture, le magasin, la réconciliation
  reconciliation.dart      un seau face à l'index
  bucket_client.dart       BucketClient et BucketClientBuilder, une sorte de fichier
  bucket_url.dart          BucketUrl, scellée : S3BucketUrl, GcsBucketUrl
  object_store.dart        ObjectStore, le port ; CheckedObjectStore et
                           ResumableObjectStore, ce que les pilotes y ajoutent
  visibility.dart          Visibility et son Cache-Control
  upload_result.dart       UploadResult, scellée : Stored, TooLarge, UploadRejected
  content/                 FileType, l'aperçu flou et les métadonnées, vérifiés par le kit
  declaration/             KeyTemplate
  index/                   scribe.yaml (les tables indexedObjects et pendingUploads),
                           gen/database.dart (écrit par scribe_cli, commité),
                           StoredObject, ObjectKey, les requêtes de l'index
  drivers/                 S3ObjectStore, GcsObjectStore et ce qu'ils partagent
  uploads/                 PendingUploads : les envois d'une route Upload
  testing/                 MemoryObjectStore et objectStoreConformity
```

`package:fiber_scribe_backend/capabilities.dart` publie ce qu'un projet nomme, `package:fiber_scribe_backend/testing.dart`
`MemoryObjectStore` et `objectStoreConformity`. `CheckedObjectStore`, `isValidBlurHash`,
`withoutMetadata`, la table générée et les requêtes de l'index restent internes ; `Size`
est publié par `package:fiber_scribe_backend/types.dart`.

## Déclarer une sorte de fichier

Un élément `<bucket>` porte le nom, l'attribut `public`, le gabarit des clés, la taille
maximale, `keepMetadata` et la liste `<accept>` des types acceptés
(`scribe_cli/manifest.md`, « Les fichiers »). `scribe_cli` en écrit `Bucket.<nom>` dans
`lib/gen/capabilities/bucket.dart`, typé `BucketClient`, donc une route ne change aucun
réglage, et `BucketTesting` dans `test/gen/capabilities/bucket.dart` :

```dart
static final BucketClient attachments = BucketClientBuilder('attachments')
  ..private('todos/{todoId}/attachment')
  ..accept(const [FileType.png, FileType.pdf], maxSize: const Size.megabytes(5));
```

```dart
final result = await Bucket.avatars.upload(bytes, [userId], filename: 'me.jpg', blurHash: hash);
final page = await Bucket.contracts.list([userId], PageRequest(offset: 0, size: 20));
await Bucket.contracts.remove([userId, documentId]);
final link = await Bucket.contracts.signedUrl([userId, documentId], const Duration(minutes: 10));
```

`backend/capabilities/global.md`, « Déclarer ce qu'un projet utilise », dit pourquoi
une déclaration par sorte de fichier, nommée et appelée comme celles des autres capacités,
et non un arbre de dossiers et de feuilles : l'imbrication s'écrit dans le gabarit
(`contracts/{userId}/{documentId}`).

- **`public` ou `private` donne le gabarit et la visibilité, `accept` les types et leur
  taille.** Dans le dossier `*.alchemy`, chaque seau nomme au moins un type et sa taille maximale, et la
  génération refuse le seau qui ne le fait pas (`binary` prend tout fichier). Sur le
  bâtisseur, les deux réglages sont obligatoires : lire `template` ou `visibility` avant
  `..public` ou `..private`, ou `types` ou `maxSize` avant `..accept`, lève une `StateError`
  qui nomme la déclaration et le réglage manquant. Un réglage donné deux fois lève une
  `DuplicateDeclarationError`, un réglage donné après le premier appel une `StateError` :
  la déclaration se scelle (`DeclarationSeal`) dès qu'elle calcule une clé. `..accept` d'une
  liste vide lève une `ArgumentError`. Une déclaration accepte n'importe quel mélange de
  types ; la famille d'un type ne compte que pour l'aperçu et l'affichage, plus bas.
- **Les segments `{...}` sont des paramètres**, passés dans l'ordre du gabarit. Dart n'a
  pas de type qui ferait d'un segment oublié une erreur de compilation ; le nombre
  d'arguments est vérifié à l'appel, et un compte faux lève une `ArgumentError` qui cite
  le gabarit et ses paramètres.
- **Un gabarit commence par un segment littéral**, et chacun de ses segments est un
  littéral (minuscules, chiffres, tirets et soulignés, sans tiret ni souligné en tête,
  ou un `{paramètre}` (une lettre puis des lettres et des chiffres). Un paramètre nommé
  deux fois est refusé par une `ArgumentError`. Le kit lit et remplit le gabarit
  (`engine_kit::capabilities::storage::key`, ops `0x1D01` et `0x1D02`) ; `KeyTemplate`
  n'en garde que la forme.
- **Deux déclarations ne commencent jamais par le même premier segment**, sauf avec le
  même gabarit, ce qu'une même déclaration relue par un test demande, ou un changement
  de visibilité d'une version à l'autre. `BucketCapability.claim` refuse le second par
  une `ArgumentError` qui nomme le premier : les clés de deux sortes de fichier ne
  peuvent pas se rencontrer, et un `removeAll` de l'une ne touche jamais l'autre.
- **Un argument fait de 1 à 200 caractères non réservés d'URL** : lettres, chiffres,
  `.`, `_`, `~` et `-`, sauf `.` et `..`. Tout le reste lève une `ArgumentError` avant
  d'atteindre le seau, qui l'aurait normalisé à sa façon, ou qui l'aurait laissé sortir
  de son dossier. Une clé n'a donc jamais besoin d'être encodée, et elle se lit pareil
  chez les trois fournisseurs.

Aucune déclaration n'a besoin d'être listée pour le serveur : chacune lit le stockage
ouvert quand une route l'appelle.

## La capacité ne vérifie aucun accès

C'est la route qui sait qui appelle et décide s'il a le droit. `bucket` n'a ni session,
ni propriétaire, ni rôle ; un identifiant de compte est un argument comme un autre. Ce
qu'elle vérifie, c'est ce que la déclaration a annoncé : le type, la taille, et que
chaque argument donne un segment de clé utilisable.

## Public et privé : deux seaux

`Visibility` n'est pas un contrôle, c'est une façon d'adresser :

- **public** : l'objet se lit sans jeton, à une adresse stable qu'un `<img>`, un courriel
  ou un CDN peuvent garder ;
- **privé** : l'objet ne se lit que par une adresse signée, de durée courte, que la route
  délivre après avoir vérifié le droit de l'appelant.

Les deux vivent dans **deux seaux**, `<nom>-public` et `<nom>-private`, plutôt que dans
deux préfixes d'un seul. Cloud Storage accorde la lecture publique par seau et non par
préfixe quand l'accès uniforme est actif, ce que Google recommande ; S3 et SeaweedFS
pourraient faire les deux, mais la règle doit être la même sur les trois cibles.
`BucketUrl.bucketOf` donne le seau d'une visibilité, et chaque cas de `Visibility`
porte le `Cache-Control` de ses objets, `public, max-age=3600` ou `private, no-store`,
si bien que les pilotes S3 et Cloud Storage écrivent les mêmes en-têtes sans répéter le
choix. `url` sur une déclaration privée et `signedUrl` sur une déclaration publique
lèvent une `StateError`.

**L'adresse publique** se calcule depuis `PUBLIC_BUCKET_URL` quand le seau est derrière
un domaine ou un CDN, ce qui est obligatoire sur un VPS, où l'adresse de SeaweedFS est
interne ; sinon depuis l'adresse publique du seau. `PUBLIC_BUCKET_URL` doit être une
adresse http ou https avec un hôte, sans quoi l'ouverture lève une `ConfigurationError`
qui la nomme ; sa barre oblique finale est retirée. L'adresse d'un objet stocké
(`StoredObject.url`) finit par `?v=` et les douze premiers caractères de son empreinte :
un cache ne sert jamais l'ancienne version d'un fichier remplacé, ce qui permet l'heure
de `max-age`. `BucketClient.url` rend l'adresse sans version. Aucune adresse n'est
écrite en base.

**Une adresse signée** vaut d'une seconde à sept jours, les bornes de S3 et de Cloud
Storage ; une durée hors de ces bornes lève une `ArgumentError`. Sur S3 et SeaweedFS,
c'est une signature Signature Version 4 en paramètres de requête ; sur Cloud Storage, la
signature V4 de Google, faite par le compte de service du conteneur à travers IAM. Les
deux sont écrites par les pilotes en Rust (`.claude/scribe/core/services.md`, « Les
magasins d'objets »), et `backend/clients/cloud.md` décrit les signatures.

## Envoyer un fichier

`BucketClient.upload(bytes, arguments, filename:, blurHash:)` rend une classe scellée :

| Cas | Quand |
| --- | --- |
| `Stored(object)` | écrit dans le seau puis dans l'index |
| `TooLarge(limit)` | plus grand que `maxSize` |
| `UploadRejected(reason)` | un type que la déclaration n'accepte pas, un contenu qui n'est pas du type que le nom annonce, un aperçu mal formé ou posé sur autre chose qu'une image |

Le refus s'appelle `UploadRejected` parce que `package:fiber_scribe_backend/fiber_scribe_backend.dart` publie déjà le
`Rejected` de `WriteResult`, et que les deux ne peuvent pas être importés ensemble. Rien
n'est écrit quand la réponse est un refus, et la phrase de `UploadRejected` peut être
montrée à la personne qui envoie le fichier. Un argument que le gabarit refuse lève une
`ArgumentError` avant tout le reste, puisque c'est la route qui l'a fourni.

**Le type** vient de l'extension du nom envoyé, parmi les types de la déclaration, et
les premiers octets doivent porter la signature de ce type : un `payload.png` qui n'est
pas un PNG est refusé avant d'atteindre le seau. Chaque type de `FileType` a sa
vérification : PNG, JPEG, GIF, WebP, BMP, ICO, TIFF par leur signature ; AVIF, HEIC,
MP4, QuickTime et M4A par la boîte `ftyp` et sa marque (QuickTime aussi par ses premiers
atomes) ; WebM, MKV, MP3, FLAC, WAV, AVI, Ogg, PDF et ZIP par leur signature ; les
documents de bureautique (`docx`, `xlsx`, `pptx`, `odt`, `ods`, `odp`) par celle d'un ZIP,
qu'ils partagent avec `zip` ; `raw` par celle de TIFF, les magies d'Olympus et de
Panasonic, ou la marque `crx` d'un CR3 ; le texte et le CSV par l'absence d'octet nul et
un UTF-8 valide. `mp4` prend aussi `m4v`, `3gp` et `3g2`. Une photo RAW et une vidéo AVI
se téléchargent, puisqu'un navigateur ne les montre pas, comme un document de
bureautique. SVG, HTML et JSON ne sont pas dans la table,
parce qu'un navigateur les exécute ou les affiche : sous une déclaration qui accepte
`FileType.binary`, une extension qu'aucun type ne réclame part en
`application/octet-stream`, sans vérification.

La vérification, comme le nettoyage des métadonnées et celle de l'aperçu flou plus bas,
tourne dans le kit de `scribe/core` (`core/kit.md`, « Le contenu des fichiers ») :
`FileType.matches` appelle `fileMatches` avec le nom de la valeur (`png`, `heic`...),
que le kit nomme de la même façon. Seuls les 12 premiers octets traversent la liaison, sauf pour le
texte et le CSV, lus entiers : vérifier une partie de 8 Mio n'en copie que 12. Les
extensions, le type servi et l'affichage restent dans l'énumération de Dart.

**Ce qui s'affiche et ce qui se télécharge** (`FileType.isShownInline`) : les images,
vidéos, sons et le PDF sont servis `Content-Disposition: inline`, le reste `attachment`.
Le texte aussi se télécharge : servi dans la page, un ancien navigateur pourrait le
prendre pour du HTML, et un magasin d'objets ne permet pas d'ajouter
`X-Content-Type-Options`.

**Les métadonnées d'un fichier** partent avant l'écriture, quel que soit son type
(`withoutMetadata`, qui passe le fichier à `stripFileMetadata` du kit ; en flux,
`MetadataStream`, plus bas). Une photo de téléphone porte l'endroit où elle a été prise,
la date, l'appareil, souvent une vignette de l'image avant recadrage ; une vidéo porte la
même position dans sa boîte `moov`, une chanson ses tags, une photo RAW son répertoire
GPS : servi tel quel, un fichier public dit où vit son auteur. Le nettoyage est donc le
défaut, pour tout type sauf le texte et le CSV (`carriesMetadata`), et une déclaration qui
a besoin des fichiers entiers, comme les originaux d'une photothèque lue par son seul
propriétaire, s'en dispense par `keep_metadata`, que le générateur écrit `..keepMetadata()`.

Le kit choisit son lecteur d'après les premiers octets du fichier, et non son extension
ni le type de la déclaration : une photo envoyée en `binary` se nettoie comme une photo.
Rien n'est décodé ni réencodé : seuls les blocs de métadonnées tombent ou s'effacent. Les
formats lus et le détail de chacun sont dans `.claude/scribe/core/kit.md` (« Le contenu
des fichiers »). Un format qui repère ses propres octets par des positions (une vidéo, un
RAW, un WAV) se nettoie sur place, chaque bloc gardant sa longueur ; les autres se recopient
sans leurs blocs. Une archive ZIP qui n'est pas un document de bureautique passe telle
quelle. Pour les images, ce qui reste est ce qu'il faut pour les afficher comme prévu :

| Type | Gardé | Retiré |
| --- | --- | --- |
| JPEG | le cadre, ses tables et ses balayages, JFIF sans vignette, le profil ICC, le marqueur Adobe, l'orientation | EXIF, XMP, IPTC, commentaires, tout autre bloc `APPn`, ce qui suit la fin de l'image |
| PNG | les blocs critiques, `tRNS`, `gAMA`, `cHRM`, `sRGB`, `iCCP`, `cICP`, `mDCV`, `cLLI`, `sBIT`, `bKGD`, `pHYs`, `hIST`, `sPLT` et ceux de l'animation | `tEXt`, `zTXt`, `iTXt`, `eXIf`, `tIME` et tout autre bloc |
| WebP | `VP8X`, l'image, l'alpha, l'animation, `ICCP`, l'orientation | `EXIF` (sauf l'orientation), `XMP `, tout autre bloc ; les drapeaux de `VP8X` et la taille du RIFF sont réécrits |
| HEIC, AVIF | tout, en place | le contenu des items `Exif` et XMP, remis à zéro |
| GIF | les images, leur minutage et leur transparence, la boucle d'une animation, le profil de couleur | les commentaires et tout autre bloc d'application, XMP compris |
| TIFF, RAW | tout, en place, la marque et le modèle compris | le répertoire GPS vidé, l'auteur, le copyright, le logiciel, les dates, les numéros de série, le propriétaire, XMP, IPTC et la note du fabricant remis à zéro |

L'orientation d'un JPEG ou d'un WebP vit dans son EXIF : elle est réécrite dans un EXIF
à elle seule, sans quoi la photo s'afficherait couchée. HEIC et AVIF tournent l'image
par leurs propres boîtes (`irot`, `imir`). Leurs items sont adressés par des positions
dans le fichier : leur contenu est écrasé par des zéros, et un fichier dont la boîte
`meta`, la liste des items ou la place d'un item EXIF ou XMP ne se lit pas est refusé
(`UploadRejected`) plutôt que gardé avec ce qu'il contient peut-être. Un JPEG, un PNG ou un
WebP coupé au milieu d'un bloc garde les blocs entiers d'avant : rien ne passe qui n'a pas
été lu. L'objet, sa taille et son empreinte sont ceux des octets nettoyés. Un PNG perd son
`eXIf` entier, orientation comprise, et les vignettes d'un HEIC ou d'un AVIF restent,
puisqu'elles sont des pixels de la même image.

Le fichier traverse la liaison en une copie à l'aller et une au retour, et le parcours
prend environ 0,35 ms par Mio, copies comprises (Mac à puce Apple, relevé du 2026-10-20).
À partir de 2 Mio (`offLoopStripBytes`), le nettoyage tourne sur un autre isolat : en
dessous, il tient la boucle d'événements moins d'une milliseconde, et `Isolate.run`
coûterait plus qu'il ne rend, puisqu'il recopie l'image et ajoute environ deux dixièmes de
milliseconde.

**Le parcours est linéaire dans la taille du fichier**, quoi qu'annoncent ses comptes :
un HEIC de 81 octets qui annoncerait 2^32 items tiendrait sinon le processeur plusieurs
secondes, sur la boucle d'événements puisqu'il fait moins de 2 Mio. Chaque compte est donc
confronté aux octets qui restent avant d'être parcouru, et les fichiers qui mentent sont
refusés (`core/kit.md`). Les `Isolate.run` simultanés ne sont pas bornés à part : il y en
a au plus un par requête, que `MAX_CONCURRENT_REQUESTS` borne (1024 par isolat par défaut),
et chacun fait un travail linéaire sur un fichier déjà borné par `maxSize`, si bien qu'un
sémaphore propre au nettoyage est écarté. Le nettoyage suit une liste blanche plutôt qu'une
liste noire de blocs : un bloc privé inconnu, qu'un éditeur invente, ne passe pas.
Réencoder l'image est écarté : c'est la seule façon de nettoyer un format qu'on ne sait pas
parcourir, mais elle coûte un décodage complet (0,8 s et 50 Mo pour 12 mégapixels, plus
bas) et dégrade un JPEG à chaque passage.

**L'aperçu flou (blurhash)** est calculé par le client et seulement vérifié par le
serveur (`isValidBlurHash`, par le kit) : l'alphabet en base 83, et la longueur `4 + 2 × x × y` que
fixe son premier caractère, de 1 à 9 composantes sur chaque axe. Seul un type de la
famille image en porte un. Le calculer côté serveur est écarté après mesure : décoder un
JPEG de 12 mégapixels avec le paquet `image` en Dart compilé prend environ 0,8 s de
processeur et 50 Mo de mémoire par envoi, là où le téléphone qui a pris la photo l'a
déjà décodée.

**L'ordre des écritures** :

1. l'index est lu, pour savoir dans quel seau vit l'objet actuel de la clé ;
2. le SHA-256 du fichier est calculé, puis les octets partent dans le seau ;
3. la ligne de l'index est écrite par un upsert sur la clé, pour que deux envois
   concurrents convergent sur une ligne. Si l'index refuse (`Rejected` de `WriteResult`),
   l'envoi lève une `StateError` et les octets restent : ils ont peut-être remplacé un
   objet valide, et le prochain envoi réussi remet les deux en phase ; sinon la
   réconciliation les signale, et `removeOrphans` les retire sur décision (« La
   réconciliation », plus bas) ;
4. si l'objet changeait de seau, l'ancien est supprimé, sinon les octets périmés
   resteraient lisibles à leur ancienne adresse.

**Le hash passe une seule fois sur les octets.** `upload` calcule le SHA-256 pour l'index,
et le passe au magasin par `CheckedObjectStore.putHashed` : S3 signe le hash du corps
qu'il reçoit (`x-amz-content-sha256`), et le pilote en Rust le prend au lieu de relire les
octets, quand Cloud Storage, qui authentifie l'appel par son jeton, l'ignore. Un hash qui
n'est pas celui du corps est refusé par S3 ; SeaweedFS ne le vérifie pas. Le hash est celui
du kit, qui lit environ 1,9 Go par seconde : à partir d'un Mio (`offLoopHashBytes`), il se
calcule hors de la boucle d'événements (`sha256Hex`, `clients/cloud/signing/payload_hash.dart`),
parce que dix Mio la tiendraient 5,5 ms, quand un Mio la tient 0,7 ms et que `Isolate.run`
coûte un quart de milliseconde de plus et copie les octets (Mac à puce Apple, `dart test`,
relevé du 2026-10-20).

## Envoyer un gros fichier

`BucketClient.uploadStream(body, arguments, filename:, length:, blurHash:)` prend le
corps comme un flux (`Stream<List<int>>`, comme `request.read()`) au lieu d'octets
entiers : une route qui passerait une vidéo d'un gigaoctet par `upload` tiendrait un
gigaoctet par requête. Il rend le même `UploadResult`, après les mêmes vérifications :

- **la taille** contre `maxSize`, comptée à mesure que les octets arrivent ; `length`,
  la taille annoncée (le `Content-Length` de la requête), refuse un fichier trop grand
  avant d'en lire un octet, et un flux qui finit plus court ou plus long qu'annoncé est
  refusé ;
- **le type** par la signature de la première partie ;
- **l'aperçu**, comme pour `upload` ;
- **les métadonnées**, retirées à mesure que le fichier arrive par `MetadataStream` du
  kit, ouvert avec `maxSize` pour limite : il ne retient que les blocs qui portent des
  métadonnées, comme la boîte `moov` d'une vidéo (quelques centaines de Kio, au début ou
  à la fin du fichier), le temps de les nettoyer, et laisse passer les échantillons tels
  qu'ils arrivent. Une structure qui ne se nettoie qu'entière (TIFF, HEIC, WebP) est
  retenue entière dans la limite de `maxSize`, un bloc plus grand que cette limite rend
  `TooLarge`, et une structure illisible `UploadRejected`. Une vidéo dont la piste GPS a
  ses échantillons avant la `moov` qui les place, comme une GoPro l'écrit, est refusée en
  flux avec la phrase « The metadata of this file cannot be removed, so it is not kept. » :
  ses échantillons sont déjà partis quand on apprend où ils sont. Envoyée par `upload`,
  entière, elle est nettoyée. La sortie est, octet pour octet, celle du nettoyage du
  fichier entier, si bien que `upload` et `uploadStream` écrivent le même objet.
  L'empreinte et la taille de l'index sont celles des octets nettoyés ; `maxSize` et
  `length` comptent les octets reçus.

Les octets partent dans le seau par parties de 8 Mio (`uploadPartBytes`) à mesure qu'ils
arrivent, par l'envoi en plusieurs parties de S3 (`CreateMultipartUpload`, `UploadPart`,
`CompleteMultipartUpload`) ou l'envoi reprenable de Cloud Storage (une session, puis des
`PUT` avec `Content-Range`). 8 Mio est au-dessus des 5 Mio que S3 exige de chaque
partie sauf la dernière, un multiple des 256 Kio que Cloud Storage exige, et la limite
de 10 000 parties de S3 laisse 80 Go. La dernière partie pleine est gardée jusqu'à ce que
d'autres octets arrivent, pour que la dernière partie envoyée soit celle qui termine
l'envoi sans connaître la taille d'avance : un envoi tient au plus deux parties, 16 Mio,
en mémoire, et un fichier d'une seule partie part en un appel, sans session. Le SHA-256
de l'index se calcule morceau par morceau à mesure qu'ils arrivent, et celui de chaque
partie, que S3 signe, hors de la boucle (`sha256Hex`).

**Un envoi abandonné ne laisse rien.** Un refus en cours de route, une erreur du flux ou
du seau abandonnent les parties déjà envoyées (`PartUpload.abort`), et l'objet qui était
à la clé reste. Un abandon qui échoue lui-même est écrit au journal (`upload not
abandoned`) sans masquer la raison de l'arrêt. Une session de Cloud Storage expire seule
au bout d'une semaine ; S3 garde et facture des parties orphelines jusqu'à ce qu'une règle
de cycle de vie `AbortIncompleteMultipartUpload` les retire, à poser sur les deux seaux
d'un projet sur AWS.

**Ce qui se lit entier.** Le texte et le CSV, dont chaque octet doit être de l'UTF-8, sont
lus entiers dans la limite de `maxSize`, puis passent par `upload`. Un magasin qui ne sait
pas écrire en parties, comme un magasin écrit par un projet ou `MemoryObjectStore`, lit
tout fichier entier de la même façon.

**L'envoi direct du client vers le seau est écarté.** Une adresse signée en écriture
(un `PUT` ou un `POST` présigné avec `content-length-range` et le type) fait passer les
octets à côté du serveur : la signature du type, le nettoyage des métadonnées et la
taille réelle ne se vérifieraient qu'après coup, en relisant l'objet entier pour
l'étape de confirmation, et un objet public serait lisible à son adresse avant d'être
vérifié. Le passage par le serveur coûte sa bande passante, mais la mémoire reste bornée
par l'envoi en parties, et rien n'entre dans un seau sans avoir été lu.

## Envoyer un fichier en parties

Une route `Upload` reçoit un fichier en parties de 8 Mio, qu'un client reprend après une
coupure, depuis n'importe quelle instance (`backend/http/endpoints/upload.md`). Les
parties attendent dans le seau privé, sous `.uploads/<SHA-256 du jeton>`, comme un envoi
reprenable du magasin (`ResumableObjectStore` : `openResumable`, `sendResumable`,
`abortResumable` et `getRange`), et l'état de chaque envoi vit dans `__storage_uploads__`
(`PendingUploads`). Les pilotes de S3 et de Cloud Storage le tiennent par
`ServiceResumable`, qui ne calcule le SHA-256 d'une partie que pour S3, qui le signe, et
`MemoryObjectStore` le tient en mémoire, si bien que les tests d'un projet envoient un
fichier en parties sans seau. Une fois le fichier entier, la route le relit en flux et le
range d'ordinaire par `uploadStream`, qui garde toutes les vérifications plus haut ; les
parties partent dès que la route a répondu. La réconciliation laisse `.uploads/` de côté,
puisque ces objets n'ont pas de ligne d'index par construction.

## Lire, lister, supprimer

- **`find`** rend l'objet tel que l'index le connaît, avec son adresse publique
  versionnée, ou `null`.
- **`read`** rend les octets, lus dans le seau de la visibilité, ou `null`. Sur S3 et
  Cloud Storage, il passe `maxSize` à `CheckedObjectStore.getAtMost` : un objet plus
  grand que la déclaration ne l'accepte n'a pas été écrit par elle, et lève une
  `CloudRefusal` avant de remplir la mémoire. Un `get` direct sur ces magasins lit au
  plus la limite du client, 16 Mio par défaut (`CloudClient.defaultMaxResponseBytes`).
- **`list` et `removeAll`** prennent les premiers arguments seulement, moins que le
  gabarit n'en demande, et parcourent le dossier qu'ils désignent
  (`KeyTemplate.prefix`) : pour `contracts/{userId}/{documentId}`, `['42']` désigne
  `contracts/42/`, et `[]` tous les contrats. Autant d'arguments que le gabarit, ou
  plus, lèvent une `ArgumentError`. `list` rend une `Page` de `StoredObject` dans l'ordre
  des clés ; `removeAll` rend le nombre d'objets retirés, et avance par lots de cinq
  cents.
- **Une suppression retire les octets d'abord, la ligne ensuite**, dans `remove` comme
  dans `removeAll`. Un échec entre les deux laisse une ligne qui ne pointe sur rien, que
  la suppression suivante retire, plutôt qu'un objet public encore lisible une fois
  oublié de l'index. `remove` cherche le seau dans l'index, et prend celui de la
  déclaration quand la clé n'y est pas ; un index qui refuse d'oublier la ligne lève une
  `StateError`.

## La réconciliation

Une panne ou un refus entre les deux temps d'un envoi ou d'une suppression laisse des
octets qu'aucune ligne ne connaît, facturés et, dans le seau public, servis pour toujours,
ou une ligne qui ne pointe sur rien. `BucketCapability.reconcile(bucket, after:, limit:,
grace:)` parcourt une tranche d'un seau face à la même tranche de l'index et rend une
`Reconciliation`, sans rien changer ni dans le seau ni dans l'index :

- **`orphans`** : les objets qu'aucune ligne de ce seau ne connaît (y compris la copie
  restée dans l'autre seau après un changement de visibilité), plus vieux que `grace`
  (une heure par défaut), gardés dans le seau ;
- **`missing`** : les lignes de ce seau, plus vieilles que `grace`, dont l'objet manque,
  gardées : seule une personne sait si le fichier est perdu ou si le seau est le mauvais,
  et oublier les lignes ferait perdre l'empreinte qui vérifie une copie de seau à seau ;
- **`next`** : la clé après laquelle commence l'étape suivante, nulle quand la tranche
  atteint la fin du seau.

**Un orphelin ne se retire que sur décision.** Après une restauration de la base à un
instant antérieur, chaque fichier envoyé depuis cet instant est dans le seau sans ligne :
une réconciliation qui retirerait les orphelins effacerait pour de bon les fichiers que
la restauration n'a pas su ramener, alors qu'ils sont la seule copie de ce qui a été
envoyé entre la sauvegarde et la panne. Une étape ne fait donc que compter, au journal
(`reconciled`, avec `orphans` et `missing`), et rendre les clés. Le retrait est un appel
explicite, `BucketCapability.removeOrphans(bucket, keys)`, sur au plus mille clés choisies
par une personne, en général les `orphans` d'un parcours lancé à la main une fois l'incident
compris. Chaque clé y est revérifiée contre l'index, si bien qu'une clé envoyée depuis le
parcours garde son objet, et une clé de `.uploads/` n'est jamais retirée : elle tient le
fichier d'un envoi en parties dont la route a répondu une 500, que son client finit en
renvoyant la dernière partie, et `PendingUploads` la retire à la fin de l'envoi ou à son
expiration. Une option `remove: true` de `reconcile` est écartée, un booléen qui change ce
que fait l'appel ; la mise en quarantaine sous un préfixe aussi, puisque le port n'a pas de
copie (chaque objet serait relu puis réécrit) et qu'un préfixe du seau public resterait
servi.

**Une étape est bornée** : une liste du seau d'au plus `limit` objets (1 à 1000, 1000 par
défaut) à partir de `after`, puis une requête sur l'index entre `after` et la dernière clé
listée, d'au plus `limit` lignes ; si l'index en a autant, la tranche s'arrête à la
dernière ligne lue. Une étape coûte donc une liste et une requête, quelle que soit la
taille du seau. Le parcours suit l'ordre des clés octet par octet,
celui de S3, de Cloud Storage et de la colonne `key` (`COLLATE "C"`). Pour cela,
`CheckedObjectStore.listAfter` lit une page de `ListObjectsV2` (clés encodées en URL)
ou de la liste JSON de Cloud Storage (`startOffset`, qui inclut la clé de départ et que
la liste retire) ; c'est la seule liste du port, et une déclaration liste toujours par
l'index. Sur un magasin écrit par un projet, `reconcile` lève une `StateError`.

**Plusieurs étapes peuvent tourner à la fois**, sur plusieurs instances, et rendent les
mêmes clés. `grace` couvre un envoi en cours, dont les octets arrivent avant la ligne, et
une suppression en cours. Reste une fenêtre assumée, au retrait seulement : un envoi dont
les octets sont écrits et la ligne pas encore, au moment même de `removeOrphans` sur sa
clé, perd ses octets, et sa ligne sera signalée manquante. Une suppression
conditionnelle fermerait la fenêtre, mais S3 et SeaweedFS ne l'offrent pas comme Cloud
Storage (`ifGenerationMatch`), et la règle doit être la même partout.

**`removeOrphans` ne retire rien tant que l'index entier est vide** : un serveur pointé
sur une base neuve, ou une base restaurée après les seaux lors d'un déménagement,
retirerait sinon tous les fichiers qu'on lui donne. Le cas est écrit au journal
(`orphans kept, the index is empty`).

**La tâche `bucket-reconcile`** (`BucketCapability.reconciliation`) fait une étape dans
chaque seau toutes les cinq minutes, soit 288 000 objets par seau et par jour, et garde
où en est chaque parcours dans le magasin du cache (`bucket:reconcile:public`,
`bucket:reconcile:private`, trente jours) : n'importe quelle instance prend l'étape
suivante, et une position perdue ne fait que recommencer le parcours. Elle ne retire
rien : ses lignes `reconciled` au journal disent qu'un seau a des orphelins ou des
lignes manquantes, et un parcours à la main donne leurs clés. Une position en base est
écartée parce qu'elle demanderait une table de plus, générée par `scribe_cli`, pour une
donnée qui se reconstruit ; une position en mémoire divergerait d'une instance à
l'autre. Le serveur généré l'ajoute aux tâches quand `BUCKET_URL` est posée
(« L'ouverture et la fermeture »).

## L'index en base

`__storage_objects__`, une ligne par objet, rend les listes rapides et les objets
portables. C'est une table de scribe et non d'un projet : elle est la table
`indexedObjects` de `index/scribe.yaml`, qui garde la forme d'un `scribe.yaml` de projet, et
un projet ne la référence pas. `scribe_cli` en écrit `index/gen/database.dart` ; scribe ne
peut pas lancer `scribe_cli`, qui dépend de lui, donc le fichier généré est commité, et
`model_golden_test.dart` de `scribe_cli` le régénère depuis ce `scribe.yaml` et le compare
octet pour octet (`backend/capabilities/storage/database.md`, « Les tables de
scribe »). Elle n'est pas une migration : `BucketCapability.open` inscrit le propriétaire
`storage` avec le schéma de la table (`registerTables`), et le serveur la crée à chaque
démarrage par les instructions du kit, avec la table des envois en cours,
`__storage_uploads__` (`.claude/scribe/core/kit.md`, « Les tables de scribe »). Le
propriétaire et les tables se nomment `storage`, le nom que ces instructions écrivent,
quand la capacité se nomme `bucket`.

| Colonne | Ce qu'elle porte |
| --- | --- |
| `key` | la clé de l'objet, un `ObjectKey`, primaire, comparée octet par octet (`COLLATE "C"`) ; seul le gabarit d'une déclaration en fabrique une |
| `visibility` | `public` ou `private` |
| `content_type` | le type servi |
| `byte_size` | la taille, en octets, positive ou nulle |
| `checksum` | le SHA-256 du contenu, en hexadécimal, qui vérifie une copie de seau à seau |
| `blur_hash` | l'aperçu envoyé avec une image, nul sinon |
| `updated_at` | le dernier envoi |

`StoredObject`, que le stockage rend, est écrit à la main : la ligne de l'index et son
adresse publique, qui n'est pas une colonne et se calcule au moment de rendre l'objet.
Son `toJson` rend les colonnes, sans l'adresse.

- **Lister et supprimer un dossier passent par l'index**, pas par un parcours du seau, qui
  diffère d'un fournisseur à l'autre. La comparaison octet par octet permet à l'index de
  la clé primaire de servir aussi les recherches par préfixe, quel que soit le
  classement de la base.
- **La recherche par préfixe** passe par `startsWith` des colonnes de texte
  (`backend/clients/postgres.md`), qui échappe `%`, `_` et `\`, et le préfixe finit par `/` : `user_1/`
  ne liste ni `userX1/` ni `user_12/`.
- **La table ne déclare aucune colonne `owner: true`** : elle est lue sans filtre par
  propriétaire, et la route décide qui touche à quoi.

## Le port et ses pilotes

`ObjectStore` : écrire, lire, supprimer, l'adresse publique, l'adresse signée, fermer.
Aucune liste dans le port : l'index répond à sa place, ce qui retire du port la
pagination et les bornes de parcours que chaque fournisseur impose différemment. Chaque
méthode peut lever une `CloudException` quand le seau ne répond pas. Une clé sans objet
se lit `null` et se supprime sans erreur.

`CheckedObjectStore` y ajoute ce qu'une déclaration sait déjà d'un fichier, sa taille
maximale (`getAtMost`) et le SHA-256 calculé pour l'index (`putHashed`), la page d'un seau
de la réconciliation (`listAfter`), et l'envoi en parties (`openUpload`, `PartUpload`), dont
l'objet n'est lisible, et l'ancien remplacé, qu'au `complete`. Les deux pilotes de nuage
l'implémentent. Il reste à côté du port pour qu'un magasin écrit par un projet n'implémente
que `ObjectStore`, qu'une déclaration utilise alors par `get` et `put`.

| `BUCKET_URL` | Pilote | Cible |
| --- | --- | --- |
| `s3://clé:secret@fichiers?endpoint=http://seaweedfs:8333` | `S3ObjectStore` | VPS, SeaweedFS |
| `s3://fichiers?region=eu-west-3` | `S3ObjectStore` | AWS, avec le rôle du conteneur |
| `gs://fichiers` | `GcsObjectStore` | Google Cloud |
| `gs://fichiers?emulator=hôte:port` | `GcsObjectStore` | l'émulateur de Cloud Storage |

Le nom, de 3 à 55 minuscules, chiffres ou tirets, sans tiret au bord, donne les deux
seaux. Une adresse S3 sans `endpoint` doit nommer sa région ; avec un `endpoint`, http ou
https, la région vaut `us-east-1` par défaut. Les identifiants ne s'écrivent dans
l'adresse que là où aucun rôle n'existe, sur un VPS, et une clé sans secret est refusée ;
un secret qui contient `/` ou `+` s'y encode en pourcentage. Une adresse inutilisable
lève une `ConfigurationError` qui nomme `BUCKET_URL` sans jamais citer l'adresse, qui
peut porter un secret. Le kit lit l'adresse (`readBucketAddress`, `scribe/core/kit.md`,
« Les adresses des services »), pour qu'un langage à venir accepte et refuse les mêmes,
et `BucketCapability.storeFor` choisit le pilote d'après le schéma.

**`S3ObjectStore`** signe chaque appel avec les clés de l'adresse ou, sans elles, la chaîne
d'identifiants du conteneur (`AwsCredentialChain`). Avec un `endpoint`, le seau va dans le
chemin, comme SeaweedFS l'attend ; sans, dans l'hôte (`<seau>.s3.<région>.amazonaws.com`),
comme S3 le préfère. Il supprime huit objets à la fois, et son client abandonne un appel au
bout de deux minutes. Le protocole des deux pilotes, leurs adresses, leurs listes, leurs
envois en parties et leurs adresses signées, est écrit en Rust dans `engine-services`
(`.claude/scribe/core/services.md`, « Les magasins d'objets ») ; `S3ObjectStore` et
`GcsObjectStore` n'en gardent que l'interface d'un `ObjectStore` et l'heure de chaque
appel. Un client S3 écrit dans scribe plutôt que `minio` de pub.dev : la signature existe
déjà dans le kit, et ses opérations, l'envoi en parties compris, tiennent en un fichier.
SeaweedFS vérifie les signatures : les tests prouvent qu'un mauvais secret est refusé et
qu'une adresse signée expirée ne sert plus.

**`GcsObjectStore`** parle l'API JSON de Cloud Storage avec le jeton du compte de service
du conteneur (`GoogleServiceAccount`), et envoie les métadonnées et le contenu en une
requête `multipart`. Pour un envoi en parties, il ouvre une session reprenable et n'en
garde que le chemin et la requête, envoyés à l'hôte de l'API, pour qu'une réponse ne
puisse pas envoyer les octets ailleurs. Il supprime un objet après l'autre. Une adresse signée est signée
par le même compte, par la méthode `signBlob` de l'API IAM Credentials, avec l'adresse
du compte : aucune clé
de compte de service n'existe nulle part. Garder un seul pilote S3 en passant par
l'interopérabilité S3 de Cloud Storage est écarté : elle demande des clés HMAC, des clés
statiques de plus, là où un compte de service existe. Contre l'émulateur, aucun jeton
n'est envoyé, et une adresse « signée » est l'adresse de téléchargement simple, puisque
l'émulateur ne vérifie rien.

**`MemoryObjectStore`** garde les objets dans le processus, avec leur type
(`contentTypeOf`), pour les tests d'un projet. Son adresse publique est
`memory://public/<clé>`, et son adresse signée porte son expiration, que `readSigned`
respecte selon `Clock`. Il ne se choisit pas par `BUCKET_URL` : un test l'ouvre par
`BucketTesting.useMemory()`, qui appelle `BucketCapability.openWith(MemoryObjectStore())`
et garde l'index dans Postgres.

## L'ouverture et la fermeture

Le serveur généré ouvre le stockage quand `BUCKET_URL` est posée, avec
`PUBLIC_BUCKET_URL` quand elle l'est (`ScribeServer`) : après Postgres, les modèles, le
courriel et les SMS, avant `auth`, `init` et les files, et avant que les migrations ne
tournent, qui créent alors l'index. Il ajoute alors `BucketCapability.reconciliation` aux
tâches, qui s'ouvrent après `init`. Sans `BUCKET_URL`, rien ne s'ouvre, et un appel de
déclaration qui atteint le magasin lève une `BindingError` qui nomme
`BucketCapability.open`. Chaque isolate ouvre ses propres connexions
(`backend/http/server.md`, « Plusieurs isolates en production »).

`BucketCapability.open` lit une fois chaque seau (la clé `__probe__`), ce qui vérifie
qu'ils répondent avant d'accepter quoi que ce soit ; un seau muet ferme le magasin et
lève une `StateError`. Il inscrit ensuite les tables de l'index et écrit `opened` au
journal `bucket`, avec l'origine des adresses publiques. `openWith` fait la même chose
sur un magasin passé directement. Comme pour les files, aucune sonde de santé : un seau
en panne ne doit pas sortir les instances du service.

À l'arrêt, `closeServices` appelle `BucketCapability.close()` après les tâches
périodiques, les files, le courriel et les SMS, puisque leurs derniers travaux peuvent
encore lire un fichier, la pièce jointe d'un courriel par exemple.
`BucketCapability.reset()`, que `BucketTesting.reset()` appelle, ferme le magasin et oublie
les premiers segments réservés par les déclarations.

## Le VPS : SeaweedFS

Sur un VPS, les fichiers vont dans SeaweedFS (Apache 2.0), qui sert l'API S3 en un
conteneur. Le même pilote sert donc au VPS et à AWS, et plusieurs instances du serveur
partagent les mêmes fichiers. Les identités et leurs droits vivent dans un fichier JSON
monté dans le conteneur ; l'identité `anonymous` reçoit la lecture du seau public, et
rien d'autre.

Le disque local est écarté : il ne tient qu'avec un seul serveur, et il aurait demandé un
pilote de plus. MinIO est écarté parce que son dépôt GitHub est archivé depuis avril
2026, sans version depuis octobre 2025 (relevé du 2026-10-01). Garage est écarté pour sa
licence AGPL et l'absence de politique de seau, RustFS parce qu'il est encore en
préversion (1.0.1-preview.14, relevé du 2026-10-01).

**Le nombre de volumes se fixe à la main.** SeaweedFS range les objets d'un seau dans des
volumes, et en crée sept d'un coup pour chaque nouveau seau. Par défaut, il déduit
combien il peut en créer de la place libre divisée par la taille d'un volume, 30 Go : sur
un petit disque, le deuxième seau n'en reçoit aucun, et chaque écriture y échoue en
`InternalError` (« No writable volumes » dans le journal du maître), sur le seau privé
seulement. Le SeaweedFS de la CI se lance donc avec
`-volume.max=64 -master.volumeSizeLimitMB=256`, et celui d'un VPS avec des valeurs tirées
de son disque.

## La conformité

`objectStoreConformity`, dans `testing/`, vérifie contre chaque magasin : un objet écrit
se relit octet pour octet, une clé jamais écrite rend `null`, les deux seaux restent
séparés, un objet réécrit remplace l'ancien, un objet supprimé est parti et supprimer un
absent réussit. Avec `overHttp`, un objet public se lit sans jeton avec son type, et un
objet privé se lit à son adresse signée ; avec `enforcesAccess` en plus, un objet privé
ne se lit pas à une adresse publique, et une adresse signée expirée ne sert plus.
L'émulateur de Cloud Storage passe sans `enforcesAccess`, puisqu'il ne contrôle aucun
accès. Un magasin écrit par un projet passe la même suite.

## Ce qui part avec les données

Aucune métadonnée utile ne vit seulement chez le fournisseur : le type, la taille, la
visibilité, l'empreinte et l'aperçu de chaque objet sont dans `__storage_objects__`. Une
copie de seau à seau ne transporte pas toujours les métadonnées propres à un
fournisseur, et la base, elle, part entière. Un changement de cible emporte donc :

- **les deux seaux entiers**, copiés de seau à seau par un outil qui parle les deux
  fournisseurs, comme `rclone`, une première fois pendant que l'ancienne cible sert
  encore, puis la différence une fois les écritures arrêtées ;
- **la table `__storage_objects__`**, dans le dump, avec l'empreinte de chaque objet, qui
  permet de vérifier la copie ;
- **aucune adresse en base** : la base ne garde qu'une clé, jamais une adresse de
  fournisseur ni une adresse signée, et chaque adresse se recalcule sur la nouvelle cible
  depuis `BUCKET_URL` ou `PUBLIC_BUCKET_URL`. Une adresse
  `https://seau.s3.eu-west-3.amazonaws.com/...` écrite par un projet dans une de ses
  tables casserait chaque lien au jour de la bascule.

## Ce qui n'est pas là

- **Les parties orphelines d'un envoi S3 abandonné** dont l'abandon a échoué : la
  réconciliation ne les liste pas ; une règle de cycle de vie
  `AbortIncompleteMultipartUpload` les retire (« Envoyer un gros fichier »).
- **Le redimensionnement des images.** Un service de transformation à la volée comme
  imgproxy est un conteneur de plus, et aucun service équivalent n'existe à l'identique
  sur les trois cibles. Les options sont un redimensionnement à l'envoi en tailles
  déclarées, ou un service devant le seau, à trancher quand un projet en aura besoin.
- **L'image d'une vidéo**, qui demande `ffmpeg` dans l'image du serveur.

## Les tests

Les tests suivent `lib/src/capabilities/storage/bucket/` sous
`test/src/capabilities/storage/bucket/`, avec dans `support/` les
adresses de test, des images construites octet par octet et `partUploadTests`, la suite que
passe chaque magasin qui écrit en parties.

`file_metadata_test.dart` vérifie à l'octet près ce qui reste d'un fichier : plus de
latitude, l'orientation gardée, l'image intacte, et refuse sans les parcourir les HEIC qui
annoncent plus d'items ou de fragments qu'ils n'en portent. Son gros JPEG dépasse
`offLoopStripBytes`, pour que le nettoyage sur un autre isolat reste exercé. Les mêmes
fichiers nettoyés se décodent avec ImageIO et `dwebp`, et ImageIO y lit l'orientation et
plus de GPS (vérifié à la main le 2026-10-11). `bucket_client_test.dart` tourne sur
`MemoryObjectStore` et un vrai Postgres, et passe `uploadStream` sur un magasin factice qui
compte les parties ; `bucket_test.dart` passe par S3 ; les tests des pilotes passent la
suite de conformité, puis l'envoi en parties, la lecture bornée et l'écriture avec le hash
de l'appelant, et sur SeaweedFS le refus d'un mauvais secret.

Ils lisent `DATABASE_TEST_URL`, `S3_TEST_URL` et `GCS_TEST_URL` (`.github/workflows/ci.yml`),
et une variable absente fait échouer le test au lieu de le sauter. La CI écrit les
identités de SeaweedFS (`backend`, et `anonymous` qui lit `fiber-test-public`), et les tests
créent eux-mêmes leurs seaux S3 `fiber-test-public` et `fiber-test-private`. L'émulateur de
Cloud Storage ne sert une adresse publique que si l'hôte appelé est celui de son option
`-public-host`, d'où `127.0.0.1` plutôt que `localhost` dans les adresses.

`reconciliation_test.dart` crée ses propres seaux, au nom tiré au hasard
(`recon-<identifiant>`), sur SeaweedFS et sur l'émulateur, et les supprime à la fin : une
réconciliation parcourt un seau entier, et les seaux partagés portent les objets d'autres
tests, qu'aucune ligne de sa base ne connaît. La tâche n'y est exercée que sur l'émulateur :
elle avance l'horloge de deux heures, ce qui fausserait les signatures de SeaweedFS. Ceux
des clients Google et d'AWS sont décrits dans `backend/clients/cloud.md`.
