# fivem-k8s

FiveM servers on Kubernetes, as many as you like. Each server is one small file in `servers/`, where
you choose the GTA V edition and the framework:

| `edition`  | `framework` | What starts |
| ---------- | ----------- | ----------- |
| `legacy`   | `qbox`      | GTA V Legacy with the newest [Qbox](https://github.com/Qbox-project/txAdminRecipe) |
| `legacy`   | `esx`       | GTA V Legacy with the newest [ESX Legacy](https://github.com/esx-framework/esx-recipes) |
| `legacy`   | `none`      | GTA V Legacy, plain server |
| `enhanced` | ignored     | GTA V Enhanced, plain server |

Every server has its own txAdmin, volume, port, and database. All databases are in one shared MariaDB.
PostgreSQL is optional. The image comes from [fivem-docker](https://github.com/cRiZZlyy-CR/fivem-docker),
which does the same with Docker Compose for a single server.

```
chart/fivem-platform/   Helm chart for the shared databases, installed once
chart/fivem-server/     Helm chart for one server, installed once per server
servers/                your servers, one file each
Makefile                short commands for all of them
```

## What you need

- A Kubernetes cluster with x86_64 nodes and a default StorageClass. Cfx.re has no ARM builds.
- `helm` 3.13 or newer, `kubectl`, and Docker to build the image.
- A server key from <https://portal.cfx.re> for every server that runs at the same time.

No cluster yet? [k3s](https://k3s.io) turns one Linux server into a complete one:

```bash
curl -sfL https://get.k3s.io | sh -
mkdir -p ~/.kube && sudo cat /etc/rancher/k3s/k3s.yaml > ~/.kube/config && chmod 600 ~/.kube/config
```

## Quick start

On Windows, use PowerShell and the commands without `make`. All of them run in this folder.

### 1. Build the image

One image per edition you use:

```bash
make image                    # GTA V Legacy
make image EDITION=enhanced   # GTA V Enhanced
```

<details>
<summary>Without make</summary>

```bash
docker build --platform linux/amd64 -t fivem-fxserver:legacy --build-arg GAME_EDITION=legacy "https://github.com/cRiZZlyy-CR/fivem-docker.git#main:docker"
docker build --platform linux/amd64 -t fivem-fxserver:enhanced --build-arg GAME_EDITION=enhanced "https://github.com/cRiZZlyy-CR/fivem-docker.git#main:docker"
```

</details>

Then bring it to the cluster:

- **k3s:** `docker save fivem-fxserver:legacy | sudo k3s ctr images import -`
- **Docker Desktop:** nothing to do if its Kubernetes uses the images of Docker. With the `kind`
  type, use a registry.
- **Several nodes:** push it to a registry and set `image.repository` in your server files, for
  example `ghcr.io/you/fivem-fxserver`. A private one also needs `imagePullSecrets`.

### 2. Install the database

```bash
make platform
```

```bash
# without make
helm upgrade --install platform chart/fivem-platform -n fivem --create-namespace
```

The passwords are random and stay in the cluster. The servers find them on their own.

### 3. Set the key and the txAdmin account

Create `servers/test-01.local.yaml`. Git ignores all `*.local.yaml` files.

```yaml
license:
  key: cfxk_...
txAdmin:
  admin:
    username: your-name
    password: a-good-password
```

### 4. Start the server

```bash
make up NAME=test-01
make logs NAME=test-01
```

```bash
# without make
helm upgrade --install test-01 chart/fivem-server -n fivem -f servers/test-01.yaml -f servers/test-01.local.yaml
kubectl -n fivem logs -f test-01-0
```

The first start with a framework downloads up to 80 packages, which takes a minute or more. Then the
server starts by itself.

### 5. Join

Players connect to the IP of the node and the `gamePort` of the server (`kubectl get nodes -o wide`).
Open that port in your firewall for TCP **and** UDP.

- Legacy: press F8 in FiveM and enter `connect <ip>:30120`.
- Enhanced: there is no F8 console in the main menu. Press Win+R and enter `cfx://connect/<ip>:30120`.

For txAdmin, run this and open <http://localhost:40120>:

```bash
kubectl -n fivem port-forward svc/test-01-txadmin 40120
```

## More servers

Copy a file in `servers/` and give it a new name and its own `gamePort` from 30000 to 32767:

```yaml
# servers/roleplay.yaml
edition: legacy
framework: esx
service:
  gamePort: 30125
```

Add `servers/roleplay.local.yaml` with its key, then `make up NAME=roleplay`. The four examples show
one server of each kind, delete the ones you do not need.

Every setting is explained in [`chart/fivem-server/values.yaml`](chart/fivem-server/values.yaml).
Wrong names and values are rejected before anything changes.

## Server settings

- **Name, description, tags, and banner** of the public server list are set at
  <https://portal.cfx.re/servers>. Cfx.re no longer reads them from the config.
- **Slots and your own config lines** go into the server file and are applied on the next `make up`:

  ```yaml
  server:
    maxClients: 48
    extraConfig: |
      sets my_setting "value"
  ```

- **Everything else** is in the `server.cfg` on the volume, which you can edit in txAdmin. It runs
  after `extraConfig`, so its value wins if both set the same thing. Qbox, for example, sets
  `sv_enforceGameBuild` there.

Do not edit `docker.cfg` next to it. It is written again on every start.

## Your own resources

They go into `resources/[local]` on the volume and start automatically, in one of two ways:

**From git**, loaded again on every start:

```yaml
resources:
  git:
    repo: https://github.com/you/your-resources.git
    branch: main
```

The repository contains your resource folders. Subfolders like `[cars]` work too. After a push, run
`make restart NAME=test-01`. If the git server is down, the server starts with the last version.
Changes made in the pod to files from git are lost.

For a private repository, create a Secret with an access token and set `resources.git.tokenSecret: git-token`:

```bash
kubectl -n fivem create secret generic git-token --from-literal=token=YOUR_TOKEN
```

**By hand:**

```bash
kubectl -n fivem cp ./my-resource "test-01-0:/server-data/resources/[local]/my-resource"
```

Then restart the server in txAdmin.

Resources can use these environment variables: `MYSQL_CONNECTION_STRING` (the same value as the
`mysql_connection_string` convar for oxmysql) and `DATABASE_URL` for PostgreSQL.

## Updates

### Framework

A normal start never changes your files. To get the newest version of all framework packages:

```bash
make update NAME=test-01
```

```bash
# without make
kubectl -n fivem exec test-01-0 -- node /app/src/main.ts update
kubectl -n fivem rollout restart statefulset/test-01
```

This saves the old resources, the `.cfg` files, and the database of Qbox or ESX to
`/server-data/backups`, and then replaces the framework folders. **Changes you made inside framework
folders are replaced.** Your `server.cfg`, `[local]`, and folders you added stay as they are. The log
lists every changed package.

### Server build

Build the image again without the cache, bring it to the cluster, and restart:

```bash
docker build --no-cache --platform linux/amd64 -t fivem-fxserver:legacy --build-arg GAME_EDITION=legacy "https://github.com/cRiZZlyy-CR/fivem-docker.git#main:docker"
docker save fivem-fxserver:legacy | sudo k3s ctr images import -
make restart NAME=test-01
```

With a registry, use a new tag for every build and set it as `image.tag`. For a fixed server version,
use `make image BUILD=<number>`.

## Commands

| Command | What it does |
| ------- | ------------ |
| `make up` | Installs or updates all servers in `servers/` |
| `make up NAME=test-01` | Installs or updates one |
| `make restart NAME=test-01` | Restarts one |
| `make update NAME=test-01` | Updates the framework of one, with a backup |
| `make down NAME=test-01` | Removes one, its volume and database stay |
| `make logs NAME=test-01` | Shows the log |
| `make list` | Shows all servers, services, and volumes |
| `make lint` | Checks all files without a cluster |

**With players online, stop the server in txAdmin first.** Only then do the frameworks save everyone.
Kubernetes stops it without that notice, and progress since the last automatic save can be lost. This
also applies to `make up`, which restarts a server if its settings changed.

To delete a server with all its data:

```bash
make down NAME=test-01
kubectl -n fivem delete pvc data-test-01-0
kubectl -n fivem exec fivem-mariadb-0 -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -e "DROP DATABASE fivem_test_01_qbox"'
```

## Network

| `service.type` | Players connect to | Notes |
| -------------- | ------------------ | ----- |
| `NodePort` (default) | `<node-ip>:<gamePort>` | `gamePort` from 30000 to 32767 |
| `LoadBalancer` | `<external-ip>:<gamePort>` | One IP per server. Needs a load balancer that accepts TCP and UDP on one port, for example MetalLB. |

`externalTrafficPolicy: Local` lets the server see the real IPs of the players, which bans and rate
limits need. With several nodes and `NodePort`, only the node that runs the server answers. Pin the
server to one node with `nodeSelector`, or set `Cluster` and give up the real IPs.

### txAdmin with your own domain

```yaml
txAdmin:
  ingress:
    enabled: true
    className: traefik   # k3s. Others often use nginx.
    host: panel.example.com
    tls: true            # certificate from the Secret test-01-txadmin-tls
    annotations:
      cert-manager.io/cluster-issuer: letsencrypt   # if you use cert-manager
```

## Databases

Each server creates its own MariaDB database on the first start:

| Server | Database |
| ------ | -------- |
| `test-01` with Qbox | `fivem_test_01_qbox` |
| `test-02` with ESX | `fivem_test_02_esx` |
| `test-03` without a framework, or Enhanced | `fivem_test_03`, empty, for your own resources |

Servers without a framework also start if there is no database. If you delete the volume of a server but keep the database, the next
start installs the files again and keeps your data.

For PostgreSQL, create `platform.local.yaml` with these lines and run `make platform`. Without make, add
`-f platform.local.yaml` to the command from step 2. The same lines go into the file of each server that
uses it.

```yaml
postgres:
  enabled: true
```

All servers log in to the shared MariaDB with the same user. To separate a server completely, give it its
own MySQL or MariaDB server in its file, and put the password into its `*.local.yaml`. The user must be
allowed to create and use the database.

```yaml
database:
  host: my-database.example.com
  user: my-user
```

## Secrets you manage yourself

Instead of `*.local.yaml`, for example with GitOps:

```bash
kubectl -n fivem create secret generic test-01-license --from-literal=licenseKey=cfxk_...
kubectl -n fivem create secret generic test-01-txadmin --from-literal=adminAccount='name::BCRYPT_HASH'
```

```yaml
license:
  existingSecret: test-01-license
txAdmin:
  existingSecret: test-01-txadmin
```

Between the two colons goes your FiveM ID, or nothing. The bcrypt hash comes from
`docker run --rm httpd:2.4-alpine htpasswd -nbBC 10 "" 'your-password'`, without the leading colon.

## Security

- The server runs as user 1000 without any rights. Only the start script is root for a moment, to
  hand over the volume. The pod has no access to the Kubernetes API.
- Legacy uses the default seccomp profile. **Enhanced runs without one**, because the usual profiles
  block `io_uring` and it hangs at startup without that.
- Namespaces with the Pod Security level `baseline` accept Legacy only, `restricted` accepts neither.

## Upgrading from the first version of this repository

The old charts cannot be upgraded in place. Your volumes are kept.

1. Write down the settings from your old server files. `txAdmin.enabled`, `hostname`, `projectName`,
   `password`, and `enforceGameBuild` no longer exist. The key goes into `*.local.yaml`.
2. Remove the old servers with `make down` **before** you pull this version.
3. Follow the quick start. Use the same server names, then the old volumes are used again. Resources
   in `resources/[local]` start as before.
4. Resources that were baked into the image or loaded into `resources/[git]` are not used any more.
   Load them with `resources.git` as described above. Delete the old folder, because it contains your
   git token in plain text:

   ```bash
   kubectl -n fivem exec test-01-0 -- rm -rf "/server-data/resources/[git]"
   ```

5. PostgreSQL: remove the old objects before you install the platform. The volume with the data stays.

   ```bash
   kubectl -n fivem delete statefulset,service,secret fivem-postgres
   ```

   Then create `platform.local.yaml` with the old version and password, and run `make platform`:

   ```yaml
   postgres:
     enabled: true
     image: postgres:16-alpine
     password: the-old-password
   ```

   The `database_url` convar is gone. Use the environment variable `DATABASE_URL`.

## Problems

| Message | Solution |
| ------- | -------- |
| `ErrImageNeverPull` or `ImagePullBackOff` | The node does not have the image. See step 1. |
| `CreateContainerConfigError` | The database is not installed. Run `make platform`. |
| `No license key yet` | Set `license.key` and run `make up`. |
| `Status code 429` | Cfx.re limits how often a key is checked. Wait, txAdmin tries again by itself. |
| `This image contains GTA V ...` | The image was built for the other edition. |
| `provided port is already allocated` | Another server uses this `gamePort`. |
| Enhanced hangs right after its start | `podSecurityContext` or a policy of the cluster sets a seccomp profile. |

## License

[MIT](LICENSE). The FiveM server itself is covered by the
[Cfx.re terms](https://fivem.net/terms).
