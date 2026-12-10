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

Le test complet, avec le nœud coupé et les sorties minute par minute, est dans
[preuves-panne.md](preuves-panne.md). Cette section explique ce qu'il implique
pour les deux composants qui ne sont pas interchangeables.

### MongoDB

Le chart déclare `replicaCount: 1` et `strategy: Recreate`. Deux instances de
mongod ne peuvent pas partager le même volume : la seconde échoue sur le verrou
`/data/db/mongod.lock`.

Le PersistentVolume vient d'un provisionneur local. Le volume est donc sur le
disque d'un seul nœud, et le PV porte une affinité vers ce nœud. Quand il tombe,
le Pod ne peut être planifié nulle part ailleurs et reste `Pending`. Les données
ne sont pas perdues pour autant, elles restent sur le disque, et le Pod redémarre
au retour du nœud.

Conséquence sur le reste de la chaîne : le `position-tracker` dépend de la base.
Sa sonde de readiness échoue, y compris sur la réplique qui tourne sur un nœud
sain, et le Service se retrouve sans endpoint. L'interface reste joignable, mais
la carte ne reçoit plus de positions tant que la base est indisponible.

MongoDB est le point faible de la chaîne : le seul composant qui ne peut pas
repartir sur un autre nœud.

### Le sort de la queue

`fleetman-queue` tourne en une seule instance, volontairement : deux instances
d'ActiveMQ se partageraient les messages au lieu de les dupliquer. Elle n'utilise
pas de volume persistant.

Pendant le test elle était sur `fleetman-worker` et n'a pas été touchée. Si
c'était son nœud qui tombait, elle serait recréée ailleurs, contrairement à
MongoDB, puisque rien ne la lie à un disque. Les positions en transit dans la
file seraient perdues, mais ce sont des données éphémères : le
`position-simulator` en émet de nouvelles en continu et l'historique est déjà en
base.

### Justification du choix de stockage

Le stockage local a été retenu parce que la StorageClass par défaut du cluster est
un provisionneur local. C'est suffisant pour démontrer la persistance, mais c'est
précisément ce qui lie la base à un nœud.

Deux solutions pour lever cette limite :

1. **Un stockage réseau ou répliqué** : un disque cloud via un pilote CSI, Longhorn
   ou Ceph. Le volume suit alors le Pod sur n'importe quel nœud.
2. **La réplication au niveau de MongoDB** : un replica set dans un StatefulSet, avec
   une PVC par réplique. Chaque réplique détient une copie complète des données et
   l'élection d'un nouveau primaire est automatique.
