# 4KUBE : Fleetman sur Kubernetes en GitOps

Ce dépôt déploie Fleetman, une application de suivi de flotte en temps réel, sur un cluster Kubernetes. Les composants sont packagés avec Helm, exposés par la Gateway API et déployés par Argo CD. Le dépôt est la seule source de vérité : on ne modifie jamais le cluster à la main, tout passe par un commit.

Dépôt distant (privé) : https://github.com/Ghost6746777/4kube-fleetman

| Membre | Partie |
|---|---|
| Junior | library chart et charts des composants |
| Sadia Mangoussi | MongoDB, persistance, Secret chiffré |
| goyo | sécurité des Pods, NetworkPolicies, Gateway API |
| Idriss Mahamat Djaroua | cluster, Argo CD, GitOps, README et preuves |

## Architecture

```
                      navigateur
                          │
                          ▼
   envoy-gateway-system   Envoy Gateway (Gateway + HTTPRoute)
                          │
   ┌──────────────────────┼──────────────────────────── namespace fleetman ─┐
   │                      ▼                                                 │
   │               fleetman-web-app (nginx, 2 réplicas)                     │
   │                      │  /api/                                          │
   │                      ▼                                                 │
   │               fleetman-api-gateway (2 réplicas)                        │
   │                      │                                                 │
   │                      ▼                                                 │
   │  position-simulator ──► queue (ActiveMQ) ──► position-tracker ──► mongodb │
   │     (1 réplica)          (1 réplica)          (2 réplicas)      (1, PVC) │
   └─────────────────────────────────────────────────────────────────────────┘

   argocd        Argo CD : lit ce dépôt et déploie tout le reste
   kube-system   contrôleur Sealed Secrets : déchiffre le Secret de MongoDB
```

Le simulateur envoie en continu des positions fictives à la queue. Le tracker les lit, les enregistre dans MongoDB et les expose en REST. L'API Gateway interroge le tracker, et la web-app relaie les appels `/api/` vers elle. Seule la Gateway est joignable depuis l'extérieur du cluster : tous les Services du namespace sont en ClusterIP.

## Organisation du dépôt

```
charts/       charts Helm : fleetman-lib (library chart) et un chart par composant
manifests/    ressources du namespace : namespace, NetworkPolicies, Gateway, Secret chiffré
argocd/       installation d'Argo CD et Applications Argo CD
cluster/      configuration du cluster kind et certificat public de Sealed Secrets
docs/         preuves de fonctionnement
```

## Prérequis

| Outil | Version utilisée | Rôle |
|---|---|---|
| Docker Desktop | 8 Go de RAM alloués au minimum | fait tourner les nœuds kind |
| kind | v0.33 | cluster local |
| kubectl | v1.34 | pilotage du cluster |
| helm | v4.3 | installation d'Argo CD, vérification des charts |
| kubeseal | v0.41 | chiffrement du Secret de MongoDB |
| git | | dépôt |

Le cluster de démonstration tourne sur un Mac Apple Silicon, donc en ARM64. MongoDB 8 a besoin d'un processeur x86-64 avec AVX ou d'un ARMv8.2-A : un Raspberry Pi 4 ne convient pas.

Il faut aussi deux choses qui ne sont pas dans le dépôt, volontairement :

- la clé privée de Sealed Secrets (`sealing.key` et `sealing.crt`), que l'équipe garde hors de Git ;
- un jeton GitHub en lecture seule sur ce dépôt (fine-grained token, droit `Contents: Read-only`), pour qu'Argo CD puisse le lire.

## Installation : du cluster vide à l'application déployée

### 1. Créer le cluster

```bash
kind create cluster --config cluster/kind-config.yaml
kubectl get nodes -o wide
```

On obtient un control-plane et trois workers. kind installe son CNI, kindnet, qui applique les NetworkPolicies, et une StorageClass par défaut, `standard` (local-path). Si Docker Desktop a aussi son propre Kubernetes activé, vérifier que `kubectl config current-context` affiche bien `kind-fleetman`.

