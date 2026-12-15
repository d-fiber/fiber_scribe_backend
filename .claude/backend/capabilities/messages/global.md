# Les messages, la famille `messages/`

`lib/src/capabilities/messages/` porte ce qui atteint une personne hors de l'application :

| Capacité | Canal | Fichier |
| --- | --- | --- |
| `smtp/` | le courriel, par SMTP, dont chaque gabarit est un élément `<email>` | `backend/capabilities/messages/smtp.md` |
| `sms/` | les SMS, par Twilio, SNS, Vonage, Brevo ou OVHcloud, dont chaque gabarit est un élément `<sms>` | `backend/capabilities/messages/sms.md` |

Les deux livrent par une file (`backend/capabilities/primitives/queue.md`), si bien qu'un
fournisseur lent ne retient jamais une requête. `auth` envoie ses codes, ses liens et ses
avis par elles (`backend/capabilities/security/auth/message/global.md`).
