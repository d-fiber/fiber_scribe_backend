# Le runtime

`runtime/` porte `AuthRuntime`, ce qu'une ouverture de `auth` construit ensemble à partir
d'un `AuthSettings` : les rôles, le hacheur, les sessions, les appareils, les jetons à usage
unique, les facteurs, les passkeys, les vérificateurs des fournisseurs, le client d'Apple et
les messages (`AuthRuntime.messages`, `backend/capabilities/security/auth/message/global.md`). `AuthCapability.open` en
construit un neuf à chaque ouverture et ferme le précédent, si bien qu'un test qui rouvre
`auth` repart de services neufs ; `close` ferme ce qui tient une connexion, les clients HTTP
des vérificateurs, d'Apple et des fuites de mots de passe.

`verifier(provider)` construit le vérificateur d'un fournisseur au premier besoin et le
garde avec ses clés, et `openIdProvider(role, name)` lit une fois les réglages d'un
fournisseur OpenID Connect qu'un rôle nomme (`backend/capabilities/security/auth/credential/provider/global.md`).
