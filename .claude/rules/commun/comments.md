# Commenter

Ce fichier dit s'il faut un commentaire et ce qu'il doit dire. La forme dépend ensuite
du langage, et elle est dans le dossier de langage correspondant.

## On commente le code, et seulement le code

Un commentaire va dans un fichier de code, et nulle part ailleurs. Pas dans les
scripts, pas dans les fichiers de configuration, pas dans les descripteurs de build ou
d'orchestration, pas dans les YAML ni les JSON.

C'est le projet qui déclare ce qui compte comme du code chez lui, et la frontière ne
tient pas au langage mais au lecteur. Un langage exécutable n'est pas du code pour
autant : un schéma, une migration ou une requête peuvent très bien tomber du côté que
le projet ne commente pas, et c'est à lui de le dire. Un fichier de code est lu par
quelqu'un qui cherche à comprendre une intention. Un fichier de configuration est consommé par un
outil, et la personne qui l'ouvre cherche une valeur, pas un raisonnement. Le pourquoi
d'un choix d'infrastructure part donc dans la documentation interne, à l'endroit qui
correspond au fichier modifié.

La règle a un effet secondaire utile : elle empêche la configuration de devenir le
brouillon où l'on explique ce qu'on n'a pas su nommer ailleurs.

## Un commentaire se pose sur une déclaration

Un commentaire décrit la chose déclarée juste en dessous : une classe, une fonction,
une méthode, un accesseur, un champ, un type. Il vit au-dessus d'elle, et nulle part
ailleurs.

**Le corps d'une fonction n'en porte aucun.** Ce qu'on aurait écrit au milieu remonte
sur la déclaration qui contient le passage, quelle que soit sa longueur. Trois raisons,
et la troisième est la plus utile.

Un commentaire posé au milieu d'un corps n'atteint que celui qui lit
l'implémentation. Celui qui appelle ne le voit jamais, alors que c'est lui qui a
besoin de savoir qu'un appel refusé consomme quand même un jeton, ou qu'une méthode
suppose une transaction ouverte. Remonté sur la déclaration, le même texte apparaît à
l'autocomplétion, au moment où la question se pose.

Un corps se découpe, se déplace et se réécrit bien plus souvent qu'une signature. Le
commentaire resté au milieu survit à la ligne qu'il expliquait, et rien ne le signale.
Sur une déclaration, il est sous les yeux de celui qui change le contrat.

Et un passage qui réclame une explication au milieu réclame d'abord autre chose : une
constante nommée, une fonction extraite, un type qui rend l'intention vérifiable. C'est
« Le nommage passe avant le commentaire », plus bas, et `code.md` prend le même sujet par
le bout de la forme.

**Les directives d'outillage ne sont pas concernées.** Une suppression de règle de
lint ou un marqueur d'erreur attendue est une instruction pour un outil, pas de la
prose, et elle doit rester collée à la ligne qu'elle vise. Le dossier de langage dit
lesquelles existent et comment on les écrit.

Un `TODO` suit la règle générale : il se pose sur la déclaration. Quand il ne veut
rien dire à cet endroit-là, c'est qu'il désigne un travail plus large que la ligne où
on l'avait posé, et sa place est dans la documentation interne.

## Chaque déclaration se documente

Toute déclaration porte un commentaire : une classe, une interface, une énumération et
chacun de ses cas, une fonction, une méthode, un constructeur, un accesseur, un champ,
une constante, une variable de premier niveau. Qu'elle soit exportée ou privée n'y
change rien.

La raison tient au lecteur. Il arrive sur une déclaration par l'autocomplétion, par un
survol ou par un lien, et il veut savoir s'il doit s'en servir et comment, sans ouvrir
l'implémentation. Une déclaration sans commentaire l'oblige à lire le corps, puis les
appelants, pour reconstituer ce que l'auteur savait en l'écrivant. Le membre privé n'y
échappe pas : celui qui reprend le fichier dans six mois est ce lecteur-là.

Deux exceptions, et seulement deux :

- **un membre qui en redéfinit un autre**, une méthode qui implémente une interface ou
  une surcharge, hérite du commentaire de celui qu'il redéfinit, que les outils
  affichent à sa place. Il n'en porte un que lorsqu'il change le contrat, et ce
  commentaire dit la différence ;
- **un fichier de test**, pour les raisons qui suivent plus bas.

## Ce qu'un commentaire dit : pourquoi, quoi, comment

Après la lecture du commentaire, et sans avoir ouvert l'implémentation, le lecteur sait
répondre à trois questions. C'est le critère, et la relecture le vérifie déclaration par
déclaration.

**Pourquoi s'en servir.** Le problème que la chose résout, ce qui se passe sans elle, et
pourquoi elle plutôt que l'alternative évidente. « Rendu à la fin du travail, ce verrou
laisserait une instance plus lente rejouer la même occurrence » dit pourquoi un verrou
n'est jamais rendu ; « Le verrou de l'occurrence » ne dit rien.

