### Se connecter au master

**En tant que super admin**
```
kubectl exec -it -n db pg-cluster-1 -c postgres -- psql -U postgres -d appdb
```

**Avec un autre compte**

```
kubectl exec -it -n db pg-cluster-1 -c postgres -- env PGPASSWORD='ChangeMeStrongPassword!' psql -h 127.0.0.1 -U appuser -d appdb
```

#### Créer la table

```
CREATE TABLE test (id serial PRIMARY KEY, name varchar(255));
```

#### Ajouter des données

```
INSERT INTO test (name) VALUES ('test1'), ('test2');
```

### Afficher les données

```
SELECT * FROM test;
```

#### Quitter

```
\q
```

### Se connecter à un esclave

```
kubernetes-lab % kubectl exec -it -n db pg-cluster-2 -c postgres -- psql -U postgres -d appdb
```

#### Afficher les données

```
SELECT * FROM test;
```