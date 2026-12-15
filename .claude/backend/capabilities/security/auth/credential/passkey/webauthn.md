# La vérification WebAuthn

`credential/passkey/webauthn/` porte `WebAuthn`, `AuthenticatorData`, `PasskeyResponse`
(la réponse d'un navigateur, lue et bornée) et `passkeyDomainOf`, qui lit le domaine et les
origines des passkeys dans l'environnement : `PASSKEY_RP_ID`, ou l'hôte de `PUBLIC_URL`, et
`PASSKEY_ORIGINS`, ou l'origine de `PUBLIC_URL`. Un domaine qui n'est pas un nom d'hôte, ou
une origine qui n'est ni sur lui ni dessous, ou en http hors de cette machine, arrête le
démarrage : un navigateur refuse une passkey d'un domaine où la page n'est pas, et une
passkey en http ne prouve rien.

- **`credential/passkey/webauthn/webauthn.dart`** vérifie les données client (le type, le défi, une origine
  de `PASSKEY_ORIGINS`, pas d'appel depuis une autre origine) et les données de
  l'authentificateur (l'empreinte du domaine, la présence **et la vérification** de
  l'utilisateur). Aucune attestation n'est demandée ni vérifiée : savoir quel modèle a
  fait une passkey ne sert pas ici, et vérifier les chaînes de chaque fabricant ferait
  confiance à leurs racines pour rien de plus.

`WebAuthn` et `AuthenticatorData` sont une API sur le kit de `scribe/core`, qui lit et
vérifie (`RelyingParty`, `webAuthnAttestedData`, `core/kit.md`, « Les passkeys ») :
`WebAuthn` tient la poignée du domaine et des origines, ouverte une fois par le runtime de
`auth`, et `AuthenticatorData` rend en base64url l'identifiant et la clé que le kit rend en
octets, comme `__passkeys__` les range. Les bornes de `WebAuthn` (`maxClientData`,
`maxAuthenticatorData`, `maxCredentialId`) restent en Dart pour `PasskeyResponse`, qui borne
la réponse avant de la décoder, et le kit tient les mêmes.
