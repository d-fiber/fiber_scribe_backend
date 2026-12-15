# Les sondes de santé, `http/health/`

`lib/src/http/health/` porte les deux sondes qu'une plateforme pose sur
chaque instance d'un serveur scribe. Rien n'est publié : le serveur les monte lui-même
devant les routes, et un projet n'a rien à écrire.

```
http/health/
  health_check.dart   HealthCheck : un service vérifié, et les deux de scribe
  health.dart         withHealth, livePath, readyPath, la mise en cache de la réponse
```

## Deux questions, deux sondes

Une plateforme pose deux questions différentes. La vivacité demande si le processus
sert encore : quand elle échoue, la plateforme redémarre l'instance. La disponibilité
demande si l'instance peut servir maintenant : quand elle échoue, l'équilibreur envoie
le trafic ailleurs, sans redémarrage, puisqu'un redémarrage ne ramène pas une base
tombée. Une seule sonde pour les deux redémarrerait toutes les instances pendant une
panne de Postgres, ou garderait du trafic vers une instance qui ne sait répondre que 500.

| Chemin | Réponse |
| --- | --- |
| `GET /_health/live` | 200 `{"status":"live"}`, sans aucun travail |
| `GET /_health/ready` | 200 `{"status":"ready"}` si chaque vérification passe, 503 `{"status":"unavailable"}` sinon |

`HEAD` répond comme `GET` sans corps, une autre méthode reçoit 405, et tout autre chemin
sous `/_health` reçoit 404 : le préfixe entier est réservé à scribe, comme `/_alchemy`
(`scribe/alchemy.md`). Chaque réponse porte `Cache-Control: no-store`.

## Ce que vérifie la disponibilité

`withHealth` lance par défaut `HealthCheck.database`, un `SELECT 1` sur le pool de toutes
les requêtes, et `HealthCheck.valkey`, un `PING` sur le pool de `Valkey.client` : les
deux services que tout serveur scribe ouvre, et sans lesquels il ne sert rien. Le
`SELECT 1` attend une connexion libre comme n'importe quelle requête, donc un pool
épuisé par des requêtes lentes fait échouer la sonde, ce qui est l'état qu'elle doit
signaler. Avant l'ouverture d'un service, sa vérification échoue.

Le stockage, les files, le courriel et les SMS ne sont pas vérifiés. Un appel à S3, à
SQS ou à un fournisseur de SMS à chaque sonde coûte des requêtes facturées, et la panne
d'un de ces services ne rend pas l'instance inutile : retirer toutes les instances de
l'équilibreur parce que le fournisseur de SMS ne répond plus couperait aussi les routes
qui n'en dépendent pas.

Les vérifications partent ensemble, sous une échéance globale de deux secondes
(`readinessDeadline`), sous le délai des sondes de Kubernetes, de Cloud Run et d'un
équilibreur AWS : une vérification qui ne répond pas donne un 503 plutôt qu'un délai
dépassé côté plateforme.

## Ce que la sonde dit, et à qui

Les sondes répondent à quiconque atteint le serveur, sans jeton : un équilibreur AWS
n'envoie aucun en-tête avec sa vérification, et un jeton que la plateforme ne sait pas
envoyer ferait tomber la sonde. Le corps ne nomme donc ni service, ni adresse, ni
erreur. Ce qui a échoué va dans le journal, sous le scope `health` : une ligne
`warning` `not ready` quand le serveur cesse d'être disponible, avec un champ par
vérification ratée qui porte son erreur masquée par `Redaction`, et une ligne `info`
`ready again` quand il le redevient. Une sonde qui ne change rien n'écrit rien, si bien
qu'une sonde par seconde ne remplit pas le journal.

Le coût est borné à la place du jeton : la réponse de disponibilité est gardée une
seconde (`readinessKept`), et les sondes qui arrivent pendant une vérification en cours
attendent la même. Un flot de sondes coûte donc au plus un `SELECT 1` et un `PING` par
seconde et par isolate.

Les routes réservées des sondes et de `/_metrics` ne prennent aucun corps : le moteur
reçoit ces routes avec une borne de zéro octet (`_reserved(..., bodiless: true)`,
`scribe_server.dart`), si bien qu'une requête qui annonce un corps reçoit 413 tout de
suite. Avec la borne par défaut, le moteur lirait un petit corps avant de passer la requête
à Dart, et un client qui annonce cent octets et n'en envoie qu'un tiendrait la connexion
d'une sonde, ouverte à tous, pendant toute l'échéance du corps, trente secondes (test
`lets go at once of a probe or a scrape that announces a body it does not send`,
`scribe_server_test.dart`).
Les routes d'alchemy gardent la borne par défaut, puisque son API reçoit des corps.

Chaque isolate d'un serveur de production répond pour ses propres pools, ceux que la
requête suivante sur cet isolate utiliserait. Les sondes répondent hors du scope d'une
requête et hors de tout middleware : aucune authentification ne les refuse, aucun
journal d'accès de scribe ne les écrit ; le moteur les compte sous leur route
(`backend/process/metrics.md`).

## Le montage dans le serveur

`EngineTable` (`server/engine_table.dart`) pose `withHealth` sur les routes réservées
de `/_health`, en tête de la table du moteur, dans les deux modes, hors des middlewares de
`ServerBoot.protection` (`backend/http/server.md`, « Ce que le serveur monte »). Le `HEALTHCHECK`
de l'image que génère `scribe build` lance `/app/bin/server --health-check`, qui demande
`/_health/live` sur `127.0.0.1` : relevé du 2026-10-11 sur le VPS, le binaire de l'exemple
sort en 1 avant que le serveur écoute et en 0 pendant qu'il sert.

## Les tests

`test/src/http/health/health_test.dart` couvre les deux sondes, le 503 dont le corps ne dit
rien et dont la ligne de journal masque le mot de passe, l'échéance dépassée, le retour à
la disponibilité, une seule vérification pour cinq sondes simultanées, et, contre les vrais
services, l'échec avant leur ouverture. `scribe_server_test.dart` les vérifie sur deux
isolates.

La lecture de `routes/` refuse une route sous `/_health`, ou à `/_metrics` exactement,
comme sous `/_alchemy` (`ReservedRoute`, `scribe_cli/routes.md`), si bien qu'aucune route
d'un projet ne se cache derrière les sondes.
