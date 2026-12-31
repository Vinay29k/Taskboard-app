# TaskBoard

A small Kanban-style task board (To Do → In Progress → Done), built as the
sample application for a hands-on DevOps learning path.

**Stack:** Node.js 22, Express 5, vanilla JS frontend, and PostgreSQL (optional).

## Project layout

```
taskboard-app/
├── public/                # Frontend (HTML/CSS/JS, served by Express or nginx)
├── src/
│   ├── server.js          # Entry point: starts HTTP server, graceful shutdown
│   ├── app.js             # Express app (routes, middleware)
│   ├── config.js          # All config from environment variables
│   ├── logger.js          # JSON logs to stdout
│   ├── metrics.js         # Prometheus metrics
│   ├── routes/            # health + tasks API
│   └── store/             # memory store and PostgreSQL store
├── tests/                 # Jest + Supertest API tests
├── deploy/
│   ├── linux/             # nginx + systemd for a bare Linux host
│   └── docker/            # nginx config used by docker compose
├── argocd/                # Argo CD Application (GitOps: syncs charts/taskboard from main)
├── charts/taskboard/      # Helm chart (the way to deploy to Kubernetes)
├── k8s/                   # Plain Kubernetes manifests (reference only)
├── monitoring/            # kube-prometheus-stack values (Prometheus + Grafana)
├── Dockerfile             # App image (non-root, with HEALTHCHECK)
├── docker-compose.yml     # nginx + app + PostgreSQL stack
├── .dockerignore
├── .env.example
└── eslint.config.js
```

## Configuration

| Variable              | Default       | Description                                          |
|-----------------------|---------------|------------------------------------------------------|
| `PORT`                | `3000`        | HTTP port                                            |
| `METRICS_PORT`        | `9091`        | Port for `GET /metrics` (kept off the public Service/Ingress) |
| `HOST`                | `0.0.0.0`     | Bind address                                         |
| `NODE_ENV`            | `development` | Environment name (shown in the UI footer)            |
| `LOG_LEVEL`           | `info`        | `debug`, `info`, `warn`, `error`, `silent`           |
| `DATABASE_URL`        | *(empty)*     | PostgreSQL URL. Empty = in-memory store              |
| `APP_VERSION`         | from package  | Version string shown in `/api/info`                  |
| `SHUTDOWN_TIMEOUT_MS` | `10000`       | Max time for graceful shutdown                       |
| `POSTGRES_USER`       | *(none)*      | Compose / K8s: DB user, also used to build `DATABASE_URL` |
| `POSTGRES_PASSWORD`   | *(none)*      | Compose / K8s: DB password. `.env` or a K8s Secret, never commit it |

## Endpoints

| Method | Path              | Purpose                                     |
|--------|-------------------|---------------------------------------------|
| GET    | `/`               | Web UI                                      |
| GET    | `/api/tasks`      | List tasks (optional `?status=todo`)        |
| POST   | `/api/tasks`      | Create `{title, description?, priority?, status?}` |
| GET    | `/api/tasks/:id`  | Get one task                                |
| PATCH  | `/api/tasks/:id`  | Update any of title/description/status/priority |
| DELETE | `/api/tasks/:id`  | Delete a task                               |
| GET    | `/api/info`       | Version, environment, hostname, storage     |
| GET    | `/healthz`        | Liveness probe                              |
| GET    | `/readyz`         | Readiness probe (checks the database)       |
| GET    | `/metrics`        | Prometheus metrics, **only on `METRICS_PORT` (9091)**, not on the public port |

`status` ∈ `todo | in_progress | done`, `priority` ∈ `low | medium | high`.

## Scripts

```bash
npm install          # install dependencies
npm run dev          # run with auto-reload, loads .env if present
npm start            # run for production
npm test             # run tests
npm run lint         # lint
```

## Run with Docker

### Full stack (nginx + app + PostgreSQL)

```bash
cp .env.example .env        # then set POSTGRES_USER and POSTGRES_PASSWORD
docker compose up -d --build
docker compose ps           # wait until app and db show (healthy)
```

Open http://localhost:8080.

| Service | Image              | Published port | Networks          |
|---------|--------------------|----------------|-------------------|
| nginx   | nginx:1.27-alpine  | `8080 → 80`    | frontend          |
| app     | built from repo    | none           | frontend, backend |
| db      | postgres:16-alpine | none           | backend           |

