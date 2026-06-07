# fivem-k8s

Run and **manage a fleet of FiveM servers on Kubernetes**. Each game server is a
single Helm release of the `fivem-server` chart; you describe each one with a
small values file under [`servers/`](servers/) and bring the whole fleet up with
one command. You build your own image (FiveM artifacts + a k8s entrypoint) — no
public registry required.

## Architecture

```
fivem-k8s/
├── chart/fivem-server/      # Helm chart — ONE release == ONE game server
│   ├── values.yaml          # all the knobs (image, ports, db, txAdmin, …)
│   └── templates/           # StatefulSet, Services, ConfigMap, Secret, Ingress
├── platform/
│   ├── namespace.yaml       # the `fivem` namespace
│   └── postgres.yaml        # ONE shared PostgreSQL for the whole fleet
├── servers/                 # the FLEET — one values file per server
│   ├── test-01.yaml         #   a game server (unique name + port)
│   ├── test-02.yaml         #   …another
│   └── test-03.yaml         #   …another
├── docker/
│   ├── fxserver.Dockerfile  # FiveM image (k8s entrypoint)
│   └── entrypoint.sh        # direct-boot OR txAdmin
└── Makefile                 # fleet manager (up / down / list / logs)
```

Each server gets its own **StatefulSet** (1 pod), its own **PersistentVolume**
(`/server-data`: resources, cache, txData) and its own **Service** for game
traffic on `30120/tcp+udp`. A single shared PostgreSQL serves every server's
resources via `DATABASE_URL`.

### Two boot modes

| Mode | When | server.cfg | License key |
| ---- | ---- | ---------- | ----------- |
| **Direct** (default) | Declarative fleets / GitOps | Rendered by the chart (ConfigMap) | From a Secret, injected as `sv_licenseKey` |
| **txAdmin** | You want the web panel per server | Managed by txAdmin in the volume | Entered in the txAdmin UI |

Set `txAdmin.enabled: true` in a server's values file to switch.

## Prerequisites

