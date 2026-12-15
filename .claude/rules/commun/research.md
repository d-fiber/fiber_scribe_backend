# Chercher

La question à se poser avant d'écrire, c'est est-ce que je sais, ou est-ce que je
crois savoir. Vues de l'intérieur les deux se ressemblent beaucoup, et c'est la
seconde qui coûte cher. Elle se paie plus tard, au moment où le choix qu'elle a fait
prendre est déjà partout dans le code.

Il ne s'agit pas de tout vérifier. Il s'agit de savoir, pour chaque décision qui
engage quelque chose, d'où vient la réponse.

## Où chercher

Il y a trois endroits, et chacun fait autorité sur une question différente. C'est en
posant la question au mauvais endroit qu'on perd le plus de temps.

**Le code dit ce qui est.** Un problème déjà résolu ici a déjà une solution ici, donc
on commence par chercher le symbole, ses appelants, le module voisin qui fait presque
la même chose. On y gagne deux fois, parce qu'on ne réécrit pas ce qui existe et
parce qu'on écrit dans la forme du dépôt. Une solution meilleure dans l'absolu mais
étrangère au code qui l'entoure reste une mauvaise solution.

**La documentation interne dit pourquoi.** Le code montre ce qui est fait, jamais
pourquoi ce n'est pas fait autrement, et c'est là que se trouvent les compromis
assumés, les limites d'un service, les impasses déjà explorées. C'est la source qu'on
saute le plus souvent et celle dont l'oubli coûte le plus, parce qu'elle contient les
décisions déjà tranchées. Défaire un choix sans savoir pourquoi il avait été fait
revient à refaire l'erreur qu'il évitait, et à la découvrir une deuxième fois au même
prix.

**L'extérieur dit ce que fait un outil qu'on n'a pas écrit.** Le comportement réel
d'une dépendance, une spécification, un format, un piège de plateforme, une limite
d'un service. On ne sort pas pour trancher une décision de conception interne.
Personne dehors ne connaît la contrainte qui la détermine, et on récupère une réponse
générale à une question qui ne l'était pas.

## Ce qui compte comme preuve

Les trois niveaux qui suivent vont du plus fort au plus faible, et on s'arrête au
premier qui tranche.

Le plus fort est le comportement observé. On lance, on regarde ce qui sort. C'est
aussi souvent le moins cher, puisque cinq minutes d'exécution valent mieux qu'une
heure de lecture.

Vient ensuite la source primaire, c'est-à-dire la documentation officielle de la
version qu'on utilise, la spécification, le code de la dépendance elle-même, son
journal de versions ou ses tickets.

En dernier, une source secondaire dont on peut vérifier ce qu'elle avance : un texte
qui montre le code, qui nomme la version dont il parle, et dont on peut refaire
l'expérience soi-même.

## Ce qui n'en est pas

**Le discours de vente.** Rapide, moderne, robuste, production-ready, best practice.
Ce sont des adjectifs, pas des mesures. Une page qui cherche à convaincre n'a pas à
démontrer, c'est sa fonction.

**La popularité.** Les étoiles, les téléchargements et le fait que tout le monde s'en
serve mesurent la diffusion d'un outil, pas son adéquation à notre problème.

**Un texte sans version ni date.** L'interface dont il parle a pu changer trois fois
depuis, et une réponse qui était juste en son temps ne prévient pas qu'elle a cessé
de l'être.

**Un exemple qui marche ailleurs.** Un extrait de README suppose tout son contexte,
la version, le moteur d'exécution, la plateforme, le mode de compilation.

**Sa propre certitude**, qui est la plus dangereuse parce qu'elle ne ressemble pas à
une source. Une interface dont on est sûr est une interface qu'on n'a pas vérifiée.

**Un texte produit par un modèle**, y compris le mien. C'est une piste, et on la
confirme contre la source primaire avant de s'en servir, jamais dans l'autre sens.

## Vraie en général, fausse ici

Une preuve doit valoir dans notre contexte à nous. Avant de conclure, on la confronte
donc à ce qui nous distingue : la version exacte de l'outil et pas la dernière en
date, le moteur d'exécution et la plateforme, le mode dans lequel on tourne, et les
limites du plan souscrit, qui rendent souvent indisponible ce que la documentation
présente comme acquis.

Une réponse exacte lue dans le mauvais contexte ne se distingue pas d'une réponse
fausse.

## La question qui tranche

Quand on hésite, la bonne question est : qu'est-ce qui me ferait dire que c'est faux ?

Si aucune observation ne pourrait faire changer d'avis, ce n'est pas une décision
technique mais une préférence, et il faut l'annoncer comme telle. La question sert
aussi à trouver quoi essayer, parce que la réponse qu'on lui donne décrit exactement
l'expérience à lancer.

## Décider, puis s'arrêter

Une décision structurante, celle qu'on ne défera pas sans tout toucher, se prend
contre au moins une autre option. On garde ce qui a été écarté et pourquoi, sinon la
même discussion recommence dans six mois avec les mêmes arguments et sans la
conclusion.

Quand rien ne tranche après un temps raisonnable, on choisit l'option réversible
plutôt que la meilleure sur le papier, on écrit l'incertitude et ce qui la lèverait,
et on avance. Continuer au-delà n'est plus de la rigueur, c'est une façon de ne pas
décider.

La preuve qui a fait décider ne vit pas dans le code. Elle part dans la
documentation, avec ce qui a été écarté. Une décision dont la raison n'est écrite
nulle part sera rejugée, et rien ne garantit qu'elle le sera dans le même sens.
