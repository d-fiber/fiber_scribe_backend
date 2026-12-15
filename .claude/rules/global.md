# Comment on travaille

Ce dossier ne décrit aucun code et n'appartient à aucun projet. Il dit comment on
écrit, quoi qu'on écrive et où qu'on l'écrive, et il se copie tel quel d'un dépôt à
l'autre.

La description d'un code précis vit ailleurs, dans la documentation interne du projet
qui l'accueille.

## Ce que chaque projet déclare

Les règles qui suivent parlent de rôles et jamais de noms. Elles disent « la
documentation interne », « la commande d'analyse », « les tags de commit », et c'est
le projet qui dit ce que ces mots désignent chez lui.

Un projet qui adopte ce dossier déclare donc neuf choses, une seule fois, dans son
fichier d'instructions à la racine :

| Ce qu'il déclare | Ce que ça peut valoir |
| --- | --- |
| où vit la documentation interne | un dossier `.claude/`, un `docs/`, un wiki |
| quels fichiers comptent comme du code | par exemple Dart et Rust, et rien d'autre |
| la commande qui compile ou qui analyse | `dart analyze`, `cargo clippy` |
| la commande qui lance les tests | `dart test`, `cargo test`, `pytest`, `go test ./...` |
| le format d'un message de commit et la liste des tags | `[TAG]: message`, et les tags admis, ou `[TICKET-12]: message` |
| les étiquettes de ticket, quand le format porte un ticket | `[AUTH]`, `[PROFIL]`, `[SEARCH]`, un par périmètre applicatif |
| les branches, et laquelle reçoit les commits | on pousse sur `dev`, `main` suit |
| la carte des périmètres | quelles zones du dépôt sont des sujets séparés |
| où vit le code partagé | un package de socle, un dossier `common/`, une racine `shared/` |

Tant que ces neuf lignes existent quelque part, les sept portes s'appliquent sans
retouche. Rien dans `rules/` n'a besoin d'être édité pour changer de projet, et un
fichier de ce dossier qui nommerait un chemin, un dépôt ou un outil précis serait un
défaut à corriger.

## Les sept portes

Elles se suivent dans l'ordre, et chacune part du principe que la précédente est
franchie.

**1. `commun/research.md`, avant d'écrire.** Où trouver la réponse selon la question
qu'on se pose, et ce qui compte comme preuve. Le fichier donne aussi la liste de ce
qui ressemble à une preuve sans en être une, depuis le discours de vente jusqu'à sa
propre certitude.

**2. `commun/code.md`, en écrivant.** À quoi ressemble un code qu'on relira sans
peine : ce qui trahit un code produit par une machine, la fonction qui fait le travail
pour lequel elle est nommée, la classe qui n'expose que ce que son nom justifie, les
mécanismes du langage qu'on emploie plutôt que de les refaire à la main, et le moment
où une fonction utilisée à plusieurs endroits monte dans le code partagé.

