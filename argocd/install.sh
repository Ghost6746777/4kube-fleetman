#!/usr/bin/env bash
# Installe Argo CD avec son chart Helm officiel, en version figée,
# puis enregistre l'accès en lecture au dépôt Git privé.
#
# Les identifiants ne sont JAMAIS dans le dépôt : ils viennent de variables
# d'environnement et sont créés directement dans le cluster.
#
# Usage, depuis la racine du dépôt :
#   export GIT_USERNAME=<utilisateur GitHub>
#   export GIT_TOKEN=<jeton fine-grained, droit Contents: Read-only sur ce dépôt>
#   argocd/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."

ARGOCD_CHART_VERSION=10.8.4   # identique à argocd/apps/argocd.yaml
GIT_REPO_URL="${GIT_REPO_URL:-https://github.com/Ghost6746777/4kube-fleetman.git}"
: "${GIT_USERNAME:?Définir GIT_USERNAME}"
: "${GIT_TOKEN:?Définir GIT_TOKEN}"

helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo

helm upgrade --install argocd argo/argo-cd \
  --version "$ARGOCD_CHART_VERSION" \
  --namespace argocd --create-namespace \
  --values argocd/values.yaml \
  --wait

# Accès au dépôt privé : Secret reconnu par Argo CD grâce à son label
kubectl -n argocd create secret generic fleetman-repo \
  --from-literal=type=git \
  --from-literal=url="$GIT_REPO_URL" \
  --from-literal=username="$GIT_USERNAME" \
  --from-literal=password="$GIT_TOKEN" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repository -o yaml \
  | kubectl apply -f -

echo
echo "Argo CD installé. Mot de passe initial de l'utilisateur admin :"
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
echo
echo "Interface : kubectl -n argocd port-forward svc/argocd-server 8443:80  puis http://localhost:8443"
echo "Étape suivante, la seule commande kubectl apply :"
echo "  kubectl apply -f argocd/root-app.yaml"
