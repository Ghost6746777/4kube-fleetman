# Preuves - MongoDB

Les preuves de persistance et du Secret ont été faites sur un cluster local
(Docker Desktop, un seul nœud, Kubernetes v1.36.1), avec une installation
manuelle : `helm install mongo charts/fleetman-mongodb -n fleetman`.

La panne d'un nœud worker a été testée sur le cluster de démonstration à trois
workers, où l'application est déployée par Argo CD.

Les commandes `mongosh` ci-dessous passent par les identifiants de la base. Le
mot de passe n'est pas recopié ici, il vient du Secret `fleetman-mongodb` :
remplacer `<mot-de-passe>` par sa valeur.

## PVC liée à un volume

```
$ kubectl get pods,pvc -n fleetman
NAME                                    READY   STATUS    RESTARTS   AGE
pod/fleetman-mongodb-54c76c6bcd-hf2pq   1/1     Running   1          17h

NAME                                     STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS
persistentvolumeclaim/fleetman-mongodb   Bound    pvc-37724386-b9ff-42f8-8095-3e015d44b6e8   1Gi        RWO            hostpath
```

Statut `Bound` : un volume de 1 Gi est attribué.

## Les données survivent à la suppression du Pod

Insertion d'un document :

```
$ kubectl exec -n fleetman deploy/fleetman-mongodb -- mongosh -u fleetman -p '<mot-de-passe>' --authenticationDatabase admin --quiet --eval "db.getSiblingDB('fleetman').vehicules.insertOne({nom: 'bus-42', position: 'Caen'})"
{
  acknowledged: true,
  insertedId: ObjectId('6b104b3f5cbe7af1787fc88c')
}
```

Suppression du Pod :

```
$ kubectl delete pod -n fleetman -l app.kubernetes.io/name=fleetman-mongodb
pod "fleetman-mongodb-54c76c6bcd-hf2pq" deleted from fleetman namespace

$ kubectl get pods -n fleetman
NAME                                READY   STATUS    RESTARTS   AGE
fleetman-mongodb-54c76c6bcd-6mxpx   1/1     Running   0          14s
```

Relecture depuis le Pod recréé par le Deployment :

```
$ kubectl exec -n fleetman deploy/fleetman-mongodb -- mongosh -u fleetman -p '<mot-de-passe>' --authenticationDatabase admin --quiet --eval "db.getSiblingDB('fleetman').vehicules.find().toArray()"
[
  {
    _id: ObjectId('6b104b3f5cbe7af1787fc88c'),
    nom: 'bus-42',
    position: 'Caen'
  }
]
```

Même `_id` avant et après, sur un Pod dont le nom a changé : les données sont
dans le volume monté sur `/data/db`, pas dans le conteneur.

## Secret chiffré

Le chart ne contient aucun identifiant : il lit le Secret `fleetman-mongodb`
par `secretKeyRef`. Le Secret est versionné chiffré dans
`manifests/fleetman-mongodb-sealedsecret.yaml`
(Sealed Secrets, chart 2.22.0, kubeseal 0.41.2).

Le chiffrement utilise le certificat public commun du cluster
(`cluster/sealed-secrets-public.crt`) : seul le contrôleur qui tourne dans ce
cluster possède la clé privée correspondante.

Authentification active sur la base :

```
$ kubectl exec -n fleetman deploy/fleetman-mongodb -- mongosh --quiet --eval "db.getSiblingDB('fleetman').vehicules.find().toArray()"
MongoServerError: Command find requires authentication
```

Le contrôleur recrée le Secret à partir du seul fichier chiffré :

```
$ kubectl delete secret fleetman-mongodb -n fleetman
secret "fleetman-mongodb" deleted from fleetman namespace

$ kubectl apply -f manifests/fleetman-mongodb-sealedsecret.yaml
sealedsecret.bitnami.com/fleetman-mongodb created

$ kubectl get secret fleetman-mongodb -n fleetman
NAME               TYPE     DATA   AGE
fleetman-mongodb   Opaque   2      13s
```

## Comportement en cas de panne d'un nœud worker

Test réalisé sur le cluster de démonstration (kind, un control-plane et trois
workers) en coupant `fleetman-worker2`, le nœud qui hébergeait MongoDB.

### Répartition des Pods avant la panne

```
$ kubectl get pods -o wide -n fleetman
NAME                                           READY   STATUS    RESTARTS   AGE   IP           NODE
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          12m   10.244.1.8   fleetman-worker
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          12m   10.244.2.5   fleetman-worker3
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          15m   10.244.3.6   fleetman-worker2
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          34m   10.244.2.4   fleetman-worker3
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          34m   10.244.3.4   fleetman-worker2
fleetman-position-tracker-7f4985b954-st5dc     1/1     Running   0          34m   10.244.1.6   fleetman-worker
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          49m   10.244.1.5   fleetman-worker
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          11m   10.244.2.6   fleetman-worker3
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          11m   10.244.3.7   fleetman-worker2
```

`api-gateway`, `position-tracker` et `web-app` ont deux répliques placées sur deux
nœuds différents, grâce aux `topologySpreadConstraints`. MongoDB n'a qu'une seule
instance, ici sur `fleetman-worker2`.

Un marqueur est écrit dans la base avant de couper le nœud :

