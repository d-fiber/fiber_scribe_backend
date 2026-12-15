# Les encodages

`crypto/encoding/` porte `base32.dart`, l'alphabet de la RFC 4648 sans remplissage, celui
que les applications d'authentification lisent dans une adresse `otpauth://` et que les
codes de secours emploient, vérifié contre les vecteurs de la RFC ; et `base64_url.dart`,
le base64url sans remplissage que portent les jetons JWT, les défis et les réponses
WebAuthn, et le nonce d'un fournisseur.
