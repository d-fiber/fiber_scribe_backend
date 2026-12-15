# Les preuves d'identité

`credential/` range les façons de prouver qui l'on est, chacune dans sa famille, avec ses
types et le flux de connexion qui la sert :

| Famille | Ce qu'elle prouve | Lis |
| --- | --- | --- |
| `password/` | un mot de passe, haché en Argon2id, et les fuites connues | `backend/capabilities/security/auth/credential/password.md` |
| `passkey/` | une passkey WebAuthn, vérifiée par scribe | `backend/capabilities/security/auth/credential/passkey/global.md` |
| `mfa/` | le code d'une application d'authentification, ou un code de secours | `backend/capabilities/security/auth/credential/mfa.md` |
| `provider/` | une identité chez Google, Apple ou un fournisseur OpenID Connect | `backend/capabilities/security/auth/credential/provider/global.md` |

Un code par courriel ou par SMS prouve une adresse plutôt qu'une personne : il vit dans
`contact/` et `sign_in/` (`backend/capabilities/security/auth/contact.md`, `backend/capabilities/security/auth/sign_in.md`). Chaque connexion se termine par
l'ouverture d'une session (`backend/capabilities/security/auth/session.md`), qui passe le bannissement, la condition du rôle,
le second facteur et l'appareil.