**3. `commun/comments.md`, en écrivant aussi.** Dans quels fichiers un commentaire a le
droit d'exister, quelles déclarations en portent un (toutes, sauf une redéfinition et un
test), les trois questions auxquelles il répond (pourquoi s'en servir, à quoi ça sert,
comment s'en servir, avec un exemple), ce qu'on reprend à la place quand un passage a
besoin d'être expliqué, et ce qui part dans la documentation interne. Sa dernière
section, « Comment on l'écrit », déborde du commentaire : elle vaut pour **tout texte
qu'on écrit**, y compris un nom de test, un message d'assertion,
une ligne de journal et une étiquette affichée par une commande. C'est là que vivent
les signes qu'on n'emploie jamais, flèches et emoji en tête.

**4. `commun/docs.md`, dans le même mouvement.** Ce qu'aucune déclaration ne porte seule,
une décision qui traverse plusieurs fichiers ou ce qui a été écarté, atterrit là, et ce
fichier dit comment l'écrire. La règle qui commande tout le reste est que la
documentation décrit le présent : quand une décision change, on récrit
le bloc au lieu de poser la nouvelle version sous l'ancienne avec une date.

**5. `commun/test.md`, avant de dire que c'est fini.** Les trois vérifications à
faire, la différence entre relire son diff et exercer vraiment son code, comment
établir ce que la modification touche, et quand un test se justifie. Il dit aussi ce
qu'on rapporte, y compris ce qu'on n'a pas pu vérifier.

**6. `commun/review.md`, avant de committer.** Cinq critères notés sur deux points
chacun, et les défauts que la note ne rachète jamais. Sous 8 sur 10, on refait.

**7. `commun/push.md`, pour committer.** Un commit ne contient qu'un sujet. Le fichier
explique comment retrouver l'étendue réelle d'un périmètre dans un dossier de travail
en désordre, comment choisir le tag, comment écrire le message, et dans quels cas on
s'arrête au lieu de pousser. Quand un périmètre n'a pas encore de ticket, `commun/tickets.md`
dit comment il s'ouvre, avant même que cette porte ne demande son numéro.

Celle qu'il coûte le plus cher de sauter est la première. Un travail impeccablement
écrit, testé et noté reste un travail à jeter s'il repose sur une mauvaise décision.
Juger un travail qui n'a jamais tourné n'a pas beaucoup plus de sens, puisque le
critère « ça tourne » vaudrait zéro et que la note serait plafonnée d'avance.

## La forme dépend du langage

`commun/` porte les décisions, les dossiers de langage ne portent que la forme. Lire
un fichier de langage sans avoir lu `commun/comments.md` revient à apprendre comment
écrire un commentaire sans savoir s'il en faut un.

Il y a un dossier par langage, et un projet n'ouvre que ceux qui le concernent. Chaque
fichier de langage déclare en tête, par `paths`, les fichiers qui le chargent, pour ne pas
peser sur une session qui n'y touche pas. Un
projet écrit dans un langage qui n'a pas encore son fichier en ajoute un, construit
sur le même plan : les formes de commentaire que le langage distingue, ce que ses
outils lisent et ce qu'ils jettent, et ce qui mérite d'être documenté.

`dart/comments.md` couvre les trois formes de commentaire, le résumé et les
paragraphes qui répondent, sans les poser, aux trois questions, ce qui se documente (tout, sauf une
redéfinition et un test), la forme grammaticale qui annonce la nature d'un membre, les
crochets qui transforment un identifiant en lien, et pourquoi il n'y a ni `@param` ni `@returns`.
Il suit Effective Dart.

`dart/structure.md` dit où va chaque fichier d'une application Flutter : `common/` pour
le partagé et `features/` par sujet, à plat, `_common/` pour ce qu'un sujet partage, un
élément fait d'une vue et d'un provider, les gabarits de page dans `common/templates/`,
un dossier par genre avec ses `layout/` et `widgets/`, une famille de variantes par
sous-dossier, le design system dans `common/ui/`, les extensions partagées dans
`common/extensions/`, les widgets rangés par zone de l'écran, la navigation déclarée comme
une liste de groupes d'entrées qui étendent la donnée de la barre latérale, et les noms
des fichiers, des classes et des dossiers, design system sans préfixe compris.

`dart/code.md` dit comment s'écrit le code d'une page : l'état qui calcule tout ce qui
s'affiche, mise en forme comprise, et des widgets qui ne font que l'afficher, les
contrôleurs dans l'état, les phases en famille scellée, l'état, les phases, le provider et
ses extensions dans un même fichier, les champs d'abord, un modificateur sur chaque classe,
le type plutôt qu'un champ nul, un gabarit qui reçoit un contenu et des panneaux, les
options regroupées en classes, une chose à plusieurs formes construite par des factories,
une famille de variantes de widgets sur une classe de base, des contrôles d'une même
hauteur et d'un même fond, des noms de variables à l'affirmative (`isEnabled`, jamais
`isDisabled`), et une couche d'interface sans commentaires.

`dart/strings.md` dit comment une application range et lit ses textes : un
`strings.csv`, la chaîne qui en tire la classe `S`, son chargement avant le premier
écran et dans les tests, et ce que la CI vérifie.

`rust/comments.md` couvre `///`, `//!` et la seule ligne `//` qu'un corps porte,
`// SAFETY:`, ce que le compilateur et clippy vérifient de la règle « chaque déclaration se
documente », les paramètres entre accents graves et les liens entre crochets, et les
exemples qui sont des tests.

## Ce qui n'est pas ici

Les conventions qui tiennent en une ligne, comme le nommage des journaux ou la langue
des identifiants, vivent dans le fichier d'instructions du projet. Elles s'appliquent
sans qu'on ait besoin d'ouvrir quoi que ce soit, et `rules/` prend le relais dès qu'une
règle demande plus d'une ligne pour être appliquée correctement.

Les commandes non plus. `commun/test.md` dit qu'il faut exécuter et quand un test se
justifie, jamais laquelle lancer ni où vivent les fichiers de test. Ça dépend du
projet, donc ça vit avec le projet.
