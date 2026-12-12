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

L'API Gateway répond. MongoDB et internet non : le nom se résout (DNS autorisé),
mais la connexion n'aboutit pas.

## Accès à la web-app par la Gateway seulement

Test du 11 décembre sur le même cluster, Envoy Gateway installé avec Helm, puis
`manifests/gateway/` et `manifests/networkpolicies/` appliqués :

```
$ helm list -n envoy-gateway-system
NAME	NAMESPACE           	REVISION	UPDATED                              	STATUS  	CHART              	APP VERSION
eg  	envoy-gateway-system	1       	2026-12-11 19:02:12.8302852 +0100 CET	deployed	gateway-helm-v1.8.0	v1.8.0

$ kubectl get gateway -n fleetman
NAME       CLASS           ADDRESS         PROGRAMMED   AGE
fleetman   envoy-gateway   10.96.187.194   True         8m14s

$ kubectl get pods -n envoy-gateway-system --show-labels
NAME                                                READY   STATUS    RESTARTS   AGE     LABELS
envoy-fleetman-fleetman-df713107-86485dc94d-sp9cd   2/2     Running   0          7m58s   app.kubernetes.io/component=proxy,app.kubernetes.io/managed-by=envoy-gateway,app.kubernetes.io/name=envoy,gateway.envoyproxy.io/owning-gateway-name=fleetman,gateway.envoyproxy.io/owning-gateway-namespace=fleetman,pod-template-hash=86485dc94d
envoy-gateway-7df4df847c-qrs89                      1/1     Running   0          8m13s   app.kubernetes.io/instance=eg,app.kubernetes.io/name=gateway-helm,control-plane=envoy-gateway,pod-template-hash=7df4df847c
```

Par un port-forward sur le Service du proxy, la page et l'API répondent, et la
carte affiche les véhicules en mouvement (les `curl.exe` sont lancés depuis
PowerShell) :

```
$ kubectl port-forward -n envoy-gateway-system svc/envoy-fleetman-fleetman-df713107 8080:80

> curl.exe -s -o NUL -w "%{http_code}`n" http://localhost:8080/
200
> curl.exe -s http://localhost:8080/api/vehicles/
[{"name":"Electronics Pcb Rush Deliveries","lat":53.3690160,"longitude":-1.5017030,"timestamp":"2026-12-11T18:12:32.436+0000","speed":14.973671729199861},{"name...
```

![La carte servie par la Gateway sur http://localhost:8888](captures/carte-via-gateway.png)

Depuis un Pod du namespace `default`, la web-app n'est pas joignable
directement, mais elle l'est en passant par le proxy :

```
$ kubectl run np-test -n default --image=busybox:1.36 --restart=Never --rm -i --command -- wget -T 3 -O /dev/null http://fleetman-web-app.fleetman.svc.cluster.local/
Connecting to fleetman-web-app.fleetman.svc.cluster.local (10.96.245.65:80)
wget: download timed out
pod "np-test" deleted from default namespace

$ kubectl run np-test2 -n default --image=busybox:1.36 --restart=Never --rm -i --command -- wget -T 3 -O /dev/null http://envoy-fleetman-fleetman-df713107.envoy-gateway-system.svc.cluster.local/
Connecting to envoy-fleetman-fleetman-df713107.envoy-gateway-system.svc.cluster.local (10.96.187.194:80)
saving to '/dev/null'
null                 100% |********************************|   598  0:00:00 ETA
'/dev/null' saved
pod "np-test2" deleted from default namespace
```

Un Pod de `envoy-gateway-system` qui porte seulement l'ancien label
`app.kubernetes.io/name: envoy` est refusé :

```
$ kubectl run np-test3 -n envoy-gateway-system --image=busybox:1.36 --labels=app.kubernetes.io/name=envoy --restart=Never --rm -i --command -- wget -T 3 -O /dev/null http://fleetman-web-app.fleetman.svc.cluster.local/
Connecting to fleetman-web-app.fleetman.svc.cluster.local (10.96.245.65:80)
wget: download timed out
pod "np-test3" deleted from envoy-gateway-system namespace
```
