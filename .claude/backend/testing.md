# Les tests d'un projet

Les aides de test d'un projet vivent dans `scribe` et s'importent avec
`package:fiber_scribe_backend/testing.dart`, une bibliothèque que `scribe.dart` n'exporte pas :

- **`TestRequestContext`** construit la requête d'un test (chemin, base, méthode,
  en-têtes, corps, `params`, `caller`) et un `RequestContext` simulé par `mocktail`, dont
  `read<T>()` rend ce que `provide` a enregistré : `context` pour un middleware,
  `route(corps)`, `page()`, `send()`, `receive(message)`, `uploadStart` et `upload` pour
  les routes ;
- **les matchers de statut** (`isOk`, `isNotFound`, `isUnauthorized`... et `hasStatus`) ;
- **`expectBody` et `expectJsonBody`** pour le corps ;
- **`expectNotAllowedMethods`**, marqué expérimental (`@experimental`), qui vérifie
  qu'une route répond 405 à toutes les méthodes sauf celles qu'on lui donne, et nomme la
  méthode fautive (`<METHODE> is allowed`) ;
- **les doubles des capacités** : `TestDatabase` (un vrai Postgres, dans un schéma à lui
  supprimé après), `FixedClock`, `LogRecorder`, `MemoryRateLimiter` ; pour les files
  `MemoryBroker`, `PushedJobs` (ce que garde `QueueCapability.fake()`) et
  `brokerConformity`, la suite qu'un broker doit passer ; pour le cache `MemoryCacheStore`
  et `cacheStoreConformity` ; pour le courriel `MemoryMailer`, `MailOutbox` (ce que garde
  `SmtpCapability.fake()`) et `MemorySuppressionList` ; pour les SMS `SmsOutbox` ; pour le
  stockage `MemoryObjectStore` et `objectStoreConformity` ;
- **`test/gen/capabilities/`**, que `scribe generate` écrit dans le projet en miroir de
  `lib/gen/capabilities/`, un fichier par capacité nommé comme le sien : `database.dart`
  porte `DatabaseTesting` (les modèles et les migrations enregistrés comme le serveur
  généré les enregistre), et chaque autre capacité déclarée qui en a la classe
  `<Capacité>Testing` qui transmet ce que seul un test appelle, `SmtpTesting.fake()` dans
  `smtp.dart` ou `QueueTesting.drain()` dans `queue.dart` par exemple. Un test n'importe
  que les capacités dont il se sert (`backend/capabilities/global.md`, « Déclarer ce
  qu'un projet utilise »).

## Le rangement

`lib/src/testing/` porte `context_double.dart`, `matchers/` (`status.dart`, `body.dart`,
`methods.dart`), `doubles/` (`fixed_clock.dart`, `log_recorder.dart`) et
`database/test_database.dart` ; les doubles d'une capacité vivent dans le dossier
`testing/` de cette capacité, et `lib/testing.dart` les exporte tous. Les tests de ces
aides sont dans `test/src/testing/testing_test.dart`.

Les trente-deux getters de statut, un par statut et nommés d'après lui, ne portent chacun
qu'un appel à `hasStatus`, et une seule classe, `_HasStatus`, écrit `status code is N` quand
le statut diffère et `is not a Result` quand la valeur n'est pas un résultat, si bien que
tous les matchers échouent avec les mêmes mots.

Aucune hiérarchie de classes n'est posée, parce qu'aucune ne servirait deux fois.
`expectBody` et `expectJsonBody` ne sont pas des `Matcher` : le corps se lit de façon
asynchrone, alors qu'un `Matcher` juge sans attendre, et chacune enveloppe donc un
`expect` sur `completion`. Une base commune pour une seule classe de matcher, ou une
famille de matchers par plage de statuts (2xx, 4xx), ajouterait de la surface publique
sans retirer une ligne. `TestRequestContext` est une `class` ouverte, pour qu'un projet
puisse l'étendre.

Ces aides dépendent de `test` et `mocktail`, que `scribe` déclare donc en dépendances
normales. Aucun serveur n'importe `testing.dart`, si bien que la compilation native
n'embarque ni l'un ni l'autre ; pub les résout en revanche dans chaque projet, avec
leurs contraintes de version.
