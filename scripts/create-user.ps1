# Usage : .\create-user.ps1 <nom> [namespace]
param(
    [Parameter(Mandatory)][string]$User,
    [string]$Namespace = "training"
)

# 1. Clé + CSR
openssl genrsa -out "$User.key" 2048 2>$null
openssl req -new -key "$User.key" -out "$User.csr" -subj "/CN=$User/O=devs" 2>$null

# 2. CSR vers le cluster
kubectl delete csr $User --ignore-not-found 2>$null
$csr = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$User.csr"))
@"
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata: {name: $User}
spec:
  request: $csr
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 2592000
  usages: [client auth]
"@ | kubectl apply -f -

kubectl certificate approve $User
Start-Sleep -Seconds 2
$cert = kubectl get csr $User -o jsonpath='{.status.certificate}'
[IO.File]::WriteAllBytes("$User.crt", [Convert]::FromBase64String($cert))

# 3. Namespace + droits "edit" sur ce namespace
kubectl create ns $Namespace --dry-run=client -o yaml | kubectl apply -f -
kubectl create rolebinding "$User-edit" --clusterrole=edit --user=$User -n $Namespace `
    --dry-run=client -o yaml | kubectl apply -f -

# 4. Kubeconfig autonome
$server = kubectl config view --raw -o jsonpath='{.clusters[0].cluster.server}'
$ca     = kubectl config view --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}'
$crt    = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$User.crt"))
$key    = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$User.key"))

@"
apiVersion: v1
kind: Config
clusters: [{name: k3s, cluster: {server: $server, certificate-authority-data: $ca}}]
users:    [{name: $User, user: {client-certificate-data: $crt, client-key-data: $key}}]
contexts: [{name: $User@k3s, context: {cluster: k3s, user: $User, namespace: $Namespace}}]
current-context: $User@k3s
"@ | Out-File "$User.kubeconfig" -Encoding ASCII

Write-Host "✅ $User.kubeconfig prêt"
Write-Host "→ `$env:KUBECONFIG = `"`$PWD\$User.kubeconfig`""