### 2. Importer la clé Sealed Secrets

À faire avant d'installer Argo CD. Le contrôleur Sealed Secrets reprend au démarrage toute clé qui porte ce label, et c'est avec elle que le Secret de MongoDB a été chiffré.

```bash
kubectl -n kube-system create secret tls fleetman-sealing-key \
  --cert=sealing.crt --key=sealing.key --dry-run=client -o yaml \
  | kubectl label --local -f - sealedsecrets.bitnami.com/sealed-secrets-key=active -o yaml \
  | kubectl apply -f -
```

### 3. Installer Argo CD

```bash
export GIT_USERNAME=<utilisateur GitHub>
read -s "GIT_TOKEN?Jeton GitHub : "; export GIT_TOKEN
argocd/install.sh
```

Le script installe le chart Helm officiel d'Argo CD en version figée (10.8.4, Argo CD v3.5) avec `argocd/values.yaml`, puis crée dans le cluster le Secret qui donne à Argo CD l'accès au dépôt. Le jeton ne passe jamais par un fichier du dépôt. À la fin, le script affiche le mot de passe initial de l'utilisateur `admin`.

### 4. Tout déployer

```bash
kubectl apply -f argocd/root-app.yaml
```

C'est la seule commande `kubectl apply` à lancer. L'Application racine lit le dossier `argocd/apps/` et crée les autres Applications, qui déploient tout le reste. Compter cinq à dix minutes la première fois, le temps de télécharger les images.

```bash
kubectl -n argocd get applications        # tout doit finir Synced et Healthy
kubectl -n fleetman get pods -o wide
```

### 5. Accéder à l'interface

```bash
kubectl -n argocd port-forward svc/argocd-server 8443:80      # Argo CD : http://localhost:8443
```

Pour l'application, voir la section Gateway API plus bas.

## GitOps avec Argo CD

Tout ce qui tourne sur le cluster est décrit par une Application dans `argocd/apps/`, y compris Argo CD lui-même. On utilise le motif app of apps : l'Application `root` déploie les autres.

| Application | Vague | Source |
|---|---|---|
| argocd | -4 | chart officiel `argo-cd` 10.8.4 + `argocd/values.yaml` |
| sealed-secrets | -3 | chart `sealed-secrets` 2.22.0, dépôt `https://bitnami.github.io/sealed-secrets` |
| envoy-gateway | -3 | chart OCI `envoyproxy/gateway-helm` v1.8.0, avec les CRDs de la Gateway API |
| fleetman-manifests | -2 | dossier `manifests/` |
| fleetman-mongodb, fleetman-queue | 0 | `charts/fleetman-mongodb`, `charts/fleetman-queue` |
| fleetman-position-tracker, fleetman-position-simulator | 1 | `charts/...` |
| fleetman-api-gateway | 2 | `charts/fleetman-api-gateway` |
| fleetman-web-app | 3 | `charts/fleetman-web-app` |

Les vagues (`argocd.argoproj.io/sync-wave`) fixent l'ordre. Le contrôleur Sealed Secrets et les CRDs de la Gateway API arrivent d'abord, puis le namespace et le Secret, puis MongoDB et la queue, puis ce qui en dépend. Argo CD attend qu'une vague soit saine avant de passer à la suivante, grâce au contrôle de santé des Applications déclaré dans `argocd/values.yaml`.

Toutes les Applications sont en synchronisation automatique avec `prune` (une ressource retirée du dépôt est supprimée du cluster) et `selfHeal` (une modification faite à la main est annulée).

Les charts restent génériques et visent x86-64. C'est dans les Applications, avec `helm.valuesObject`, qu'on adapte le déploiement à notre cluster ARM64 : tag `1.0.1` (`1.0.0` pour la web-app) et `nodeSelector: kubernetes.io/arch: arm64`. Pour un cluster x86-64, il suffit de retirer ces lignes.

## Charts Helm

### Organisation

