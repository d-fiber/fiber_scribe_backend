---
paths:
  - "**/*.dart"
---

# Commentaires et documentation en Dart

## Les trois formes

| Forme   | Pour quoi                                                                                   |
| ------- | ------------------------------------------------------------------------------------------- |
| `///`   | le seul commentaire qu'on écrit, posé sur une déclaration                                   |
| `//`    | une directive d'analyse comme `// ignore: ...`, et l'en-tête de licence. Jamais de la prose |
| `/* */` | **jamais** pour documenter — seulement pour neutraliser du code le temps d'un essai         |

Le choix ne se fait pas au goût : un commentaire décrit une déclaration, donc il s'écrit `///`
et se place au-dessus d'elle. Un corps de fonction ne porte rien d'autre que les directives que
l'analyseur lit.

## Un commentaire s'écrit comme une phrase

Majuscule en tête — sauf si le premier mot est un identifiant sensible à la casse — et un point
final. Vrai pour toutes les formes, y compris les fragments et les `TODO`.

```dart
/// Whether this chunk opens the line it belongs to.
bool get opensLine => ...;
```

---

## Rien dans un corps de fonction

`../commun/comments.md` pose la règle : le corps d'une fonction ne porte aucun commentaire, et
ce qu'on allait y écrire remonte sur la déclaration, là où l'appelant le verra.

```dart
// Non : seul celui qui ouvre l'implémentation lira cette phrase.
Future<Response> send(Request request) async {
  // The pool refuses a second call while the first is in flight.
  await _lock.acquire();
  ...
}
```

```dart
// Oui : celui qui appelle [send] voit la contrainte au survol.
/// Sends [request] and waits for the answer.
///
/// The pool refuses a second call while the first is in flight, so a caller that
/// fans out needs a connection of its own.
Future<Response> send(Request request) async {
  await _lock.acquire();
  ...
}
```

Le texte reste sur la déclaration quelle que soit sa longueur. Seule une décision qui
traverse plusieurs fichiers descend dans la documentation interne, comme le dit
`../commun/comments.md`.

## Le commentaire de documentation

### Un résumé d'une phrase, seul dans son paragraphe

La première phrase se suffit à elle-même et se termine par un point. Les outils n'affichent
qu'elle dans les listes : ce qui déborde n'est pas lu. Une ligne vide la sépare du reste.

```dart
/// Deletes the file at [path].
///
/// Throws an [IOError] if the file could not be found. Throws a
/// [PermissionError] if the file is present but could not be deleted.
void delete(String path) { ... }
```

### Après le résumé : pourquoi, quoi, comment

Le commentaire répond aux trois questions de `../commun/comments.md` : pourquoi s'en
servir, à quoi ça sert, comment s'en servir. Il ne les pose pas : aucun intitulé
`Why:`, `What:` ou `How:`, aucune phrase qui annonce la réponse qu'elle va donner. Il se
lit comme une explication suivie, et c'est à la fin de la lecture que le lecteur sait
répondre seul aux trois questions. Sur un type principal ou un point d'entrée, chaque
réponse prend son paragraphe, dans cet ordre, et le dernier se termine par un exemple
complet.

```dart
/// How a failed task is tried again: how many times, and how long it waits
/// before each try.
///
/// A task that calls a provider fails now and then for a reason that
/// passes in a few seconds. Trying again soon saves the run; trying too
/// often or too long piles requests onto a service that is down.
///
/// The task is tried up to [times] more times, waiting [firstDelay] before
/// the first try and twice as long before each next one, up to [maxDelay].
///
/// A task takes one and asks it, after each failure, how long to wait.
///
/// ```dart
/// final policy = RetryPolicy(3);
/// policy.delayAfter(1); // 10 seconds
/// policy.delayAfter(3); // 40 seconds
/// ```
final class RetryPolicy {
  /// A policy of [times] more tries.
  ///
  /// Throws an [ArgumentError] unless [times] is between 1 and 10: beyond
  /// that, the work belongs to a queue.
  RetryPolicy(this.times) { ... }

  /// The wait before the first retry, ten seconds.
  static const Duration firstDelay = Duration(seconds: 10);

  /// The longest wait between two tries, five minutes.
  static const Duration maxDelay = Duration(minutes: 5);

  /// How many more times a failed task is tried, 1 to 10.
  final int times;

  /// The wait after the [attempt]th try fails.
  ///
  /// ```dart
  /// RetryPolicy(10).delayAfter(9); // 5 minutes, the cap
  /// ```
  Duration delayAfter(int attempt) => ...;
}
```

Un membre n'a pas besoin de trois paragraphes : son résumé, puis ce que sa signature ne dit
pas, puis un exemple quand il apprend quelque chose. Un champ sans particularité tient en
une phrase, avec son unité ou ses bornes.

### La forme grammaticale annonce la nature du membre

C'est la règle la plus mécanique, et la plus souvent ratée.

| Ce qu'on documente                            | Ça commence par                              | Exemple                                                                         |
| --------------------------------------------- | -------------------------------------------- | ------------------------------------------------------------------------------- |
| une fonction dont l'effet de bord est le but  | un verbe à la 3ᵉ personne                    | `/// Connects to the server and fetches the query results.`                     |
| une fonction dont la valeur rendue est le but | un groupe nominal                            | `/// The [index]th element of this iterable in iteration order.`                |
| une variable ou un accesseur non booléen      | un groupe nominal                            | `/// The current day of the week.`                                              |
| un booléen                                    | `Whether` + nom ou gérondif                  | `/// Whether the modal is currently displayed to the user.`                     |
| une classe, un type, une bibliothèque         | un groupe nominal décrivant **une instance** | `/// A chunk of non-breaking output text terminated by a hard or soft newline.` |

