# Les sessions

`session/` porte `Sessions`, l'ouverture d'une session (`session_opening.dart`, avec
`DeviceCheck`), `RoleSessions` (`Auth.user.sessions`) et `Reauthentication`
(`Auth.user.reauthenticate`), et dans `token/` les jetons d'une session : `AccessToken`,
`SessionKeys` et `SigningKey`, `SessionTokens`, dont le JSON (`access_token`,
`access_expires_at`, `refresh_token`) est celui que le SDK lit.

- **Deux clés dérivées de `SESSION_SECRET`** par HKDF-SHA256 (RFC 5869, `deriveKey` de
  `crypto/digests.dart`) : l'une signe les jetons d'accès, l'autre enchaîne les secrets de
  rafraîchissement (`session/token/session_keys.dart`). Le kit de `scribe/core` signe et
  vérifie les jetons d'accès (`AccessTokenKeys`, `core/kit.md`), le même code pour toute
  instance du projet. Une valeur faite avec l'une des clés n'est jamais
  acceptée là où l'autre est vérifiée, et une clé dérivée apprise ne dit rien du secret.
- **Un jeton d'accès de quinze minutes**, un JWT signé HMAC-SHA256, qui porte le compte,
  son rôle et sa session. Son en-tête nomme la clé qui l'a signé (`kid`, les seize premiers
  caractères du HMAC de `kid` par la clé, qui ne dit rien d'elle). Le serveur ne lit que
  les en-têtes exacts de ses propres clés, ce qui écarte `none` et tout autre algorithme
  avant même la signature ; la signature, qui couvre l'en-tête, suffirait à elle seule.
- **Un jeton de rafraîchissement**, `<session>.<secret>`, valable trente jours après son
  dernier usage. Seul le SHA-256 du secret est en base, dans une colonne secrète.
- **Chaque rafraîchissement fait tourner le secret**, et le suivant est dérivé du courant
  par HMAC sous la clé de rafraîchissement, au lieu d'être tiré au hasard : les secrets
  d'une session forment une chaîne. Un client qui réessaie un rafraîchissement dont il a
  perdu la réponse présente le secret précédent : dans les quinze secondes, le même
  suivant est redérivé et rendu, sans être stocké nulle part. Un cache d'idempotence de
  quinze secondes dans Valkey donnerait la même réponse en gardant le nouveau secret ; la
  dérivation n'en garde aucun.
- **Un ancien secret qui revient révoque la session**, jusqu'à soixante-quatre tours en
  arrière (`Sessions.reuseDepth`, deux jours d'usage continu). Le serveur suit la chaîne
  depuis le secret présenté : s'il retombe sur le condensat courant, le secret est un vrai
  secret ancien de cette session, donc deux personnes la tiennent, dont un voleur, et le
  vol est journalisé (`refresh token reused, session revoked`). Un secret inventé ne
  mène nulle part et ne révoque rien : connaître l'identifiant d'une session, qui est dans
  chaque jeton d'accès, ne suffit pas à la fermer. Garder le condensat de chaque ancien
  secret est écarté : la table grossirait à chaque rafraîchissement, quand soixante-quatre
  HMAC coûtent quelques dizaines de microsecondes.
- **Deux rafraîchissements simultanés** se départagent par une mise à jour conditionnée
  au condensat courant : un seul fait tourner le secret, l'autre retombe dans le cas du
  réessai.
- **Un rafraîchissement** est refusé pour un compte disparu, d'un rôle qui n'est plus
  déclaré, ou banni à cet instant.
- **Un identifiant venu du client se vérifie avant la requête.** Une session et un compte
  ont pour identifiant un UUID v7 que scribe écrit (`Identifier.next`), et un texte d'une
  autre forme ne nomme rien : `Sessions.refresh` rend null (donc 401) pour un jeton dont la
  partie avant le point n'a pas cette forme (`Identifier.isValid`), `Sessions.revoke`
  (`AuthCapability.signOut`) ne supprime rien, `Sessions.revokeOf` rend faux, et
  `RoleSessions`, `RoleDevices`, `RolePasskeys` (`of`) et `RoleMfa` (`enabled`,
  `recoveryCodesLeft`) répondent comme pour un compte d'un autre rôle quand
  l'identifiant du compte est mal formé ; un identifiant d'appareil ou de passkey mal
  formé ne retire rien (`RoleDevices.remove` rend faux, `RolePasskeys.remove`
  `invalidInput`). Sans ce contrôle, Postgres refuse le texte comme `uuid` et la route
  répond 400, ce qui distingue un identifiant mal formé d'un identifiant inconnu. Les
  méthodes qui ne reçoivent que l'identifiant d'un jeton d'accès signé (`isAlive`,
  `isRecent`, `reauthenticated`) ne le revérifient pas.
- **Une révocation** supprime la ligne. Un jeton d'accès déjà délivré est refusé dans les
  dix secondes, d'où sa durée courte.
- **Une session garde où elle a été ouverte** : l'adresse IP et le `User-Agent` de la
  requête (`RequestScope.userAgent`, coupé à 256 caractères), sa date d'ouverture, celle
  de la dernière preuve de son titulaire (`authenticatedAt`) et celle de son dernier
  rafraîchissement. `Auth.user.sessions.of(accountId)` les liste, cent au plus, et
  `.revoke(accountId, sessionId)` en ferme une, seulement si elle appartient au compte et
  au rôle, pour qu'une personne ferme la session qu'elle ne reconnaît pas sans se
  déconnecter partout. Ces valeurs viennent du client et ne prouvent rien.

## Changer `SESSION_SECRET` sans déconnecter personne

Les jetons d'accès sont signés avec la clé de `SESSION_SECRET` et acceptés aussi sous celle
de `SESSION_SECRET_PREVIOUS`, quand elle est posée. Un secret se remplace en deux
déploiements : le premier pose le nouveau secret et passe l'ancien dans
`SESSION_SECRET_PREVIOUS`, le second, un quart d'heure plus tard, quand plus aucun jeton
de l'ancienne clé n'est vivant, la retire. Les secrets de rafraîchissement ne sont dérivés
qu'avec le secret courant : un rafraîchissement réessayé dans les quinze secondes qui
suivent la bascule reçoit un secret que le serveur n'a jamais gardé, et sa session se
ferme. Cette fenêtre, une fois par rotation, est préférée à deux chaînes tenues en
parallèle.
