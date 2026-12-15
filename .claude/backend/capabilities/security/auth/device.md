# Les appareils

`device/` porte `DeviceProof`, `Devices` et `DeviceStanding`, scellée, et `RoleDevices` (`Auth.user.devices`).

Le client tire une fois un identifiant d'appareil et le garde ; il n'est pas une preuve.
Le seul secret est **le jeton de confiance** que le serveur délivre à chaque connexion
réussie, comparé en temps constant à son SHA-256 en base. La confiance dure **sept jours**
sans connexion, renouvelée à chacune, avec un jeton neuf : le client garde le dernier
(`SessionTokens.deviceToken`).

Un identifiant connu présenté sans le bon jeton est journalisé à part, sans valeur :
quelqu'un a repris l'identifiant d'un appareil connu. Il reçoit un défi, comme un appareil
inconnu. Chaque opération sur les appareils vérifie le rôle du compte visé : les appareils
de tous les rôles partagent une table, et sans ce contrôle une route d'un rôle pourrait
lister et éjecter les appareils de n'importe qui. Éjecter un appareil ferme les sessions
que son compte y a ouvertes, et seulement celles-là : `Sessions.revokeDevice` prend le
compte avec l'appareil, si bien qu'une route qui passe l'identifiant d'appareil envoyé
par son appelant ne ferme jamais les sessions d'un autre compte, et un appareil d'un autre
compte reste en place avec ses sessions (test « leaves the sessions on the device of
another account open when asked to remove it »). `Device`, publié, porte le condensat de son jeton dans `tokenHash`, une
colonne secrète que son `toJson` n'écrit pas.
