# Les jetons à usage unique

`token/` porte `TokenPurpose`, dont chaque cas dit sa durée et, pour un lien, la page de
l'application qui le dépense (`linkPage`), et `OneTimeTokens`, le magasin des codes, des
liens, des tickets et des défis. Ses quatre sortes de jetons partagent l'écriture, le
décompte des erreurs et la dépense, si bien que le magasin reste entier plutôt que coupé par
sorte.

Un code de connexion (six chiffres, dix minutes, lié à l'appareil pour lequel il a été
envoyé), un lien de réinitialisation (trente minutes), un lien de preuve d'adresse (vingt-
quatre heures), un code d'inscription (six chiffres, quinze minutes, lié à l'appareil), un
code de connexion sans mot de passe et un code de connexion ou d'inscription par SMS (six
chiffres, dix minutes, liés à l'appareil), un code de réauthentification (dix minutes), un
code de nouvelle adresse (quinze minutes) ou de nouveau téléphone (dix minutes), ces trois
derniers liés à la session plutôt qu'à l'appareil, et le ticket d'une connexion qui attend
son second facteur (cinq minutes) ou l'ajout d'une application (dix minutes), lié à
l'appareil, le défi que signe une passkey à son ajout (lié à la session) ou à une
connexion (lié à l'appareil), cinq minutes, et le nonce d'une connexion par un fournisseur
(lié à l'appareil, dix minutes) : les cas de `TokenPurpose`. Un défi de passkey
revient dans les données client que la passkey a signées : son jeton se retrouve par le
début du SHA-256 du défi, et seul son HMAC est gardé. Un ticket (`OneTimeTokens.ticket`) s'écrit
`<id>.<secret>` comme un lien, se vérifie sans se dépenser (`checkTicket`) pour qu'un code
mal tapé ne fasse pas perdre la connexion, puis se dépense une fois le code juste
(`remove`). Un jeton appartient à un rôle, et à un compte dès qu'il en
existe un : celui d'une inscription n'en a pas encore. **Seul le HMAC du secret est écrit**,
avec `TOKEN_SECRET` : une copie de la table ne donne aucun jeton utilisable.

- **Un seul jeton vaut par rôle, par but et par adresse.** En créer un supprime ceux qu'il
  remplace : un courriel lu en retard ne sert plus une fois qu'un plus récent est parti.
- **Un jeton prouve l'adresse à laquelle il est parti**, gardée dans `target`. Un code, un
  lien de réinitialisation ou une preuve d'adresse est refusé dès que le compte tient une
  autre adresse.
- **Chaque essai se réserve sur la ligne elle-même avant que son secret soit comparé** :
  une seule instruction (`UPDATE ... SET attempts = attempts + 1 WHERE id = ... AND
  attempts < 5 AND expires_at > ... RETURNING ...`) trouve le jeton et compte l'essai, et
  seul l'essai qu'elle rend est comparé. Un jeton n'est donc comparé que cinq fois, même
  contre des essais envoyés tous à la fois, que Valkey réponde ou non, et la cinquième
  erreur le supprime. Lire la ligne, comparer, puis compter l'erreur est écarté : tous les
  essais simultanés seraient comparés avant que le premier ne compte. Un ticket
  (`checkTicket`) fait exception : il compare son secret puis compte l'erreur, parce que
  ses 32 octets aléatoires ne se devinent pas, même par des essais simultanés, alors
  qu'une réservation par vérification refuserait un ticket juste présenté cinq fois à la
  fois.
- **Les vérifications sans secret font partie de la réservation** (le but, le rôle,
  l'appareil), si bien qu'un code essayé depuis un autre appareil n'est pas compté et reste
  en place pour son propriétaire. La suppression d'un jeton dépensé est une seule
  instruction qu'un seul appelant peut gagner, donc un jeton présenté deux fois ne trouve
  plus rien.
- **Un nouveau mot de passe**, par réinitialisation ou par changement, supprime les codes de
  connexion et les liens de réinitialisation encore en attente du compte.

Une réinitialisation ferme toutes les sessions et compte l'adresse comme prouvée : suivre
le lien l'a prouvée. Une adresse qui ne l'était pas encore remet d'abord le compte à son
titulaire, sans ce qu'il avait gagné avant (`backend/capabilities/security/auth/account/lifecycle.md`,
« Remettre un compte à qui prouve son adresse »). Une demande de réinitialisation répond pareil que l'adresse existe ou
non, et dans le même temps : le lien s'écrit et part après la réponse
(`Passwords.requestReset`), sans quoi l'écriture du jeton et la mise en file du courriel
allongeraient la seule réponse d'une adresse qu'un compte tient, et quelques mesures
diraient qui a un compte. Un lien qui ne peut ni s'écrire ni partir est écrit au journal
(`password reset link not sent`), jamais rendu à l'appelant, et un serveur arrêté entre
les deux le perd : son titulaire redemande. Égaliser le travail des deux branches est
écarté : une adresse inconnue n'a pas de compte à qui écrire un jeton ni d'adresse de
confiance à qui envoyer un courriel, et un travail factice n'aurait jamais exactement le
coût du vrai.
