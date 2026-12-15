# Le processus, la famille `process/`

`lib/src/process/` porte ce qui tient au processus plutôt qu'à une requête, publié par
`package:fiber_scribe_backend/process.dart` :

| Dossier | Ce qu'il porte | Fichier |
| --- | --- | --- |
| `config/` | `Environment` et la lecture commune des adresses de service | `backend/process/config.md` |
| `logging/` | `Logger`, le masquage des secrets, la trace W3C de la requête | `backend/process/logging.md` |
| `metrics/` | les mesures au format de Prometheus et leur somme entre isolates | `backend/process/metrics.md` |
