# 4KUBE

Déploiement de l'application Fleetman sur Kubernetes.

## Organisation du dépôt

```
charts/       charts Helm : fleetman-lib (library chart) et un chart par composant
manifests/    ressources du namespace : namespace, NetworkPolicies, Gateway, Secret chiffré
argocd/       installation d'Argo CD et Applications Argo CD
cluster/      configuration du cluster local
docs/         preuves de fonctionnement
```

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

- **Tracker, api-gateway, web-app : 2 réplicas répartis sur les nœuds.** Ils sont sans état (le tracker stocke tout dans MongoDB). Des `topologySpreadConstraints` (`topologyKey: kubernetes.io/hostname`, `maxSkew: 1`) placent leurs réplicas sur des nœuds différents : si un worker tombe, l'autre réplica continue de servir. La contrainte est en `ScheduleAnyway` et non `DoNotSchedule`, pour que le Pod perdu puisse être recréé sur le nœud restant au lieu de rester en attente.
- **Simulator : 1 réplica.** Deux simulateurs émettraient chacun les positions des mêmes véhicules, ce qui produirait des trajets en double et incohérents. S'il est perdu, il est recréé sur un autre nœud et reprend l'émission.
- **Simulator sans sonde.** Il n'expose aucun port et aucun endpoint : il ne fait qu'envoyer des messages à la queue. Si le processus Java s'arrête, le conteneur s'arrête et Kubernetes le redémarre, ce qui est le rôle d'une `livenessProbe`. Une sonde `exec` ne vérifierait rien de plus.
- **Queue : 1 réplica.** ActiveMQ Classic est un broker unique, sans stockage partagé entre instances. Plusieurs réplicas seraient des brokers indépendants, entre lesquels les messages seraient répartis au hasard.
- **web-app sur le port 8080.** Un processus non-root ne peut pas toujours ouvrir un port inférieur à 1024. nginx écrit aussi son PID et ses fichiers temporaires dans `/tmp`, ce qui permet un système de fichiers racine en lecture seule. Le Service conserve le port 80.

### Vérifier et modifier les charts

```bash
helm dependency update charts/fleetman-queue     # récupère fleetman-lib
helm lint charts/fleetman-*                      # vérification
helm template test charts/fleetman-web-app --namespace fleetman   # rendu YAML
```

Les archives générées par `helm dependency update` (`charts/*/charts/*.tgz`) sont ignorées par Git ; les `Chart.lock` sont versionnés.

Après une modification de `fleetman-lib`, il faut incrémenter sa `version` dans `Chart.yaml`, la reporter dans la dépendance de chaque chart, puis relancer `helm dependency update`. Avec `file://`, la version demandée doit correspondre exactement.

## Sécurité des Pods

Le namespace `fleetman` applique le profil `restricted` des Pod Security Standards
en mode `enforce` (`manifests/namespace.yaml`) : un Pod qui ne le respecte pas est
refusé. Les modes `warn` et `audit` sont aussi activés.

Tous les charts renseignent `podSecurityContext` et `securityContext` sur ce modèle
(seul l'utilisateur change d'un composant à l'autre) :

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

Les images de l'application ont été construites pour tourner en root. Pour trouver
les dossiers qui doivent rester inscriptibles, chaque image a été lancée avec Docker
dans les mêmes conditions (`--read-only --user 1000:1000 --cap-drop ALL
--security-opt no-new-privileges`), en ajoutant un `--tmpfs` à chaque erreur
`Read-only file system` ou `Permission denied`. Les dossiers trouvés sont montés en
`emptyDir` :

| Composant | Utilisateur | Dossiers inscriptibles | Raison |
|---|---|---|---|
| queue | 1000 | `/apache-activemq-5.17.3/data`, `/apache-activemq-5.17.3/tmp` | PID, logs et base KahaDB ; `java.io.tmpdir` |
| position-simulator | 1000 | `/tmp` | dossier temporaire de la JVM |
| position-tracker, api-gateway | 1000 | `/tmp` | dossier de travail de Tomcat |
| web-app | 100 (nginx), groupe 101 | `/tmp` | PID et fichiers temporaires de nginx |
| mongodb | 999 (mongodb) | `/tmp`, en plus du volume persistant `/data/db` | socket de mongod |

Pour web-app et MongoDB, c'est l'utilisateur prévu par l'image qui est repris
(`docker run --entrypoint id <image> nginx`) : il possède déjà les fichiers dont le
processus a besoin, en particulier les données existantes de `/data/db`. Les images
ARM64 (`1.0.1`, `1.0.0` pour web-app) ont été vérifiées de la même façon : même
utilisateur nginx, même dossier ActiveMQ.

Le dossier `data/` de la queue étant un `emptyDir`, les messages en attente sont
perdus si son Pod est recréé, par exemple quand son nœud tombe. Pour Fleetman ce
n'est pas gênant : le simulateur renvoie les positions en continu, et la carte se
remet à jour dès que la nouvelle queue a démarré.

## Preuves de fonctionnement

- [MongoDB : persistance des données, Secret chiffré, comportement en cas de panne](docs/preuves-mongodb.md)
- [Sécurité des Pods : profil restricted, utilisateur non-root, système de fichiers en lecture seule](docs/preuves-securite.md)
