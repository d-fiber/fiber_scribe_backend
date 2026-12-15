# Tester

Écrire n'est pas finir. Un changement est fini quand il a tourné, pas quand il a
l'air juste, et « ça devrait marcher » n'est pas un état, c'est une hypothèse.

Cette règle vient avant l'écriture des tests et ne s'y substitue pas. Exécuter est
obligatoire, écrire un test est une décision.

## Les trois vérifications

Elles vont de la moins chère à la plus lente, et on ne saute pas la troisième sous
prétexte que les deux premières sont vertes.

La première est que ça compile et que ça analyse. C'est le contrôle le plus bête et
le plus rentable, parce qu'un analyseur strict attrape ce qu'aucune relecture
attentive n'attrape.

La deuxième est que la suite existante passe. Elle ne dit rien de ce qu'on vient
d'écrire, elle dit seulement qu'on n'a rien cassé d'autre.

La troisième est que le chemin qu'on vient d'écrire soit exercé pour de vrai. C'est
celle qu'on saute, et c'est la seule qui parle du travail du jour.

## Exercer, ce n'est pas relire

Relire son propre diff ne prouve rien, parce qu'on y relit ce qu'on avait l'intention
d'écrire. Il faut passer par le point d'entrée réel, avec de vraies entrées.

Pour une commande, on la lance, avec et sans ses options, et sur les cas où elle doit
refuser. Un refus qui ne refuse pas est un bug complet. Pour une fonction, on
l'appelle, depuis un test ou depuis un point d'entrée. Pour un correctif, on
reproduit le défaut, on vérifie qu'il est bien là, on applique, et on vérifie qu'il
tombe, dans cet ordre : un correctif appliqué à un bug jamais reproduit corrige une
hypothèse. Pour une sortie, qu'il s'agisse d'un fichier généré, d'un rendu ou d'un
message, on regarde le résultat produit et pas le code qui le produit.

Le cas non passant compte autant que le cas passant. Entrée vide, fichier absent,
option incompatible, terminal qui ne répond pas : c'est là que le code neuf casse, et
jamais sur l'exemple qu'on avait en tête en l'écrivant.

## Tout ce que la modification touche doit répondre

La question n'est pas de savoir si la nouveauté marche, c'est de savoir si tout ce
qui dépendait de ce qu'on a changé marche encore. Les deux ont des réponses
différentes.

Le rayon d'impact s'établit, il ne se devine pas. Il faut regarder qui appelle le
symbole modifié, ce qui est produit à partir de lui, ce qui le lit sans l'appeler
comme une configuration, un gabarit ou un contrat entre deux composants, et ce qui
l'exerçait déjà sans avoir été relancé depuis.

Renommer, déplacer et extraire sont les cas les plus traîtres. Le compilateur en
attrape une partie et laisse passer tout ce qui transite par une chaîne de
caractères, un chemin de fichier ou de la réflexion.

## Quand écrire un test

Quand son absence laisserait le problème revenir.

Un défaut trouvé en demande un, et il s'écrit avant le correctif, en échouant sans
lui. Une règle, un refus ou une limite en demandent un aussi, parce que ces chemins
ne sont jamais parcourus par l'usage normal et que rien ne signalera le jour où ils
cesseront de fonctionner. Une fonction pure à branches offre le meilleur rapport qui
existe, beaucoup de cas pour très peu de mise en place. Et un comportement qu'on
vient de décider mérite un test, qui empêche la décision d'être défaite par accident.

Il n'en faut pas quand l'exécution suffit à tout dire : un renommage que le
compilateur vérifie entièrement, un changement de texte, un déplacement sans
changement de comportement, un réglage d'outillage.

En cas de doute, la question est de savoir ce qui préviendra si ça casse dans six
mois. Quand la réponse est personne, le test se justifie.

## Un test se lit sans commentaire

Un fichier de test n'en porte aucun, et `comments.md` dit pourquoi : ce qu'on aurait
écrit en commentaire n'apparaît pas quand la suite est rouge, alors que le nom du cas
et le message d'assertion, si. Une mise en place qui demande une explication demande
en réalité une fonction de préparation nommée, ou une constante nommée à la place du
littéral qu'on allait commenter.

## Un test qui ne peut pas échouer ne teste rien

On le voit rouge avant de le voir vert. Un test écrit après le correctif et qui passe
du premier coup n'a rien démontré, et il peut très bien ne rien vérifier du tout.

Écrit après coup, il a aussi tendance à épouser le comportement observé plutôt que le
comportement voulu, bug compris, parce qu'on recopie la sortie dans l'attendu.
L'attendu se décide avant de regarder le résultat.

## Trois façons de mentir sans le vouloir

Dire que les tests passent sans les avoir lancés est la plus fréquente, et la seule
qui soit gratuite à éviter.

Lancer une partie et conclure sur le tout en est une autre. Un fichier vert ne dit
rien de la suite, et une suite verte en local ne dit rien de l'intégration continue.

Corriger un test au lieu du code est la troisième. Quand un test tombe, la première
hypothèse est que le changement est faux, et ajuster l'attendu supprime le seul
avertissement qu'on avait.

## Ce qu'on crée pour tester, on l'enlève

Dossiers, projets d'exemple, fichiers temporaires, entrées glissées quelque part pour
voir comment le code réagit : tout ça se retire une fois la vérification faite, sinon
ça devient un état que quelqu'un finira par prendre pour du réel.

Et ça se retire en regardant ce qu'on supprime. Une suppression large lancée dans un
répertoire qui contient aussi du travail coûte infiniment plus cher que le temps
qu'elle économise, surtout là où rien n'est encore versionné. On liste avant
d'effacer, on nomme ce qu'on efface, et on n'efface jamais un motif.

## Ce qu'on rapporte

On dit ce qu'on a lancé, et on dit ce qu'on n'a pas lancé.

Une vérification annoncée mais pas faite est pire que pas de vérification, parce
qu'elle transfère une confiance sans fondement. Quand une partie n'a pas pu être
exercée, faute d'un service, à cause d'un terminal interactif ou d'une plateforme
absente, on le dit avec la raison, et on nomme ce qui reste à vérifier.

Quand quelque chose échoue, on le rapporte avec la sortie réelle. Un échec décrit de
mémoire perd exactement le détail qui aurait permis de le comprendre.
