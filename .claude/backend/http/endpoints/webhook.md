# Les webhooks

```dart
class TodoHook extends Webhook<NewTodo> {
  @override
  WebhookSignature get signature => const WebhookSignature.hmacSha256(
    header: 'x-signature',
    secret: 'TODO_HOOK_SECRET',
  );

  @override
  Future<Result> call(RequestContext<NewTodo> context) async { ... }
}
```

Une route `Webhook<T>` répond à `POST`, avec `caller` fixé à `AllowedCaller.webhook`
(`@nonVirtual`), et déclare obligatoirement `signature`, la façon dont l'expéditeur signe.
Son `verify`, lui aussi fixé, vérifie la signature avant que le corps ne soit décodé : une
signature absente, fausse ou trop vieille reçoit un 401 et `call` ne la voit jamais ; un
corps signé qui ne va pas à `T` reçoit ensuite un 400, comme sur un `Post`. Le secret
n'est jamais écrit dans le code : `signature` nomme la variable de l'`Environment` qui le
porte, et sans elle aucune requête ne passe.

- **`WebhookSignature.standard(secret)`** suit la spécification Standard Webhooks
  (Svix, Resend, Clerk…) : `webhook-id`, `webhook-timestamp` en secondes,
  `webhook-signature` qui liste des `v1,<base64>`, HMAC-SHA256 de `id.horodatage.corps`
  avec la clé en base64 après le préfixe `whsec_`. Une entrée qui correspond suffit, ce qui
  laisse l'expéditeur changer de secret. Un horodatage de plus de cinq minutes
  (`maxAge`), ou de plus de trente secondes dans le futur (`maxDrift`), est refusé : une
  requête rejouée plus tard porte une signature valide, et seul son âge l'arrête. Les
  bornes sont celles que le kit vérifie (`MAX_AGE_SECONDS`, `MAX_DRIFT_SECONDS`), que
  `WebhookSignature` redonne en constantes. Le test de scribe vérifie l'exemple publié par
  la spécification.
- **`WebhookSignature.hmacSha256(header:, secret:)`** sert un expéditeur maison :
  HMAC-SHA256 du corps en hexadécimal, dans l'en-tête donné, éventuellement précédé de
  `sha256=`, la clé étant le secret en UTF-8. Sans horodatage, cette forme n'arrête pas un
  rejeu.

`verify` commence par ce qui ne coûte rien : sans la variable du secret, ou sans les
en-têtes de la signature (`WebhookSignature.presentIn`), il refuse avant de lire le
corps, si bien qu'un envoi non signé ne coûte pas de mémoire. Le corps est ensuite lu
dans `maxBodyBytes` (un 413 au-delà) ; la signature porte sur le corps en UTF-8, l'octet
près ce que l'expéditeur a envoyé pour un webhook JSON, et un corps qui n'est pas du
texte valide échoue à la vérification, un 401, plutôt que d'être accepté. L'horodatage de
Standard Webhooks se compare en secondes entières, sans construire de date à partir de
l'en-tête, qu'une valeur démesurée ferait lever. Les deux formes sont vérifiées par le kit
du moteur (`engine-kit`, module `webhook`, `.claude/scribe/core/kit.md`), qui compare en
temps constant (`same_bytes`) et décide seul des formes acceptées (un
signe, des zéros en tête, des espaces autour ou `0x` pour l'horodatage ; l'un ou l'autre
alphabet de base64, avec le remplissage exact, `%3D` compris, pour la clé). Un `Post` à
`AllowedCaller.webhook` avec son propre `verify` lit le corps dans `maxBodyBytes` lui aussi
(`backend/http/endpoints/global.md`, « Les corps typés »). Seules ces deux formes sont
fournies ; un expéditeur qui signe autrement passe par un `Post` dont `caller` vaut
`AllowedCaller.webhook` et qui redéfinit `verify`.

Un expéditeur relivre un événement quand il n'a pas vu de réponse à temps, si bien qu'un
`Webhook` ne traite qu'une fois chaque livraison, reconnue par l'identifiant que
`WebhookSignature.deliveryOf` lit : `webhook-id` pour Standard Webhooks, l'en-tête `id:`
pour un HMAC maison (sans lui, rien ne distingue une relivraison et tout est traité).
L'état vit dans Valkey, sous `<prefix>scribe:webhook:<variable du secret>:<sha256>`, après le
`prefix` de `VALKEY_URL`, partagé par
toutes les instances, et seul `_DeliveryLedger` (`http/endpoints/webhook/delivery_ledger.dart`)
le lit et l'écrit : `claim` prend la livraison et rend un `_Claim` (`taken`, `handling`
ou `handled`), `settle` la marque traitée ou la rend, et la valeur de la clé est le nom
d'un `_DeliveryState`. Le condensé porte sur l'identifiant seul quand la signature le
couvre (`WebhookSignature.signsDelivery`, vrai pour Standard Webhooks, qui signe
`webhook-id`), et sur l'identifiant et le corps sinon (le HMAC maison ne signe que le
corps) : sans cela, un corps signé capturé, rejoué sous l'identifiant d'une livraison à
venir, la ferait passer pour traitée, et le vrai événement recevrait un 200 sans que
`call` tourne. Une vraie relivraison
garde son identifiant et son corps, et reste reconnue ; un expéditeur qui change le corps
d'une relivraison, avec un compteur de tentatives par exemple, la voit traitée à nouveau.

- la première livraison prend la clé (`SET NX`) pour `Webhook.handlingFor`, cinq minutes ;
- une réponse sous 500, ou un `Refusal` sous 500, marque la clé traitée pour `rememberFor`
  (sept jours, une route peut le redéfinir), et une relivraison reçoit un 200 sans que
  `call` tourne ;
- une réponse en 500 ou une exception rend la clé, et la relivraison que l'expéditeur
  fera sera traitée ;
- une réponse de `call` part même quand Valkey échoue à marquer la livraison traitée :
  le travail est fait, et une 500 ferait relivrer l'expéditeur. L'échec s'écrit en
  erreur par `Logger('http:webhook')`, la clé dans le champ `delivery` (un champ nommé
  `key` serait masqué) et le texte de l'erreur masqué, puisque l'erreur d'un client
  Valkey peut citer son adresse et son mot de passe ; la livraison reste prise `handlingFor`, si bien qu'une relivraison dans ce délai
  reçoit un 409 et qu'une plus tardive est traitée à nouveau ;
- une livraison qui arrive pendant le traitement de la première reçoit un 409, que
  l'expéditeur relivre, plutôt qu'un accusé de réception pour un travail qui peut encore
  échouer.

Marquer la livraison dès son arrivée a été écarté, parce qu'une route qui échoue
perdrait l'événement, l'expéditeur ne relivrant plus ce qu'il croit reçu. Les clés ne
partent pas avec les données lors d'un changement de cible : elles ne vivent que le temps
des relivraisons, et le prix d'une perte est de traiter à nouveau une relivraison arrivée
pendant le déménagement.