**À quoi ça sert.** Ce que la chose fait ou ce qu'elle est, vu de celui qui l'appelle,
c'est-à-dire son contrat : les unités, les bornes, la provenance d'une valeur, ce qu'elle
vaut quand elle est absente, ce qui lève une erreur, les effets de bord, les cas limites
comme l'entrée vide, l'absence ou le refus.

**Comment s'en servir.** Un exemple d'appel, avec de vraies valeurs et le résultat
attendu, écrit comme on l'écrirait chez l'appelant. Un exemple montre en trois lignes ce
qu'un paragraphe met dix lignes à décrire, et il se vérifie d'un coup d'œil.

Les trois questions sont le critère, pas la forme. Le commentaire ne les écrit pas :
pas d'intitulé « pourquoi », « quoi », « comment », ni de phrase qui annonce ce qu'elle
va dire. Il se lit comme une explication qu'on donnerait à voix haute, et c'est en
arrivant au bout que le lecteur sait y répondre lui-même.

La longueur suit ce que la déclaration porte :

- un type principal ou un point d'entrée, ce qu'un autre module ou un autre développeur
  appelle en premier, reçoit les trois réponses en paragraphes séparés et au moins un
  exemple complet ;
- une fonction ou une méthode reçoit son résumé, puis ce que sa signature ne dit pas,
  puis un exemple dès qu'il apprend quelque chose qu'on ne devine pas ;
- un champ, une constante ou un cas d'énumération sans particularité reçoit une phrase
  qui nomme la chose, avec son unité ou ses bornes. Elle coûte une ligne et dit au
  lecteur que le champ a été relu.

Le dossier de langage dit comment ces paragraphes s'écrivent dans chaque langage.

## Une structure se documente champ par champ

Un type, une interface, un modèle portent un commentaire sur **chacun** de leurs champs.
Pas les trois qui avaient quelque chose à dire, tous.

C'est la règle précédente appliquée à un modèle, et c'est là qu'on est le plus tenté de
la sauter, parce que la plupart des champs semblent n'avoir rien à dire. L'autre choix
produit pourtant un défaut précis. Un bloc où deux champs sur cinq sont documentés se lit
comme une affirmation : les trois autres n'ont ni unité, ni plage, ni provenance, ni
invariant. Le lecteur n'a aucun moyen de distinguer le champ réellement évident du champ
que personne n'a relu, donc il se méfie des cinq, et la documentation des deux premiers
perd sa valeur.

Chaque ligne dit ce que la signature ne peut pas dire : d'où vient la valeur, qui la
remplit, dans quelle unité, entre quelles bornes, ce qui la rend invalide, ce qu'elle
vaut quand elle est absente. Quand un champ n'a vraiment rien de plus que son nom, la
phrase reste courte et nomme la chose. Elle coûte une ligne et retire le doute sur les
quatre autres.

## Un test ne porte aucun commentaire

Un test se suffit à lui-même, sinon il est mal écrit. Ce qu'on voulait mettre dans un
commentaire a déjà deux endroits où aller, et les deux sont lus au moment où ça compte,
c'est-à-dire quand le test tombe.

Le nom du test porte le cas et l'attendu, en une phrase qui se lit dans la sortie de la
suite. Le message d'assertion porte ce qui distingue cet appel-là des autres. Un
commentaire, lui, n'apparaît nulle part quand la suite est rouge, et c'est le seul
moment où quelqu'un cherche à comprendre le test.

Quand la mise en place demande une explication, ce n'est pas un commentaire qu'il faut,
c'est un nom : une fonction de préparation nommée, une constante nommée à la place d'un
littéral obscur, un jeu de données nommé par ce qu'il représente.

L'en-tête de licence reste, comme partout. Et un harnais exporté, celui que d'autres
tests importent, est du code comme le reste : sa surface se documente selon les règles
ci-dessus. C'est le fichier de test lui-même qui ne porte rien.

## Le nommage passe avant le commentaire

Quand un passage a besoin d'être expliqué, la première question n'est pas comment
l'expliquer, c'est pourquoi il en a besoin. Trois choses règlent le problème mieux
qu'un commentaire, dans cet ordre : une constante nommée à la place d'un littéral, une
fonction extraite dont le nom dit ce que le commentaire aurait dit, un type explicite
qui rend l'intention vérifiable par le compilateur.

Un commentaire qu'on hésite à supprimer signale presque toujours qu'une de ces trois
choses manque. `code.md` prend le sujet par l'autre bout, celui de la forme que doit
avoir le code pour qu'il n'y ait rien à expliquer.

## Le quoi décrit un contrat, jamais la ligne d'en dessous

Répondre à « à quoi ça sert » n'est pas paraphraser le code. « Incrémente le compteur »
au-dessus d'une ligne qui incrémente le compteur répète ce que le lecteur voit, et cesse
d'être vrai à la première modification. Le quoi d'un commentaire est ce que l'appelant ne
peut pas lire dans la signature : ce qui est garanti, ce qui est refusé, ce qui coûte.

Le test tient en une question : cette phrase, pourrait-on l'écrire en lisant seulement le
corps de la fonction ? Si oui, elle ne dit rien que le corps ne dise déjà, et elle se
retire.

