# Les mots de passe

`credential/password/` porte `PasswordHasher`, `BreachedPasswords`,
`isAcceptablePassword`, `Passwords` (`Auth.user.passwords`, la réinitialisation et le
changement) et `signInWithPassword` (`password_sign_in.dart`), le travail de
`SignIn.password`.

## L'ordre d'une connexion par mot de passe

1. **le limiteur de l'appelant**, dix tentatives par minute et par adresse IP ;
2. **le limiteur de la personne visée**, indexé sur le SHA-256 de l'adresse, qui compte la
   tentative avant que le mot de passe soit vérifié : des tentatives envoyées toutes à la
   fois ne vérifient que dix mots de passe par quart d'heure, et la onzième est refusée
   avant même d'être vérifiée (`backend/capabilities/security/auth/limits.md`) ;
3. **le compte et son mot de passe**, vérifié même pour une adresse inconnue, contre un
   condensat leurre, pour que les deux cas prennent le même temps. Le compte est cherché
   dans le rôle de la connexion : un compte d'un autre rôle n'est jamais trouvé, et rend le
   même `invalidCredentials` qu'une adresse inconnue. Un échec, quel qu'il soit, reste
   compté sur le limiteur de la personne visée ; une connexion réussie lui rend sa
   tentative (`RateLimiter.refundPort`), si bien qu'elle ne lui coûte rien ;
4. **le rehachage**, quand le condensat a été fait avec d'autres paramètres ;
5. **le bannissement**, puis la condition du rôle ;
6. **le second facteur** : un compte qui a une application d'authentification reçoit
   `MfaRequired`, un compte sans application d'un rôle `requireMfa` reçoit
   `MfaEnrollmentRequired` (`backend/capabilities/security/auth/credential/mfa.md`, « La double authentification »), et le défi de l'étape
   suivante n'a plus lieu ;
7. **le défi** : un appareil sans la confiance du compte reçoit un code, pas une session,
   dans la limite de cinq codes par heure et par compte ;
8. **la confiance de l'appareil**, renouvelée avec un jeton neuf, et la session, après
   laquelle le bannissement est relu : un bannissement écrit pendant la connexion, après
   l'étape 5, ferme la session qu'elle vient d'ouvrir et la connexion rend `banned`. Un
   bannissement écrit sa ligne puis ferme les sessions du compte, donc la relecture le
   voit, ou bien il ferme cette session après elle ; sans elle, une connexion passée par
   l'étape 5 juste avant garderait une session que le bannissement ne verrait pas (test
   « refuses a sign-in banned while under way, and leaves it no session »).

Ce que la connexion sait déjà de l'appareil décide de la suite (`DeviceCheck` de
`session/session_opening.dart`) : un mot de passe prouve la personne mais pas l'appareil,
qui reçoit un défi ; Google et Apple sautent le défi, le fournisseur ayant prouvé la
personne avec ses propres contrôles ; un code confirmé depuis cet appareil le prouve, et
rien de plus n'est demandé. **Un appareil inconnu qui ouvre une session sans code** (Google,
Apple, un rôle `trustNewDevices`, ou un compte sans adresse où aucun code ne peut partir)
envoie au titulaire l'avis `newDevice`, avec l'adresse IP et le `User-Agent` de la requête :
un mot de passe ou un compte Google volé se remarque ainsi, sans rien bloquer.

## Le hachage et les fuites

**Argon2id**, avec les paramètres minimaux de l'OWASP : 19 Mio de mémoire, deux passes,
une voie. Le kit de `scribe/core` hache, en Rust par le crate `argon2` (`core/kit.md`), plus
vite que Dart : 31,5 ms par condensat sur
un Mac à puce Apple (relevé du 2026-10-19, bibliothèque en release), quand le meilleur
paquet Dart mesuré sur la même machine, `hashlib` 2.4.2, en prenait 46 en Dart compilé,
`cryptography` 83 et `pointycastle` 108 ; bcrypt au coût 12 prenait 455 ms. Chaque condensat tourne dans un isolat de courte durée, pour ne
pas faire attendre les requêtes qui partagent la boucle, et quatre au plus tournent en même
temps, ce qui borne la mémoire qu'une rafale de connexions peut prendre. Soixante-quatre
au plus attendent leur tour (`maxWaiting`), environ une seconde d'attente ; au-delà, le
hachage ou la vérification lève un `Refusal.unavailable`, qu'une route rend en 503 avec
`Retry-After: 1`. Une file sans borne garderait chaque requête acceptée pendant un afflux,
mot de passe en mémoire compris, pour répondre à toutes trop tard. Un refus de la file
laisse compté l'essai que la limite de la personne visée a déjà pris, comme toute panne
pendant la vérification.

Le texte stocké est la chaîne PHC, qui porte ses paramètres : en relever un rehache chaque
mot de passe à sa prochaine connexion sans casser les autres. Le kit ne lit qu'une chaîne
d'une seule voie, de la version 19, de 256 Mio de mémoire et dix passes au plus, un sel de
11 à 64 caractères et un condensat de 22 à 86, et compare le résultat en temps constant
(`engine_kit::same_bytes`) ; une chaîne mal formée répond faux après avoir pris son tour
dans la file comme une autre, sans rien hacher. Les paramètres d'une chaîne décident de
la mémoire et du temps de sa vérification : sans borne, une seule ligne écrite avec
`m=9999999` ferait allouer près de 10 Gio à chaque essai de son mot de passe, et quelques
connexions à la fois arrêteraient le processus. 256 Mio font treize fois les 19 Mio de
l'OWASP ; le kit refuse aussi de hacher au-delà, pour qu'un serveur n'écrive jamais une
chaîne qu'il ne vérifierait pas. Un mot de passe fait de 8 à 128 caractères, sans
autre règle, comme le conseille la NIST SP 800-63B. `AuthCapability.open(hasher:)` prend un
autre hacheur ; les tests en passent un aux paramètres bas, et le serveur généré n'en passe
aucun.

**Un rôle qui appelle `..rejectBreachedPasswords()` refuse un mot de passe présent dans une
fuite**, comme la même norme le demande pour un nouveau mot de passe : à l'inscription, à
la réinitialisation, au changement et à `set`, qui rendent `breachedPassword`. La
vérification (`credential/password/breached_passwords.dart`) interroge Pwned Passwords, l'API de
Have I Been Pwned, en k-anonymat : seuls les cinq premiers caractères du SHA-1 du mot de
passe sortent du serveur, la réponse liste les centaines de suffixes connus sous ce
préfixe, et le serveur y cherche le sien. La requête demande `Add-Padding`, si bien que la
réponse porte des suffixes factices, comptés zéro, et que sa taille ne dit rien. Un
service qui ne répond pas en trois secondes laisse passer le mot de passe et l'écrit au
journal sous `leaked password check skipped` : c'est l'exception assumée à « ce qui
protège ferme en cas de doute », puisque la vérification est une règle sur un nouveau mot
de passe et pas la preuve d'une identité, et qu'une panne d'un tiers ne doit pas arrêter
toutes les inscriptions. Le réglage est facultatif parce qu'il fait sortir une requête vers
un service tiers ; une réinitialisation refusée pour ce motif ne dépense pas le lien, si
bien que son titulaire en choisit un autre. `AuthCapability.breachRange`, réservé aux
tests, pointe la vérification vers une page locale.
