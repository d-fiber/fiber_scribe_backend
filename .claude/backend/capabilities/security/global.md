# La sécurité, la famille `security/`

`lib/src/capabilities/security/` porte ce qui dit qui appelle et ce qu'il a le droit de
faire. Elle tient une capacité, `auth/`, les comptes et leurs sessions, rangée elle-même
par famille (`backend/capabilities/security/auth/global.md`). Les middlewares qui prouvent un
appelant sans compte, les clés d'API et les jetons porteurs, ne sont pas une capacité :
ils vivent dans `http/auth/` (`backend/http/auth.md`), et `auth` s'appuie sur eux.
