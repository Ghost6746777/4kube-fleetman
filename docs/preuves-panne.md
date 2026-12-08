# Preuves : perte d'un nœud worker

Test fait le 2 décembre 2026 sur le cluster de démonstration (un control-plane, trois workers). On coupe brutalement le nœud `fleetman-worker2` avec `docker stop`, comme une panne de courant. Il hébergeait MongoDB, un des deux trackers et une des deux web-app.

Avant de couper, on écrit un document marqueur dans MongoDB. On le relit après la panne pour vérifier que les données ont survécu. Les lectures se font avec les identifiants du Secret, sans jamais les afficher.

## Ce qui s'est passé

| Heure | Événement |
|---|---|
| 22:18 | État normal. Marqueur écrit, 10 814 positions en base |
| 22:19 | Arrêt de `fleetman-worker2` |
| 22:20 | Le nœud passe en `NotReady`. Kubernetes ne déplace encore rien |
| 22:25 | Après cinq minutes (délai par défaut), les Pods du nœud passent en `Terminating` et sont recréés ailleurs : la web-app sur `fleetman-worker`, le tracker sur `fleetman-worker3` |
| 22:25 | Le nouveau Pod MongoDB reste en `Pending` : son volume est sur le nœud coupé |
| 22:26 | Les trackers ne sont plus prêts, leur Service n'a plus aucun endpoint. La base est injoignable |
| 22:29 | Redémarrage de `fleetman-worker2` |
| 22:31 | MongoDB redémarre sur son nœud. Le marqueur est toujours là, la base compte 14 815 positions |

L'API Gateway n'a pas été touchée : ses deux réplicas étaient sur les autres nœuds. La web-app est restée joignable grâce à son second réplica. Par contre, sans MongoDB, le tracker ne répond plus et la carte ne se met plus à jour.

## Pourquoi MongoDB ne repart pas ailleurs

```
--- Raison du Pending du nouveau Pod MongoDB
Events:
  Type     Reason            Age    From               Message
  ----     ------            ----   ----               -------
  Warning  FailedScheduling  3m47s  default-scheduler  0/4 nodes are available: 2 node(s) didn't match PersistentVolume's node affinity, 2 node(s) had untolerated taint(s). preemption: 0/4 nodes are available: 4 Preemption is not helpful for scheduling.
```

Deux nœuds sont exclus parce que le volume de MongoDB est attaché à `fleetman-worker2` (`didn't match PersistentVolume's node affinity`), les deux autres parce qu'ils sont indisponibles (le nœud en panne et le control-plane).

## Sorties complètes

<details>
<summary>Afficher les sorties minute par minute</summary>

