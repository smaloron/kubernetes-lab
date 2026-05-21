#!/bin/bash
# Usage : ./create-user.sh <nom> [namespace]
set -e

USER=$1
NS=${2:-training}

# 1. Clé + CSR
openssl genrsa -out $USER.key 2048 2>/dev/null
openssl req -new -key $USER.key -out $USER.csr -subj "/CN=$USER/O=devs" 2>/dev/null

# 2. CSR vers le cluster
kubectl delete csr $USER --ignore-not-found 2>/dev/null
cat <<EOF | kubectl apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata: {name: $USER}
spec:
  request: $(base64 < $USER.csr | tr -d '\n')
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 2592000
  usages: [client auth]
EOF
kubectl certificate approve $USER
sleep 2
kubectl get csr $USER -o jsonpath='{.status.certificate}' | base64 -d > $USER.crt

# 3. Namespace + droits "edit" sur ce namespace
kubectl create ns $NS --dry-run=client -o yaml | kubectl apply -f -
kubectl create rolebinding $USER-edit --clusterrole=edit --user=$USER -n $NS \
  --dry-run=client -o yaml | kubectl apply -f -

# 4. Kubeconfig autonome
SERVER=$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}')
CA=$(kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')
cat > $USER.kubeconfig <<EOF
apiVersion: v1
kind: Config
clusters: [{name: k3s, cluster: {server: $SERVER, certificate-authority-data: $CA}}]
users:    [{name: $USER, user: {client-certificate-data: $(base64 < $USER.crt | tr -d '\n'), client-key-data: $(base64 < $USER.key | tr -d '\n')}}]
contexts: [{name: $USER@k3s, context: {cluster: k3s, user: $USER, namespace: $NS}}]
current-context: $USER@k3s
EOF

echo "✅ $USER.kubeconfig prêt"
echo "→ export KUBECONFIG=\$PWD/$USER.kubeconfig"