```
charts/
├── fleetman-lib/                  library chart (non installable seule)
│   └── templates/
│       ├── _helpers.tpl           nom et labels communs
│       ├── _deployment.tpl        modèle de Deployment
│       ├── _service.tpl           modèle de Service (ClusterIP)
│       └── _configmap.tpl         modèle de ConfigMap
├── fleetman-queue/
├── fleetman-position-simulator/
├── fleetman-position-tracker/
├── fleetman-api-gateway/
├── fleetman-web-app/
└── fleetman-mongodb/              + templates/pvc.yaml (volume persistant)
```

Toute la logique est dans `fleetman-lib`. Chaque chart de composant la déclare comme dépendance (`repository: file://../fleetman-lib`), et ses templates se limitent à une ligne, par exemple `{{ include "fleetman-lib.deployment" . }}`. Ce qui distingue les composants se trouve uniquement dans leur `values.yaml`. Seul `fleetman-mongodb` ajoute un template qui lui est propre, `pvc.yaml`, pour son PersistentVolumeClaim.

### Paramètres communs (`values.yaml`)

| Clé | Rôle |
|---|---|
| `replicaCount` | nombre de Pods |
| `strategy` | stratégie de mise à jour (vide = RollingUpdate ; `Recreate` pour MongoDB) |
| `image.repository`, `image.tag` | image et tag figé |
| `ports`, `service` | ports du conteneur ; `service.enabled` crée un Service ClusterIP |
| `env` | variables d'environnement (passées par `tpl`, voir ci-dessous) |
| `resources` | `requests` et `limits` CPU et mémoire |
| `startupProbe`, `livenessProbe`, `readinessProbe` | sondes |
| `configMap.enabled`, `configMap.data` | ConfigMap `<composant>-config` (passé par `tpl`) |
| `podSecurityContext`, `securityContext`, `volumes`, `volumeMounts` | sécurité et volumes |
| `nodeSelector`, `affinity`, `topologySpreadConstraints` | placement des Pods |

Un bloc laissé vide (`{}` ou `[]`) n'est pas rendu.

### Composants

| Chart | Réplicas | Service | Sondes |
|---|---|---|---|
| fleetman-queue | 1 | 8161 (console), 61616 (OpenWire) | TCP 61616 |
| fleetman-position-simulator | 1 | aucun | aucune (voir ci-dessous) |
| fleetman-position-tracker | 2 | 8080 | TCP 8080 ; prêt si `GET /vehicles/` répond |
| fleetman-api-gateway | 2 | 8080 | TCP 8080 |
| fleetman-web-app | 2 | 80 → 8080 | `GET /` |
| fleetman-mongodb | 1 | 27017 | TCP 27017 |

Les images de l'application sont celles du dépôt Docker Hub `supinfo4kube` (lettre « o »). Les charts ciblent par défaut x86-64 (`tag: 1.1.0`, `nodeSelector: kubernetes.io/arch: amd64`). Les Applications Argo CD surchargent ces deux valeurs pour un cluster ARM64 (`1.0.1`, et `1.0.0` pour web-app). MongoDB utilise l'image officielle `mongo:8.0.38`, multi-architecture : seul son `nodeSelector` est surchargé.

