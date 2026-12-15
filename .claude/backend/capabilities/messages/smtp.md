# Le courriel, la capacité `smtp`

`lib/src/capabilities/messages/smtp/` porte l'envoi de courriels : des
gabarits que le projet déclare, une file qui porte chaque courriel rendu, et un serveur
SMTP qui le remet. Un courriel ne ralentit jamais la requête qui l'envoie et survit à un
fournisseur en panne : il attend dans la file `mail`, n'importe quelle instance le livre,
avec nouvelles tentatives, une marque contre les doublons, la liste blanche d'un serveur
de recette (`MAIL_ALLOW`), la liste de suppression dans Postgres et les rappels de chaque
livraison. C'est aussi par elle que partent les codes et les liens de `auth` (`backend/capabilities/security/auth/message/mail.md`).

Un projet déclare ses gabarits par des éléments `<email>` de son dossier `*.alchemy`, avec
leurs traductions et leurs pièces jointes (`<translations>` d'un courriel, `<attachments>` d'un courriel),
et en reçoit des membres `SmtpClient`. Il n'ouvre rien lui-même : le serveur généré ouvre le
courriel dès que `MAIL_URL` est posée.

## Le rangement

```
capabilities/messages/smtp/
  smtp_capability.dart   SmtpCapability : queue, open, openWith, close, fake, reset,
                         unsuppress, onSent, onRefused, onFailed ; sends et deliver, internes
  smtp_client.dart       SmtpClient<T>, SmtpClientBuilder<T>
  address/               MailAddress, AllowedDomains
  message/               Email, MailAttachment et ses cas, MailTag ; MailLanguage est générée
  delivery/              Delivery, ses gardiens, ses observateurs, ses issues, MailEvent
  suppression/           SuppressionList, le port, et PostgresSuppressionList
  transport/             Mailer, le port ; MailException, scellée ; MailUrl ; mimeEmail
  drivers/               SmtpMailer, sur le mailer d'engine-services
  testing/               MailOutbox, SentMail, MemoryMailer, MemorySuppressionList
```

`package:fiber_scribe_backend/capabilities.dart` en publie ce qu'un projet nomme, et
`package:fiber_scribe_backend/testing.dart` le contenu de `testing/`. La livraison, ses gardiens, ses
observateurs et la session SMTP restent internes. Le dossier s'appuie sur la file, le magasin
du cache (où `SentMarker` pose sa marque), le stockage, Postgres, le journal et son masque
`[redacted]`, `Callbacks` et `DeclarationSeal`, et le SHA-256 du kit (`sha256Hex`) pour l'empreinte de la
liste de suppression. Hors de lui, seuls `auth` et le serveur (`scribe_server.dart`,
`shutdown.dart`) l'importent.

## Ce qu'un projet écrit : des gabarits

```json
{
  "welcome": {
    "model": "Account",
    "subject": "Welcome {{name}}",
    "text": "Your account is ready.",
    "html": "<p>Your account is ready.</p>",
    "tag": "AppTag.onboarding"
  }
}
```

puis, n'importe où dans le projet :

```dart
await Smtp.welcome.send(account, to: MailAddress(account.email));
```

Un gabarit porte le `model` de ses données, une classe publique du projet ou de scribe, puis
son sujet, son texte et son HTML, des gabarits qui écrivent les champs du modèle entre doubles
accolades, vérifiés contre le modèle par le générateur, chaque champ du HTML passant par
`htmlEscape` (`scribe/scribe_cli/manifest.md`, « Les courriels et les SMS »). Le générateur de
`scribe_cli` en écrit le membre `Smtp.welcome` dans `lib/gen/capabilities/smtp.dart`, typé
`SmtpClient<Account>`. Le nom du gabarit est celui du membre en kebab case (`todoAdded`
donne `todo-added`), de 3 à 63 minuscules, chiffres et tirets, commençant par une lettre ;
les tags, les tests et l'aperçu s'y réfèrent.

Le builder prend chaque réglage une seule fois, sauf `attach`, qui ajoute un fichier à
chaque appel : un second sujet lève une `DuplicateDeclarationError`, un réglage donné après le
premier envoi une `StateError`, puisque le premier `send` scelle le gabarit. `subject` et
`text` sont des colonnes `NOT NULL`, et `send`, `preview` et `render` lèvent une `StateError`
qui nomme celui qui manque sur un builder écrit à la main, comme ceux de `auth`. Le texte
reste obligatoire même avec un HTML : les clients qui ne montrent pas le HTML, et les filtres
qui notent un message, le lisent.

`send(données, to:, cc:, bcc:, replyTo:, language:)` est la seule façon d'envoyer un
courriel, et le compilateur refuse des données d'un autre type que celui du gabarit. Les mots
et l'apparence appartiennent au produit, donc les gabarits vivent dans le projet, jamais
dans scribe ni dans un paquet, à l'exception des trois gabarits par défaut de `auth`, que
chaque rôle remplace.

## Comment le courriel s'ouvre et se ferme

| Variable | Rôle |
| --- | --- |
| `MAIL_URL` | le serveur SMTP ; sans elle, rien ne s'ouvre et aucune autre variable n'est lue |
| `MAIL_FROM` | l'expéditeur par défaut, `Nom <adresse>`, exigé avec `MAIL_URL` |
| `MAIL_ALLOW` | sur un serveur de recette seulement, les domaines qui reçoivent |
| `QUEUE_URL` | le broker des files, exigé dès que `MAIL_URL` est posée |
| `DATABASE_ENCRYPTION_KEYS` | les clés dont dérive le sceau des courriels en file, exigées dès que `MAIL_URL` est posée |

`ScribeServer` ouvre le courriel après Valkey, le cache et Postgres et après l'inscription
des modèles et des migrations, avant le stockage, `auth` et `init`, par
`SmtpCapability.open(url, from:, allow:)`. `open` inscrit le propriétaire `mail`
(`registerTables`), lit `MailUrl.parse(url)`, construit un `SmtpMailer`, lit le sceau des
courriels en file (`JobSeal.fromEnvironment`) et assemble la livraison.
`MAIL_FROM` qui n'est pas une adresse lève une `ConfigurationError` qui la nomme, comme
`MAIL_ALLOW` mal écrite ou `DATABASE_ENCRYPTION_KEYS` absente ou mal écrite, et une
`MAIL_URL` inutilisable une `ConfigurationError` qui nomme `MAIL_URL` sans jamais citer
l'adresse, qui porte un mot de passe. Le serveur donne ensuite `SmtpCapability.queue` à
`QueueCapability.open` avec les files du projet, ce qui rend `QUEUE_URL` obligatoire : un
serveur avec `MAIL_URL` et sans `QUEUE_URL` s'arrête avant d'écouter en la nommant.

