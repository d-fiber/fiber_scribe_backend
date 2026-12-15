# Les primitives, la famille `primitives/`

`lib/src/capabilities/primitives/` porte les deux mécanismes sur lesquels d'autres
capacités s'appuient pour faire un travail hors de la requête :

| Capacité | Ce qu'elle fait | Fichier |
| --- | --- | --- |
| `queue/` | les files, un travail poussé maintenant et fait plus tard, réessayé | `backend/capabilities/primitives/queue.md` |
| `cron/` | les tâches périodiques, un travail fait à heure fixe, une fois par occurrence sur toute la flotte | `backend/capabilities/primitives/cron.md` |

Le courriel et les SMS partent par une file, et `auth` et le stockage font leur ménage par une
tâche : les capacités des messages et de la sécurité en dépendent, jamais l'inverse.