MongoDB tourne avec un seul réplica, la stratégie `Recreate` (l'ancien Pod libère le verrou `/data/db/mongod.lock` avant que le nouveau démarre) et un volume persistant de 1 Gi monté sur `/data/db`. Le détail et les preuves sont dans [docs/preuves-mongodb.md](docs/preuves-mongodb.md).

Les applications Spring utilisent le profil `production-microservice`. Les ressources ont été choisies pour une JVM : `JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=75.0` limite le tas à 75 % de la limite mémoire. Une `startupProbe` laisse jusqu'à 2 minutes au démarrage avant que les autres sondes ne s'appliquent.

### Adresses entre composants

Le profil `production-microservice` cherche les autres composants dans le namespace `default`. Les charts remplacent ces adresses :

| Composant | Propriété d'origine | Surcharge |
|---|---|---|
| simulator, tracker | `spring.activemq.broker-url` | `SPRING_ACTIVEMQ_BROKER_URL` |
| tracker | `spring.data.mongodb.host` | `SPRING_DATA_MONGODB_HOST` |
| tracker | identifiants MongoDB | `SPRING_DATA_MONGODB_USERNAME` / `_PASSWORD`, lus dans le Secret `fleetman-mongodb` ; `SPRING_DATA_MONGODB_AUTHENTICATION_DATABASE=admin` |
| api-gateway | `position-tracker-url` | `POSITION_TRACKER_URL` |
| web-app | `proxy_pass` de `nginx.conf` | `nginx.conf` remplacé par un ConfigMap |

Les valeurs de `env` et du ConfigMap passent par la fonction Helm `tpl`. Elles peuvent donc contenir `{{ .Release.Namespace }}`, par exemple `tcp://fleetman-queue.{{ .Release.Namespace }}.svc.cluster.local:61616`. Aucun nom de namespace n'est écrit en dur : c'est la destination de l'Application Argo CD qui le fixe.

Le Deployment de web-app porte l'annotation `checksum/config`, une empreinte du ConfigMap. Modifier `nginx.conf` dans le dépôt change cette empreinte, ce qui redémarre les Pods pour qu'ils chargent la nouvelle configuration.

### Choix techniques

- Tracker, api-gateway, web-app : 2 réplicas répartis sur les nœuds. Ils sont sans état (le tracker stocke tout dans MongoDB). Des `topologySpreadConstraints` (`topologyKey: kubernetes.io/hostname`, `maxSkew: 1`) placent leurs réplicas sur des nœuds différents : si un worker tombe, l'autre réplica continue de servir. La contrainte est en `ScheduleAnyway` et non `DoNotSchedule`, pour que le Pod perdu puisse être recréé sur le nœud restant au lieu de rester en attente.
- Simulator : 1 réplica. Deux simulateurs émettraient chacun les positions des mêmes véhicules, ce qui produirait des trajets en double et incohérents. S'il est perdu, il est recréé sur un autre nœud et reprend l'émission.
- Simulator sans sonde. Il n'expose aucun port et aucun endpoint : il ne fait qu'envoyer des messages à la queue. Si le processus Java s'arrête, le conteneur s'arrête et Kubernetes le redémarre, ce qui est le rôle d'une `livenessProbe`. Une sonde `exec` ne vérifierait rien de plus.
- Queue : 1 réplica. ActiveMQ Classic est un broker unique, sans stockage partagé entre instances. Plusieurs réplicas seraient des brokers indépendants, entre lesquels les messages seraient répartis au hasard.
- web-app sur le port 8080. Un processus non-root ne peut pas toujours ouvrir un port inférieur à 1024. nginx écrit aussi son PID et ses fichiers temporaires dans `/tmp`, ce qui permet un système de fichiers racine en lecture seule. Le Service conserve le port 80.

### Vérifier et modifier les charts

```bash
helm dependency update charts/fleetman-queue     # récupère fleetman-lib
helm lint charts/fleetman-*                      # vérification
helm template test charts/fleetman-web-app --namespace fleetman   # rendu YAML
```

Les archives générées par `helm dependency update` (`charts/*/charts/*.tgz`) sont ignorées par Git ; les `Chart.lock` sont versionnés.

Après une modification de `fleetman-lib`, il faut incrémenter sa `version` dans `Chart.yaml`, la reporter dans la dépendance de chaque chart, puis relancer `helm dependency update`. Avec `file://`, la version demandée doit correspondre exactement.

## Sécurité des Pods

Le namespace `fleetman` applique le profil `restricted` des Pod Security Standards en mode `enforce`, avec `warn` et `audit` (`manifests/namespace.yaml`). Tous les charts renseignent `podSecurityContext` et `securityContext` sur ce modèle, seul l'utilisateur change :

```yaml
podSecurityContext:
  runAsNonRoot: true
  runAsUser: 1000
  runAsGroup: 1000
  seccompProfile:
    type: RuntimeDefault
securityContext:
  allowPrivilegeEscalation: false
  readOnlyRootFilesystem: true
  capabilities:
    drop: ["ALL"]
```

Les images ont été construites pour tourner en root. On a lancé chacune avec Docker dans les mêmes conditions (`--read-only --user 1000:1000 --cap-drop ALL --security-opt no-new-privileges`) pour trouver les dossiers où elle doit écrire, montés ensuite en `emptyDir` :

| Composant | Utilisateur | Dossiers inscriptibles | Raison |
|---|---|---|---|
| queue | 1000 | `/apache-activemq-5.17.3/data`, `/apache-activemq-5.17.3/tmp` | PID, logs, base KahaDB, `java.io.tmpdir` |
| position-simulator | 1000 | `/tmp` | dossier temporaire de la JVM |
| position-tracker, api-gateway | 1000 | `/tmp` | dossier de travail de Tomcat |
| web-app | 100 (nginx), groupe 101 | `/tmp` | PID et fichiers temporaires de nginx |
| mongodb | 999 (mongodb) | `/tmp`, en plus du volume `/data/db` | socket de mongod |

Pour web-app et MongoDB, on garde l'utilisateur prévu par l'image, propriétaire des fichiers existants (dont les données de `/data/db`). Les images ARM64 ont le même utilisateur nginx et le même dossier ActiveMQ.

## Isolation réseau

Dans `manifests/networkpolicies/`, `default-deny` interdit tout le trafic entrant et sortant du namespace. Les autres fichiers rouvrent uniquement les flux nécessaires : `allow-dns`, puis un fichier par composant.

| De | Vers | Port |
|---|---|---|
| tous les Pods | CoreDNS (`kube-system`) | 53, UDP et TCP |
| position-simulator | queue | 61616 |
| position-tracker | queue | 61616 |
| position-tracker | mongodb | 27017 |
| api-gateway | position-tracker | 8080 |
| web-app | api-gateway | 8080 |
| proxy Envoy (`envoy-gateway-system`) | web-app | 8080 |

Chaque flux est autorisé en sortie chez l'émetteur et en entrée chez le destinataire. Les ports sont ceux des conteneurs : la Gateway arrive sur le 8080 de nginx, pas sur le port 80 du Service. Seul le proxy Envoy de la Gateway `fleetman` peut joindre la web-app (labels `app.kubernetes.io/component: proxy` et `gateway.envoyproxy.io/owning-gateway-name: fleetman`), pas le contrôleur Envoy Gateway. Les sondes ne sont pas bloquées par `default-deny` : le trafic du kubelet vers les Pods de son propre nœud est toujours autorisé.

Ces règles sont appliquées par kindnet, le CNI de kind. Les tests (flux autorisés, flux vers MongoDB et internet bloqués, accès à la web-app par la Gateway seulement) sont dans les [preuves de sécurité](docs/preuves-securite.md).

## Exposition par la Gateway API

L'implémentation choisie est Envoy Gateway. Elle est installée par l'Application `envoy-gateway` (chart officiel v1.8.0), qui pose aussi les CRDs de la Gateway API : GatewayClass, Gateway, HTTPRoute.

Dans `manifests/gateway/` :

- `gatewayclass.yaml` : la classe `envoy-gateway`, rattachée au contrôleur d'Envoy Gateway. Le chart ne la crée pas.
- `gateway.yaml` : la Gateway `fleetman`, listener HTTP sur le port 80, qui n'accepte que les routes de son namespace.
- `httproute.yaml` : tout le trafic vers le Service `fleetman-web-app`, port 80. nginx relaie ensuite `/api/` vers l'API Gateway.
- `envoyproxy.yaml` : passe le Service du proxy en ClusterIP. La Gateway y fait référence dans `infrastructure.parametersRef`.

Envoy Gateway crée pour cette Gateway un proxy et son Service dans `envoy-gateway-system`. C'est le seul point d'entrée : les Services de `fleetman` sont tous en ClusterIP. On y accède par un port-forward :

```bash
SVC=$(kubectl -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-name=fleetman -o jsonpath='{.items[0].metadata.name}')
kubectl -n envoy-gateway-system port-forward svc/$SVC 8888:80      # application : http://localhost:8888
```

## Secrets

Le Secret de MongoDB (`fleetman-mongodb`, clés `MONGO_INITDB_ROOT_USERNAME` et `MONGO_INITDB_ROOT_PASSWORD`) est dans le dépôt, mais chiffré avec Sealed Secrets : `manifests/fleetman-mongodb-sealedsecret.yaml`. Seul le contrôleur du cluster, qui détient la clé privée, peut le déchiffrer.

Toute l'équipe chiffre avec la même clé. Son certificat public est versionné dans `cluster/sealed-secrets-public.crt` : il sert seulement à chiffrer, on peut donc le publier sans risque. La clé privée reste hors du dépôt et s'importe dans chaque nouveau cluster (étape 2 de l'installation). Sans ça, un SealedSecret chiffré sur le cluster d'un membre ne serait pas lisible sur celui d'un autre, ce qui nous est arrivé au début.

Pour changer les identifiants :

```bash
kubectl create secret generic fleetman-mongodb -n fleetman \
  --from-literal=MONGO_INITDB_ROOT_USERNAME=<utilisateur> \
  --from-literal=MONGO_INITDB_ROOT_PASSWORD=<mot de passe> \
  --dry-run=client -o yaml \
  | kubeseal --cert cluster/sealed-secrets-public.crt --format yaml \
  > manifests/fleetman-mongodb-sealedsecret.yaml
```

Le jeton GitHub d'Argo CD n'est pas non plus dans le dépôt : `argocd/install.sh` le lit dans une variable d'environnement et crée le Secret directement dans le cluster.

## Modifier l'application

On ne touche pas au cluster : on modifie le dépôt, on fait un commit et Argo CD applique le changement. Par exemple, pour changer la version d'une image ou le nombre de réplicas :

```bash
git switch -c fix/api-gateway-replicas
# modifier charts/fleetman-api-gateway/values.yaml (image.tag, replicaCount...)
git commit -am "fix(api-gateway): ..."
git push -u origin fix/api-gateway-replicas
```

Une fois la Pull Request fusionnée dans `main`, Argo CD voit le nouveau commit en moins d'une minute et redéploie. Les Deployments à plusieurs réplicas se mettent à jour progressivement, sans coupure.

C'est arrivé pour de vrai pendant le projet : les charts visaient au départ une image `supinf04kube` (avec un zéro), qui n'existe pas. Le commit `b3e68f7` a corrigé le nom, et Argo CD a remplacé le Pod de la queue en `ImagePullBackOff` par un Pod qui tourne, sans aucune commande sur le cluster. Le détail est dans les preuves GitOps.

Le tag des images ARM64 se change dans `argocd/apps/<composant>.yaml`, pas dans le chart (voir la section GitOps).

## Résistance à la perte d'un nœud worker

Sur trois workers, la perte de l'un d'eux n'a pas le même effet selon le composant.

La web-app, l'API Gateway et le tracker tournent en deux réplicas répartis sur des nœuds différents. Si un nœud tombe, l'autre réplica continue de servir, et Kubernetes recrée le Pod perdu sur un nœud restant. Il attend pour cela cinq minutes, son délai par défaut avant de déclarer perdus les Pods d'un nœud injoignable. Si on draine le nœud pour une maintenance, le déplacement est immédiat.

La queue et le simulateur n'ont qu'un réplica, pour les raisons données dans les choix techniques. Ils sont recréés sur un autre nœud. Les messages en attente dans la queue sont perdus, mais le simulateur en renvoie en continu.

MongoDB est le point faible. Son volume `local-path` est un dossier sur le disque d'un seul nœud. Si ce nœud tombe, les données ne sont pas perdues, mais le Pod ne peut pas redémarrer ailleurs : le planificateur refuse (`didn't match PersistentVolume's node affinity`) et il reste en `Pending`. Les trackers ne sont alors plus prêts, puisque leur sonde interroge MongoDB, et la carte ne se met plus à jour. Tout revient quand le nœud revient.

On l'a testé le 2 décembre en coupant `fleetman-worker2`, qui hébergeait MongoDB, un tracker et une web-app. La web-app et le tracker ont été recréés sur les autres nœuds au bout de six minutes. MongoDB est resté en attente jusqu'au retour du nœud. Un document écrit avant la panne était toujours là après, et la base est passée de 10 814 à 14 815 positions une fois l'application relancée. Les sorties complètes, minute par minute, sont dans [docs/preuves-panne.md](docs/preuves-panne.md).

Le choix du stockage local vient du cluster : kind ne propose que `local-path`. Pour que MongoDB survive aussi à la perte de son nœud, il faudrait soit un stockage répliqué (Longhorn, Ceph, disque cloud), soit un replica set MongoDB de trois membres dans un StatefulSet, chacun avec son volume.

## Problèmes rencontrés

Quelques pièges qui nous ont coûté du temps, utiles si vous refaites l'installation :

- Le dépôt Helm de Sealed Secrets a déménagé. `https://bitnami-labs.github.io/sealed-secrets`, encore cité par beaucoup de tutoriels, renvoie une erreur 404. Le bon dépôt est `https://bitnami.github.io/sealed-secrets`.
- Tant que le Secret de MongoDB n'existe pas, le tracker reste en `CreateContainerConfigError`, et l'Application `root` attend indéfiniment qu'il soit sain. Après avoir corrigé la cause dans le dépôt, il a fallu interrompre la synchronisation en cours de `root` dans l'interface d'Argo CD (Terminate), puis la relancer.
- Au redémarrage du cluster, nginx peut démarrer avant que le DNS soit prêt (`host not found in upstream`). La web-app redémarre alors quelques fois avant de tourner normalement.
- Docker Desktop peut activer son propre Kubernetes et changer le contexte de `kubectl`. Toujours vérifier `kubectl config current-context`.
- Pour tester une image en non-root avec Docker, `--tmpfs /chemin` ne suffit pas : le dossier créé appartient à root et l'utilisateur 1000 obtient `Permission denied`. Il faut `--tmpfs /chemin:mode=1777`, ce qui correspond aux droits d'un `emptyDir`.
- Le Service du proxy Envoy est par défaut de type LoadBalancer. kind n'en fournit pas : l'adresse restait en `<pending>`, la Gateway en `Programmed=False` (`AddressNotAssigned`), et Argo CD bloquait `fleetman-manifests` en Progressing, donc toutes les vagues suivantes. Corrigé en passant ce Service en ClusterIP avec une ressource EnvoyProxy.
- La première version de la NetworkPolicy de la web-app laissait entrer tout Pod de `envoy-gateway-system` labellisé `app.kubernetes.io/name: envoy`. Ce label est commun à tous les proxys créés par Envoy Gateway, quelle que soit leur Gateway, et n'importe quel Pod du namespace peut le porter. La règle vise maintenant `app.kubernetes.io/component: proxy` et `gateway.envoyproxy.io/owning-gateway-name: fleetman`. Les labels réels se lisent avec `kubectl get pods -n envoy-gateway-system --show-labels`.
- L'utilisateur nginx des images web-app n'est pas 101 comme dans l'image nginx officielle, mais 100 (groupe 101). On l'a vu avec `docker run --rm --entrypoint id supinfo4kube/web-app:1.1.0 nginx`, après avoir d'abord mis 101 par erreur.

## Preuves de fonctionnement

- [GitOps : un commit déploie un changement, une modification manuelle est corrigée](docs/preuves-gitops.md)
- [Perte d'un nœud worker : test du 2 décembre, minute par minute](docs/preuves-panne.md)
- [MongoDB : persistance des données, Secret chiffré, comportement en cas de panne](docs/preuves-mongodb.md)
- [Sécurité : profil restricted, utilisateur non-root, système de fichiers en lecture seule, isolation réseau, carte servie par la Gateway](docs/preuves-securite.md)
