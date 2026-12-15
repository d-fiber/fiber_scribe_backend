# Écrire du code

`comments.md` dit s'il faut un commentaire et ce qu'il doit dire. Ce fichier dit à quoi
ressemble le code autour, parce qu'un commentaire ne rachète pas une fonction qu'on ne
comprend qu'en la lisant deux fois.

Ce qui justifie ce fichier, c'est que le code est lu bien plus souvent qu'il n'est
écrit, et presque toujours par quelqu'un qui cherche autre chose que ce qu'on avait en
tête en l'écrivant. Le lecteur est pressé, il ne connaît pas le contexte, et il n'a que
le source sous les yeux.

« Du code propre » ne veut rien dire tout seul. Ce fichier dit ce qu'on met derrière.

## Le code doit se lire comme si un humain l'avait écrit

Ce n'est pas une question de goût, c'est le même critère que pour la prose : quelqu'un
qui tombe dessus sans rien connaître du contexte doit comprendre en une lecture.

**Le fichier d'à côté fait autorité sur la forme.** Nommage, découpage, façon de
signaler une erreur, ordre des déclarations : on écrit comme le code qui entoure, même
quand on ferait autrement dans un dépôt vide. Une solution meilleure dans l'absolu mais
étrangère au code qu'elle rejoint reste une mauvaise solution, parce que le lecteur
perd plus à changer de convention en cours de fichier qu'il ne gagne à la convention
neuve.

**Ce qui trahit un code produit par une machine.** Aucun n'est une erreur de
compilation, et c'est ce qui les rend faciles à laisser passer.

| Le signe | Ce qu'il dit |
| --- | --- |
| `process`, `handle`, `doWork`, `data`, `result`, `obj` | le nom ne nomme rien, et personne n'a cherché celui qui aurait convenu |
| `Manager`, `Helper`, `Utils`, `Service` posés en suffixe | la classe n'a pas de sujet, elle a une catégorie |
| trois fonctions presque identiques aux noms numérotés | un découpage qu'on a subi, jamais choisi |
| le même bloc de traitement d'erreur recopié dans chaque branche | la répétition passe pour de la rigueur |
| un paramètre que personne ne passe, une option dont personne ne change la valeur | on a construit pour un besoin supposé |
| des abréviations, sauf celles que n'importe qui lit | de la place gagnée contre du temps perdu |
| l'alignement en colonnes des `=` et des commentaires | le premier renommage le casse, et le diff double |
| une bannière de commentaire pour séparer deux sections | le fichier en contient deux, il faut le couper |

**Agréable à l'œil, concrètement.** Une fonction tient sous les yeux sans faire
défiler, et quand elle ne tient pas c'est qu'elle fait plus d'une chose. Une ligne ne
déborde pas de la largeur que le dépôt utilise. Le formateur du langage décide de
l'espacement, et on ne discute pas avec lui. Un fichier se lit de haut en bas, la
surface exportée d'abord et les détails ensuite, pour qu'on puisse s'arrêter dès qu'on
a trouvé ce qu'on cherchait.

## Une fonction fait le travail pour lequel elle est nommée

Le nom est un contrat, et le corps doit le tenir exactement : ni moins, ni plus.

**Le « et » est le test.** Si le nom honnête de la fonction contient un « et », il y a
deux fonctions. `validateAndSave` en fait deux, et l'appelant qui voulait seulement
valider n'a aucun moyen de le dire.

**Un effet de bord non annoncé est un mensonge.** Une fonction qui vérifie n'écrit
rien. Une fonction qui lit ne modifie rien. Une fonction qui rend une valeur ne dépose
pas un fichier au passage. Le jour où quelqu'un l'appelle deux fois pour vérifier deux
entrées, c'est là que le défaut sort, et il ne ressemble pas à sa cause.

**Un seul niveau d'abstraction par fonction.** Celle qui orchestre appelle des étapes
nommées, elle n'ouvre pas un fichier ni ne concatène une requête entre deux appels. Le
mélange se repère à la lecture : le regard descend de trois lignes de vocabulaire
métier à une ligne de plomberie, puis remonte.