```
===== AVANT LA PANNE (mer.  2 déc. 2026 22:18:30 EET) =====
Noeud hebergeant MongoDB : fleetman-worker2
NAME                     STATUS   ROLES           AGE    VERSION
fleetman-control-plane   Ready    control-plane   5d9h   v1.37.0
fleetman-worker          Ready    <none>          5d9h   v1.37.0
fleetman-worker2         Ready    <none>          5d9h   v1.37.0
fleetman-worker3         Ready    <none>          5d9h   v1.37.0
NAME                                           READY   STATUS    RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          12m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          12m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          15m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          34m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          34m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     1/1     Running   0          34m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          49m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          11m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          11m   10.244.3.7   fleetman-worker2   <none>           <none>

--- Ecriture d un marqueur dans la base
{
  acknowledged: true,
  insertedId: ObjectId('6b107d1d5219c5d8461e77bd')
}
--- Lecture de la base (authentifiee)
[
  {
    marqueur: 'ecrit-avant-la-panne',
    date: ISODate('2026-12-02T20:18:37.909Z')
  }
]
preuve.panne : 1 documents
test.vehiclePosition : 10814 documents

===== PENDANT LA PANNE : 1 min apres l arret de fleetman-worker2 (mer.  2 déc. 2026 22:20:25 EET) =====
NAME                     STATUS     ROLES           AGE    VERSION
fleetman-control-plane   Ready      control-plane   5d9h   v1.37.0
fleetman-worker          Ready      <none>          5d9h   v1.37.0
fleetman-worker2         NotReady   <none>          5d9h   v1.37.0
fleetman-worker3         Ready      <none>          5d9h   v1.37.0
NAME                                           READY   STATUS    RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          14m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          14m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          17m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          36m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          36m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     0/1     Running   0          36m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          51m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          13m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          13m   10.244.3.7   fleetman-worker2   <none>           <none>

===== PENDANT LA PANNE : 2 min apres l arret de fleetman-worker2 (mer.  2 déc. 2026 22:21:25 EET) =====
NAME                     STATUS     ROLES           AGE    VERSION
fleetman-control-plane   Ready      control-plane   5d9h   v1.37.0
fleetman-worker          Ready      <none>          5d9h   v1.37.0
fleetman-worker2         NotReady   <none>          5d9h   v1.37.0
fleetman-worker3         Ready      <none>          5d9h   v1.37.0
NAME                                           READY   STATUS    RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          15m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          15m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          18m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          37m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          37m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     0/1     Running   0          37m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          52m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          14m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          14m   10.244.3.7   fleetman-worker2   <none>           <none>

===== PENDANT LA PANNE : 3 min apres l arret de fleetman-worker2 (mer.  2 déc. 2026 22:22:25 EET) =====
NAME                     STATUS     ROLES           AGE    VERSION
fleetman-control-plane   Ready      control-plane   5d9h   v1.37.0
fleetman-worker          Ready      <none>          5d9h   v1.37.0
fleetman-worker2         NotReady   <none>          5d9h   v1.37.0
fleetman-worker3         Ready      <none>          5d9h   v1.37.0
NAME                                           READY   STATUS    RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          16m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          16m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          19m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          38m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          38m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     0/1     Running   0          38m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          53m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          15m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          15m   10.244.3.7   fleetman-worker2   <none>           <none>

===== PENDANT LA PANNE : 4 min apres l arret de fleetman-worker2 (mer.  2 déc. 2026 22:23:26 EET) =====
NAME                     STATUS     ROLES           AGE    VERSION
fleetman-control-plane   Ready      control-plane   5d9h   v1.37.0
fleetman-worker          Ready      <none>          5d9h   v1.37.0
fleetman-worker2         NotReady   <none>          5d9h   v1.37.0
fleetman-worker3         Ready      <none>          5d9h   v1.37.0
NAME                                           READY   STATUS    RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          17m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          17m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          20m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          39m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          39m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     0/1     Running   0          39m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          54m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          16m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          16m   10.244.3.7   fleetman-worker2   <none>           <none>

===== PENDANT LA PANNE : 5 min apres l arret de fleetman-worker2 (mer.  2 déc. 2026 22:24:26 EET) =====
NAME                     STATUS     ROLES           AGE    VERSION
fleetman-control-plane   Ready      control-plane   5d9h   v1.37.0
fleetman-worker          Ready      <none>          5d9h   v1.37.0
fleetman-worker2         NotReady   <none>          5d9h   v1.37.0
fleetman-worker3         Ready      <none>          5d9h   v1.37.0
NAME                                           READY   STATUS    RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          18m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          18m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          21m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          40m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          40m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     0/1     Running   0          40m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          55m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          17m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          17m   10.244.3.7   fleetman-worker2   <none>           <none>

===== PENDANT LA PANNE : 6 min apres l arret de fleetman-worker2 (mer.  2 déc. 2026 22:25:26 EET) =====
NAME                     STATUS     ROLES           AGE    VERSION
fleetman-control-plane   Ready      control-plane   5d9h   v1.37.0
fleetman-worker          Ready      <none>          5d9h   v1.37.0
fleetman-worker2         NotReady   <none>          5d9h   v1.37.0
fleetman-worker3         Ready      <none>          5d9h   v1.37.0
NAME                                           READY   STATUS              RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running             0          19m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running             0          19m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-hhmg4              0/1     Pending             0          8s    <none>       <none>             <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Terminating         0          22m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running             0          41m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pp527     0/1     ContainerCreating   0          8s    <none>       fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Terminating         0          41m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     0/1     Running             0          41m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running             0          56m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-7j2wp              0/1     ContainerCreating   0          8s    <none>       fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running             0          18m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Terminating         0          18m   10.244.3.7   fleetman-worker2   <none>           <none>

===== PENDANT LA PANNE : 7 min apres l arret de fleetman-worker2 (mer.  2 déc. 2026 22:26:26 EET) =====
NAME                     STATUS     ROLES           AGE    VERSION
fleetman-control-plane   Ready      control-plane   5d9h   v1.37.0
fleetman-worker          Ready      <none>          5d9h   v1.37.0
fleetman-worker2         NotReady   <none>          5d9h   v1.37.0
fleetman-worker3         Ready      <none>          5d9h   v1.37.0
NAME                                           READY   STATUS        RESTARTS   AGE   IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running       0          20m   10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running       0          20m   10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-hhmg4              0/1     Pending       0          69s   <none>       <none>             <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Terminating   0          23m   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running       0          42m   10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pp527     0/1     Running       0          69s   10.244.2.7   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Terminating   0          42m   10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     0/1     Running       0          42m   10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running       0          57m   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-7j2wp              1/1     Running       0          69s   10.244.1.9   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running       0          19m   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Terminating   0          19m   10.244.3.7   fleetman-worker2   <none>           <none>

--- Tentative de lecture de la base pendant la panne
error: unable to upgrade connection: error dialing backend: dial tcp 172.24.0.2:10250: connect: no route to host

--- Pourquoi le nouveau Pod MongoDB ne demarre pas
Volumes:
    Type:       PersistentVolumeClaim (a reference to a PersistentVolumeClaim in the same namespace)
    Type:                    Projected (a volume that contains injected data from multiple sources)
Volumes:
    Type:       PersistentVolumeClaim (a reference to a PersistentVolumeClaim in the same namespace)
    Type:                    Projected (a volume that contains injected data from multiple sources)

--- Raison du Pending du nouveau Pod MongoDB
Events:
  Type     Reason            Age    From               Message
  ----     ------            ----   ----               -------
  Warning  FailedScheduling  3m47s  default-scheduler  0/4 nodes are available: 2 node(s) didn't match PersistentVolume's node affinity, 2 node(s) had untolerated taint(s). preemption: 0/4 nodes are available: 4 Preemption is not helpful for scheduling.

--- Etat du tracker vu par l API
Warning: v1 Endpoints is deprecated in v1.33+; use discovery.k8s.io/v1 EndpointSlice
NAME                        ENDPOINTS   AGE
fleetman-position-tracker               44m

===== APRES LE RETOUR DE fleetman-worker2 (mer.  2 déc. 2026 22:30:53 EET) =====
NAME                     STATUS   ROLES           AGE    VERSION
fleetman-control-plane   Ready    control-plane   5d9h   v1.37.0
fleetman-worker          Ready    <none>          5d9h   v1.37.0
fleetman-worker2         Ready    <none>          5d9h   v1.37.0
fleetman-worker3         Ready    <none>          5d9h   v1.37.0
NAME                                           READY   STATUS    RESTARTS   AGE     IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          24m     10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          24m     10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-hhmg4              1/1     Running   0          5m35s   10.244.3.2   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          46m     10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pp527     1/1     Running   0          5m35s   10.244.2.7   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     1/1     Running   0          46m     10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          61m     10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-7j2wp              1/1     Running   0          5m35s   10.244.1.9   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          24m     10.244.2.6   fleetman-worker3   <none>           <none>

--- Lecture de la base apres la panne (le marqueur doit etre toujours la)
[
  {
    marqueur: 'ecrit-avant-la-panne',
    date: ISODate('2026-12-02T20:18:37.909Z')
  }
]
preuve.panne : 1 documents
test.vehiclePosition : 14815 documents
```

</details>
