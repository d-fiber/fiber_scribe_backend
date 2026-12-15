# Les envois en parties, `Upload`

```dart
class VideoUpload extends Upload<VideoNote?> {
  @override
  int get maxFileBytes => Bucket.videos.maxSize.bytes;

  @override
  Future<void> start(UploadStartContext<VideoNote?> context) => todoIn(context);

  @override
  Future<Result<StoredObject>> call(UploadContext<VideoNote?> context) async {
    final file = context.file;
    switch (await Bucket.videos.uploadStream(file.bytes(), [context.account!.id],
        filename: file.name, length: file.size)) { ... }
  }
}
```

Une route `Upload<T>` répond à `POST` par un fichier envoyé en parties de 8 Mio, avec, à
côté, des données de type `T`, décodées comme le corps d'un `Post` : null pour un `T`
nullable quand le client n'en envoie pas, un 400 sur le champ `data` sinon. Un fichier d'un
gigaoctet envoyé d'une traite se perd entier quand un téléphone change de réseau, et la
personne ne voit rien avancer. Envoyé en parties, une requête perdue coûte une partie : le
client demande où en est le serveur et reprend, sur n'importe quelle instance et même après
un redémarrage de l'application, et chaque partie reçue fait avancer sa barre.

Le code vit dans `lib/src/http/endpoints/upload/upload.dart` (`Upload`, `UploadStartContext`,
`UploadContext`, `ReceivedFile`, une partie de `runtime.dart` comme les autres bases), et
l'état entre deux requêtes dans `lib/src/capabilities/storage/bucket/uploads/pending_uploads.dart`
(`PendingUploads`), du côté du stockage, qui ne sait rien du HTTP. Les règles d'une partie
et le SQL de la table sont écrits par le kit (`.claude/scribe/core/kit.md`, « Les envois en
parties » et « Les tables de scribe »), les appels au magasin par `engine-services`
(`.claude/scribe/core/services.md`, « Les magasins d'objets »), les mêmes pour chaque
instance : un client peut commencer un envoi sur une instance et le finir sur une autre.

## Le protocole

Toutes les requêtes vont au chemin de la route, en `POST`, et le SDK généré les écrit
(`scribe_cli/sdk.md`) :

| Requête | En-têtes | Corps | Réponse |
| --- | --- | --- | --- |
| le départ | aucun de l'envoi | `{"name", "size", "data"?}` en JSON, 1 Mio au plus | 201 `{"upload", "offset": 0, "chunkSize", "expiresAt"}` |
| une partie | `Upload-Id`, `Upload-Offset` | les octets de la partie | 200 `{"offset"}`, les octets tenus |
| la dernière partie | `Upload-Id`, `Upload-Offset` | les derniers octets | la réponse de `call` |
| l'état | `Upload-Id` seul | aucun | 200 `{"offset", "size", "chunkSize", "expiresAt"}` |
| l'abandon | `Upload-Id`, `Upload-Cancel` | aucun | 204 |

Tout passe par `POST`, plutôt que `PATCH` pour une partie, `HEAD` pour l'état et `DELETE`
pour l'abandon comme le fait tus : un fichier de route ne tient qu'une classe par méthode,
et une route `Upload` qui prendrait quatre méthodes empêcherait le `Get` et le `Delete`
d'une pièce jointe de vivre dans le même fichier. Une route `Upload` prend donc la place du
`Post` de son fichier, et `Endpoints` refuse les deux ensemble.

Chaque partie commence sur un multiple de `chunkSize` et en porte autant, sauf la dernière.
Une partie que le serveur tient déjà, renvoyée après une réponse perdue, est reçue sans être
écrite deux fois ; une partie après un trou est un 409, après lequel le client demande
l'état ; une partie mal placée ou de la mauvaise longueur un 400 sur `offset` ou `length`.
Le jeton appartient au chemin et au compte qui ont commencé l'envoi : un autre chemin, un
autre compte, un jeton inconnu ou expiré reçoivent le même 404, pour qu'un essai n'apprenne
rien.

La réponse du départ porte le jeton, qui prouve chaque partie suivante, et donc
`Cache-Control: no-store` : aucun cache ne la garde, et une `Idempotency-Key` ne la garde ni
ne la rejoue (`../global.md`, « La clé d'idempotence d'une écriture »). Un
départ renvoyé sous la même clé après une réponse perdue ouvre un second envoi, que le
ménage retire à son expiration, plutôt que de laisser le jeton du premier un jour en clair
dans Valkey (test `answers the token of a new upload with Cache-Control: no-store`).

## Ce qui se passe entre deux requêtes

- **Le départ** : `PendingUploads.checkStart` fait d'abord vérifier par le kit le nom (1 à 255
  caractères, ni contrôle, ni barre oblique, ni `.` seul) et la taille (au moins un octet, au
  plus `maxFileBytes`, un 413 au-delà), pour que la route ne voie jamais une valeur refusée ;
  `start`, la méthode que la route redéfinit pour refuser avant qu'un octet ne parte (une
  tâche qui n'existe pas, une extension refusée), tourne ensuite, puis `PendingUploads.start`
  tire un jeton de
  32 octets, ouvre un envoi reprenable du magasin sous `.uploads/<SHA-256 du jeton>` du seau
  privé et écrit la ligne de `__storage_uploads__`, dont la clé est ce même SHA-256 : une
  copie de la base ne permet de reprendre aucun envoi.
