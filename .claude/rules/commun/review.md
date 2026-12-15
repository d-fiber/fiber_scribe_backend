# Juger — la dernière porte avant le commit

Le travail est écrit, il a tourné. Reste la question qu'on saute presque toujours : **est-ce que
c'est bien fait ?** Pas « est-ce que ça marche » — ça, c'est `test.md`, et c'est déjà répondu.

Un commit est difficile à défaire ; un jugement porté trois minutes plus tôt ne coûte rien.

## La posture : chercher le défaut, pas la confirmation

On relit en cherchant ce qui cloche, comme si le travail venait de quelqu'un d'autre et qu'on
devait le refuser. Deux réflexes le rendent honnête :

- **noter avant de résumer.** Une fois qu'on a écrit un compte rendu affirmatif, on le défend ;
- **nommer le point le plus faible du travail.** Il y en a toujours un. Ne pas pouvoir le nommer
  veut dire qu'on n'a pas regardé.

## Cinq critères, deux points chacun

Chacun se note **0, 1 ou 2**. Pas de demi-point : c'est une façon de ne pas trancher.

### 1. Ça répond à ce qui a été demandé

- Est-ce que je livre ce qui a été demandé, ou ce que j'ai eu envie de faire à la place ?
- Ai-je rétréci la demande en silence parce qu'une partie était pénible ? Élargi de mon propre
  chef ? Laissé une partie en plan sans le dire ?
- L'approche s'appuie-t-elle sur quelque chose de vérifié, ou sur ce que je croyais savoir en
  commençant ?

`2` tout y est, l'approche est fondée, ce qui a été laissé de côté est nommé · `1` un bout a été
rogné ou ajouté sans le dire · `0` je réponds à une autre question.

### 2. Ça tourne, et je l'ai vu tourner

- Est-ce que j'ai exécuté ce que je viens d'écrire, ou est-ce que je le déduis du code ?
- Les cas de refus, d'entrée vide, d'absence : essayés ?
- Le rayon d'impact est-il couvert — appelants, sorties produites, ce qui l'exerçait déjà ?
- Un test était-il nécessaire, et l'ai-je écrit ?

`2` exécuté, cas limites compris, impact vérifié · `1` le chemin nominal seulement · `0` rien n'a
tourné.

### 3. Ça tient dans le dépôt

- Les conventions sont-elles respectées, y compris celles que rien ne vérifie automatiquement ?
- Chaque déclaration dit-elle pourquoi s'en servir, à quoi elle sert et comment l'appeler,
  et ce qu'aucune déclaration ne porte seule est-il dans la documentation interne ?
- La documentation qui décrit ce code dit-elle encore la vérité ?
- Est-ce que ça ressemble au code d'à côté — nommage, découpage, façon de nommer les erreurs ?

`2` indiscernable du reste, doc à jour · `1` conforme mais doc en retard · `0` ça jure, ou ça
enfreint une règle explicite.

### 4. C'est la forme la plus simple qui marche

- Qu'est-ce que je peux retirer sans rien perdre ?
- Une fonction fait-elle le travail pour lequel elle est nommée, et une classe n'expose-t-elle que
  ce que son nom justifie ? `code.md` détaille ce qui se juge ici.
- Une abstraction pour un seul usage, une option que personne ne passera, une couche qui ne fait
  que transmettre ?
- Ai-je dupliqué quelque chose qui existait déjà ?
- Reste-t-il de l'échafaudage — code mort, essai oublié, fichier temporaire, dossier de test ?

`2` rien à retirer sans casser quelque chose · `1` du gras identifiable · `0` la solution est plus
compliquée que le problème.

### 5. Ce que j'en dis est vrai

- Chaque chose que j'affirme avoir vérifiée, l'ai-je vraiment lancée ?
- Est-ce que j'annonce vert quelque chose que je n'ai pas vu vert ?
- Les limites et ce qui reste à faire sont-ils dits, ou noyés ?
- Ai-je employé « ça devrait marcher » quelque part ?

`2` le compte rendu et la réalité coïncident · `1` exact mais optimiste, une réserve manque · `0`
j'annonce une vérification que je n'ai pas faite.

## Les vetos — la note ne les rachète pas

Une moyenne peut cacher un défaut fatal. Ces cas imposent la réécriture même à 9 :

- quelque chose n'a jamais été exécuté ;
- une affirmation est invérifiée, ou fausse ;
- du travail a été détruit, ou un fichier supprimé sans avoir été regardé avant ;
- un secret, un binaire ou un fichier dérivé s'apprête à partir dans un commit ;
- le changement fait quelque chose qui n'a pas été demandé, sans prévenir ;
- une règle explicite du dépôt est enfreinte en connaissance de cause.

## Rendre la note honnête

Une note qu'on se donne à soi-même monte toute seule. Trois règles la tiennent :

**Un point perdu, un défaut nommé.** On n'enlève pas un point « pour la forme » : on écrit lequel
et pourquoi. À l'inverse, un point perdu sans défaut nommable n'est pas perdu.

**Un `2` se justifie par ce qu'on a fait**, pas par ce qu'on croit. « Ça tourne » vaut `2`
seulement si on peut dire quelle commande a été lancée et ce qu'elle a rendu.

**Arrondir vers le haut, c'est la note du dessous.** Un 8 hésitant est un 7 : le doute compte
contre le travail.

## Sous 8, on récrit

Pas de rustine sur le symptôme : on identifie **quel critère** a coûté les points, on refait cette
partie, puis on renote en entier — une réécriture peut abîmer un critère qui était bon.

Trois passages sous 8 sur **le même critère** ne sont plus un problème d'exécution : c'est
l'approche, ou la demande, qui est mauvaise. On s'arrête et on le dit.

`8` est un plancher, pas une cible. Un `10` existe : c'est un travail dont on a sérieusement
essayé de trouver le défaut sans en trouver.

## À 8 ou plus

On passe à `push.md`. La note ne se met nulle part — elle n'a pas à survivre à la porte qu'elle
vient d'ouvrir. Ce qui survit, c'est ce qu'elle a fait corriger.