```
{
  acknowledged: true,
  insertedId: ObjectId('6b107d1d5219c5d8461e77bd')
}

preuve.panne : 1 documents
test.vehiclePosition : 10814 documents
```

### Pendant la panne

`fleetman-worker2` passe en `NotReady`, mais pendant cinq minutes ses Pods
continuent de s'afficher en `Running` :

```
$ kubectl get nodes
fleetman-worker2         NotReady   <none>   5d9h   v1.37.0

$ kubectl get pods -o wide -n fleetman
fleetman-mongodb-777c56bf85-r9qzb            1/1   Running   0   17m   10.244.3.6   fleetman-worker2
fleetman-position-tracker-7f4985b954-st5dc   0/1   Running   0   36m   10.244.1.6   fleetman-worker
```

Kubernetes ne sait pas si le nœud est mort ou seulement injoignable. Il attend
cinq minutes, la tolérance par défaut sur `node.kubernetes.io/unreachable`, avant
d'expulser ses Pods. C'est ce qui se produit à la cinquième minute :

```
fleetman-mongodb-777c56bf85-hhmg4            0/1   Pending             0   8s    <none>       <none>
fleetman-mongodb-777c56bf85-r9qzb            1/1   Terminating         0   22m   10.244.3.6   fleetman-worker2
fleetman-position-tracker-7f4985b954-pp527   0/1   ContainerCreating   0   8s    <none>       fleetman-worker3
fleetman-web-app-597c846bf8-7j2wp            0/1   ContainerCreating   0   8s    <none>       fleetman-worker
```

Les composants sans état sont recréés sur les nœuds restants. MongoDB, lui, reste
`Pending`.

### Pourquoi MongoDB ne repart pas ailleurs

```
$ kubectl describe pod fleetman-mongodb-777c56bf85-hhmg4 -n fleetman
Events:
  Type     Reason            Age     From                Message
  Warning  FailedScheduling  3m47s   default-scheduler   0/4 nodes are available: 2 node(s) didn't match PersistentVolume's node affinity, 2 node(s) had untolerated taint(s).
```

Le PersistentVolume vient d'un provisionneur local : il est physiquement sur le
disque de `fleetman-worker2` et porte une affinité de nœud vers lui. Les deux autres
workers ne la satisfont pas, le control-plane et le nœud en panne portent des taints.
Aucun nœud ne convient, le Pod attend.

Les données ne sont pas perdues pour autant : elles restent sur le disque du nœud.

### Conséquence sur le reste de l'application

`web-app` et `api-gateway` continuent de répondre. En revanche le
`position-tracker` dépend de MongoDB : sa sonde de readiness échoue, y compris sur
la réplique qui tourne sur un nœud sain, et le Service se retrouve sans endpoint.

```
$ kubectl get endpoints fleetman-position-tracker -n fleetman
NAME                        ENDPOINTS   AGE
fleetman-position-tracker               44m
```

L'interface reste donc joignable, mais la carte ne reçoit plus de positions tant
que la base est indisponible.

### Après le retour du nœud

```
$ kubectl get nodes
fleetman-worker2         Ready    <none>   5d9h   v1.37.0

$ kubectl get pods -o wide -n fleetman
fleetman-mongodb-777c56bf85-hhmg4            1/1   Running   0   5m35s   10.244.3.2   fleetman-worker2
fleetman-position-tracker-7f4985b954-pp527   1/1   Running   0   5m35s   10.244.2.7   fleetman-worker3
fleetman-position-tracker-7f4985b954-st5dc   1/1   Running   0   46m     10.244.1.6   fleetman-worker
```

Le volume redevient disponible, le Pod est planifié sur `fleetman-worker2` et
MongoDB redémarre. Le marqueur écrit avant la panne est toujours là :

```
[
  {
    marqueur: 'ecrit-avant-la-panne',
    date: ISODate('2026-12-02T20:18:37.909Z')
  }
]

preuve.panne : 1 documents
test.vehiclePosition : 14815 documents
```

Aucune donnée perdue, et les positions ont repris : la collection est passée de
10 814 à 14 815 documents.

### Le sort de la queue

`fleetman-queue` tourne en une seule instance, volontairement : deux instances
d'ActiveMQ se partageraient les messages au lieu de les dupliquer. Elle n'utilise
pas de volume persistant.

Pendant ce test elle était sur `fleetman-worker` et n'a pas été touchée. Si c'était
son nœud qui tombait, elle serait recréée ailleurs, contrairement à MongoDB, puisque
rien ne la lie à un disque. Les positions en transit dans la file seraient perdues,
mais ce sont des données éphémères : le `position-simulator` en émet de nouvelles en
continu et l'historique est déjà en base.

### Justification du choix de stockage

Le stockage local a été retenu parce que la StorageClass par défaut du cluster est
un provisionneur local. C'est suffisant pour démontrer la persistance, mais c'est
précisément ce qui lie la base à un nœud, comme le test ci-dessus le montre.

Deux solutions pour lever cette limite :

1. **Un stockage réseau ou répliqué** : un disque cloud via un pilote CSI, Longhorn
   ou Ceph. Le volume suit alors le Pod sur n'importe quel nœud.
2. **La réplication au niveau de MongoDB** : un replica set dans un StatefulSet, avec
   une PVC par réplique. Chaque réplique détient une copie complète des données et
   l'élection d'un nouveau primaire est automatique.
