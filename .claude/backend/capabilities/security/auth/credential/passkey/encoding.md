# La clé d'une passkey

`credential/passkey/encoding/` porte `CoseKey`, la clé publique COSE qu'un authentificateur
envoie à l'enregistrement et que `__passkeys__` range telle quelle : ES256 (ECDSA sur P-256
et SHA-256), que toutes les plateformes offrent, et RS256, que Windows Hello emploie
encore. EdDSA n'est pas demandé.

`CoseKey` ne lit rien elle-même : `CoseKey.parse` demande au kit de `scribe/core` l'algorithme
de la clé (`coseKeyAlgorithm`), et `verifies` lui passe la clé, le message et la signature
(`verifyCoseSignature`, `core/kit.md`, « Les passkeys »). Le kit lit le CBOR borné de
WebAuthn, refuse un point hors de la courbe et un module RSA de moins de 2048 bits, et
vérifie la signature, en DER pour ES256 et en bloc brut pour RS256. Le format ne se lit
ainsi qu'à un endroit, sans seconde lecture qui finirait par différer, et un langage à venir
lirait la même table de la même façon.

La clé n'est pas gardée derrière une poignée du kit : elle est relue à chaque connexion
depuis ses octets rangés, ce qui coûte moins qu'une poignée et sa libération pour une clé
d'une centaine d'octets.