- A Kubernetes cluster on **x86_64 / amd64** nodes (FiveM's server is amd64-only)
  with a default `StorageClass`. ARM nodes (incl. Apple Silicon, AWS Graviton)
  will **not** run the game server — schedule onto amd64.
- `kubectl` and `helm` (v3+).
- A **Cfx.re license key** (<https://portal.cfx.re>), and a way to get the image
  onto the nodes (a registry, or import it directly — see the VPS quickstart).

## Quick start on a single amd64 VPS (k3s)

No cluster yet? On a fresh **amd64** VPS (Debian/Ubuntu), [k3s](https://k3s.io) gets
you a one-node cluster with a default `StorageClass` (local-path) and an ingress
controller (Traefik) in one command:

```bash
# 1. Install k3s (bundles kubectl + StorageClass + Traefik ingress)
curl -sfL https://get.k3s.io | sh -
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml          # or copy to ~/.kube/config

# 2. Open the game port(s) in the firewall — TCP *and* UDP (per server)
ufw allow 30120/tcp && ufw allow 30120/udp

# 3. Get the image onto the node. Either push to a registry and set image.repository,
#    or build it amd64 and import straight into k3s (no registry needed):
docker build --platform linux/amd64 \
  --build-arg FXSERVER_VERSION=30439-cc6032bec3569c48097f708419f0690ace0bbe14 \
  -t fivem-fxserver:30439 -f docker/fxserver.Dockerfile .
docker save fivem-fxserver:30439 | sudo k3s ctr images import -
#    then set image.repository=fivem-fxserver, image.tag=30439, image.pullPolicy=Never

# 4. License key + deploy
kubectl create ns fivem
kubectl -n fivem create secret generic test-01-license --from-literal=licenseKey=cfxk_xxx
make platform && make up

# Players connect in the F8 console to:  <vps-public-ip>:30120
```

> On k3s the txAdmin Ingress class is `traefik` (set `txAdmin.ingress.className: traefik`).
> NodePort (the default) needs the firewall opened for each server's `gamePort` on
> TCP **and** UDP.

## 1. Build the image

It's your **own** image (just the FiveM artifacts + a k8s entrypoint) — no public
registry involved. Build it from the repo root, always `--platform linux/amd64`
(FiveM is amd64-only):

```bash
docker build --platform linux/amd64 \
  --build-arg FXSERVER_VERSION=30439-cc6032bec3569c48097f708419f0690ace0bbe14 \
  -t fivem-fxserver:30439 \
  -f docker/fxserver.Dockerfile .
```

Pick the build number from the
[FiveM Linux artifacts list](https://runtime.fivem.net/artifacts/fivem/build_proot_linux/master/);
the chart defaults to `image.repository: fivem-fxserver`, `tag: "30439"`.

- **Single-node** (Docker Desktop / k3s): the local image is used directly —
  nothing to push. On k3s, import it once:
  `docker save fivem-fxserver:30439 | sudo k3s ctr images import -`.
- **Multi-node:** push to your own registry and set `image.repository` to that
  path (e.g. `ghcr.io/you/fivem-fxserver`), adding `imagePullSecrets` if private.

## 2. Deploy the shared platform

```bash
make platform        # creates the `fivem` namespace + shared PostgreSQL
```

> ⚠️ Edit the password in [`platform/postgres.yaml`](platform/postgres.yaml)
> before anything but a throwaway cluster. The servers read that same Secret by
> default (`database.existingSecret: fivem-postgres`).

## 3. Add your license key

Per server (recommended — keep it out of git):

```bash
kubectl -n fivem create secret generic test-01-license \
  --from-literal=licenseKey=cfxk_xxxxxxxxxxxxxxxxxxxx
```

then in `servers/test-01.yaml`:

```yaml
license:
  existingSecret: test-01-license
```

(Or drop the key straight into `license.key` for local testing.)

## 4. Bring the fleet up

```bash
make up                  # deploy/upgrade EVERY server in servers/
make up NAME=test-01   # …or just one
make list                # releases + pods + services
make logs NAME=test-01 # tail one server
```

`make up` simply loops over `servers/*.yaml` doing `helm upgrade --install`, so
it's idempotent — run it again after editing any values file to roll the change.

## 5. Connect

```bash
kubectl get nodes -o wide          # NodePort: connect <node-ip>:<gamePort>
make list                          # LoadBalancer: read the EXTERNAL-IP
```

In the FiveM client's **F8 console**: `connect <ip>:<gamePort>`.

## Adding another server

1. Copy a file in `servers/`, e.g. `cp servers/test-01.yaml servers/test-04.yaml`.
2. Give it a unique `server.hostname` and a unique `service.gamePort`.
3. `make up NAME=test-04` (or `make up` for the whole fleet).

That's the whole "manage many servers" workflow — the fleet is just the set of
files in `servers/`.

## Networking — important

Every container listens on `30120`. To run **many** servers you need a unique
**external** entry point per server. Two supported patterns:

| `service.type` | How players reach it | Notes |
| -------------- | -------------------- | ----- |
| **NodePort** (default) | `<node-ip>:<gamePort>` | `gamePort` must be in the node-port range (default `30000–32767`) and **unique per server**. Same number is used for TCP and UDP. Simplest on bare-metal / a single public IP. |
| **LoadBalancer** | `<external-ip>:30120` | One IP per server, keep `gamePort: 30120`. On bare-metal needs **MetalLB**; the LB must allow **TCP+UDP on one port** (mixed-protocol, GA since k8s 1.26). |

Because the public port can differ from the internal `30120` (NodePort case),
list the server with its real address if you publish it — e.g. add
`set sv_listingHostOverride "<public-ip>:<gamePort>"` via `server.extraConfig`.
For private/direct-connect servers you can ignore this.

## Resources (your scripts)

The image ships **no resources of its own** — the FiveM artifacts contain only the
server binary. You bring every resource you want loaded, including any base resources
your framework needs, and `ensure` them in `server.extraConfig`.

Three ways to get your resources into a server:

1. **Bake them into the image** — drop them under
   `docker/server-data-skel/resources/` and rebuild. Immutable & reproducible.
2. **git-sync** — set `resources.git.*` (see [`values.yaml`](chart/fivem-server/values.yaml))
   in the server's values file; an init container clones the repo into
   `resources/[git]` on every (re)start. Great for per-server content.
3. **Manual** — `kubectl -n fivem cp ./my-resource test-01-0:/server-data/resources/[local]/my-resource`.

Enable them with `ensure <name>` lines in `server.extraConfig`.

## Using the database from a resource

`DATABASE_URL` is injected into the container and exposed as the `database_url`
ConVar:

- **JS:** `process.env.DATABASE_URL` (e.g. the `pg` npm module).
- **Lua:** `GetConvar('database_url', '')`.

> This is **PostgreSQL**. Off-the-shelf resources (oxmysql, …) expect MySQL/MariaDB —
> use it from your own `pg`/Postgres-speaking resources.

## Common commands

```bash
make fleet                       # list servers defined in servers/
make lint                        # helm lint every server (no cluster)
make template NAME=test-01     # render manifests to stdout
make up        / make up NAME=…  # deploy all / one
make down      / make down NAME=…# remove all / one
make logs NAME=test-01
kubectl -n fivem get pvc         # the per-server volumes
```

## Cleanup

```bash
make down                                  # remove all game servers (keeps PVCs)
kubectl delete -f platform/postgres.yaml   # remove shared Postgres
kubectl -n fivem delete pvc --all          # delete ALL persisted data ⚠️
kubectl delete -f platform/namespace.yaml  # remove the namespace
```

## Caveats

- **amd64 only** — FiveM's Linux server is x86_64. Schedule onto amd64 nodes
  (`nodeSelector: { kubernetes.io/arch: amd64 }`) on mixed clusters.
- The proot artifacts need an **unconfined seccomp profile** — the StatefulSet
  sets `securityContext.seccompProfile.type: Unconfined` by default. Clusters with
  a restrictive Pod Security admission policy must allow this.
- One pod per server (`replicas: 1`). FiveM servers are **stateful and not
  horizontally scalable** — to add capacity, add another server, not replicas.

## License

[MIT](LICENSE). FiveM/FXServer itself is covered by the
[Cfx.re terms](https://runtime.fivem.net/terms.html) — this project only packages it.
