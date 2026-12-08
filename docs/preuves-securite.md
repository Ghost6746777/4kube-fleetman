# Preuves - Sécurité des Pods

Cluster : Docker Desktop (kind), 2 nœuds, Kubernetes v1.36.1
Installation : les 6 charts avec `helm upgrade --install`, dans le namespace
`fleetman` créé à partir de `manifests/namespace.yaml`.

## Les Pods respectent le profil restricted

Le namespace était d'abord en `warn` seulement. L'installation des 6 charts n'a
affiché aucun avertissement `would violate PodSecurity`. Passage en `enforce`
simulé côté serveur :

```
$ kubectl label --dry-run=server --overwrite ns fleetman pod-security.kubernetes.io/enforce=restricted
namespace/fleetman labeled (server dry run)
```

Aucun avertissement : tous les Pods en cours d'exécution sont conformes.

## Les Pods sont acceptés en mode enforce

Application du namespace avec `enforce: restricted`, puis recréation des Pods de
l'api-gateway :

```
$ kubectl apply -f manifests/namespace.yaml
namespace/fleetman configured

$ kubectl rollout restart deployment -n fleetman fleetman-api-gateway
deployment.apps/fleetman-api-gateway restarted

$ kubectl rollout status deployment -n fleetman fleetman-api-gateway
Waiting for deployment "fleetman-api-gateway" rollout to finish: 1 out of 2 new replicas have been updated...
Waiting for deployment "fleetman-api-gateway" rollout to finish: 1 out of 2 new replicas have been updated...
Waiting for deployment "fleetman-api-gateway" rollout to finish: 1 out of 2 new replicas have been updated...
Waiting for deployment "fleetman-api-gateway" rollout to finish: 1 old replicas are pending termination...
Waiting for deployment "fleetman-api-gateway" rollout to finish: 1 old replicas are pending termination...
Waiting for deployment "fleetman-api-gateway" rollout to finish: 1 old replicas are pending termination...
deployment "fleetman-api-gateway" successfully rolled out
```

Un Pod refusé par le contrôle d'admission aurait bloqué le déploiement.

## Utilisateur non-root et système de fichiers en lecture seule

```
$ kubectl exec -n fleetman deploy/fleetman-api-gateway -- id
uid=1000 gid=1000 groups=1000

$ kubectl exec -n fleetman deploy/fleetman-api-gateway -- touch /test
touch: cannot touch '/test': Read-only file system
command terminated with exit code 1
```

Le processus tourne avec l'uid 1000 et ne peut pas écrire en dehors de ses
volumes `emptyDir`. Avec ces réglages, l'application fonctionne : les véhicules
se déplacent sur la carte (`kubectl port-forward -n fleetman svc/fleetman-web-app 8080:80`).
