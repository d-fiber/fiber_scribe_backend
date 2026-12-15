# Les primitives cryptographiques

`crypto/` porte les primitives sans état que plusieurs familles de `auth` partagent : les
condensats et les HMAC (`digests.dart`, avec `deriveKey`, HKDF-SHA256 de la RFC 5869, qui
dérive une clé par usage d'un secret de l'environnement), et `SealedBox`, qui scelle en
AES-256-GCM sous une clé dérivée de `TOKEN_SECRET`, avec un nonce aléatoire et un contexte
pour données associées : le secret d'une application d'authentification et le jeton de
rafraîchissement d'Apple, liés à leur compte, si bien qu'un chiffré recopié sur la ligne
d'un autre compte ne s'ouvre pas. Les encodages sont dans `encoding/` (`backend/capabilities/security/auth/crypto/encoding.md`),
les clés asymétriques dans `key/` (`backend/capabilities/security/auth/crypto/key.md`).