nginx is the only way in. It serves `public/` directly and proxies `/api/`,
`/healthz` and `/readyz` to the app. `/metrics` is blocked from outside.
The database is only reachable from the app.

```bash
docker compose logs -f app nginx    # follow logs
docker compose down                 # stop; data is kept in the pgdata volume
docker compose down -v              # stop AND delete all data
```

### Image only (in-memory store)

```bash
docker build -t taskboard-app .
docker run --rm -p 3001:3000 taskboard-app
```

The image runs as the non-root `node` user and has a `HEALTHCHECK` on `/healthz`.

## Run on Kubernetes (minikube) with Helm

The Helm chart in [`charts/taskboard/`](charts/taskboard/) is the way to deploy
to Kubernetes. The `helm` commands below are for a cluster **without** Argo CD;
with Argo CD, see [GitOps with Argo CD](#gitops-with-argo-cd). The chart creates:

| Template          | Objects                                                              |
|-------------------|----------------------------------------------------------------------|
| `deployment.yaml` | Deployment `taskboard` (startup, readiness and liveness probes)      |
| `service.yaml`    | ClusterIP Service `taskboard` (port 80 → 3000)                       |
| `ingress.yaml`    | Ingress `taskboard.local` (if `ingress.enabled`)                     |
| `postgres.yaml`   | Headless Service + StatefulSet `postgres`, 1Gi PVC (if `postgres.enabled`) |
| `servicemonitor.yaml` | ServiceMonitor `taskboard` (if `metrics.serviceMonitor.enabled`; needs the Prometheus Operator CRDs) |

The database Secret is **not** in git and not in the chart. Create the
namespace and the Secret once per cluster, then install:

```bash
minikube start --cpus=2 --memory=3072
minikube addons enable ingress

kubectl create namespace taskboard
kubectl -n taskboard create secret generic postgres-credentials \
  --from-literal=POSTGRES_USER=taskboard \
  --from-literal=POSTGRES_PASSWORD='<choose-a-password>' \
  --from-literal=POSTGRES_DB=taskboard

helm lint charts/taskboard
helm upgrade --install taskboard charts/taskboard -n taskboard --wait
```

Reach it through the Ingress (from the same machine/WSL as minikube):

```bash
echo "$(minikube ip) taskboard.local" | sudo tee -a /etc/hosts
curl http://taskboard.local/api/info
```

Or without the Ingress: `kubectl -n taskboard port-forward svc/taskboard 3001:80`.

### Main values

| Value                     | Default                          | Description                                  |
|---------------------------|----------------------------------|----------------------------------------------|
| `replicaCount`            | `2`                              | App replicas                                 |
| `image.repository`        | `ghcr.io/vinay29k/taskboard-app` | Image                                        |
| `image.tag`               | chart `appVersion`               | Image tag (`sha-<commit>`), also `APP_VERSION` |
| `app.logLevel`            | `info`                           | `LOG_LEVEL`                                  |
| `ingress.enabled` / `.host` | `true` / `taskboard.local`     | Ingress on/off and hostname                  |
| `postgres.enabled`        | `true`                           | In-cluster Postgres. `false` = in-memory store |
| `postgres.existingSecret` | `postgres-credentials`           | Secret with `POSTGRES_USER/PASSWORD/DB`      |
| `postgres.name`           | `postgres`                       | **Don't change** on a running install: the PVC name depends on it |
| `metrics.serviceMonitor.enabled` | `true` (`false` in values-dev) | Create a ServiceMonitor so Prometheus scrapes `/metrics` |

### Day-2 operations

```bash
helm upgrade taskboard charts/taskboard -n taskboard --set image.tag=sha-<commit> --wait   # deploy a new version
helm history taskboard -n taskboard                                                       # revisions
helm rollback taskboard <revision> -n taskboard --wait                                    # roll back the whole release
helm template taskboard charts/taskboard -n taskboard | kubectl diff -f -                 # preview changes
```

Notes:

- The app runs as non-root with a read-only root filesystem and all capabilities
  dropped; Postgres runs as uid 70 the same way.
- The PVC is created by the StatefulSet, not by the chart, so `helm uninstall`
  does **not** delete the data. Deleting the PVC or the namespace does
  (reclaim policy `Delete`).

### Plain manifests (`k8s/`, reference only)

[`k8s/`](k8s/) contains the same app as plain manifests, kept for learning and
comparison. **Don't `kubectl apply -f k8s/` to a cluster where the Helm release
is installed**: both tools would manage the same objects and fight over their
fields. Use one or the other per cluster. They are not kept in sync
automatically; the chart is the source of truth.

## GitOps with Argo CD

On the minikube cluster the chart is deployed by **Argo CD**, not by running
`helm` by hand. [`argocd/taskboard.yaml`](argocd/taskboard.yaml) is an Argo CD
`Application` that renders `charts/taskboard` from the `main` branch (release
name `taskboard`) into the `taskboard` namespace, with automated sync:

- **automated**: a merge to `main` is deployed automatically (Argo CD polls git
  about every 3 minutes).
- **selfHeal**: manual changes in the cluster (`kubectl scale`, `kubectl edit`)
  are reverted to what git says.
- **prune**: objects removed from the chart are deleted. Only objects tracked by
  this Application are pruned; the Postgres PVC and the `postgres-credentials`
  Secret are not.

Install Argo CD (version pinned to match the `argocd` CLI) and register the app:

```bash
kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.5.6/manifests/install.yaml

kubectl -n argocd port-forward svc/argocd-server 8443:443   # UI: https://localhost:8443
argocd admin initial-password -n argocd                      # then change it and delete the initial secret

# namespace + postgres-credentials Secret as in the Helm section above, then:
kubectl apply -f argocd/taskboard.yaml
argocd app get taskboard
```

Day-2 with GitOps:

| Task | How |
|------|-----|
| Deploy a new version | PR that changes `appVersion` / `image.tag` in the chart → merge → Argo CD syncs |
| Roll back | `git revert` the change → PR → merge |
| Check status | `argocd app get taskboard`, `argocd app diff taskboard`, or the UI |
| Emergency manual change | not possible while `selfHeal` is on; change git instead |

**Don't run `helm upgrade/rollback/uninstall` or `kubectl apply -f k8s/` against
this namespace** while the Application exists: Argo CD owns these objects.

## Monitoring with Prometheus and Grafana

The app exposes Prometheus metrics at `GET /metrics` ([`src/metrics.js`](src/metrics.js)):
`http_request_duration_seconds` (histogram by `method`, `route`, `status_code`),
`taskboard_tasks_created_total`, `taskboard_tasks_deleted_total` and the Node.js
default metrics.

On minikube they are collected by
[kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack)
(Prometheus Operator, Prometheus, Grafana, Alertmanager, kube-state-metrics,
node-exporter), installed with Helm into the `monitoring` namespace using
[`monitoring/kube-prometheus-stack-values.yaml`](monitoring/kube-prometheus-stack-values.yaml)
(trimmed for a 2 CPU / 3 GB node). The Grafana admin password comes from a
Secret created with kubectl, never from git:

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

kubectl create namespace monitoring
kubectl -n monitoring create secret generic grafana-admin \
  --from-literal=admin-user=admin \
  --from-literal=admin-password="$(openssl rand -base64 18)"

helm upgrade --install kps prometheus-community/kube-prometheus-stack \
  -n monitoring --version 96.14.0 \
  -f monitoring/kube-prometheus-stack-values.yaml --wait --timeout 10m
```

The app chart's ServiceMonitor (deployed by Argo CD with the app) tells
Prometheus to scrape every app pod on the Service port `http`. Prometheus picks
up ServiceMonitors from all namespaces (`*SelectorNilUsesHelmValues: false`).

```bash
kubectl -n monitoring port-forward svc/kps-kube-prometheus-stack-prometheus 9090:9090   # http://localhost:9090
kubectl -n monitoring port-forward svc/kps-grafana 3003:80                              # http://localhost:3003
kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

Useful queries:

```promql
up{namespace="taskboard"}                                                  # 1 per app pod
sum by (route) (rate(http_request_duration_seconds_count{namespace="taskboard"}[5m]))
```

## Run on a Linux host

For a bare Linux host (systemd + nginx), see [`deploy/linux/`](deploy/linux/).
