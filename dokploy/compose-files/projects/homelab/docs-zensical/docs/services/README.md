# Service catalog

Everything running on the Docker nodes, from `docker ps`, `docker inspect` and `docker service ls` (captured 2026-10-06). Add a dedicated page (`services/<name>.md`) when a service needs one.

**Reachability:** *Domains* go through Traefik — `*.homelab.capilabs.dev` via Cloudflare Tunnel (internet), `*.home.capilabs.dev` via Technitium (LAN + Tailscale). *Host ports* are published on all of the node's interfaces: reachable from the LAN and over Tailscale, **not** from the internet (nothing is port-forwarded on the router). Swarm ingress ports (`*:port`) answer on every Swarm node.

## Platform

| Service | Node | Deploy | Version | Domains | Host ports | Data |
|---|---|---|---|---|---|---|
| Dokploy | `docker-dev-1` | Swarm service (Dokploy-managed) | v0.30.7 | — | 3000 | `/etc/dokploy`, volume `dokploy` |
| Dokploy Postgres | `docker-dev-1` | Swarm service (Dokploy-managed) | Postgres 16 | — | — | volume `dokploy-postgres` |
| Traefik (`dokploy-traefik`) | `docker-dev-1` | Container (Dokploy-managed) | v3.6.25 | — | 80, 443 (tcp+udp) | `/etc/dokploy/traefik/` (`traefik.yml`, `dynamic/`: `technitium.yml` (standby copy of `pi-1`'s), `authentik-fw.yml`) |
| [Traefik (`traefik`)](../pi-1/traefik.md) | `pi-1` | Compose (plain Docker) | v3.6.25 | `traefik-pi.home…` | 80, 443 (tcp+udp), 8080 | `~/docker/traefik/` (`config/traefik.yml`, `config/dynamic/` incl. `upsnap.yml`, `certs/acme.json`), log `logs/traefik.log` |
| [cloudflared](cloudflared.md) | `docker-dev-1` | Compose · `local-infra-cloudflare-tunnel-e0cbqi` | `latest` | — | — | — |

## Homelab apps

| Service | Node | Deploy · stack | Version | Domains | Host ports | Data (volumes) | Notes |
|---|---|---|---|---|---|---|---|
| [Forgejo](forgejo.md) | `docker-worker-1` | Swarm · `homelab-forgejo-rgu8rl` | 10 | `forgejo.homelab…`, `forgejo.home…` | — | `forgejo-data`, `forgejo-db-data` (Postgres 16), `forgejo-redis-data` (Redis 7) | Admin user `configmin` |
| [Forgejo runner](forgejo.md#runners) | `docker-worker-1` | Swarm · `homelab-forgejo-runner1-a28nkd` | 12.9.0 | — | — | `forgejo-runner1` | Mounts `docker.sock` |
| [Infisical](infisical.md) | `docker-dev-1` | Compose · `homelab-infisical-kfplct` | v0.135.0 | `infisical.homelab…`, `infisical.home…` | 9003 | `infisical-pg-data` (Postgres 14), `infisical-redis-data` (Redis 7) | Reference dual-router label pattern |
| [Portainer](portainer.md) | `docker-dev-1` | Compose · `homelab-portainer-ydf7mb` | `latest` | `portainer.homelab…`, `portainer.home…` | 8000, 9001 | `portainer_data` | Mounts `docker.sock` |
| [Databasus](databasus.md) | `docker-dev-1` | Compose · `homelab-databasus-kd3hwx` | `latest` | `databasus.homelab…`, `databasus.home…` | 9002 | `databasus_data` | Backs up the tenant-os Postgres DBs |
| [Beszel](beszel.md) hub | `docker-worker-1` | Swarm · `homelab-beszel-eynrop` | 0.19.0 | `beszel.homelab…`, `beszel.home…` | — | `beszel_hub_data` | Monitoring dashboard. Login via authentik OIDC |
| Beszel agents | both nodes | Swarm · `homelab-beszel-eynrop` | 0.19.0 | — | — | `beszel_agent_data`, `…_dev1` | One service per node (`beszel-agent`, `beszel-agent-dev1`) |
| [authentik](authentik.md) | `docker-worker-1` | Swarm · `homelab-authentik-nwlvpq` | 2026.8.5 | `authentik.homelab…`, `authentik.home…` | — | `/mnt/docker-storage/authentik/*`, DB on the Patroni VIP | SSO / IdP. [Forward auth](authentik-forward-auth.md) for apps without SSO |
| [Dozzle](dozzle.md) | both nodes (global, 2/2) | Swarm · `homelab-dozzle-8apzz5` | `latest` | `dozzle.homelab…`, `dozzle.home…` | — | `dozzle-data` | Log viewer, swarm mode. Login via authentik forward auth |
| [Docs site](docs-site.md) | `docker-dev-1` | Compose · `homelab-zensical-l9cgdm` | built from repo | `docs.home.capilabs.dev` | — | — | This site. Local only |
| [Termix](termix.md) | `docker-worker-1` | Swarm · TODO: stack name | `latest` | `ssh.home…` | — | `/mnt/docker-storage/termix` | Web SSH. TODO: confirm deployed (added after this snapshot) |
| [Dockge](dockge.md) | `pi-1` | Compose (plain Docker) · `~/docker/dockge` | 1.5.0 | `dockge.home…` | `127.0.0.1:5001` (SSH-tunnel fallback) | `~/docker/dockge/data`; manages `~/docker/*` | Web UI for the Pi's compose stacks. Mounts `docker.sock`. Own login. Local only. Deployed 2026-12-20, `1.5.0` |
| [Beszel (pi-1)](../pi-1/beszel.md) hub + agent | `pi-1` | Compose (plain Docker) · `~/docker/beszel` | 0.19.0 (agent `-alpine`) | `beszel-pi.home…` | `127.0.0.1:8091` (agent → hub) | `~/docker/beszel/{hub_data,agent_data,socket}` | Separate from the Swarm Beszel, works while the cluster is off. Own login. Agent on host network, `docker.sock` ro. Local only. Deployed 2026-12-20 |
| [Dozzle (pi-1)](../pi-1/dozzle.md) | `pi-1` | Compose (plain Docker) · `~/docker/dozzle` | `latest` | `dozzle-pi.home…` | — | `~/docker/dozzle/data` (`users.yml`) | Log viewer for the Pi's containers. Own login (`simple`). Mounts `docker.sock` ro. Local only. Deployed 2026-12-20 |
| [UpSnap](upsnap.md) | `pi-1` | Compose (plain Docker, host network) · `~/docker/upsnap` | 5 | `upsnap.home…` | `192.168.10.2:8090` (host network) | `~/docker/upsnap/data`, `~/docker/upsnap/ssh` | Wake-on-LAN and SSH shutdown for the Proxmox nodes. Routed by `pi-1`'s Traefik file provider. Local only. Added 2026-11-27, shutdown 2026-12-02, moved from `docker-dev-1` (Dokploy) 2026-12-19 |
| [Backrest](../pi-1/backrest.md) | `pi-1` | Compose (plain Docker) · `~/docker/backrest` | 1.15.1 | `backrest.home…` | `127.0.0.1:9898` (SSH-tunnel fallback) | `~/docker/backrest/{config,data,cache}`, `/mnt/sdcard/backrest`, `/mnt/nas/restic-backups` | Daily encrypted backups of the Technitium config |

## tenant-os

| Service | Node | Deploy · stack | Version | Domains | Host ports | Data |
|---|---|---|---|---|---|---|
| Registrar DB | `docker-dev-1` | Compose · `tenantos-tenantos-registrar-db-server-22ikq3` | Postgres 17.11 | — | 54321 | `tenant-os-db-server` + custom `postgresql.conf`, Databasus backup user |
| Tenants DB | `docker-dev-1` | Compose · `tenantos-tenantos-tenants-serverdb-yhuk6y` | Postgres 17.11 | — | 54322 | `tenant-os-tenants-db-server` + custom `postgresql.conf`, Databasus backup user |
| Redis | `docker-worker-1` | Swarm · `tenantos-tenants-redis-db-d82cuj` | Redis 7 | — | — | `redis-data` |
| Mailpit | `docker-worker-1` | Swarm · `tenantos-mailpit-z13wcp` | `latest` | `mailpit.homelab…`, `mailpit.home…` | `*:1025` (SMTP), `*:9005` (UI) — ingress | `mailpit-data` |

`…homelab…` = `.homelab.capilabs.dev` (public), `…home…` = `.home.capilabs.dev` (local). Volume names are prefixed with the stack name on disk under `/var/lib/docker/volumes/`.

## Outside Docker

| Service | Where | Address | Notes |
|---|---|---|---|
| Technitium DNS | Primary on [`pi-1`](../pi-1/README.md) (native); Secondaries LXC 108 on `pvemaster1` and LXC 101 (TODO: node) | `192.168.10.2` (Primary), `.3`, `.4` | Native install — [how to build one](technitium-dns-lxc.md) |
| PostgreSQL HA (Patroni + etcd + HAProxy + keepalived) | 3 VMs `pg1`–`pg3` on VLAN 40 (TODO: VM IDs / Proxmox hosts) | VIP `192.168.40.120:54321` (primary) | **Main Postgres cluster** — [build guide](patroni-cluster-guide.md). Used by authentik |
| Headlamp | Kubernetes | MetalLB IP in `192.168.30.210–250` | Remote access via Tailscale (VLAN 30 route) |

## Planned

| Service | Where | Notes |
|---|---|---|
| Pterodactyl Panel | `docker-worker-1`, Dokploy | MariaDB + Redis, `pterodactyl.homelab.capilabs.dev` |
| Pterodactyl Wings | VM 110 `wings-gameserver-01` on `pvenode1` (created, stopped), plain Compose | Needs host net, privileged, docker.sock |
| MariaDB Galera + MaxScale | 3 VMs | Learning lab, latest stable MariaDB |

## Retired

| Service | Replaced by / reason |
|---|---|
| GitLab CE + registry | Forgejo |
| `prod-postgres`, `prod-postgres-lite` | Removed from `docker-dev-1` |
