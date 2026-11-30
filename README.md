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
