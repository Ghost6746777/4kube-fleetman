# Preuves - MongoDB

Cluster : Docker Desktop, 1 nœud, Kubernetes v1.36.1
Installation : `helm install mongo charts/fleetman-mongodb -n fleetman`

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
## Comportement en cas de panne d'un nœud worker

### MongoDB

Le chart déclare `replicaCount: 1` et `strategy: Recreate`. Deux instances de
mongod ne peuvent pas partager le même volume : la seconde échoue sur le verrou
`/data/db/mongod.lock`.

Le PersistentVolume est fourni par la StorageClass par défaut du cluster, qui
est un provisionneur local (`hostpath` sur Docker Desktop, `local-path` sur
kind). Le volume est donc physiquement sur le disque d'un seul nœud.

Si ce nœud tombe :

- les données ne sont pas perdues, elles restent sur le disque du nœud ;
- le Pod ne peut pas être replanifié ailleurs, le volume n'existant que sur ce
  nœud. Il reste `Pending` avec un conflit d'affinité de volume ;
- au retour du nœud, le Pod redémarre et retrouve ses données.

MongoDB est donc le point faible de la chaîne : c'est le seul composant qui ne
peut pas repartir sur un autre nœud.
### La queue

`fleetman-queue` tourne aussi en une seule instance : deux instances d'ActiveMQ
se partageraient les messages au lieu de les dupliquer. Elle n'utilise pas de
volume persistant.

Si son nœud tombe, elle est recréée sur un autre nœud. Les positions en transit
dans la file sont perdues, mais il s'agit de données éphémères : le
`position-simulator` en émet de nouvelles en continu, et l'historique est déjà
en base. La carte se remplit à nouveau après quelques secondes.
### Justification du choix de stockage

Le stockage local a été retenu parce que le cluster du projet est local et que
sa StorageClass par défaut est un provisionneur local. C'est suffisant pour
démontrer la persistance, mais cela lie la base à un nœud.

Deux solutions pour lever cette limite :

1. **Un stockage réseau ou répliqué** : un disque cloud via un pilote CSI,
   Longhorn ou Ceph. Le volume suit alors le Pod sur n'importe quel nœud.
2. **La réplication au niveau de MongoDB** : un replica set dans un
   StatefulSet, avec une PVC par réplique. Chaque réplique détient une copie
   complète des données, et l'élection d'un nouveau primaire est automatique.

Les composants sans état (`web-app`, `api-gateway`, `position-tracker`), eux,
n'ont aucun volume à suivre : ils sont recréés sur un autre nœud sans rien
perdre, et leur nombre de répliques se règle dans leurs values.
