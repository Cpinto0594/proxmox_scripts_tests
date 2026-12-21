# Dockge (pi-1 stacks UI)

Web UI for the Docker Compose stacks on [`pi-1`](../platforms/pi-1.md). It manages the folders
already in `~/docker/` (Traefik, UpSnap, Beszel, Dozzle, Uptime Kuma) in place. Nothing is moved or
converted, so `docker compose` from the shell keeps working on the same files.

| | |
|---|---|
| Compose | `pi-1/docker/dockge/compose.yml` (+ `.env.sample`) → `~/docker/dockge/` on `pi-1` |
| Deploy | Plain Docker Compose on [`pi-1`](../platforms/pi-1.md) (not Dokploy), `docker compose up -d` |
| Node | `pi-1` (Raspberry Pi 5, `192.168.10.2`, VLAN 10) |
| Image | `louislam/dockge:1.5.0` (pinned 2026-12-20, multi-arch, arm64 on the Pi) |
| Stacks dir | `/home/carlosp/docker` (`STACKS_DIR` in `.env`), mounted at the same path inside the container |
| URL | `https://dockge.home.capilabs.dev` (local only, LAN / Tailscale) |
| Traefik | `pi-1`'s Traefik, Docker labels, router `dockge-pi-local`, middleware `secure-headers@file` |
| Host ports | `127.0.0.1:5001` only (SSH-tunnel fallback) |
| Data | `~/docker/dockge/data` (users, settings) |
| Login | Dockge's own admin user: username `cpinto0594@gmail.com`, password is the owner's usual homelab admin password (not written here). TODO: store it in `infisical:/homelab/dockge-pi/admin-password` |

!!! note "Status (2026-12-20)"
    Deployed 2026-12-20, version `1.5.0`, admin user created. TODO: confirm the Technitium record
    `dockge.home.capilabs.dev`, the [Check](#check) results and that the existing stacks show as
    running.

## Why Dockge, not Dokploy

`pi-1` is the node that must keep working when the Proxmox cluster is off (DNS Primary, UpSnap,
monitoring). Dokploy was considered and ruled out on 2026-12-20:

- It brings Postgres, Redis and Docker Swarm (`docker swarm init`) onto the DNS server.
- It installs its own Traefik on 80/443, which the Pi's [Traefik](../platforms/pi-1.md#traefik) already uses.
- Adding the Pi as a remote server of the Dokploy on `docker-dev-1` puts the control plane on the
  cluster, so the Pi can't be managed while the cluster is down.

Dockge is one container with no database. It only runs `docker compose` against the files in
`~/docker/`.

```mermaid
flowchart LR
    user[Browser<br/>LAN / Tailscale] -->|dockge.home.capilabs.dev| traefik[Traefik<br/>pi-1]
    traefik -->|proxy network :5001| dockge[Dockge<br/>pi-1]
    ssh[SSH tunnel] -.->|127.0.0.1:5001| dockge
    dockge -->|docker.sock| docker[Docker Engine<br/>pi-1]
    dockge -->|reads / writes| stacks[(~/docker/*<br/>traefik · upsnap · beszel<br/>dozzle · uptime-kuma · dockge)]
    docker -->|docker compose| stacks
```

## Deploy

```bash
# on pi-1
mkdir -p ~/docker/dockge/data
# copy compose.yml and .env.sample from pi-1/docker/dockge/ in the repo into ~/docker/dockge/
cd ~/docker/dockge
cp .env.sample .env
ss -ltnp | grep 5001                 # must print nothing
docker network ls | grep proxy       # the Pi's Traefik network must exist
docker compose up -d
docker compose logs -f dockge
```

1. Technitium A record `dockge.home.capilabs.dev` → `192.168.10.2` (`pi-1`'s Traefik).
2. Open `https://dockge.home.capilabs.dev` **right away** and create the admin user: the first
   visitor gets it. Username `cpinto0594@gmail.com`, the usual homelab admin password (see the
   Login row above).
3. The existing stacks appear in the left list. A stack started earlier with `docker compose up -d`
   from its folder shows as running, because the compose project name is the folder name in both
   cases.

## Check

```bash
# on pi-1
docker ps --filter name=dockge
docker inspect dockge --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'
#   /home/carlosp/docker -> /home/carlosp/docker   (same path on both sides)
curl -s http://192.168.10.2:8080/api/http/routers/dockge-pi-local@docker | head -c 300; echo
curl -sI --resolve dockge.home.capilabs.dev:443:192.168.10.2 https://dockge.home.capilabs.dev | head -1
```

## Rules for using it

- **Same path inside and out.** `STACKS_DIR` must be an absolute path mounted at the same path in
  the container. Dockge runs `docker compose` in there, and the Docker daemon resolves relative bind
  mounts (`./data`, `./config`) against that path on the host. With a different path, every
  relative mount points at a wrong, empty folder.
- **No `~` or `$HOME` in `STACKS_DIR`.** Compose doesn't expand `~`, and `$HOME` is `/root` when
  Dockge redeploys its own stack from inside the container.
- **Don't stop `dockge` or `traefik` from Dockge.** Both show up as stacks. Stopping `traefik` cuts
  off the UI (use the SSH tunnel below); stopping `dockge` stops the UI itself. Restart them from
  the shell instead.
- **New stacks created in the UI are owned by root.** Dockge runs as root, so its folders and files
  in `~/docker/` are `root:root`. Fix with `sudo chown -R carlosp:carlosp ~/docker/<stack>`, and
  copy new stacks back into `pi-1/docker/<stack>/` in the repo.
- **The repo stays the source of truth.** An edit made in the UI only changes the file on the Pi.
  Copy it back to `pi-1/docker/<stack>/` and commit, or it's lost on the next copy from the repo.
- **docker.sock = root.** Anyone who can log in is root on `pi-1`. Keep it local only (no tunnel
  route), and keep `DOCKGE_ENABLE_CONSOLE=false` (it adds a shell to the UI).
- **No memory limit yet.** The 512 MB limit is ignored until `cgroup_enable=memory` is set, see
  [pi-1 → Docker](../platforms/pi-1.md#docker).

## Access when Traefik is down

```bash
# from the workstation
ssh -L 5001:127.0.0.1:5001 carlosp@192.168.10.2
# then open http://localhost:5001
```

## Update

The image tag is pinned, so `docker compose pull` alone never changes the version. Change the tag
in `pi-1/docker/dockge/compose.yml` in the repo (releases:
[github.com/louislam/dockge/releases](https://github.com/louislam/dockge/releases)), commit, then
on the Pi:

```bash
# on pi-1: set the same tag as in the repo, e.g. 1.5.0 -> <new>
cd ~/docker/dockge
sed -i 's|louislam/dockge:1.5.0|louislam/dockge:<new>|' compose.yml
docker compose pull && docker compose up -d
docker exec dockge sh -c 'grep "\"version\"" /app/package.json'   # check the running version
```

## Remove

```bash
# on pi-1: removes only Dockge, the other stacks keep running
cd ~/docker/dockge
docker compose down
rm -rf ~/docker/dockge
```

Then delete the Technitium record `dockge.home.capilabs.dev`.
