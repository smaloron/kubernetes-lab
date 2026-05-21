# Observer un HorizontalPodAutoscaler (HPA)

Cible : `Deployment/php-apache` exposé par `Service/php-apache`, piloté par `HorizontalPodAutoscaler/php-apache` (cible CPU 50 %, min 1, max 10).

Manifests :
- `manifests/deploy-apache-hpa.yaml` (ConfigMap + Deployment + Service)
- `manifests/hpa-apache.yaml` (HPA)

---

## 1. Pré-requis : metrics-server

Le HPA `type: Resource` ne fonctionne que si l'API `metrics.k8s.io` est servie.

```bash
# l'APIService doit être AVAILABLE=True
kubectl get apiservice v1beta1.metrics.k8s.io

# si la commande suivante répond, metrics-server fonctionne
kubectl top nodes
kubectl top pods
```

---

## 2. Déploiement

```bash
kubectl apply -f manifests/deploy-apache-hpa.yaml
kubectl apply -f manifests/hpa-apache.yaml

kubectl rollout status deploy/php-apache
kubectl get deploy,svc,hpa -l app=php-apache
```

Smoke test du Service (depuis un pod éphémère) :

```bash
kubectl run smoke --rm -it --restart=Never --image=busybox:1.36 \
  -- wget -qO- http://php-apache
# attendu : OK!
```

---

## 3. État initial du HPA

```bash
# vue compacte
kubectl get hpa php-apache

# détail complet : seuils, conditions, derniers évènements de scaling
kubectl describe hpa php-apache
```

La colonne `TARGETS` doit afficher quelque chose comme `cpu: 1%/50%`.
Si elle affiche `cpu: <unknown>/50%`, c'est que metrics-server ne renvoie pas les métriques du pod (attendre 30–60 s, ou voir §1).

---

## 4. Générer la charge (scale-up)

Lancer un pod générateur en boucle de requêtes HTTP :

```bash
kubectl run load-generator --image=busybox:1.36 --restart=Never \
  -- /bin/sh -c "while true; do wget -q -O- http://php-apache; done"
```

> Variante plus agressive avec plusieurs générateurs en parallèle :
> ```bash
> for i in 1 2 3; do
>   kubectl run load-gen-$i --image=busybox:1.36 --restart=Never \
>     -- /bin/sh -c "while true; do wget -q -O- http://php-apache; done"
> done
> ```

---

## 5. Observer la montée en charge

Trois fenêtres complémentaires (idéalement dans 3 terminaux) :

```bash
# A) le HPA en direct (cpu actuel / cible, replicas)
kubectl get hpa php-apache -w

# B) le Deployment en direct (DESIRED / CURRENT / READY)
kubectl get deploy php-apache -w

# C) la consommation CPU réelle par pod
watch -n 2 kubectl top pods -l app=php-apache
```

Boucle d'observation tout-en-un (sans `-w`) :

```bash
while true; do
  date +%T
  kubectl get hpa php-apache --no-headers
  kubectl get deploy php-apache --no-headers
  kubectl top pods -l app=php-apache --no-headers 2>/dev/null
  echo '---'
  sleep 15
done
```

Évènements de scaling décidés par le HPA :

```bash
kubectl describe hpa php-apache | sed -n '/Events:/,$p'
# ou, filtré sur les évènements de scaling
kubectl get events --field-selector involvedObject.name=php-apache \
  --sort-by=.lastTimestamp
```

Attendu : `cpu` dépasse 50 %, le HPA passe les répliques de 1 → 4 → 8 → 10 (plafond `maxReplicas`).

---

## 6. Arrêter la charge (scale-down)

```bash
kubectl delete pod load-generator
# ou, si plusieurs générateurs
kubectl delete pod -l run=load-gen-1 --ignore-not-found
```

---

## 7. Observer la baisse de régime

Mêmes commandes qu'au point 5. **Important :** le scale-down a une fenêtre de stabilisation par défaut de **5 minutes** (`--horizontal-pod-autoscaler-downscale-stabilization`). Le nombre de répliques reste donc figé au pic pendant ~5 min après la chute du CPU, puis décroît jusqu'à `minReplicas`.

Pour suivre la décrue :

```bash
kubectl get hpa php-apache -w
```

Attendu : `cpu` retombe à ~1 %, puis après ~5 min `REPLICAS` 10 → … → 1.

---

## 8. Diagnostiquer si le HPA reste à `<unknown>`

```bash
# 1. metrics-server répond-il ?
kubectl top pods -l app=php-apache

# 2. le pod a-t-il bien resources.requests.cpu ? (obligatoire pour le HPA CPU)
kubectl get deploy php-apache -o jsonpath='{.spec.template.spec.containers[0].resources}'; echo

# 3. conditions du HPA (AbleToScale, ScalingActive, ScalingLimited)
kubectl get hpa php-apache -o jsonpath='{.status.conditions}' | jq .

# 4. logs metrics-server
kubectl -n kube-system logs deploy/metrics-server --tail=50
```

---

## 9. Nettoyage

```bash
kubectl delete pod load-generator --ignore-not-found
kubectl delete -f manifests/hpa-apache.yaml
kubectl delete -f manifests/deploy-apache-hpa.yaml
```
