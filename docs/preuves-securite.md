# Preuves - Sécurité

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

## Isolation réseau

Les NetworkPolicies de `manifests/networkpolicies/` appliquées, puis tous les
Deployments relancés pour couper les connexions ouvertes avant :

```
$ kubectl apply -f manifests/networkpolicies/
networkpolicy.networking.k8s.io/allow-dns created
networkpolicy.networking.k8s.io/default-deny created
networkpolicy.networking.k8s.io/fleetman-api-gateway created
networkpolicy.networking.k8s.io/fleetman-mongodb created
networkpolicy.networking.k8s.io/fleetman-position-simulator created
networkpolicy.networking.k8s.io/fleetman-position-tracker created
networkpolicy.networking.k8s.io/fleetman-queue created
networkpolicy.networking.k8s.io/fleetman-web-app created

$ kubectl rollout restart deployment -n fleetman
```

Tous les Pods sont revenus en `1/1 Running` et les véhicules se déplacent sur la
carte : les flux autorisés passent. Depuis un Pod de la web-app :

```
$ kubectl exec -n fleetman deploy/fleetman-web-app -- wget -T 3 -O /dev/null http://fleetman-api-gateway:8080/
Connecting to fleetman-api-gateway:8080 (10.96.250.63:8080)
null                 100% |*******************************|    71   0:00:00 ETA

$ kubectl exec -n fleetman deploy/fleetman-web-app -- wget -T 3 -O /dev/null http://fleetman-mongodb:27017/
Connecting to fleetman-mongodb:27017 (10.96.141.21:27017)
wget: download timed out
command terminated with exit code 1

$ kubectl exec -n fleetman deploy/fleetman-web-app -- wget -T 3 -O /dev/null http://example.com/
Connecting to example.com (104.20.23.154:80)
wget: download timed out
command terminated with exit code 1
```

La web-app joint l'API Gateway, qui fait partie de ses flux. MongoDB et internet
ne répondent pas : les noms se résolvent (le DNS est autorisé), mais les
connexions n'aboutissent pas.
