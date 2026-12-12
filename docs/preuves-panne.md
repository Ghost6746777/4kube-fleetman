# Preuves : perte d'un nœud worker

Test fait le 2 décembre 2026 sur le cluster de démonstration (un control-plane, trois workers). On coupe brutalement le nœud `fleetman-worker2` avec `docker stop`, comme une panne de courant. Il hébergeait MongoDB, un des deux trackers et une des deux web-app.

Avant de couper, on écrit un document marqueur dans MongoDB. On le relit après la panne pour vérifier que les données ont survécu. Les lectures se font avec les identifiants du Secret, sans jamais les afficher.

Un second test, fait le 12 décembre sur un worker qui n'héberge pas MongoDB, est à la fin de ce fichier.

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

## Deuxième test, 12 décembre : un worker sans MongoDB

Le premier test coupe le nœud qui porte MongoDB, ce qui fige la carte. Pour voir l'autre cas, on a refait la panne sur un worker qui n'héberge ni MongoDB ni le proxy Envoy de la Gateway. Un script, `test-panne-worker.sh`, choisit le nœud, le coupe avec `docker stop`, puis interroge l'application par la Gateway pendant sept minutes : la page d'accueil, cinq appels à `/api/vehicles/` et la position la plus récente renvoyée par l'API.

Le nœud coupé est `fleetman-worker`. Il portait un tracker et une des deux API Gateway. MongoDB était sur `fleetman-worker2` et le proxy Envoy sur `fleetman-worker3`.

| Heure (Paris) | Événement |
|---|---|
| 21:57:56 | Arrêt de `fleetman-worker` |
| 21:58:41 | Premier relevé. Kubernetes voit encore le nœud `Ready`, 2 appels sur 5 aboutissent |
| 21:59:19 | Le nœud passe en `NotReady`. À partir de ce relevé, 5 appels sur 5 aboutissent |
| 21:59:19 à 22:06:52 | 13 relevés d'affilée à 5/5, et la position la plus récente avance à chaque relevé |
| vers 22:04 | Après le délai de cinq minutes, une API Gateway et un tracker sont recréés sur `fleetman-worker3` |
| 22:06:53 | Redémarrage de `fleetman-worker` |

La page d'accueil a répondu 200 aux 17 relevés. Pendant la panne, l'application est restée utilisable avec un seul réplica de l'API Gateway et du tracker sur les nœuds restants, et MongoDB, intact sur `fleetman-worker2`, a continué à enregistrer les positions. Les horodatages renvoyés par l'API sont en UTC, une heure de moins que l'heure de Paris.

Trois relevés sur 17 ne sont pas à 5/5 :

- 21:57:55, avant la panne : 4/5. Une requête a dépassé le délai de 4 secondes de `curl`, la mesure a donc un peu de bruit.
- 21:58:41, 45 secondes après l'arrêt : 2/5. Kubernetes n'avait pas encore déclaré le nœud perdu, et une partie des requêtes partait probablement encore vers les Pods du nœud coupé.
- 22:07:32, 39 secondes après le retour du nœud : 3/5. On n'a pas vérifié la cause.

Ce test complète le premier. Quand le nœud perdu n'héberge pas MongoDB, les composants à deux réplicas répartis sur des nœuds différents suffisent à garder l'application disponible. MongoDB reste le seul composant dont la panne du nœud arrête la carte.

### Sorties complètes

<details>
<summary>Afficher la sortie du script</summary>

