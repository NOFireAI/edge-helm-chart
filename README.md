# NOFire Edge Helm Chart

A Helm chart for deploying NOFire Edge - Kubernetes Resource Graph & Causal Analysis monitoring client.

## Quick Start

### Add Helm Repository

```bash
helm repo add nofire https://nofireai.github.io/edge-helm-chart
helm repo update
```

### Install

```bash
helm install nofire-edge nofire/nofire-edge \
  --set config.publisher.apiKey=YOUR_API_KEY \
  -n nofire-system --create-namespace
```

**Important:**
- Replace `YOUR_API_KEY` with your actual API key from the NOFire dashboard
- The graph URL defaults to `https://my.nofire.ai/api/edge`
- ServiceMonitor is disabled by default (enable with `--set monitoring.serviceMonitor.enabled=true` if using Prometheus Operator)

## Key Configuration Values

| Parameter | Description | Default | Required |
|-----------|-------------|---------|----------|
| `config.publisher.apiKey` | API key for authentication | `""` | **Yes** |
| `config.publisher.graph.url` | NOFire API endpoint | `https://my.nofire.ai/api/edge` | No |
| `service.clusterIP` | Static ClusterIP (recommended) | `""` | No |
| `monitoring.serviceMonitor.enabled` | Enable Prometheus ServiceMonitor | `false` | No |
| `strategy` | Deployment rollout strategy (`RollingUpdate`, `maxSurge: 1`, `maxUnavailable: 0` keeps the old pod serving until the new pod is Ready) | `RollingUpdate (1/0)` | No |
| `progressDeadlineSeconds` | Rollout stall deadline in seconds before `Progressing=False` | `600` | No |
| `edgeProxy.strategy` | Rollout strategy for `edge-proxy` when `edgeProxy.enabled` is true (`maxSurge: 1`, `maxUnavailable: 0`) | `RollingUpdate (1/0)` | No |
| `edgeProxy.progressDeadlineSeconds` | Rollout stall deadline in seconds for `edge-proxy` | `600` | No |
| `edgeProxy.readinessProbe.httpGet.path` | Readiness path for `edge-proxy`. `/readyz` answers 200 once the stream to NOFire is connected and 503 from `SIGTERM` on. It needs Edge v3.13.0 or later: set `/healthz` when you pin an older image. The chart refuses to render `/readyz` with an image tag older than v3.13.0. | `/readyz` | No |
| `edgeProxy.livenessProbe.httpGet.path` | Liveness path for `edge-proxy`. `/healthz` answers 200 while the process runs. | `/healthz` | No |
| `edgeProxy.terminationGracePeriodSeconds` | Seconds Kubernetes waits after `SIGTERM` before it kills the `edge-proxy` pod. The proxy waits up to 35s for the requests it took, then closes the stream; its whole shutdown takes about 51s in the worst case, which leaves 9s of headroom. An explicit `0` is kept; `null` or an unset key (for example after `helm upgrade --reuse-values` from 0.12.0) renders `60`. Must be a non-negative integer: `""` or a non-numeric value fails the render. | `60` | No |
| `edgeProxy.stream.protocolVersion` | Stream protocol version the agent announces. `3` needs Edge v3.13.0 or later; set `2` for v3.11.0 to v3.12.x and `1` for older images. The chart refuses to render `3` with an image tag older than v3.13.0. | `3` | No |
| `godebug` | `GODEBUG` for the edge and edge-proxy containers. The default turns off MPTCP listeners (CVE-2026-98432). `""` omits it; a `GODEBUG` entry in `env` overrides it on edge. | `multipathtcp=0` | No |

## Edge Proxy (On-Prem Connections)

To proxy requests from Brain to on-prem/internal backends, enable `edgeProxy` and configure `onPremConnections`.

**Prerequisites:**

- Create the `nofire-credentials` secret (used for Brain authentication):

```bash
kubectl create secret generic nofire-credentials --from-literal=api-key=YOUR_KEY -n nofire-system
```

**Supported connection types:** `prometheus`, `victoriametrics`, `victorialogs`, `victoriatraces`, `loki`, `tempo`, `grafana`, `alertmanager`, `elasticsearch`, `open_search`, `custom_http`, `honeycomb`, `postgres` and `mongodb_atlas`. For any other type the Edge proxy logs `failed to create connector` and skips the entry.

`victoriametrics` needs Edge v3.11.0 or later. To switch an existing `prometheus` entry to `victoriametrics`, keep its key. NOFire updates the existing connection to the new type, and its pipelines stay attached.

`victorialogs` and `victoriatraces` need Edge v3.12.0 or later. An older image logs `failed to create connector` and skips the entry. `victoriatraces` takes no `accountId` or `projectId`: Edge refuses an entry that sets one. For a multitenant VictoriaLogs, set `accountId` and `projectId`. The agent sends them as the `AccountID` and `ProjectID` headers. An unquoted `0` is left out of the config, and VictoriaLogs then reads tenant 0, its default.

**Example:**

