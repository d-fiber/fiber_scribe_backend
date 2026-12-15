# Les clés asymétriques

`crypto/key/` porte `Es256PrivateKey`, la clé `.p8` d'Apple : le kit de `scribe/core` en tient
la clé et signe en ECDSA sur P-256 de façon
déterministe (RFC 6979, `Es256Signer`, `core/kit.md`). Les clés publiques qui vérifient,
celles des fournisseurs et celles des passkeys, vivent dans le kit, qui les lit
(`core/kit.md`, « Les jetons signés » et « Les passkeys »).
