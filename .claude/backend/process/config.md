# L'environnement

`Environment` (`lib/src/process/config/environment.dart`) porte les variables du serveur : celles
du `.env` du projet sous `scribe dev`, sous celles du processus, et celles du processus seules
dans un build de production
(`Environment.withFile`). Une variable posée dans le processus l'emporte sur celle du
fichier, si bien qu'une cible change une valeur sans reconstruire. Le serveur généré la
pose dans `Environment.current` avant `init`, si bien qu'`init` et chaque route lisent les
mêmes valeurs. Elle lit `Platform.environment`, jamais `String.fromEnvironment`, qui ne voit
que les constantes passées au compilateur. Elle n'a qu'une méthode de lecture, `get<T>`,
typée :

Le serveur pose aussi, sous le `.env` et sous le processus, les **valeurs scellées** que
le projet garde pour son environnement (`scribe_cli/sealed_values.md`). `sealedVariables`
(`lib/src/process/config/sealed_environment.dart`) lit `environment.sealed.json` dans le
dossier de travail, que `scribe build` y pose, choisit l'environnement par
`SCRIBE_ENVIRONMENT`, à défaut celui que le fichier nomme, et ouvre chaque valeur par le kit
(`openSealedValue`) avec `SCRIBE_PRIVATE_KEY_<ENV>`, lue dans le processus puis dans le
`.env`. Sans fichier, sans clé, ou pour un fichier d'un autre environnement que celui
demandé, elle ne rend rien, si bien qu'une variable exigée manque et arrête le serveur par
son nom, comme toute variable absente. Une valeur que la clé n'ouvre pas, scellée pour une
autre clé, une autre variable ou un autre environnement, arrête le serveur par
`ConfigurationError.unsealed`, qui nomme la variable, l'environnement et la variable de la
clé, jamais la valeur ; une clé illisible, par `ConfigurationError.invalid` contre sa
variable ; un fichier qui n'est pas un fichier scellé, par une `FormatException` qui le
nomme. `ServerBoot.openEnvironment` passe le tout à `Environment.withFile(fileVariables,
sealed: ...)`, qui met le processus devant le `.env`, et le `.env` devant les valeurs
scellées.

```dart
final env = Environment.current;
env.get<String>('VALKEY_URL');                 // exigée
env.get<int>('PORT', fallback: 8080);
env.get<String?>('SENTRY_DSN');                // null quand absente
env.get<List<String>>('ALLOWED_ORIGINS', fallback: const []);
```

Le type dit à la fois la forme et l'exigence : un `T` non nullable sans `fallback` exige
la variable, un `T?` rend le `fallback`, ou null. Une valeur se lit sans ses espaces autour,
et une valeur vide compte comme absente. Les types lus sont `String`, `int`,
`double`, `bool` (`true`, `false`, `1`, `0`), `Uri` (une adresse absolue) et
`List<String>` (séparée par des virgules), et leurs versions nullables ; un autre type
lève une `ArgumentError`. Une variable exigée absente, ou qui ne se lit pas comme `T`,
lève une `ConfigurationError` qui la nomme sans jamais citer sa valeur, pour qu'un secret
n'atteigne pas un journal. Une adresse de service dont aucun pilote ne lit le schéma
(`ConfigurationError.unsupportedScheme`) nomme les schémas acceptés, jamais celui
qu'elle porte : une adresse écrite sans son schéma, comme `admin:s3cret@db/main`, se lit
avec son utilisateur ou son mot de passe à la place du schéma. Une seule méthode typée
plutôt qu'une méthode par forme et par exigence : chaque type lu a son lecteur
(`_VariableReader`, une table de six), si bien qu'un type de plus est une ligne de la
table, pas une méthode ni une branche de plus.

`Environment.lookup<T>(nom)` lit une variable facultative de l'environnement ouvert, et
rend null quand aucun n'est ouvert ou que la variable est absente : le code qui tourne à
la fois sous le serveur généré et dans un test qui sert des routes sans lui
(`requestScope()`, la preuve d'un service, la signature d'un webhook) l'appelle au lieu
de tester `Environment.isOpen`.

`config/kit_address.dart` (`configuredAddress`) traduit le refus d'une adresse, l'unique
`AddressRefusal` du binding que lèvent le kit et le lecteur de Valkey, en
`ConfigurationError` ; les adresses elles-mêmes sont décrites dans
`backend/clients/valkey.md`, « Le rangement ».
