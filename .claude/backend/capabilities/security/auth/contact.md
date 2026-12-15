# L'adresse qu'un code prouve

`contact/` porte une seule hiérarchie, scellée.

Quatre flux envoient un code à une adresse : la connexion et l'inscription sans mot de
passe, le changement d'adresse et la nouvelle preuve d'une session. Ils font les mêmes
étapes, et ne diffèrent que par l'adresse. `contact/contact.dart` déclare donc une classe
scellée, `Contact`, et ses deux cas, `EmailContact` (`Contact.email`) et `PhoneContact`
(`Contact.phone`), dans deux fichiers `part`. Chaque cas répond à chaque étape :
- la forme d'une adresse (`normalize`, qui pour un téléphone applique les préfixes du rôle) ;
- le compte qui la tient dans le rôle (`holder`), sa colonne, sa date de preuve, et la
  façon de la marquer prouvée (`markProven`) ou de la remplacer (`replace`) ;
- les buts de ses codes (`signInPurpose`, `signUpPurpose`, `changePurpose`) ;
- ses limites (`callerLimit`, `limitsOf`, où le téléphone ajoute le budget horaire des SMS) ;
- ce qui transporte le code (`deliver`, par `AuthMessages`, qui lève une `StateError`
  quand ni le courriel ni les SMS ne sont ouverts) ;
- l'avis d'un changement et les jetons qu'il rend caducs (`outdatedByChange`, ceux qu'a
  reçus l'ancienne adresse de courriel).

`Contact.provedBy` retrouve le contact d'un code d'après son but, et `Contact.reaching`
celui qui joint un compte : son courriel, ou son téléphone s'il n'en a pas. Une énumération
avec un `switch` à chaque étape est écartée : chaque flux répéterait les mêmes aiguillages,
et un troisième contact demanderait de les retrouver tous, alors qu'un cas de plus de la
classe scellée est refusé par le compilateur tant qu'il ne répond pas à chaque étape.

Un changement d'adresse compte, en plus de la limite de trois changements par heure du
compte, les limites de l'adresse visée, comme un code de connexion : celles d'un numéro et
le budget des SMS pour un téléphone, celle de la boîte visée pour un courriel.
