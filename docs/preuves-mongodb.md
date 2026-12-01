# Preuves - MongoDB

Cluster : Docker Desktop, 1 nœud, Kubernetes v1.36.1
Installation : `helm install mongo charts/fleetman-mongodb -n fleetman`

## PVC liée à un volume

```
$ kubectl get pods,pvc -n fleetman
NAME                                    READY   STATUS    RESTARTS   AGE
pod/fleetman-mongodb-558fcb5574-ff5ms   1/1     Running   0          67s

NAME                                     STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS
persistentvolumeclaim/fleetman-mongodb   Bound    pvc-1cf682dc-a0a0-4e80-8c1e-361bf7d74a43   1Gi        RWO            hostpath
```

Statut `Bound` : un volume de 1 Gi est attribué.

## Les données survivent à la suppression du Pod

Insertion d'un document :

```
$ kubectl exec -n fleetman deploy/fleetman-mongodb -- mongosh --quiet --eval "db.getSiblingDB('fleetman').vehicules.insertOne({nom:'camion-test'})"
{
  acknowledged: true,
  insertedId: ObjectId('6b0f4126a90c6584d6156cb5')
}
```

Suppression du Pod :

```
$ kubectl delete pod -n fleetman -l app.kubernetes.io/name=fleetman-mongodb
pod "fleetman-mongodb-558fcb5574-ff5ms" deleted from fleetman namespace
```

Relecture depuis le Pod recréé par le Deployment :

```
$ kubectl exec -n fleetman deploy/fleetman-mongodb -- mongosh --quiet --eval "db.getSiblingDB('fleetman').vehicules.find().toArray()"
[ { _id: ObjectId('6b0f4126a90c6584d6156cb5'), nom: 'camion-test' } ]
```

Même `_id` avant et après : les données sont dans le volume monté sur
`/data/db`, pas dans le conteneur.
## Secret chiffré

Le chart ne contient aucun identifiant : il lit le Secret `fleetman-mongodb`
par `secretKeyRef`. Le Secret est versionné chiffré dans
`manifests/fleetman-mongodb-sealedsecret.yaml`
(Sealed Secrets, chart 2.22.0, kubeseal 0.41.2).

Authentification active sur la base :

```
$ kubectl exec -n fleetman deploy/fleetman-mongodb -- mongosh --quiet --eval "db.getSiblingDB('fleetman').vehicules.find().toArray()"
MongoServerError: Command find requires authentication
```

Le contrôleur recrée le Secret à partir du seul fichier chiffré :

```
$ kubectl delete secret fleetman-mongodb -n fleetman
secret "fleetman-mongodb" deleted from fleetman namespace

$ kubectl apply -f manifests\fleetman-mongodb-sealedsecret.yaml
sealedsecret.bitnami.com/fleetman-mongodb created

$ kubectl get secret fleetman-mongodb -n fleetman
NAME               TYPE     DATA   AGE
fleetman-mongodb   Opaque   2      13s
```