# Ouvrir un ticket

Ce fichier dit comment un ticket se nomme et se décrit avant que `push.md` ne demande
son numéro. Il ne s'applique qu'aux projets dont le format de commit porte un numéro de
ticket ; un projet qui n'a pas de tracker l'ignore.

Un ticket porte toujours les trois : un titre, une étiquette, et une description. Un
commit qui touche du code sans ticket ne part pas : on s'arrête, on ouvre le ticket dans
la forme que ce fichier décrit, et seulement ensuite on demande son numéro à qui a
commandé le travail.

## Le titre

Un titre s'écrit à l'infinitif, dans la langue de travail de l'équipe, sans point final.
Il nomme l'action que le ticket fait faire, pas le résultat ni le symptôme.

```
Ajouter une règle de validation des messages de commit dans la CI
Corriger l'affichage des photos sur la page de détail d'un produit
Vérifier que toute la plage horaire d'un événement s'affiche sur sa page
```

## L'étiquette

Le titre s'ouvre par une étiquette entre crochets, qui dit où vit le sujet du ticket.
Une seule étiquette, sauf `[CODE]`, qui en porte une seconde.

### Les étiquettes du projet

Chaque projet déclare, dans son fichier d'instructions, la liste de ses étiquettes
applicatives : une par périmètre qu'un utilisateur reconnaît, comme un écran, un
parcours ou une fonctionnalité. Par exemple, pour une application grand public :

| Étiquette | Ce qu'elle couvre |
| --- | --- |
| `[AUTH]` | connexion, inscription, session |
| `[PROFIL]` | le profil de l'utilisateur |
| `[ONBOARDING]` | le parcours d'accueil d'un nouvel utilisateur |
| `[SEARCH]` | la recherche |
| `[NOTIFICATION]` | les notifications |

Cette liste est fermée pour un projet donné : un ticket qui ne trouve pas son étiquette
signale un périmètre nouveau, que le projet ajoute à sa liste avant d'ouvrir le ticket.

### Les deux étiquettes communes

Deux étiquettes existent dans tous les projets, en plus de leur liste :

| Étiquette | Ce qu'elle couvre |
| --- | --- |
| `[ALL]` | un composant ou un mécanisme partagé, visible depuis plusieurs périmètres à la fois, ou une modification qui les traverse tous |
| `[CODE]` | un sujet technique qui ne correspond à aucun périmètre applicatif : outillage, CI, dépendances, couche réseau ou de persistance |

`[ALL]` et `[CODE]` se distinguent par qui les voit. `[ALL]` reste un sujet qu'un
utilisateur peut voir : un composant qui apparaît sur plusieurs pages, un comportement
qui change partout à la fois. `[CODE]` ne se voit jamais depuis l'application : c'est la
CI, une dépendance, un service interne.

### La seconde étiquette de `[CODE]`

`[CODE]` porte toujours une seconde étiquette entre crochets, qui nomme le sujet
technique précis : le paquet ou le module concerné (`DATABASE`, `STORAGE`, `AUTH`...),
l'outil concerné (`CI`, `DOCKER`...), ou toute autre zone technique qu'un ticket ouvre.
Cette seconde liste n'est pas fermée : elle s'étend au fur et à mesure que de nouveaux
sujets techniques apparaissent.

```
[CODE][CI] Ajouter une règle de validation des messages de commit dans la CI
[CODE][DATABASE] Ajouter l'index sur la colonne propriétaire des commandes
```

## La description

Deux formes, selon que le ticket ouvre un bug ou autre chose.

### Un bug

La description suit toujours ce gabarit, rempli entièrement même quand un champ reste
vide.

```
ALWAYS : OUI/NON
ENVIRONNEMENT :
PLATEFORME :
TESTER SUR :
PRESENCE :
DESCRIPTION DU PROBLÈME :
CE QUI EST ATTENDU :
ÉTAPES POUR REPRODUIRE :
```

`ALWAYS` dit si le bug est systématique. `ENVIRONNEMENT` nomme là où il a été vu :
l'appareil, le navigateur, la machine, la version de l'application ou du serveur, la
cible de déploiement. `PLATEFORME` dit sur quelle plateforme il a été reproduit (un
système mobile, un navigateur, un système d'exploitation, un serveur), et `TESTER SUR`
où le retester une fois corrigé. `PRESENCE` dit sur quelles plateformes le bug existe,
indépendamment de celle utilisée pour le reproduire. `DESCRIPTION DU PROBLÈME` décrit ce
qui se passe, `CE QUI EST ATTENDU` ce qui devrait se passer à la place, et `ÉTAPES POUR
REPRODUIRE` est une liste numérotée, assez précise pour que quiconque l'ouvre reproduise
le bug sans poser de question.

Un projet peut préciser dans son fichier d'instructions les valeurs attendues de
`PLATEFORME` et `PRESENCE`, par exemple les deux systèmes mobiles qu'il vise.

### Autre chose

Une fonctionnalité, un nettoyage, une tâche d'outillage n'a pas de gabarit fixe. La
description dit ce que le ticket fait faire et pourquoi, en quelques phrases, au présent
et sans raconter comment on en est arrivé là, comme le veut `docs.md`.

## Le veto sur un commit sans ticket

`push.md` demande le numéro du ticket de chaque périmètre avant d'écrire un message.
Quand un périmètre touche du code et qu'aucun ticket ne le couvre, on ne pousse pas : on
le dit, on propose un titre, une étiquette et une description dans la forme de ce
fichier, et on attend que le ticket existe et que son numéro soit donné avant d'écrire
le premier commit.
