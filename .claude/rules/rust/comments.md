---
paths:
  - "**/*.rs"
---

# Commentaires et documentation en Rust

À lire après `../commun/comments.md`, jamais à sa place : ce fichier ne dit que la forme
que prend un commentaire en Rust.

## Les formes

| Forme | Pour quoi |
| --- | --- |
| `///` | le commentaire d'une déclaration, posé au-dessus d'elle |
| `//!` | le commentaire d'une bibliothèque ou d'un module, en tête de son fichier, après l'en-tête de licence |
| `//` | l'en-tête de licence, et `// SAFETY:` juste au-dessus d'un bloc `unsafe`. Jamais de la prose |
| `/* */` | jamais |

`// SAFETY:` est la seule ligne en `//` qu'un corps de fonction porte : c'est une directive
que l'outil lit (la règle `undocumented_unsafe_blocks` de clippy refuse un bloc `unsafe`
sans elle), et elle dit pourquoi ce bloc-là tient les promesses que le compilateur ne
vérifie plus. Elle reste collée au bloc qu'elle couvre.

Une suppression de règle s'écrit en attribut, `#[allow(clippy::...)]` sur la déclaration
qu'elle vise, ou `#![allow(...)]` en tête d'un fichier de test, jamais en commentaire.

## Ce que l'outil vérifie

Les règles `missing_docs` du compilateur et `missing_docs_in_private_items` de clippy
refusent une déclaration sans `///`, qu'elle soit publique ou privée : la règle commune
« chaque déclaration se documente » est vérifiée à chaque analyse. Les deux exceptions
communes valent ici :

- **une implémentation de trait** (`impl Display for ...`, `fn poll_read`) hérite du
  commentaire du trait, et n'en porte un que lorsqu'elle change le contrat ;
- **un fichier de test** n'en porte aucun ; un fichier de `tests/` commence par
  `#![allow(missing_docs)]`, qui est une directive. Un harnais que plusieurs fichiers de test
  importent documente sa surface.

Une macro qui génère des champs sans place pour leur commentaire ne s'emploie pas : la
règle tomberait sur des champs que personne ne peut documenter.

## Le commentaire d'une déclaration

Il suit la forme de `../commun/comments.md` : un résumé d'une phrase, seul dans son
paragraphe, puis ce que la signature ne dit pas, puis un exemple. La forme grammaticale
annonce la nature du membre, comme en Dart : un verbe à la troisième personne pour une
fonction dont l'effet est le but (`/// Starts serving ...`), un groupe nominal pour une
valeur ou un type (`/// The address the server listens on.`), `Whether` pour un booléen.

**Un paramètre se cite entre accents graves**, `` `pattern` ``, et un élément en portée
entre crochets et accents graves, `` [`Self::delay_after`] ``, qui devient un lien. Un
paramètre entre crochets serait un lien cassé, que `cargo doc` signale.

**Pas d'intitulé `# Errors`, `# Panics`, `# Safety` ni `# Examples`.** Les erreurs, les
paniques et ce qu'une fonction `unsafe` demande à son appelant se disent en prose,
`Returns an error when ...`, `Panics when ...`, `Safe only when ...`, comme le reste du
commentaire, et l'exemple suit dans son bloc de code sans titre. Les règles de clippy qui
réclament ces intitulés sont désactivées : `missing_errors_doc` pour tout le workspace,
`missing_safety_doc` dans le crate qui expose des fonctions `unsafe`, en tête de ce crate.

**Un exemple est un test.** Un bloc de code d'un `///` public est compilé et lancé par
`cargo test` ; il ne s'écrit `no_run` que lorsqu'il ouvrirait un port ou attendrait le
réseau, et `ignore` que sur une déclaration privée, qu'un exemple ne peut pas atteindre.

```rust
/// The wait after the `attempt`th try fails, twice the one before, up to
/// [`Self::MAX_DELAY`].
///
/// Panics when `attempt` is zero, since no try has failed yet.
///
/// ```
/// # use retry::RetryPolicy;
/// let policy = RetryPolicy::new(3);
/// assert_eq!(policy.delay_after(1).as_secs(), 10);
/// assert_eq!(policy.delay_after(3).as_secs(), 40);
/// ```
pub fn delay_after(&self, attempt: u32) -> Duration { ... }
```

**Un champ, un cas d'énumération** reçoit sa phrase, avec son unité ou ses bornes, comme
dans tout autre langage.