```
== Test de panne d'un worker sans MongoDB : sam. 12 déc. 2026 21:57:28
MongoDB tourne sur  : fleetman-worker2
Proxy Envoy sur      : fleetman-worker3 
Worker qui sera coupe: fleetman-worker (1 pod(s) web-app/tracker dessus)

== AVANT : noeuds
NAME                     STATUS   ROLES           AGE   VERSION   INTERNAL-IP   EXTERNAL-IP   OS-IMAGE                       KERNEL-VERSION            CONTAINER-RUNTIME
fleetman-control-plane   Ready    control-plane   15d   v1.37.0   172.24.0.2    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4
fleetman-worker          Ready    <none>          15d   v1.37.0   172.24.0.3    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4
fleetman-worker2         Ready    <none>          15d   v1.37.0   172.24.0.7    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4
fleetman-worker3         Ready    <none>          15d   v1.37.0   172.24.0.4    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4

== AVANT : pods
NAME                                          READY   STATUS    RESTARTS       AGE     IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-6668c6656-8tnqr          1/1     Running   6 (18m ago)    4d12h   10.244.3.8   fleetman-worker2   <none>           <none>
fleetman-api-gateway-6668c6656-mgf67          1/1     Running   5 (18m ago)    4d12h   10.244.1.4   fleetman-worker    <none>           <none>
fleetman-mongodb-5858c97c47-8gqlv             1/1     Running   6 (18m ago)    4d12h   10.244.3.7   fleetman-worker2   <none>           <none>
fleetman-position-simulator-dc6658b79-dnnfc   1/1     Running   6 (18m ago)    4d12h   10.244.3.3   fleetman-worker2   <none>           <none>
fleetman-position-tracker-d7d8f8488-jbzf4     1/1     Running   6 (18m ago)    4d12h   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-position-tracker-d7d8f8488-trjht     1/1     Running   6 (18m ago)    4d12h   10.244.3.5   fleetman-worker2   <none>           <none>
fleetman-queue-878f867b7-zpvps                1/1     Running   6 (18m ago)    4d12h   10.244.3.2   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-l86xb             1/1     Running   15 (18m ago)   4d12h   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-mdml2             1/1     Running   16 (18m ago)   4d12h   10.244.2.4   fleetman-worker3   <none>           <none>

== Etat normal (2 mesures)
21:57:40 page=200 api=5/5 derniere_position=2026-12-12T20:57:38.890+0000
         fleetman-control-plane=Ready fleetman-worker=Ready fleetman-worker2=Ready fleetman-worker3=Ready 
21:57:55 page=200 api=4/5 derniere_position=2026-12-12T20:57:54.800+0000
         fleetman-control-plane=Ready fleetman-worker=Ready fleetman-worker2=Ready fleetman-worker3=Ready 

== 21:57:56 : docker stop fleetman-worker (panne brutale)
21:58:41 page=200 api=2/5 derniere_position=aucune
         fleetman-control-plane=Ready fleetman-worker=Ready fleetman-worker2=Ready fleetman-worker3=Ready 
21:59:19 page=200 api=5/5 derniere_position=2026-12-12T20:59:19.003+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
--- pods apres 60 s
NAME                                          READY   STATUS    RESTARTS       AGE     IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-6668c6656-8tnqr          1/1     Running   6 (20m ago)    4d12h   10.244.3.8   fleetman-worker2   <none>           <none>
fleetman-api-gateway-6668c6656-mgf67          1/1     Running   5 (20m ago)    4d12h   10.244.1.4   fleetman-worker    <none>           <none>
fleetman-mongodb-5858c97c47-8gqlv             1/1     Running   6 (20m ago)    4d12h   10.244.3.7   fleetman-worker2   <none>           <none>
fleetman-position-simulator-dc6658b79-dnnfc   1/1     Running   6 (20m ago)    4d12h   10.244.3.3   fleetman-worker2   <none>           <none>
fleetman-position-tracker-d7d8f8488-jbzf4     1/1     Running   6 (20m ago)    4d12h   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-position-tracker-d7d8f8488-trjht     1/1     Running   6 (20m ago)    4d12h   10.244.3.5   fleetman-worker2   <none>           <none>
fleetman-queue-878f867b7-zpvps                1/1     Running   6 (20m ago)    4d12h   10.244.3.2   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-l86xb             1/1     Running   15 (20m ago)   4d12h   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-mdml2             1/1     Running   16 (20m ago)   4d12h   10.244.2.4   fleetman-worker3   <none>           <none>
21:59:55 page=200 api=5/5 derniere_position=2026-12-12T20:59:54.246+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:00:31 page=200 api=5/5 derniere_position=2026-12-12T21:00:30.617+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:01:09 page=200 api=5/5 derniere_position=2026-12-12T21:01:08.812+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:01:45 page=200 api=5/5 derniere_position=2026-12-12T21:01:44.911+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:02:22 page=200 api=5/5 derniere_position=2026-12-12T21:02:21.588+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:02:59 page=200 api=5/5 derniere_position=2026-12-12T21:02:58.901+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:03:36 page=200 api=5/5 derniere_position=2026-12-12T21:03:35.217+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:04:19 page=200 api=5/5 derniere_position=2026-12-12T21:04:18.230+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:04:57 page=200 api=5/5 derniere_position=2026-12-12T21:04:56.830+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:05:34 page=200 api=5/5 derniere_position=2026-12-12T21:05:33.970+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:06:12 page=200 api=5/5 derniere_position=2026-12-12T21:06:12.411+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 
22:06:52 page=200 api=5/5 derniere_position=2026-12-12T21:06:52.666+0000
         fleetman-control-plane=Ready fleetman-worker=NotReady fleetman-worker2=Ready fleetman-worker3=Ready 

== Pods apres 420 s de panne
NAME                                          READY   STATUS        RESTARTS       AGE     IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-6668c6656-5xrxz          1/1     Running       0              3m5s    10.244.2.7   fleetman-worker3   <none>           <none>
fleetman-api-gateway-6668c6656-8tnqr          1/1     Running       6 (27m ago)    4d12h   10.244.3.8   fleetman-worker2   <none>           <none>
fleetman-api-gateway-6668c6656-mgf67          1/1     Terminating   5 (27m ago)    4d12h   10.244.1.4   fleetman-worker    <none>           <none>
fleetman-mongodb-5858c97c47-8gqlv             1/1     Running       6 (27m ago)    4d12h   10.244.3.7   fleetman-worker2   <none>           <none>
fleetman-position-simulator-dc6658b79-dnnfc   1/1     Running       6 (27m ago)    4d12h   10.244.3.3   fleetman-worker2   <none>           <none>
fleetman-position-tracker-d7d8f8488-ffjwd     1/1     Running       0              3m5s    10.244.2.9   fleetman-worker3   <none>           <none>
fleetman-position-tracker-d7d8f8488-jbzf4     1/1     Terminating   6 (27m ago)    4d12h   10.244.1.5   fleetman-worker    <none>           <none>
fleetman-position-tracker-d7d8f8488-trjht     1/1     Running       6 (27m ago)    4d12h   10.244.3.5   fleetman-worker2   <none>           <none>
fleetman-queue-878f867b7-zpvps                1/1     Running       6 (27m ago)    4d12h   10.244.3.2   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-l86xb             1/1     Running       15 (27m ago)   4d12h   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-mdml2             1/1     Running       16 (27m ago)   4d12h   10.244.2.4   fleetman-worker3   <none>           <none>

== Noeuds pendant la panne
NAME                     STATUS     ROLES           AGE   VERSION
fleetman-control-plane   Ready      control-plane   15d   v1.37.0
fleetman-worker          NotReady   <none>          15d   v1.37.0
fleetman-worker2         Ready      <none>          15d   v1.37.0
fleetman-worker3         Ready      <none>          15d   v1.37.0

== 22:06:53 : docker start fleetman-worker
node/fleetman-worker condition met

== Apres le retour du noeud
22:07:32 page=200 api=3/5 derniere_position=2026-12-12T21:07:31.931+0000
         fleetman-control-plane=Ready fleetman-worker=Ready fleetman-worker2=Ready fleetman-worker3=Ready 
NAME                     STATUS   ROLES           AGE   VERSION
fleetman-control-plane   Ready    control-plane   15d   v1.37.0
fleetman-worker          Ready    <none>          15d   v1.37.0
fleetman-worker2         Ready    <none>          15d   v1.37.0
fleetman-worker3         Ready    <none>          15d   v1.37.0
NAME                                          READY   STATUS    RESTARTS       AGE     IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-6668c6656-5xrxz          1/1     Running   0              3m44s   10.244.2.7   fleetman-worker3   <none>           <none>
fleetman-api-gateway-6668c6656-8tnqr          1/1     Running   6 (28m ago)    4d12h   10.244.3.8   fleetman-worker2   <none>           <none>
fleetman-mongodb-5858c97c47-8gqlv             1/1     Running   6 (28m ago)    4d12h   10.244.3.7   fleetman-worker2   <none>           <none>
fleetman-position-simulator-dc6658b79-dnnfc   1/1     Running   6 (28m ago)    4d12h   10.244.3.3   fleetman-worker2   <none>           <none>
fleetman-position-tracker-d7d8f8488-ffjwd     1/1     Running   0              3m44s   10.244.2.9   fleetman-worker3   <none>           <none>
fleetman-position-tracker-d7d8f8488-trjht     1/1     Running   6 (28m ago)    4d12h   10.244.3.5   fleetman-worker2   <none>           <none>
fleetman-queue-878f867b7-zpvps                1/1     Running   6 (28m ago)    4d12h   10.244.3.2   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-l86xb             1/1     Running   15 (28m ago)   4d12h   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-web-app-7bcc4bb7d5-mdml2             1/1     Running   16 (28m ago)   4d12h   10.244.2.4   fleetman-worker3   <none>           <none>

== RESUME
Mesures                    : 17
Page d'accueil en 200      : 17/17
API 5/5 en 200             : 14/17
API au moins 1 reponse 200 : 17/17
Fichier de preuve          : /Users/imd/Documents/4kube-preuves/08-panne-worker-sans-mongodb.txt
```

</details>