```yaml
edgeProxy:
  enabled: true
  stream:
    serverAddress: "brain-host:443"

onPremConnections:
  prod-postgres:
    type: postgres
    name: "Production Postgres"
    secretName: postgres-creds
    dbHost: "postgres.default.svc.cluster.local"
    dbPort: 5432
    dbName: "app"
    dbSSLMode: "require"

  internal-api:
    type: custom_http
    name: "Internal API"
    secretName: internal-api-creds
    url: "https://api.internal.example.com"

  prod-vm:
    type: victoriametrics
    name: "Production VictoriaMetrics"
    secretName: victoriametrics-creds   # holds a token key (bearer auth)
    # Cluster version: vmselect with the tenant in the path (tenant 0 here).
    # Single-node version: the server itself, e.g. http://victoria-metrics:8428
    url: "http://vmselect.monitoring:8481/select/0/prometheus"

  prod-vl:
    type: victorialogs
    name: "Production VictoriaLogs"
    secretName: victorialogs-creds   # optional, holds a token key
    url: "http://victorialogs:9428"
    accountId: "0"                   # optional, multitenant VictoriaLogs
    projectId: "0"

  prod-vt:
    type: victoriatraces
    name: "Production VictoriaTraces"
    url: "http://victoriatraces:10428"
```

**Notes:**

- `secretName` is optional, but recommended. The secret is mounted under `edgeProxy.secretsPath` and used for credentials (token/username/password).
- For `postgres`, the chart renders DB fields (`dbHost`, `dbPort`, `dbName`, `dbSSLMode`) instead of `url`.

## Advanced Installation with Static IP

For production deployments, it's recommended to use a static ClusterIP:

```bash
# Initial install to get ClusterIP
helm install nofire-edge nofire/nofire-edge \
  --set config.publisher.apiKey=YOUR_API_KEY \
  -n nofire-system --create-namespace

# Get the assigned ClusterIP
kubectl get service nofire-edge -n nofire-system

# Reinstall with static IP
helm uninstall nofire-edge -n nofire-system
helm install nofire-edge nofire/nofire-edge \
  --set config.publisher.apiKey=YOUR_API_KEY \
  --set service.clusterIP=<CLUSTER_IP_FROM_ABOVE> \
  -n nofire-system --create-namespace
```

## Using a Values File

Create a `values.yaml` file:

```yaml
config:
  publisher:
    apiKey: "your-api-key-here"
    graph:
      url: "https://my.nofire.ai/api/edge"  # Optional, this is the default

service:
  clusterIP: "10.96.145.200"  # Optional: Use static IP

monitoring:
  serviceMonitor:
    enabled: false  # Set to true if Prometheus Operator is installed
```

Install with values file:

```bash
helm install nofire-edge nofire/nofire-edge -f values.yaml -n nofire-system --create-namespace
```

## Upgrading from 0.12.x to 0.13.0

Chart 0.13.0 runs Edge v3.13.0, probes `edge-proxy` readiness on `/readyz`,
announces stream protocol 3 and gives the `edge-proxy` pod a 60s grace period.
Edge v3.12.x and older have no `/readyz` endpoint and do not support protocol 3,
so the chart now fails the render, with a message that names the setting, when
the `edge-proxy` image tag is older than v3.13.0 and the readiness path is
`/readyz` or the protocol version is 3 or higher. Tags that are not versions
(digests, `latest`) are not checked.

- `helm upgrade --reuse-values` keeps every value of the 0.12.0 release,
  `image.tag: v3.12.0` included. The image does not change: you keep Edge
  v3.12.0 on `/healthz` with protocol 2. Only `edgeProxy.terminationGracePeriodSeconds`,
  which 0.12.0 did not have, takes the new default of 60.
- `helm upgrade --reuse-values --set image.tag=v3.13.0` runs v3.13.0 but keeps
  the old `/healthz` readiness probe and protocol 2, so a rollout does not wait
  for the new pod's stream: a rollout can briefly leave no pod connected.
- Recommended: `helm upgrade --reset-then-reuse-values` (Helm 3.14 or later).
  It takes the 0.13.0 defaults and reapplies only the values you set yourself.
  If you pinned `image.tag` (or `edgeProxy.image.tag`) to `v3.12.0` in your
  own values, for example by copying `examples/production-values.yaml` from
  0.12.0, that pin comes back and the render fails with the message above.
  Remove the pin or set it to `v3.13.0`; to stay on v3.12.0, also set
  `edgeProxy.readinessProbe.httpGet.path=/healthz` and
  `edgeProxy.stream.protocolVersion=2`.

## Troubleshooting

### ServiceMonitor CRD Not Found (if enabled)

**Error:** `no matches for kind "ServiceMonitor" in version "monitoring.coreos.com/v1"`

**Solution:** ServiceMonitor requires Prometheus Operator. Either install Prometheus Operator or keep ServiceMonitor disabled (default).

### Configuration Issues

Check the pod logs for errors:
```bash
kubectl logs -l app=nofire-edge -n nofire-system
```

### Verify Installation

```bash
# Check pod status
kubectl get pods -n nofire-system

# Check service
kubectl get svc nofire-edge -n nofire-system

# View logs
kubectl logs -f deployment/nofire-edge -n nofire-system
```

## Full Documentation

Complete installation guide, DNSTap configuration, and advanced settings:
- [Quick Start Guide](https://docs.nofire.ai/edge/quick-start)
- [Installation Guide](https://docs.nofire.ai/edge/installation)
- [Configuration Reference](https://docs.nofire.ai/edge/configuration)

## Support

For issues and questions:
- Documentation: https://docs.nofire.ai
- Email: team@nofire.ai
