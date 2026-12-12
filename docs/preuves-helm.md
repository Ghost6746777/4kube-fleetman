# Preuves : helm lint

Les six charts de composants passent `helm lint` sans erreur ni avertissement. La seule ligne affichée est un `[INFO]` : Helm recommande d'ajouter une icône dans `Chart.yaml`, ce qui est facultatif.

Les archives de `fleetman-lib` ne sont pas dans Git (`charts/*/charts/*.tgz` est ignoré), il faut donc les récupérer avec `helm dependency update` avant de lancer le lint. C'est ce que fait la boucle ci-dessous, lancée le 12 décembre 2026 à la racine du dépôt :

```
for c in charts/fleetman-*; do [ "$c" = charts/fleetman-lib ] && continue; helm dependency update "$c" && helm lint "$c"; done
```

Sortie :

```
Hang tight while we grab the latest from your chart repositories...
...Successfully got an update from the "argo" chart repository
Update Complete. ⎈Happy Helming!⎈
Saving 1 charts
Deleting outdated charts
==> Linting charts/fleetman-api-gateway
[INFO] Chart.yaml: icon is recommended

1 chart(s) linted, 0 chart(s) failed
Hang tight while we grab the latest from your chart repositories...
...Successfully got an update from the "argo" chart repository
Update Complete. ⎈Happy Helming!⎈
Saving 1 charts
Deleting outdated charts
==> Linting charts/fleetman-mongodb
[INFO] Chart.yaml: icon is recommended

1 chart(s) linted, 0 chart(s) failed
Hang tight while we grab the latest from your chart repositories...
...Successfully got an update from the "argo" chart repository
Update Complete. ⎈Happy Helming!⎈
Saving 1 charts
Deleting outdated charts
==> Linting charts/fleetman-position-simulator
[INFO] Chart.yaml: icon is recommended

1 chart(s) linted, 0 chart(s) failed
Hang tight while we grab the latest from your chart repositories...
...Successfully got an update from the "argo" chart repository
Update Complete. ⎈Happy Helming!⎈
Saving 1 charts
Deleting outdated charts
==> Linting charts/fleetman-position-tracker
[INFO] Chart.yaml: icon is recommended

1 chart(s) linted, 0 chart(s) failed
Hang tight while we grab the latest from your chart repositories...
...Successfully got an update from the "argo" chart repository
Update Complete. ⎈Happy Helming!⎈
Saving 1 charts
Deleting outdated charts
==> Linting charts/fleetman-queue
[INFO] Chart.yaml: icon is recommended

1 chart(s) linted, 0 chart(s) failed
Hang tight while we grab the latest from your chart repositories...
...Successfully got an update from the "argo" chart repository
Update Complete. ⎈Happy Helming!⎈
Saving 1 charts
Deleting outdated charts
==> Linting charts/fleetman-web-app
[INFO] Chart.yaml: icon is recommended

1 chart(s) linted, 0 chart(s) failed
```