**Le nombre de paramètres est une mesure.** Au-delà de trois, il manque un type qui les
regroupe. Un booléen de commutation en paramètre demande deux fonctions nommées, parce
qu'un appel avec `true` en dernière position n'apprend rien à celui qui le lit.

**On extrait pour nommer, pas pour raccourcir.** Une fonction extraite dont le nom
n'apprend rien de plus que son corps a déplacé le problème d'un cran. Le bon signe
qu'il faut extraire, c'est qu'on a un nom à donner.

## Une classe n'expose que ce que son nom justifie

Une classe est un nom, et ses membres sont ce que la chose nommée sait faire ou ce
qu'elle porte. C'est la même règle que pour la fonction, appliquée à une liste de
membres au lieu d'un corps.

`Person` sait `run()`, `sleep()`, `jump()`, et porte un âge et un nom. Elle ne sait pas
envoyer un courriel, ne parle pas à une base de données et ne sait pas se sérialiser en
JSON pour l'API du jour. Ces trois choses existent, elles appartiennent simplement à
autre chose.

**Le test tient en deux lectures.** On lit le nom de la classe, puis la liste de ses
membres. Un membre qui surprend appartient à une autre classe. Quand plus aucun nom ne
couvre la liste entière, la classe en contient deux, et il faut la couper avant qu'un
troisième sujet arrive.

**Un accesseur existe parce que l'état qu'il expose appartient à la chose.** Un getter
et un setter par champ, posés par réflexe, transforment la classe en sac de données :
la logique qui devait vivre dedans se retrouve dispersée chez tous les appelants,
chacun avec sa version. La question n'est pas « comment lire ce champ » mais «
qu'est-ce que l'appelant veut faire », et souvent la réponse est une méthode de plus et
un accesseur de moins.

**L'état se ferme par défaut.** Champs privés, valeurs non modifiables quand rien
n'exige le contraire, et un objet valide dès sa construction plutôt qu'un objet qu'il
faut initialiser en trois appels dans le bon ordre.

**Une classe sans état n'est pas une classe.** Dans un langage qui a des fonctions de
premier plan, un ensemble de fonctions se range dans un module. Les emballer dans une
classe qu'on n'instancie jamais n'ajoute qu'un préfixe à écrire.

## Les mécanismes du langage servent quand le problème les demande

Un langage a déjà résolu une partie du problème, et sa solution est vérifiée par le
compilateur alors que la nôtre ne l'est pas.

**Le polymorphisme remplace le test sur un type.** Un `switch` sur un champ qui dit de
quelle sorte est l'objet est un polymorphisme écrit à la main : il faut penser à
compléter chaque `switch` du dépôt à chaque nouvelle sorte, et rien ne le rappelle. Une
interface déplace ce rappel dans le compilateur, qui refuse l'implémentation
incomplète.

**On hérite pour être substituable, jamais pour économiser des lignes.** Une
sous-classe promet qu'on peut la passer partout où la classe mère est attendue, et ce
qui casse cette promesse casse du code qu'on ne relit pas. Hériter pour récupérer trois
méthodes utiles crée un lien qu'on paiera au premier changement de la mère. Quand le
besoin est de partager du code, c'est la composition.

**Pas de hiérarchie pour une seule implémentation.** Une interface avec un implémenteur
et un appelant est une indirection à traverser à chaque lecture, pour une souplesse
dont personne ne se sert. Elle se justifie quand plusieurs choses sont réellement
interchangeables, ou quand la frontière sert à isoler ce qu'on ne contrôle pas.

**Un type plutôt qu'un contrôle à l'exécution.** Une chaîne qui porte une convention se
vérifie partout où elle passe et se rate une fois sur dix. Un type qui rend l'état
incorrect impossible à écrire se vérifie une seule fois, à la construction. Même
raisonnement pour les erreurs : le mécanisme du langage, et pas un code de retour
maison que la moitié des appelants ignoreront.

## Le troisième usage monte dans le code partagé

C'est la règle qui demande le plus de discipline, parce qu'elle se joue au moment où on
est pressé.

