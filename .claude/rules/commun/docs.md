# Documenter

`comments.md` dit ce que porte le commentaire d'une déclaration : pourquoi s'en servir, à
quoi elle sert, comment s'en servir. Ce fichier dit où va ce qu'aucune déclaration ne
porte seule, une décision qui traverse plusieurs fichiers, ce qui a été écarté, un état
d'infrastructure, et comment ça s'écrit.

La documentation interne est le seul endroit où vit le contexte d'une décision. Quand
elle n'est pas publiée, ce qui est le cas le plus courant, elle peut décrire des
compromis, des limites de prestataires et des états d'infrastructure qu'on n'écrirait
pas dans un fichier destiné à sortir du dépôt.

## La doc décrit le présent

C'est la règle dont tout le reste découle. Un fichier de documentation dit ce qui est
vrai aujourd'hui, et rien d'autre. Il ne raconte pas comment on en est arrivé là.

Quand une décision change, on ne pose pas la nouvelle version sous l'ancienne avec une
date. On récrit le bloc concerné pour qu'il décrive le nouvel état, et l'ancien texte
disparaît. Quelqu'un qui ouvre le fichier doit lire l'état actuel du système sans
pouvoir deviner qu'il a changé la veille.

Voilà la forme que ça prend quand la règle n'est pas tenue :

```md
## Intégration continue (2026-08-10)

Le workflow s'exécute à chaque push et à chaque pull request. Le job principal
tourne en quatre temps ...

Ajouté le 2026-08-14 : jusque-là la CI ne lançait que la dernière étape. Jusqu'ici
rien n'exécutait automatiquement les tests, la suite était verte parce que
quelqu'un pensait à la lancer.
```

Trois choses ne vont pas. Le titre porte une date qui ne décrit rien du mécanisme. Le
dernier paragraphe raconte un changement au lieu de décrire un état. Et le lecteur doit
lire les deux versions pour comprendre laquelle est vraie, alors que seule la seconde
l'est.

Ce qui reste après réécriture, c'est la section sans sa date et sans son dernier
paragraphe. Les quatre étapes décrivent la CI telle qu'elle tourne, ce qui suffit. Si
le fait que la suite ne tournait pas automatiquement avait encore une conséquence
aujourd'hui, elle s'écrirait au présent, comme une propriété du système et pas comme un
épisode.

L'historique existe déjà, et il est ailleurs. Les commits disent quand et par qui, et
`git log -p` sur un chemin donne l'enchaînement complet. La documentation n'a pas à le
doubler, et un doublon qui vieillit moins bien que l'original ne rend service à
personne.

## Les mots qui trahissent un historique

Ils sont faciles à repérer, et leur présence signale presque toujours qu'un bloc a été
complété au lieu d'être récrit : désormais, maintenant, auparavant, anciennement, à
partir de, depuis la version, a été remplacé par, on utilisait, suite à.

Une date suit la même règle, avec une exception. Elle n'a rien à faire dans la
description d'un mécanisme. Elle est en revanche légitime quand elle date un relevé
qu'il faudra refaire, comme l'état d'une infrastructure, une clé qui expire ou une
limite de plan constatée un jour donné. Là, la date fait partie du fait, parce qu'elle
dit à partir de quand il faut se méfier.

## Ce qui a été écarté n'est pas de l'historique

`research.md` demande de garder ce qui a été écarté et pourquoi, sinon la même
discussion recommence dans six mois avec les mêmes arguments et sans la conclusion. Ça
n'entre pas en conflit avec la règle du présent, à condition de l'écrire au présent.

Une option écartée est une propriété du système tel qu'il est aujourd'hui, pas un
épisode de son passé. « Le compteur local n'est pas utilisé, parce qu'il vit dans un
seul worker et que la limite effective se trouverait multipliée par le nombre de
répliques » est une phrase au présent, qui reste vraie tant que le choix tient. « On
utilisait un compteur local, on est passé à un compteur partagé » est un récit, qui
commence à vieillir le jour où on l'écrit.

La différence tient à ce qu'on décrit : la raison du choix actuel, jamais le mouvement
qui y a mené.

## Où va quoi

La documentation suit l'arborescence du code, racine par racine. Un dossier de code qui
a plusieurs sous-dossiers reçoit un dossier de doc avec un fichier d'entrée et un
fichier par sous-dossier direct. Un dossier sans sous-dossier reçoit un seul fichier
plat.

Le fichier d'entrée d'un dossier dit quels fichiers ouvrir selon la tâche, et c'est lui
qu'on lit en premier.

Quand un projet est construit sur un socle partagé, rien de spécifique au projet ne
remonte dans la documentation du socle, et rien de générique ne redescend dans celle du
projet.

## Mettre la doc à jour

Ça se fait dans le même mouvement que la modification du code, jamais dans une passe
séparée qu'on remet à plus tard.

On liste d'abord ce qui a bougé.

```
git diff --name-only HEAD
git status --short --untracked-files=all
```

Pour chaque fichier modifié, on cherche le fichier de documentation qui lui correspond
en suivant l'arborescence, ou par l'index du projet quand le chemin ne suffit pas.

Ensuite, et c'est le point qui compte, on lit le fichier de documentation en entier
avant d'y toucher. On ne peut pas récrire un bloc qu'on n'a pas lu, et c'est en lisant
le reste qu'on s'aperçoit que le changement du jour invalide un paragraphe situé trois
sections plus loin.

Puis on récrit les blocs touchés. Chirurgical à l'échelle du fichier, complet à
l'échelle du bloc : on ne refait pas un fichier de trois cents lignes parce qu'une
table a gagné une colonne, mais le paragraphe qui parle de cette table est récrit
entièrement plutôt que rapiécé.

Enfin on dit ce qui a été mis à jour, et ce qui n'en avait pas besoin.

## Les cas qui se ratent

**Le code disparaît, la doc reste.** Un module supprimé emporte son fichier de
documentation, et la ligne qui le nommait dans l'index et dans le fichier d'entrée du
dossier parent. Une doc qui décrit du code inexistant est pire qu'une doc absente,
parce qu'on la croit.

**Le code déménage, les chemins de la doc pointent dans le vide.** La documentation
cite des chemins de fichiers en permanence, et un renommage de dossier les casse tous
en silence.

**Un fichier neuf n'a aucun correspondant.** Ça veut dire qu'il faut créer le fichier
de documentation, pas que la règle ne s'applique pas.

**Le changement traverse deux racines.** Un module qui touche à son contrat, à du code
généré depuis ce contrat et à un type partagé se documente là où la décision a été
prise, avec un renvoi depuis les autres. Pas trois copies qui finiront par diverger.

## Comment ça s'écrit

Dans la langue de travail de l'équipe, alors que ce qui vit dans le source reste en
anglais.

Les règles d'écriture de `comments.md` valent ici aussi. Des phrases normales avec un
sujet et un verbe, pas de tiret employé comme liant, pas d'emoji, pas de vocabulaire de
brochure, et surtout la chose réelle plutôt que la formule abstraite. Le service qui se
comporte mal se nomme, le quota se chiffre, la limite se cite.

Un tableau quand le contenu est vraiment tabulaire, de la prose sinon. Un tableau dont
les cellules contiennent des phrases entières est une liste déguisée, et il se lit
moins bien que la liste.