## Ce qui reste dans la documentation interne

Tout ce qu'un appelant a besoin de savoir pour se servir d'une déclaration vit sur elle,
même quand ça prend plusieurs paragraphes. La documentation interne ne sert pas de
débarras au commentaire trop long.

Ce qui part dans la documentation interne, c'est ce qu'aucune déclaration ne porte seule :
une décision qui traverse plusieurs fichiers, l'architecture d'un module, ce qui a été
écarté et pourquoi, une mesure datée, l'état d'une infrastructure, un relevé qu'il faudra
refaire. Le commentaire en garde ce qui concerne sa déclaration et peut nommer la
décision ; la documentation porte la discussion entière. La suite est dans `docs.md`.

Dans les deux sens, chaque fois qu'on modifie du code, on récrit dans le même mouvement
le commentaire de chaque déclaration touchée et la documentation qui lui correspond. Un
commentaire qui décrit l'ancien contrat est pire que pas de commentaire, parce qu'on le
croit.

## Deux choses qui n'en sont pas

L'en-tête de licence, en tête de fichier, après le shebang s'il y en a un. C'est une
mention légale, souvent vérifiée par un script de CI, qu'on conserve telle quelle et à
laquelle aucune règle d'écriture ne s'applique. C'est aussi elle qui explique qu'un
script de soixante-dix lignes puisse en compter trente qui commencent par un dièse
sans porter le moindre commentaire.

La prose affichée par une commande. Une ligne écrite sur la sortie standard pour dire à
un humain ce qui vient de se passer est de l'interface, et elle s'adresse à quelqu'un
qui lit un terminal, pas à quelqu'un qui lit le source.

## Comment on l'écrit

Cette section ne parle pas que des commentaires. **Elle vaut pour tout texte qu'on
écrit, où qu'il aille** : un commentaire, un message de commit, un nom de test, un
message d'assertion, une ligne de journal, une étiquette affichée par une commande, un
fichier de documentation. Le lecteur est un humain dans tous les cas, et un texte qui
sent la machine le fait sentir partout pareil.

Un texte s'écrit comme on l'expliquerait à quelqu'un assis à côté de soi, avec des
phrases normales, un sujet et un verbe. Pas une notice, pas un télégramme.

### Les signes qu'on n'emploie pas

Ce sont eux qui trahissent un texte produit par une machine, avant même le vocabulaire.
Aucun n'a d'usage légitime dans ce dépôt.

| Signe | À la place |
| --- | --- |
| une flèche, `→` `⇒` `->` `=>` | un mot : `donne`, `soit`, `vers`, ou deux champs séparés |
| une puce décorative, `·` `•` `▸` `✓` `✗` | rien, ou un tiret de liste en markdown |
| un tiret cadratin ou demi-cadratin employé comme liant, `—` `–` | une virgule, un deux-points, un point, ou une vraie conjonction |
| un emoji, un smiley | rien |
| un point d'exclamation | un point |
| des majuscules d'insistance | la phrase qui dit pourquoi c'est important |
| un séparateur dessiné, `═══` `───` `***` | rien, la structure suffit |

Le tiret garde ses usages normaux : un mot composé, un intervalle, une puce de liste en
markdown. Ce qu'on refuse, c'est le tiret qui remplace une construction de phrase.

Une sortie de commande n'y échappe pas. Une mesure s'écrit
`0.412 ms par lecture, soit 2427 par seconde`, pas
`0.412 ms/op → 2427 ops/s`.

### Le vocabulaire qu'on n'emploie pas

Le vocabulaire de brochure, comme robuste, élégant, puissant, optimisé, seamless ou
production-ready. Et les formules creuses qui ne nomment rien, du genre « handles the
logic », « does the work » ou « pour des raisons de performance ».

Ce qu'on écrit à la place, c'est la chose réelle. Le service qui se comporte mal, le
cas précis qui pose problème, la conséquence exacte si on fait autrement. Un
commentaire abstrait ne se vérifie pas, et il ne se périme pas non plus, ce qui est
pire, puisqu'il survit à ce qu'il décrivait.

```
Non
Handles the edge case for robustness.

Oui
Stripe sends the same event twice when the webhook times out, and the second one
must not create a second invoice, so the handler keys on the event identifier.
```

Le test, c'est que quelqu'un qui tombe dessus sans rien connaître du contexte comprenne
à quoi ça sert en une lecture. S'il faut relire, c'est raté, et c'est le commentaire
qu'il faut reprendre.

Un commentaire se travaille comme le code. Le premier jet dit rarement ce qu'on voulait
dire, et un commentaire écrit à la va-vite coûte plus cher que pas de commentaire du
tout, parce qu'il donne l'impression que la question a été traitée.

## La langue

Le code, les identifiants, les journaux et les commentaires s'écrivent en anglais,
quelle que soit la langue dans laquelle on travaille et quelle que soit celle de la
documentation interne. Ce qui vit dans le source n'est jamais traduit.