Pour une variable, on décrit ce que la valeur **est**, jamais le travail fait pour l'obtenir :

```dart
/// The number of checked buttons on the page.
int get checkedCount => ...
```

### Il ne répète pas la signature

Le nom, les types et la classe englobante sont sous les yeux du lecteur. On n'explique que ce qui
ne se lit pas.

```dart
class RadioButtonWidget extends Widget {
  /// Sets the tooltip to [lines].
  ///
  /// The lines should be word wrapped using the current font.
  void tooltip(List<String> lines) { ... }
}
```

### Les identifiants en portée vont entre crochets

Cités entre crochets, ils deviennent des liens. Écrits en clair, ce sont des liens perdus.

```dart
/// Throws a [StateError] if the queue is closed.
///
/// Similar to [Duration.inDays], but handles fractional days.
///
/// To create a point, call [Point.new] or use [Point.polar].
```

### Paramètres, retour et exceptions en prose

Pas de balise `@param`, `@returns` ni `@throws`. On cite les paramètres entre crochets dans le
texte, et on ouvre au besoin une phrase par `Returns` ou `Throws`.

```dart
/// Defines a flag with the given [name] and [abbreviation].
///
/// The [name] and [abbreviation] strings must not be empty.
///
/// Returns a new flag.
///
/// Throws a [DuplicateFlagException] if there is already an option named
/// [name] or there is already an option using the [abbreviation].
Flag addFlag(String name, String abbreviation) => ...
```

### Un accesseur et son mutateur ne se documentent qu'une fois

Les deux sont présentés comme un seul champ : documenter les deux fait perdre l'un des textes.

```dart
/// The pH level of the water in the pool.
///
/// Ranges from 0-14, representing acidic to basic, with 7 being neutral.
int get phLevel => ...
set phLevel(int level) => ...
```

### Le commentaire passe avant les annotations

```dart
/// A button that can be flipped on and off.
@Component(selector: 'toggle')
class ToggleComponent {}
```

### Un exemple vaut souvent mieux qu'un paragraphe

````dart
/// The lesser of two numbers.
///
/// ```dart
/// min(5, 3) == 3
/// ```
num min(num a, num b) => ...
````

### Tous les champs d'un modèle

Une classe exportée documente **chacun** de ses champs et de ses accesseurs. Trois champs
documentés sur cinq laissent croire que les deux autres n'ont ni provenance ni invariant, alors
qu'ils n'ont pas été relus, et le doute retombe sur les trois premiers.

```dart
/// A message as its handler sees it.
class QueueMessage<T> {
  /// The identifier the queue assigned when this message was enqueued.
  final String id;

  /// The payload the producer sent, decoded into the handler's own type.
  final T data;

  /// How many times this message has been delivered, starting at one.
  ///
  /// It is the server's count, not the payload's, so it cannot drift from what
  /// happened.
  final int attempts;
}
```

Les deux premières lignes n'apprennent presque rien, et c'est le but : elles coûtent une ligne
chacune et rendent la troisième lisible, parce qu'un champ sans particularité le dit au lieu
de se taire.

### Tout se documente, sauf trois choses

**Toute déclaration**, exportée ou privée : une classe, un `extension type`, une
énumération et chacun de ses cas, un constructeur, une méthode, un accesseur, un champ, une
constante, une variable ou une fonction de premier niveau, une expression régulière
privée. Un membre privé porte une phrase de moins qu'un membre exporté, jamais aucune.

**Une bibliothèque**, au-dessus de sa directive : un résumé, le vocabulaire qu'elle introduit, un
exemple complet, les points d'entrée à regarder en premier.

**Pas un membre `@override`**, qui hérite du commentaire du membre qu'il redéfinit :
l'analyseur et l'éditeur affichent celui-là à sa place. Il n'en porte un que lorsqu'il
change le contrat, pour dire la différence.

**Jamais un fichier de test.** Le nom du cas et le message d'assertion portent l'intention, et
eux s'affichent quand la suite est rouge.

**Ni la couche d'interface d'une application Flutter**, que `code.md` décrit : les pages,
leurs widgets, leurs gabarits et les extensions qu'elles partagent ne portent aucun
commentaire, et ce qu'un commentaire y dirait se dit par un nom ou un découpage. Le
projet déclare quels dossiers forment cette couche.

---

## La mise en forme

**Peu de balisage** : il éclaire le texte, il ne le remplace pas. Un tableau en markdown
quand le contenu est vraiment tabulaire, comme les réglages d'une classe ou les cas d'un
événement, une liste à tirets pour des étapes. **Pas de HTML** — si une mise en forme en
demande, c'est le contenu qu'il faut reprendre. **Les blocs de code s'ouvrent par des
accents graves**, jamais par une indentation : le langage peut être annoncé, et l'indentation se
casse dès qu'on est dans une liste.

````dart
/// You can use [CodeBlockExample] like this:
///
/// ```dart
/// var example = CodeBlockExample();
/// print(example.isItGreat); // "Yes."
/// ```
````

## L'écriture

Le ton et le degré de concret sont dans `../commun/comments.md`. Ici, ce qui
tient au langage.

**Complet, puis bref.** Le commentaire répond aux trois questions ; une phrase qui ne
répond à aucune se retire. **Pas d'abréviation ni de sigle** sauf s'ils sont évidents pour
n'importe quel lecteur. **`this` plutôt que `the`** pour désigner
l'instance à laquelle un membre appartient : `the` laisse planer de quelle instance on parle.

```dart
class Box {
  /// The value this box wraps.
  Object? _value;

  /// Whether this box contains a value.
  bool get hasValue => _value != null;
}
```