- **Une partie** part au magasin sous son numéro, puis la ligne la compte, seulement si
  aucune autre requête ne l'a comptée entre-temps (`received` comparé dans le `WHERE`), et
  l'expiration recule d'un jour. Le serveur ne tient jamais plus d'une partie par requête :
  `maxBodyBytes` vaut la taille d'une partie et ne se redéfinit pas, `bodyTimeout` deux
  minutes (8 Mio à 560 kbit/s) et `deadline` cinq minutes, qu'une route qui prend des
  fichiers de plusieurs gigaoctets relève, puisque la dernière partie lit le fichier entier.
- **La dernière partie** ferme l'objet dans le magasin, puis `call` reçoit `context.file`
  (`ReceivedFile` : son nom, sa taille, et `bytes()`, qui relit l'objet par plages de 8 Mio,
  la plage suivante demandée pendant que la précédente est lue, deux parties en mémoire au
  plus). Une réponse sous 500, un refus compris, retire l'objet et la ligne ; une 500 les
  garde, si bien que le client qui renvoie la dernière partie relance `call` sans renvoyer
  le fichier. Avec Valkey, la clé d'idempotence que le SDK envoie avec la dernière partie
  rend la réponse gardée à un renvoi après un succès.
- **Le ménage** : chaque départ, sur n'importe quelle instance, prend au plus dix envois
  expirés, chacun réclamé par la suppression de sa ligne pour que deux instances ne
  l'abandonnent pas ensemble, et abandonne leurs parties dans le magasin. Un abandon qui
  échoue s'écrit au journal (`bucket:uploads`), et le magasin jette seul les parties d'une
  session au bout d'une semaine (Cloud Storage) ou par la règle de cycle de vie
  `AbortIncompleteMultipartUpload` (S3). La réconciliation du seau laisse `.uploads/` de
  côté : ces objets n'ont pas de ligne d'index par construction.

## Ce qui a été écarté

- **Traiter chaque partie à son arrivée**, en vérifiant le type et en nettoyant les
  métadonnées au fil de l'eau comme `uploadStream` : l'état du nettoyage vivrait dans la
  mémoire d'une instance, et la partie suivante, arrivée sur une autre, ne pourrait pas
  continuer. Les parties attendent donc dans le seau privé, et la route relit le fichier
  entier une fois, ce qui coûte un second passage entre le serveur et le seau, dans le même
  centre de données, mais garde toutes les vérifications du seau.
- **L'envoi direct du client vers le seau**, par une adresse signée : écarté pour la même
  raison que dans `backend/capabilities/storage/bucket.md` (« Envoyer un gros fichier ») ;
  rien n'entre dans un seau public sans avoir été lu.
- **Un état dans Valkey** : Valkey est facultatif, et un envoi expiré perdrait l'identifiant
  de son envoi dans le magasin, dont les parties ne seraient plus abandonnées. **Un jeton
  scellé** qui porterait l'état demanderait une clé de plus, et ne se révoquerait pas.
- **Une table versionnée par migration** : la table ne tient rien qu'un projet garde, et les
  tables de scribe sont créées par le kit à chaque démarrage.
- **Une progression envoyée par le serveur pendant l'envoi** : un navigateur ne lit pas la
  réponse avant d'avoir fini d'envoyer le corps ; la progression vient du client, qui compte
  ses octets, et des accusés de chaque partie.

## Les tests

`test/src/http/endpoints/upload/upload_test.dart` passe par un vrai serveur, contre la base
de test et `MemoryObjectStore`, et couvre chaque ligne du protocole, chaque refus du départ,
une 500 de `call` qui garde le fichier, l'abandon, le ménage d'un envoi expiré et `Endpoints`
qui refuse un `maxFileBytes` au-delà de 80 Gio. La suite de conformité des
magasins (`objectStoreConformity`) ferme un envoi reprenable, une partie et la dernière
envoyées deux fois, le relit par plages et l'abandonne deux fois, contre SeaweedFS,
l'émulateur de Cloud Storage et `MemoryObjectStore`. `package:fiber_scribe_backend/testing.dart` donne
`TestRequestContext.uploadStart` et `upload`, qui appellent `start` et `call` sans parties
ni magasin.