**Deux usages, on regarde. Trois, on partage.** Le premier doublon peut être une
coïncidence, et une mauvaise abstraction coûte plus cher qu'une duplication : elle se
paie à chaque lecture et se défait mal. Au troisième, ce n'est plus une coïncidence.

**Une fonction que deux zones utilisent ne vit dans aucune des deux.** La laisser chez
l'une fait de cette zone une dépendance de l'autre, pour une seule fonction, et le lien
qui en résulte n'a aucune raison d'être. Elle remonte dans l'endroit que le projet
déclare pour le code partagé, et les deux appelants l'importent de là.

**Ce qui monte perd son contexte d'origine.** Une fonction partagée ne sait pas qui
l'appelle. Si elle a besoin d'un paramètre pour distinguer ses appelants, elle n'est
pas partageable : ce sont deux fonctions qui se ressemblent, et les fusionner produit
un corps que chaque nouvel appelant élargit d'une branche.

**La ressemblance du texte n'est pas le critère, la raison de changer l'est.** Deux
blocs identiques aujourd'hui qui évolueront pour deux raisons différentes ne se
fusionnent pas. C'est la question à poser : est-ce que ces deux endroits changeront
ensemble ? Si la réponse est non, ce sont deux choses qui se ressemblent, et la
ressemblance est un accident.

**Le partagé ne connaît jamais ses utilisateurs.** Les dépendances vont du particulier
vers le général, et un import qui repart du partagé vers celui qui l'utilise annonce
que le découpage est faux.

**Un endroit partagé n'est pas un dépotoir.** On range par sujet, jamais par nature :
un fichier pour le temps, un pour l'adresse, un pour la monnaie, et pas un fichier
d'outils, d'aides ou de divers. Un nom qui ne dit pas ce qu'il contient devient
l'endroit où l'on pose ce qu'on ne veut pas classer, puis l'endroit où l'on ne trouve
plus rien.

## On découpe en fichiers, mais pas en miettes

**Un fichier a un sujet, et son nom le dit.** Quand il faut deux mots reliés par un «
et » pour dire ce qu'il contient, il en contient deux. Trois signes le confirment : on
fait défiler pour retrouver une déclaration qu'on vient de lire, deux travaux sans
rapport touchent le même fichier, et la liste des imports en tête mêle deux mondes.

**Ce qui change ensemble reste ensemble.** Un type et les fonctions qui le manipulent,
un cas et ses variantes. Couper au milieu d'un sujet oblige à ouvrir deux fichiers pour
comprendre un seul mécanisme, et à en modifier deux pour un seul changement.

**Un fichier par déclaration coûte plus qu'il ne rapporte.** Vingt fichiers de six
lignes demandent vingt ouvertures et vingt imports pour lire ce qu'un fichier montrait
d'un coup.

## Écrire pour dans six mois

**Le lecteur de dans six mois est presque toujours soi**, et il aura tout oublié du
raisonnement du jour. C'est lui qu'on sert en nommant correctement maintenant, parce
que c'est le seul moment où l'on connaît l'intention.

**Préparer l'avenir, ce n'est pas le deviner.** Un point d'extension que personne
n'implémente, une option que personne ne passe, une couche qui ne fait que transmettre
: tout ça est du poids posé pour un besoin imaginé, et le besoin réel arrive rarement à
l'endroit prévu. Ce qui se change facilement vaut mieux que ce qui a déjà été tordu
pour un cas hypothétique, et en cas de doute on prend l'option réversible.

**On laisse le passage en meilleur état qu'on l'a trouvé.** Un nom qui a cessé d'être
vrai se corrige, du code mort se retire, un doublon qui vient d'atteindre son troisième
usage monte. Sans transformer le passage en refonte : ce qui n'a rien à voir avec le
travail du jour part dans un autre commit, et `push.md` dit comment.

## Ce que juge la relecture

Le critère 4 de `review.md`, la forme la plus simple qui marche, est celui que ce
fichier alimente. Les questions qu'il pose sont les mêmes prises par l'autre bout :
qu'est-ce qu'on peut retirer sans rien perdre, quelle abstraction ne sert qu'une fois,
quel doublon a été laissé.