`init` tourne avec le courriel ouvert et les files pas encore : il peut envoyer, et
donner ses rappels avant que le premier courriel ne parte. À l'arrêt, `closeServices`
appelle `SmtpCapability.close()` après les files, dont les derniers travaux peuvent
encore envoyer, et avant le stockage et Postgres ; `close` ferme les sessions SMTP
gardées. Sur un serveur de plusieurs isolates, chaque isolate ouvre le sien et garde ses
propres sessions.

`SmtpCapability.openWith(mailer, from:, allow:, suppressions:, seal:)` assemble la même
livraison sur un `Mailer` donné, sans inscrire de table ; c'est l'ouverture des
tests, et `open` l'appelle avec le sceau qu'il a lu. Sans `seal`, elle scelle sous une
clé que ce seul processus tient (`JobSeal.ephemeral`). Elle inscrit `MailEvent` auprès de
`Models`. La première lecture de `SmtpCapability.queue`, un champ statique final
initialisé une seule fois, inscrit `Email`, pour que la file relise ses messages ;
`Email.toJson` scelle le courriel et `Email.fromJson` l'ouvre, par
`SmtpCapability.seal`.

`SmtpCapability.sends` dit si un courriel envoyé à cet instant va quelque part (le courriel
est ouvert, ou un test a appelé `fake()`) : `auth` le lit avant d'écrire un code ou un
lien que seul un courriel peut porter.

## Le chemin d'un courriel

`SmtpClient.send` rend le gabarit (`render`, qui le scelle), résout ses pièces jointes
(`MailAttachment.resolveAll`) et pousse l'`Email` dans la file `mail`, où son `toJson`
l'écrit scellé : le broker, la file morte et `__queue_outbox__` n'en voient que le chiffré,
destinataires, mots et pièces jointes compris (`backend/capabilities/shared.md`, « Les
travaux scellés du courriel et des SMS »). Le traitement de la file l'ouvre et appelle
`SmtpCapability.deliver`, qui le confie à la `Delivery` qu'`openWith` a assemblée ; un
courriel qui ne s'ouvre pas est enterré aussitôt dans la file morte, sans envoi. Un courriel y passe cinq étapes, dans cet ordre :

