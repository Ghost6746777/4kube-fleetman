# Preuves : GitOps avec Argo CD

Toutes ces sorties viennent du cluster de démonstration (kind sur Mac Apple Silicon, un control-plane et trois workers), entre le 1er et le 2 décembre 2026. À ce moment, la sécurité des Pods, les NetworkPolicies et la Gateway n'étaient pas encore en place : ces preuves portent sur le déploiement par Argo CD.

## Nœuds du cluster

```
$ kubectl get nodes -o wide   (mer.  2 déc. 2026 15:58:24 EET)
NAME                     STATUS   ROLES           AGE    VERSION   INTERNAL-IP   EXTERNAL-IP   OS-IMAGE                       KERNEL-VERSION            CONTAINER-RUNTIME
fleetman-control-plane   Ready    control-plane   5d3h   v1.37.0   172.24.0.5    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4
fleetman-worker          Ready    <none>          5d3h   v1.37.0   172.24.0.4    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4
fleetman-worker2         Ready    <none>          5d3h   v1.37.0   172.24.0.2    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4
fleetman-worker3         Ready    <none>          5d3h   v1.37.0   172.24.0.3    <none>        Debian GNU/Linux 13 (trixie)   7.0.14-linuxkit (arm64)   containerd://2.3.4
```

Quatre nœuds `Ready`, dont trois workers, tous en ARM64.

## Toute l'application déployée par Argo CD

```
$ kubectl -n argocd get applications   (mer.  2 déc. 2026 22:11:09 EET)
NAME                          SYNC STATUS   HEALTH STATUS
argocd                        Synced        Healthy
fleetman-api-gateway          Synced        Healthy
fleetman-manifests            Synced        Healthy
fleetman-mongodb              Synced        Healthy
fleetman-position-simulator   Synced        Healthy
fleetman-position-tracker     Synced        Healthy
fleetman-queue                Synced        Healthy
fleetman-web-app              Synced        Healthy
root                          Synced        Healthy
sealed-secrets                Synced        Healthy

$ kubectl -n fleetman get pods -o wide
NAME                                           READY   STATUS    RESTARTS   AGE     IP           NODE               NOMINATED NODE   READINESS GATES
fleetman-api-gateway-755dd684f6-nwpp4          1/1     Running   0          5m6s    10.244.1.8   fleetman-worker    <none>           <none>
fleetman-api-gateway-755dd684f6-vj4fm          1/1     Running   0          5m6s    10.244.2.5   fleetman-worker3   <none>           <none>
fleetman-mongodb-777c56bf85-r9qzb              1/1     Running   0          8m11s   10.244.3.6   fleetman-worker2   <none>           <none>
fleetman-position-simulator-6ff8ddf979-mlmml   1/1     Running   0          27m     10.244.2.4   fleetman-worker3   <none>           <none>
fleetman-position-tracker-7f4985b954-pz2lv     1/1     Running   0          27m     10.244.3.4   fleetman-worker2   <none>           <none>
fleetman-position-tracker-7f4985b954-st5dc     1/1     Running   0          27m     10.244.1.6   fleetman-worker    <none>           <none>
fleetman-queue-65c7db7f4b-4fmnx                1/1     Running   0          41m     10.244.1.5   fleetman-worker    <none>           <none>
fleetman-web-app-597c846bf8-k6pz6              1/1     Running   0          4m24s   10.244.2.6   fleetman-worker3   <none>           <none>
fleetman-web-app-597c846bf8-zgs86              1/1     Running   0          4m24s   10.244.3.7   fleetman-worker2   <none>           <none>
```

Les dix Applications sont `Synced` et `Healthy`. Les deux réplicas de l'API Gateway, du tracker et de la web-app tournent chacun sur deux nœuds différents.

![Argo CD : toutes les Applications synchronisées et en bonne santé](captures/argocd-tout-vert.png)

## Un commit déploie un changement

Les charts visaient au départ l'image `supinf04kube/queue` (avec un zéro), qui n'existe pas sur Docker Hub. Le Pod de la queue restait donc bloqué en `ImagePullBackOff`.

Avant la correction, le 1er décembre :

```
mar.  1 déc. 2026 16:22:48 EET
NAME                              READY   STATUS             RESTARTS   AGE     IP           NODE              NOMINATED NODE   READINESS GATES
fleetman-queue-556945b76c-x5fxn   0/1     ImagePullBackOff   0          3m48s   10.244.1.3   fleetman-worker   <none>           <none>
NAME             SYNC STATUS   HEALTH STATUS
argocd           Synced        Healthy
fleetman-queue   Synced        Progressing
root             Synced        Progressing
```

Junior a corrigé le nom dans les charts (commit `b3e68f7`, `fix(charts): use correct supinfo4kube image repository`), puis la Pull Request a été fusionnée dans `main`. Personne n'a touché au cluster. Le lendemain :

```
mer.  2 déc. 2026 21:19:22 EET
NAME                              READY   STATUS    RESTARTS   AGE     IP           NODE              NOMINATED NODE   READINESS GATES
fleetman-queue-65c7db7f4b-c6lsz   1/1     Running   0          5h22m   10.244.1.4   fleetman-worker   <none>           <none>
NAME             SYNC STATUS   HEALTH STATUS
argocd           Synced        Healthy
fleetman-queue   Synced        Healthy
root             Synced        Healthy
```

L'historique d'Argo CD montre le déploiement de ce commit, déclenché par la synchronisation automatique (`Initiated by: automated sync policy`) :

![Historique de fleetman-queue dans Argo CD](captures/argocd-historique-commit.png)

![Les Applications après le commit](captures/argocd-apres-commit.png)

## Une modification manuelle est corrigée

On passe la queue à zéro réplica à la main, sans passer par Git, puis on attend.

```
== mer.  2 déc. 2026 21:29:11 EET : état déclaré dans Git (1 réplica)
NAME             READY   UP-TO-DATE   AVAILABLE   AGE
fleetman-queue   1/1     1            1           29h

== Modification manuelle hors Git : kubectl scale --replicas=0
deployment.apps/fleetman-queue scaled
NAME             READY   UP-TO-DATE   AVAILABLE   AGE
fleetman-queue   1/0     1            1           29h

== Attente de 30 secondes...
== mer.  2 déc. 2026 21:29:41 EET : après correction automatique par Argo CD
NAME             READY   UP-TO-DATE   AVAILABLE   AGE
fleetman-queue   1/1     1            1           29h

== Trace côté Argo CD (dernière opération sur fleetman-queue)
Début : 2026-12-02T19:29:11Z
Fin : 2026-12-02T19:29:12Z
Résultat : Succeeded
Message : successfully synced (all tasks run)
```

Dans la colonne `READY`, le chiffre de droite est le nombre de réplicas demandé. Il tombe à 0 après le `kubectl scale`, puis revient à 1 : Argo CD a remis l'état du dépôt. La trace d'Argo CD (heures en UTC, soit 21:29:11 heure locale) montre que la correction a commencé à la seconde même de la modification et a duré une seconde. Le Pod n'a même pas eu le temps de s'arrêter.

![Le même test dans le terminal](captures/self-heal-terminal.png)