1. **les gardiens**, des `DeliveryGuard`, qui rendent le courriel avec les destinataires
   qu'ils laissent passer, ou `null` pour le retenir : `SentMarker` (déjà envoyé),
   `AllowListGuard` (`MAIL_ALLOW`, posé seulement quand elle l'est), `SuppressionGuard`
   (la liste de suppression), chacun sur ce que le précédent a laissé passer ;
2. **l'expéditeur par défaut**, quand le courriel n'en nomme pas ;
3. **les fichiers** : les octets de chaque fichier rangé sont lus dans le stockage ;
4. **le `Mailer`**, qui prend le courriel ou lève `MailRefused` ou `MailUnavailable` ;
5. **les observateurs**, des `DeliveryObserver`, qui entendent l'issue, une
   `DeliveryOutcome` scellée (`DeliverySent`, `DeliveryRefused`, `DeliveryFailed`) :
   `SentMarker` pose la marque, `DeliveryLog` journalise un refus, `SuppressionGuard`
   retient le destinataire refusé, `DeliveryCallbacks` appelle les rappels du projet,
   dans cet ordre. Un `DeliveryFailed` est ensuite relevé pour que la file réessaie.

Un courriel retenu par un gardien, ou dont un fichier a disparu, s'arrête sans issue :
aucun observateur ne l'entend, donc aucun rappel.

Les gardiens et les observateurs sont des types de fonction plutôt que des interfaces :
chacun n'a qu'une méthode, et l'analyseur (`one_member_abstracts`) demande alors une
fonction. `SentMarker` et `SuppressionGuard` sont les deux à la fois, puisque la marque et
la liste se lisent avant l'envoi et s'écrivent après : leurs méthodes `admit` et `heard`
sont passées en tear-off. Un nouveau contrôle avant l'envoi est un gardien de plus, un
nouveau lecteur des issues (des mesures, par exemple) un observateur de plus, et ni
`Delivery` ni `SmtpCapability` ne changent. `DeliveryOutcome` est scellée :
`DeliveryLog` et `DeliveryCallbacks` font un `switch` dessus, que le compilateur oblige à
compléter si une issue s'ajoute. Chaque cas commence par `Delivery`, pour ne pas croiser
le `Failed` d'une tâche périodique dans un fichier qui importe les deux.

Ailleurs, pas de hiérarchie pour une seule implémentation : une pièce jointe se résout et
se lit elle-même, et la session SMTP vit dans ses propres fichiers, séparée du mailer qui
les garde.

## Envoyer

- **`send` ne parle jamais au serveur SMTP** : il pousse le courriel dans la file `mail`.
  Elle traite quatre courriels à la fois par instance, attend dix secondes avant la
  première nouvelle tentative puis le double à chaque fois, jusqu'à dix minutes, et
  arrête un essai au bout de deux minutes. Un fournisseur lent ne ralentit pas une
  inscription, et un échec se rejoue selon la politique de la file (`backend/capabilities/primitives/queue.md`).
- **Seul un refus du courriel lui-même est définitif** : un destinataire que le serveur
  dit inexistant, ou un message qu'il refuse. Il est journalisé en `ERROR` (`email refused for
  good, not tried again`), avec le nombre de destinataires et la réponse du serveur, et
  ne se rejoue pas. Les serveurs citent volontiers l'adresse refusée dans leur réponse
  (`550 5.1.1 <ada@example.com> unknown`), donc toute adresse y est masquée en
  `[redacted]`, par le mailer d'`engine-services`, avant d'entrer dans l'exception : aucune adresse
  n'atteint le journal. Tout le reste se rejoue, jusqu'à la file morte : un serveur
  injoignable, un quota atteint, mais aussi un refus qui tient au serveur ou à ses
  réglages, un mot de passe changé, un expéditeur non autorisé, un compte suspendu. Le
  courriel n'y est pour rien, et le jeter ferait perdre tout le courrier jusqu'à ce que
  le réglage soit corrigé ; dans la file morte, il attend d'être rejoué.
- **Un rejeu de la file ne renvoie pas un courriel déjà parti.** Chaque courriel reçoit un
  identifiant, un UUID version 7, quand il est rendu, et le garde à travers la file et ses
  rejeux. Une fois le courriel accepté par le serveur, une marque `mail:sent:<id>` est
  posée dans le magasin du cache (`CacheStore.current`, Valkey en service, `backend/capabilities/storage/cache.md`)
  pour un jour (`SentMarker.lifetime`) ; un rejeu qui la trouve s'arrête, journalisé. La
  file livre au moins une fois et SMTP n'accepte pas de clé d'idempotence, d'où cette
  marque. Il reste une fenêtre : une instance qui meurt entre l'acceptation et la marque
  laisse le rejeu renvoyer. Une marque illisible compte comme « pas envoyé », et une
  marque qui ne s'écrit pas est journalisée sans lever, car lever ferait rejouer : dans
  les deux cas un doublon vaut mieux qu'un courriel perdu. Un refus définitif n'est pas
  marqué, puisqu'il ne se rejoue pas.
- **Le `Message-ID` est l'identifiant du courriel** au domaine de l'expéditeur, le même à
  chaque essai : un doublon qui passe malgré tout se reconnaît chez le destinataire, et
  certains clients le fusionnent.
- **Chaque courriel porte `Auto-Submitted: auto-generated`** (RFC 3834) : il est envoyé
  par le serveur et non par une personne, et un répondeur d'absence n'y répond pas.
  `X-Auto-Response-Suppress`, propre à Microsoft, et `Precedence: bulk`, hors norme et
  que la RFC 3834 déconseille, ne sont pas posés.

Un `Email` refuse à la construction ce qui sortirait de son en-tête : un identifiant qui
n'est pas un UUID version 7 en minuscules (`Identifier.isValid`), puisqu'il entre dans le
`Message-ID` et qu'un retour à la ligne y ajouterait un en-tête, aucun destinataire
ou plus de cinquante (`Email.maxRecipients`), copies et copies cachées comprises, une
adresse de désabonnement qui n'est ni `https` ni `mailto` ou qui casserait son en-tête,
un sujet vide, sur deux lignes ou de plus de
200 caractères, un texte vide, un tag qui n'est pas de 1 à 256 lettres, chiffres,
soulignés ou tirets, vérifié de nouveau ici parce qu'un courriel relu de la file n'est
pas passé par son gabarit. Une `MailAddress` refuse une adresse qui n'est pas simple ou
dépasse 254 caractères : une partie locale des caractères que la RFC 5322 admet sans
guillemets, l'apostrophe de `o'brien@example.com` comprise, à un domaine de lettres, de
chiffres et de tirets, en ASCII seulement, puisqu'une adresse dans une autre écriture
demande l'extension SMTPUTF8, que scribe ne demande pas au serveur ; un domaine
internationalisé s'écrit donc sous sa forme ASCII (`xn--...`). Elle refuse aussi un nom
vide, de plus de 200 caractères, ou qui porte un saut
de ligne, `<`, `>`, `"` ou un caractère de contrôle : une valeur qui atteindrait un
en-tête sans contrôle pourrait y ajouter un en-tête ou un destinataire.
`MailAddress.parse` lit `Nom <adresse>` ou une adresse nue et lève sinon,
`MailAddress.tryParse` rend `null`. Le kit porte ces règles et celles d'`AllowedDomains`
(`engine_kit::capabilities::messages::address`, ops `0x0C02` à `0x0C05`) : la classe de
Dart n'en garde que la forme.

## Les copies, les copies cachées et le désabonnement

```dart
await Smtp.invoice.send(
  order,
  to: MailAddress(order.email),
  cc: [MailAddress(order.billingEmail)],
  bcc: [MailAddress('accounting@example.com')],
);
```

```json
{ "digest": { "model": "Account", "subject": "This week", "text": "...", "unsubscribe": "unsubscribeLink" } }
```

```dart
Uri unsubscribeLink(Account account) => Uri.parse(
  'https://app.example.com/unsubscribe?token=${account.unsubscribeToken}',
);
```

- **`cc` et `bcc`** sont des paramètres de `send`, comme `to`, parce que les destinataires
  changent à chaque envoi alors que les réglages en cascade appartiennent au gabarit. Un
  `Email` porte trois listes, `to`, `cc` et `bcc`, cinquante adresses au plus ensemble ;
  `to` ne peut être vide que si une copie reste, et le message dit alors
  `To: undisclosed-recipients:;`, la forme que montre la RFC 5322.
- **Une copie cachée n'apparaît dans aucun en-tête** : le message écrit `To` et `Cc`,
  jamais `Bcc`, et seule l'enveloppe (`RCPT TO`, sur `Email.recipients`) la nomme. Écrire
  un en-tête `Bcc` que le serveur devrait retirer est écarté : la RFC 5322 laisse ce
  retrait au choix de chaque implémentation, et un relais qui le garde montrerait
  l'adresse à tous les destinataires. Mailpit ajoute de lui-même un `Bcc` en tête du
  message qu'il garde, à partir de l'enveloppe ; le message envoyé, à partir de `From`,
  n'en porte pas.
- **Les gardiens voient tous les destinataires** : `MAIL_ALLOW` et la liste de
  suppression trient `to`, `cc` et `bcc` (`Email.recipients`, puis `Email.onlyFor`, qui
  garde chaque adresse dans sa liste), si bien qu'un serveur de recette ne met jamais un
  inconnu en copie cachée. Le journal et les rappels comptent les trois listes.
- **`unsubscribe`** nomme une fonction publique de premier niveau de `lib/`, qui reçoit
  les données et rend une `Uri`, et que le générateur passe à `..unsubscribe` ; elle donne
  à chaque courriel du gabarit l'en-tête
  `List-Unsubscribe: <adresse>`. Une adresse `https` ajoute
  `List-Unsubscribe-Post: List-Unsubscribe=One-Click` (RFC 8058) : Gmail et Yahoo
  demandent les deux à qui envoie en nombre, et désabonnent d'un clic par un `POST` sur
  l'adresse, que le projet sert sans demander de confirmation. Une adresse `mailto` n'a
  que le premier en-tête, et toute autre forme (`http`, `javascript:`, un hôte vide, plus
  de 900 caractères, un caractère non imprimable, une espace, `<` ou `>`) lève une
  `ArgumentError` au rendu. L'adresse porte ce qui désigne le destinataire, signé par le
  projet, pour que personne d'autre ne puisse le désabonner ; scribe ne tient pas de liste
  de désabonnement, qui appartient au métier du projet. La RFC 8058 demande aussi que les
  deux en-têtes soient couverts par la signature DKIM, que pose le relais SMTP. Un
  gabarit de codes ou de reçus n'en donne pas.

## Les pièces jointes

```json
{
  "receipt": {
    "model": "Order",
    "subject": "Your receipt",
    "text": "Your receipt and invoice are attached.",
    "attach": ["receiptFile", "invoiceFile"]
  }
}
```

```dart
MailAttachment receiptFile(Order order) => MailAttachment(
  receiptPdf(order),
  filename: 'receipt-${order.number}.pdf',
  contentType: 'application/pdf',
);

MailAttachment invoiceFile(Order order) => MailAttachment.stored(
  Bucket.invoices,
  [order.accountId, order.id],
  filename: 'invoice-${order.number}.pdf',
);
```

Chaque fonction que nomme `attach` est une fonction publique de premier niveau de `lib/`
qui reçoit les données du gabarit et rend une `MailAttachment`, et le générateur en écrit
un `..attach` chacune, dans l'ordre de la liste.

`MailAttachment` est une classe scellée à deux formes, et aucune ne remplace l'autre : un
reçu fabriqué à l'envoi n'a rien à faire dans le stockage, et une facture de plusieurs
mégaoctets ne tient pas dans un message de file.

- **`MailAttachment(octets, filename:, contentType:)`**, un `BytesAttachment`, porte ses
  octets, qui passent en base64 dans le message de la file. Ces octets pèsent au plus
  120 Kio ensemble (`MailAttachment.maxBytesInQueue`) : encodés deux fois, en base64 dans
  le courriel puis en base64url une fois le courriel scellé, ils montent à environ
  213 Kio, et laissent une trentaine de Kio aux mots sous les 256 Kio d'un message SQS. Le type de média s'écrit `type/sous-type`,
  sans paramètre, et une `ArgumentError` refuse toute autre forme, qui casserait son
  en-tête.
- **`MailAttachment.stored(stockage, arguments, filename:)`** nomme un fichier d'un
  `BucketClient` (`backend/capabilities/storage/bucket.md`). `send` le cherche dans l'index (`BucketClient.find`),
  lève une `StateError` quand rien n'y est rangé, et ne met dans la file que sa
  référence : la clé (`ObjectKey`), la visibilité, le nom, le type et la taille que
  l'index connaît. Les octets sont lus au départ, par l'instance qui envoie, dans
  `BucketCapability.store`.
- **Toutes les pièces jointes d'un courriel pèsent au plus 10 Mio**
  (`MailAttachment.maxTotalBytes`), fichiers rangés compris, comptés avant l'encodage
  base64 qui ajoute un tiers : Gmail prend 25 Mo et SES 40 Mo, encodage compris. `send`
  vérifie d'abord la limite de la file, puis celle-ci, et lève une `ArgumentError` qui
  nomme la limite dépassée.
- **Un fichier rangé disparu au départ** n'est pas ramené par un rejeu : le courriel est
  journalisé en `ERROR` (`attachment gone from its bucket, email not sent`) et n'est pas
  envoyé. Un stockage qui ne répond pas lève, et la file réessaie.
- **Le nom du fichier** fait de 1 à 255 caractères, sans caractère de contrôle, sans `/`
  ni `\`, qu'un client lirait comme un chemin ; une `ArgumentError` le refuse sinon.
- **Dans le message**, le courriel devient `multipart/mixed` : le corps (texte, ou texte
  et HTML), puis chaque fichier en base64, en lignes de 76 caractères. Un nom ASCII sans
  guillemet ni barre oblique inverse s'écrit `filename="..."`, un autre en RFC 2231,
  `filename*=UTF-8''...`, que tous les clients actuels lisent ; c'est vérifié contre
  Mailpit, nom accentué compris.

Les deux formes que la file transporte, les octets et la référence trouvée dans l'index,
héritent d'une classe privée, `_QueuedAttachment`, qui donne le poids de chaque fichier
dans la file et en tout : `resolveAll` résout chaque pièce par une méthode redéfinie et
additionne ces poids sans tester de type. Seul le fichier nommé, encore à chercher,
refuse `toJson` et `load` (`StateError`), puisqu'un `Email` construit à la main peut en
porter un. Le port `Mailer.send(Email)` ne prend que le courriel : la livraison a lu
chaque pièce jointe, et le mailer n'y trouve que des `BytesAttachment`.

## Les langues

```json
{
  "welcome": {
    "model": "Account",
    "subject": "Welcome",
    "text": "Your account is ready.",
    "translations": {
      "fr": {
        "subject": "Bienvenue",
        "text": "Votre compte est prêt.",
        "html": "<p>Votre compte est prêt.</p>"
      }
    }
  }
}
```

```dart
await Smtp.welcome.send(account, to: to, language: MailLanguage.french);
await Smtp.welcome.send(account, to: to, language: MailLanguage.portuguese.inRegion('BR'));
```

- **Une langue est une constante de `MailLanguage`**, une par langue de l'ISO 639-1 (183),
  nommée d'après son premier nom anglais (`french`, `spanish`, `norwegianBokmal`) : une
  faute de frappe ne compile pas, et l'éditeur propose la liste. Dans
  `<translations>` d'un courriel, la langue s'écrit par son code de deux lettres (`fr`), que la
  règle de `DeclaredEmail` garde et que le générateur lit parmi ces constantes, si bien qu'un
  gabarit du dossier `*.alchemy` ne traduit pas une région. `inRegion('BR')` donne une variante
  régionale à l'envoi, `pt-BR`, sa région de deux majuscules vérifiée à l'appel. Le
  constructeur est privé : aucune étiquette inventée ne devient une langue, sauf en
  relisant un courriel de la file (`MailLanguage.fromTag`, qui n'accepte qu'une étiquette
  bien formée).
- **Les constantes sont générées** par `tools/generate_languages.dart` depuis
  `tools/iso_639_1.csv`, la liste du dépôt `datasets/language-codes` gardée dans le dépôt
  pour que la génération ne dépende pas du réseau. L'outil se lance depuis
  `scribe`, par `dart run tools/generate_languages.dart && dart format lib`, et
  écrit `lib/src/capabilities/messages/smtp/message/mail_language.g.dart` ;
  `test/src/capabilities/messages/smtp/message/mail_language_test.dart` échoue tant que le fichier
  et la liste divergent. Deux noms sont choisis à la main pour se lire mieux : `greek`
  pour « Modern Greek (1453-) » et `southernSotho` pour « Sotho, Southern ».
- **Une langue sans traduction retombe sur les mots par défaut**, et le courriel ne porte
  alors pas de langue. Une traduction ne reprend pas le HTML par défaut : elle donne le
  sien, ou n'en a pas.
- **Le courriel dit sa langue** dans `Content-Language` ; les clients et les lecteurs
  d'écran s'en servent.
- **Le choix se fait au rendu**, dans `send`, avant la file : la file porte le courriel
  déjà écrit, et sa langue avec lui.

Il n'y a pas de traducteur global : chaque traduction est un gabarit des champs du même
modèle, que le générateur vérifie comme les mots par défaut, et qui devient une fonction
typée par les données du gabarit.

## Les tags

Un gabarit prend un tag par sa colonne `tag`, `AppTag.security`, que le générateur écrit
`..tag(AppTag.security)`. Les tags sont les valeurs
d'un enum du projet, déclaré `enum AppTag implements MailTag { onboarding, security }` et
rien de plus : `MailTag` est une interface qui implémente `Enum`, si bien que seul un enum
peut l'implémenter, et un tag mal écrit ne compile pas. Un enum Dart tient son nom d'une
extension (`EnumName`), pas d'un membre, d'où cette forme plutôt qu'une interface qui
exigerait un `name` que chaque enum devrait réécrire. Le nom de la valeur est le tag ; il
doit être de 1 à 256 lettres, chiffres, soulignés ou tirets, ce que tout nom de valeur est
sauf s'il contient un `$`, vérifié quand le gabarit le prend (`checkTag`). Le courriel
porte le nom de son gabarit et celui de son tag à travers la file ; le tag ne voyage que
par son nom, puisque scribe ne connaît pas l'enum du projet.

Le tag part dans l'en-tête `X-SES-MESSAGE-TAGS: tag=<tag>`, que SES lit sur son point
d'accès SMTP pour compter ses remises, rebonds et plaintes par tag, et qu'un autre
serveur ignore. Les autres relais ont chacun leur propre en-tête (`X-PM-Tag` chez
Postmark, `X-Mailgun-Tag` chez Mailgun), et la capacité n'en pose aucun. Les rappels
reçoivent aussi le tag et le gabarit.

## Les rappels

```dart
// dans init, depuis main.dart
SmtpCapability.onRefused((event) async => alerts.send('${event.template} refused'));
SmtpCapability.onSent((event) async => metrics.count('mail.${event.tag}'));
```

scribe n'a pas de capacité d'événements : trois rappels de `SmtpCapability` disent comment
finit un essai, `onSent` (le serveur a pris le courriel), `onRefused` (refus définitif)
et `onFailed` (le serveur ne peut pas le prendre pour l'instant ; la file réessaie, et un
`onSent` peut suivre pour le même identifiant). Chacun reçoit un `MailEvent` :
l'identifiant du courriel, son gabarit, son tag, le nombre de destinataires et, pour un
refus ou un échec, la réponse du serveur aux adresses masquées, jamais une adresse.

Un rappel tourne dans le processus qui a livré le courriel, sans file, après la marque,
le journal et la liste de suppression (`DeliveryCallbacks.heard` est le dernier
observateur). Plusieurs rappels tournent l'un après l'autre, dans l'ordre où ils ont été
donnés, chacun attendu ; un rappel qui lève est journalisé sous `callback failed` et le
suivant tourne quand même : un rappel ne fait jamais échouer une livraison et ne fait
pas retenter un courriel. Sans rappel, aucun `MailEvent` n'est construit. Les rappels se
donnent depuis `init`, avant comme après l'ouverture ; `openWith` les garde d'une
ouverture à l'autre et `reset` les oublie. Un courriel attrapé par `fake()` n'est jamais
livré et n'en appelle aucun. `MailEvent` est un `JsonModel` inscrit auprès de `Models` :
un rappel dont le travail doit survivre à un redémarrage ou être retenté pousse
l'événement tel quel dans une file du projet. `backend/capabilities/shared.md`, « Les rappels des tâches et du
courriel », dit ce que les rappels des capacités partagent et ce qui a été écarté.

## La liste de suppression

Une adresse qu'un serveur refuse comme inconnue le reste : lui écrire encore dépense le
quota du fournisseur et abîme la réputation de l'expéditeur, que les fournisseurs
mesurent au nombre d'envois vers des adresses mortes. La liste retient ces adresses, et
tout courriel suivant vers l'une d'elles est retenu avant le serveur.

- **Elle se remplit d'une adresse que le serveur dit inexistante** : un 5xx sur `RCPT
  TO` dont le code d'état étendu (RFC 3463) est de la classe `5.1`, `550 5.1.1` pour une
  boîte qui n'existe pas, que le mailer d'`engine-services` rend par l'indice de chaque
  destinataire refusé et que `SmtpMailer` traduit en `MailRefused` portant les destinataires refusés (le champ `recipients`, qui n'atteint
  jamais un journal ni un rappel). Tout autre 5xx sur un destinataire, comme `554 5.7.1
  Relay access denied`, dit que le serveur ou ses réglages sont en faute : retenir
  l'adresse mettrait chaque destinataire sur la liste pour toujours le jour où le relais
  est mal réglé. C'est un `MailUnavailable`, qui se rejoue jusqu'à la file morte, comme
  un 5xx sans code étendu, qui ne distingue pas les deux cas. Mailpit répond `550 5.1.0`
  à un destinataire qu'il n'admet pas. Un refus du message entier, sur `DATA` ou sur le
  point final, ne nomme personne et ne retient personne.
- **Un destinataire refusé ne fait pas perdre le courriel aux autres** : la session nomme
  chaque destinataire, même après un refus, et n'envoie le message que si le serveur les
  a tous pris. Sinon le `MailRefused` nomme les adresses inexistantes, la livraison le dit
  pour elles seules (`DeliveryRefused` sur `Email.onlyFor`, que la liste et `onRefused`
  entendent) et renvoie aussitôt le courriel aux autres, qui finit en `DeliverySent` ou
  en `DeliveryFailed`. Chaque tour retire au moins un destinataire, si bien que les tours
  finissent ; au rejeu de la file, la liste retient déjà les adresses refusées. Les
  destinataires se comptent comme un ensemble : une adresse nommée à la fois dans `to` et
  dans `cc` est un seul destinataire, si bien qu'un refus du message entier reste un
  `DeliveryRefused` du courriel entier au lieu de construire un courriel sans
  destinataire, qui lèverait et ferait rejouer par la file un message déjà refusé.
- **Elle vit dans Postgres**, la table `__mail_suppressions__`, que `SmtpCapability.open`
  inscrit sous le propriétaire `mail` (`registerTables`) et que le serveur crée à chaque
  démarrage sans migration (`backend/clients/postgres.md`, « Les migrations ») : la liste
  part avec les données lors d'un changement de cible, ce que Valkey ne ferait pas. La
  table n'a pas de propriétaire ; elle est lue et écrite hors du filtre par propriétaire,
  sous la preuve `System.trusted('mail')`, par `Postgres.unscopedSql`, chaque instruction
  écrivant sa ligne `owner filter bypassed` (`backend/clients/postgres.md`). `internalSql`, qui ne
  journalise pas, reste aux instructions que le moteur répète sans cesse, comme celles
  de la boîte d'envoi des réactions ; la liste, lue à chaque envoi et écrite à chaque
  refus, garde chaque contournement visible au journal.
- **Elle garde une empreinte, pas l'adresse** : le SHA-256 de l'adresse en minuscules
  (`fingerprint`), et la raison du refus aux adresses masquées. Un dump ne livre donc pas
  une liste d'adresses ; qui connaît une adresse peut savoir si elle est retenue, ce qui
  est tout ce que la liste sert à dire.
- **`Smtp.unsuppress(adresse)`**, le membre que le générateur écrit dans
  `lib/gen/capabilities/smtp.dart` pour `SmtpCapability.unsuppress`, la laisse passer de
  nouveau : la boîte existe à nouveau, ou le refus était une erreur du serveur. Il lève
  une `BindingError` avant l'ouverture, et ne fait rien sans liste.
- **Une liste illisible ne retient personne** et une écriture qui échoue est
  journalisée : un courriel vers une adresse morte vaut mieux qu'un courriel perdu.
- **`SuppressionList` est un port**, que `PostgresSuppressionList` remplit en service et
  `MemorySuppressionList` (de `package:fiber_scribe_backend/testing.dart`) dans les tests, donnés à
  `SmtpCapability.openWith(suppressions:)`. Sans liste, rien n'est retenu.

## Le serveur de recette

Un serveur de recette tourne souvent sur une copie de la base de production, avec les
adresses de vrais clients. `MAIL_ALLOW`, une liste de domaines séparés par des virgules
(`example.com,fiber.dev`), retient tout destinataire hors de ces domaines et de leurs
sous-domaines, copies et copies cachées comprises : le serveur la lit par
`AllowedDomains.parse`, qui la refuse au démarrage
si elle n'est pas une liste de domaines, et la passe à `SmtpCapability.open(allow:)`. Le
tri se fait au dernier moment, dans le traitement de la file, si bien qu'un courriel déjà
en file est trié lui aussi. Les destinataires retenus sont journalisés par leur nombre
(`recipients held back, outside MAIL_ALLOW`), jamais par leur adresse ; un courriel dont
il ne reste aucun destinataire n'est pas envoyé. La production ne pose pas la variable,
et tout destinataire passe.

Tout rediriger vers une seule adresse de l'équipe est écarté : l'équipe recevrait des
courriels destinés à des clients, codes et liens compris.

## Le serveur SMTP

| `MAIL_URL` | Connexion | Pour |
| --- | --- | --- |
| `smtp://utilisateur:mot-de-passe@smtp.fournisseur.com` | STARTTLS exigé, port 587 par défaut | partout |
| `smtps://utilisateur:mot-de-passe@smtp.fournisseur.com` | TLS dès le premier octet, port 465 par défaut | partout |
| `smtps://utilisateur:mot-de-passe@email-smtp.eu-west-3.amazonaws.com` | le point d'accès SMTP de SES, avec les identifiants SMTP que SES donne | AWS |
| `smtp://127.0.0.1:1025?tls=none` | en clair | un serveur sur la machine même, ou nommé sans point |

SMTP est le seul transport : tout fournisseur le prend (Brevo, Mailgun, Postmark,
Resend...), Google Cloud n'a pas de service d'envoi et un projet qui y tourne passe par
le relais SMTP de son fournisseur, et SES répond sur son point d'accès SMTP. Un projet
change donc de cible en ne changeant que `MAIL_URL`. Un pilote par API HTTP (celle de
SES, de Brevo, de Postmark...) est écarté : le relais SMTP suffit, et garde le code
identique d'un fournisseur à l'autre.

`MailUrl.parse` fait lire l'adresse par le kit (`readMailAddress`, `scribe/core/kit.md`,
« Les adresses des services ») : le schéma (`smtp` ou `smtps`, rien d'autre), le paramètre
`tls`, et `tls=none` admis seulement pour un serveur de cette machine ou un nom sans point.
`SmtpSecurity` est une énumération enrichie qui porte son port par défaut et le moment où
TLS commence (`implicitTls`, `startTls`, `none`), si bien que la session interroge le cas
au lieu de le comparer. `MailUrl.credentials`, un `SmtpCredentials`, réunit l'utilisateur
et son mot de passe ; un mot de passe sans utilisateur (`smtp://:secret@hôte`) n'est pas
pris, puisque `AUTH PLAIN` demande un utilisateur, et une adresse sans utilisateur envoie
sans s'authentifier. Un mot de passe qui contient `/`, `@` ou `:` s'encode en
pourcentage.

### Pourquoi un client écrit dans scribe

Le client SMTP est écrit dans scribe plutôt que pris sur pub.dev ou crates.io. `mailer`
(7.2, 2026), sur pub.dev, tire neuf paquets, que scribe porterait pour tout projet, et ses
erreurs ne distinguent pas un refus définitif (5xx) d'un échec passager (4xx), ce que la
file a besoin de savoir pour décider de rejouer. Le besoin est étroit : texte et HTML en
UTF-8, et des fichiers joints en base64. `lettre`, le client SMTP de Rust, n'a pas été pesé
contre lui.

### L'échange

L'échange tourne en Rust, dans `scribe/core/services/src/capabilities/messages/smtp/`
(`.claude/scribe/core/services.md`, « Le courriel par SMTP »), écrit une fois pour tous
les langages : `connection.rs` porte le socket, `reply.rs` lit une réponse, `session.rs`
ne garde que le dialogue, dans son ordre, et `mailer.rs` les sessions gardées.
`SmtpMailer` lui passe l'enveloppe, le courriel et les octets de ses fichiers
(`SmtpMailerHandle` de `package:engine/services.dart`), puis traduit son refus en
`MailRefused` ou `MailUnavailable`.

- **STARTTLS exigé sur `smtp://`** : un serveur qui ne l'offre pas reçoit un refus, et ni
  le mot de passe ni le message ne partent en clair. Un attaquant placé entre les deux,
  qui retirerait `STARTTLS` de la liste des capacités, n'obtient donc rien. La
  connexion reprend son socket TCP pour la poignée de main de `tokio-rustls`. Le serveur ne doit rien avoir
  envoyé après son `220` : des octets déjà reçus sont arrivés en clair, et lus après la
  poignée de main ils passeraient pour des réponses du canal chiffré, si bien qu'un
  attaquant sur le chemin pourrait répondre au second `EHLO` à la place du serveur.
  `Connection::secure` refuse donc la session en `MailUnavailable` quand elle a reçu
  quoi que ce soit après la réponse.
- **La poignée de main TLS a son délai**, sur `smtps://` comme après `STARTTLS` : la
  connexion TCP s'ouvre d'abord, puis la poignée de main la chiffre sous le délai d'un
  échange, et le socket est fermé quand ce délai passe : un serveur qui accepte la
  connexion sans jamais répondre à la poignée de main ne retient pas le courriel.
- **`tls=none` n'est accepté qu'après `smtp://` et pour un serveur local** :
  `localhost`, une adresse de bouclage (`127.0.0.0/8`, `::1`), ou un nom sans point,
  comme le service d'un fichier compose. Toute autre adresse lève une
  `ConfigurationError`, pour qu'un mot de passe ne traverse pas un réseau public en
  clair : une adresse IPv6 comme `[2001:4860:4860::8888]` n'a pas de point et n'est pas
  locale, et un libellé de chiffres, `134744072`, ou hexadécimal, `0x08080808`, n'est pas
  un nom, puisque le résolveur le lit comme l'adresse `8.8.8.8`.
- **Le nom donné dans `EHLO`** (`hello_name` de `session.rs`, sur le nom de la machine
  que l'hôte passe, `Platform.localHostname`) est celui de la machine quand
  c'est un nom de domaine complet, et sinon l'adresse littérale de la connexion,
  `[10.0.0.5]` ou `[IPv6:fd00::1]`. La RFC 5321 demande l'un ou l'autre, et le nom d'un
  conteneur, `f86210372cae` sous Docker, n'est ni l'un ni l'autre : un serveur qui vérifie
  le nom le refuserait. C'est la règle de nodemailer, du `smtplib` de Python et de lettre.
  Un nom qui n'est pas un nom de domaine, retour à la ligne compris, n'atteint jamais la
  commande.
- **L'authentification** est `AUTH PLAIN`, toujours après TLS sur `smtp://`. Une erreur
  ne cite que le verbe de la commande refusée, jamais ses arguments, qui portent un mot
  de passe ou une adresse.
- **Le message** est écrit par le kit de `scribe/core` (`segments` du MIME,
  `.claude/scribe/core/kit.md`, « Le message MIME »), à partir de `mimeEmail`, si bien
  que le même courriel donne le même texte sur chaque instance et dans tout langage qui
  atteint le kit : en-têtes encodés
  en mots RFC 2047 dès qu'ils sortent de l'ASCII imprimable, de 39 octets au plus pour qu'une ligne d'en-tête reste sous 78
  caractères ; un nom d'expéditeur qui porte un caractère spécial, `Fiber, Inc`, entre
  guillemets ; corps en UTF-8 et base64, en lignes de 76 caractères, donc aucune ligne
  trop longue et aucune qui commence par un point, quel que soit le texte ; le
  `Message-ID` et la `Date` en UTC. La session double malgré tout tout point en début de
  ligne avant de l'envoyer.
- **La base64 d'un fichier n'est jamais tenue entière** : les octets d'une pièce jointe
  ne passent pas dans le MIME du kit, qui laisse leur place entre deux morceaux de son
  texte ; le mailer écrit leur base64 une ligne à la fois, depuis 57 octets, et envoie le
  message par morceaux d'environ 64 Ki caractères. Les octets d'un fichier sont copiés
  une fois dans l'appel au mailer.
- **Un délai de trente secondes** par échange (`timeout` de `SmtpMailer`), **cinquante
  secondes par courriel** (`limit`), de la connexion à la réponse au message,
  et deux secondes pour le `QUIT` final, envoi et réponse compris. La limite d'un
  courriel est une échéance que la connexion impose à chaque attente, la
  connexion TCP et la poignée de main TLS comprises : des échanges de trente secondes à
  la suite dépasseraient sinon les deux minutes que la file `mail` donne à un essai, et
  la file renverrait le courriel pendant que le premier envoi continue. Cinquante
  secondes laissent la place aux fichiers lus avant l'envoi, et au second envoi que la
  livraison fait aux destinataires restants après un refus. Au `QUIT`, la session attend le `221` avant de
  fermer, comme la RFC 5321 le demande, puisqu'une connexion fermée aussitôt peut
  disparaître avant qu'un serveur lent ou chargé n'ait lu le `QUIT`. Un échec ou un
  silence ne change rien, les courriels de la session étant déjà acceptés.
- **Une réponse du serveur est bornée** : 1 000 octets par ligne (`MAX_LINE`) et
  100 Kio en tout (`MAX_SIZE`), lignes de continuation comprises, et la connexion ne
  garde pas plus de 128 Kio reçus et pas encore lus (`MAX_UNREAD`), assez pour une
  réponse entière et le début de la suivante. Chaque lecture prend aussi ce qui est déjà
  arrivé, et une commande ne part pas tant qu'un octet que personne n'a demandé attend :
  le client n'envoie jamais une commande avant d'avoir lu la réponse à la précédente,
  et une ligne en trop, lue plus tard, passerait pour la réponse à la commande suivante.
  Dans les deux cas l'échange s'arrête en `MailUnavailable` (« sent more than it was
  asked for »). Un relais
  défaillant ou hostile qui n'enverrait jamais de fin de ligne, ou des milliers de lignes
  `250-`, remplirait sinon la mémoire jusqu'à la fin du délai. Les bornes sont celles de
  lettre (le client SMTP de Rust) ; nodemailer prend 1 Mio par réponse et le `smtplib` de
  Python 8 192 octets par ligne, et `net/smtp` de Go laisse la borne à l'appelant. La
  norme fixe 512 octets par ligne, et 1 000 laisse de la marge aux serveurs qui la
  dépassent.
- **Le code de réponse décide** (`Reply::expect`) : un 5xx de la classe `5.1` sur
  `RCPT TO` est un `MailRefused` qui nomme les destinataires inexistants, tout autre refus
  d'un destinataire un `MailUnavailable`, un 5xx sur `DATA` ou sur le point final un
  `MailRefused` qui ne nomme personne. Un `251` sur `RCPT TO` (le serveur fait suivre)
  vaut un `250`. Un 5xx plus tôt, au salut, sur `EHLO`, sur `AUTH`
  ou sur `MAIL FROM`, dit que le serveur ou ses réglages sont en faute et devient un
  `MailUnavailable`, comme un serveur sans STARTTLS, un 4xx, un délai dépassé, un échec
  de la poignée de main TLS ou une connexion coupée.

### La session gardée

Ouvrir une session coûte le salut, `EHLO`, la poignée de main TLS de `STARTTLS`, un second
`EHLO` et `AUTH`, plusieurs allers-retours avant le premier octet du courriel.
`Session::open` se présente une fois, et `deliver` ne joue que `MAIL FROM`, `RCPT TO`
et `DATA`, si bien que le mailer garde une session après un courriel pour le suivant :

- au plus quatre sessions gardées (`MAX_IDLE_SESSIONS`, la concurrence de la
  file `mail` sur une instance) ;
- dix secondes sans courriel (`MAX_IDLE`), qu'une tâche fait respecter même quand plus
  rien ne part, sous le délai d'inactivité des serveurs, que la RFC 5321 met à cinq
  minutes et que les fournisseurs raccourcissent souvent ;
- cent courriels par session (`MAX_PER_SESSION`), sous les limites des fournisseurs qui
  comptent les messages par connexion.

Une session gardée que le serveur a fermée entre-temps échoue avant le message, et le
courriel passe aussitôt par une session neuve, sans coûter un rejeu de la file. Après le
début du message (`Session::sent_message`), l'échec remonte sans nouvel essai, puisque
le serveur a pu le prendre et que la file le retentera avec sa marque contre les
doublons. `SmtpCapability.close` ferme les sessions gardées.

Une connexion par courriel est écartée : chacune repaie le salut et, avec `STARTTLS`, la
poignée de main TLS, soit des dizaines de millisecondes de plus par courriel sur Mailpit.

## Tester un envoi et regarder un gabarit

`SmtpCapability.fake()`, que le test appelle par `SmtpTesting.fake()` de
`test/gen/capabilities/smtp.dart`, installe une `MailOutbox` : chaque `send` y est
consigné avec son gabarit, ses données et le courriel rendu, au lieu de partir dans la
file. Un test n'a besoin ni de Valkey ni de file, et il vérifie les données typées plutôt
que de chercher un lien dans un corps HTML :

```dart
final outbox = SmtpTesting.fake();
await signUp(email: 'ada@example.com');

final sent = outbox.sent(Smtp.welcome).single; // SentMail<Account>
expect(sent.to, MailAddress('ada@example.com'));
expect(sent.data.email, 'ada@example.com');
expect(sent.email.subject, 'Welcome');
```

Les pièces jointes sont résolues avant l'outbox, si bien qu'un fichier rangé absent de
l'index lève aussi dans un test. `SmtpTesting.reset()` (`SmtpCapability.reset`) oublie le
serveur, la liste de suppression, l'outbox et les rappels. `MemoryMailer` reste pour un
test qui passe par la file et la livraison, comme le rejeu ou la marque d'envoi, ouvert
par `SmtpCapability.openWith(MemoryMailer(), from: ...)`, avec au besoin une
`MemorySuppressionList`.

`sample` nomme une fonction publique de premier niveau de `lib/` sans paramètre qui rend les
données d'un exemple, passée à `..sample`, et `Smtp.welcome.preview(language:)` rend ce
courriel, adressé à `preview@example.com`, sans l'envoyer ni sceller le gabarit : une route de
développement du projet le montre dans un navigateur. scribe n'expose pas cette route, qui ne
doit pas exister en production.

## Ce qui part avec les données

La liste de suppression, `__mail_suppressions__`, avec le dump de la base. La file se
vide avant une bascule, et les marques d'envoi du magasin du cache, qui ne servent qu'aux
rejeux en cours, repartent vides. Un courriel resté dans `__queue_outbox__` ou dans la
file morte ne s'ouvre qu'avec les clés de `DATABASE_ENCRYPTION_KEYS`, que la nouvelle
cible reçoit de toute façon pour les colonnes chiffrées.

## Ce qui n'est pas là

- **Un pilote par API HTTP**, celle de SES comprise : « Le serveur SMTP » dit pourquoi.
- **Le suivi des rebonds et des plaintes**, que chaque fournisseur signale par un webhook
  différent.

## Les tests

Les tests lisent `DATABASE_TEST_URL`, `VALKEY_TEST_URL`, `SMTP_TEST_URL` et
`MAILPIT_TEST_URL`, et échouent quand une variable manque. La CI démarre Mailpit
(`.github/workflows/ci.yml`, « Start Mailpit ») avec son propre certificat, n'importe quel
identifiant accepté, et seuls les destinataires en `@example.com` admis, ce qui permet de
provoquer un vrai refus 550.

`test/src/capabilities/messages/smtp/` reprend l'arbre du code, plus `template/` pour le
rendu d'un gabarit et `mail_test.dart` pour le chemin par la file. Les tests du mailer envoient
pour de vrai à Mailpit, par STARTTLS avec authentification et en clair, et relisent le message
reçu par son API (`support/mail_environment.dart`). Le certificat de Mailpit n'est accepté que
par le paramètre `acceptAnyCertificate` du constructeur de `SmtpMailer`, réservé aux tests, qui
accepte tout certificat en vérifiant encore que le serveur tient sa clé (`accepting_any` de
`clients/tls.rs`). Les réponses que Mailpit ne sait pas donner, un 535 sur `AUTH`, un 550 sur
`MAIL FROM`, un 554 au salut, sur `DATA` ou sur le point final, une ligne trop longue ou une
réponse sans fin, et la session gardée, viennent de `support/fake_smtp_server.dart`, un serveur
local qui répond ce que le test lui dicte. `support/delivery_harness.dart` pose, pour les tests
de la livraison, le magasin de cache en mémoire, le journal enregistré et un expéditeur.

Hors de ce dossier, `test/src/server/scribe_server_test.dart` démarre un serveur avec la
file du courriel et vérifie qu'il s'arrête avant d'écouter sans `QUEUE_URL`, sans `MAIL_FROM` ou
sans `DATABASE_ENCRYPTION_KEYS` ; les tests de `auth` livrent ses courriels à Mailpit par la
file `mail` (`backend/capabilities/security/auth/global.md`, « Les tests ») ; ceux de
l'exemple (`example/dart/test/capabilities/smtp/`) vérifient ses deux gabarits.
