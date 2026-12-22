# Beszel (`pi-1`)

A separate [Beszel](../services/beszel.md) hub and agent for the Pi, deployed 2026-12-20. It's
independent of the Swarm Beszel (`beszel.home.capilabs.dev`): its own hub, data, users and alerts,
so the Pi's dashboard and alerts keep working while the cluster is off. Login is Beszel's own,
not authentik (authentik runs on the cluster).

| Item | Detail |
|---|---|
| Folder | `~/docker/beszel/` (`compose.yml`, `.env`, `hub_data/`, `agent_data/`, `socket/`), from `pi-1/docker/beszel/` in the repo |
| Version | `henrygd/beszel:0.19.0`, `henrygd/beszel-agent:0.19.0-alpine` (same version as the Swarm Beszel; keep hub and agent equal). The agent uses the `-alpine` variant because only it includes `smartctl` for S.M.A.R.T. |
| URL | `https://beszel-pi.home.capilabs.dev` (Traefik labels, router `beszel-pi-local`) |
| Fallback | `ssh -L 8091:127.0.0.1:8091 carlosp@192.168.10.2`, then `http://localhost:8091` |
| Hub ↔ agent | System `pi-1`, host `/beszel_socket/beszel.sock` (unix socket in `./socket`); the agent also connects to the hub on `127.0.0.1:8091`. Nothing listens on the LAN (`192.168.10.2:8090` is UpSnap) |
| Agent | host network (real NIC stats), `docker.sock` read-only for per-container stats |
| Disks | root (NVMe) and `sdcard` (`/mnt/sdcard/.beszel` → `/extra-filesystems/sdcard`) |
| Login | Beszel's own admin user; password is the owner's usual homelab admin password (not written here) |
| Secrets | Agent `KEY`/`TOKEN` in `~/docker/beszel/.env` (chmod 600) on the Pi, token in `infisical:/homelab/beszel-pi/PI_AGENT_TOKEN`; admin login in `infisical:/homelab/beszel-pi/ADMIN_USERNAME` / `ADMIN_PASSWORD` |
| Alerts | Hub → Settings → Notifications |

```mermaid
flowchart LR
    user[Browser<br/>LAN / Tailscale] -->|beszel-pi.home.capilabs.dev| traefik[Traefik<br/>pi-1]
    traefik -->|proxy network :8090| hub[beszel-hub]
    hub -->|unix socket ./socket| agent[beszel-agent<br/>host network]
    agent -.->|WebSocket 127.0.0.1:8091| hub
    agent -->|docker.sock ro| docker[Docker Engine]
```

**NVMe health (S.M.A.R.T.)** shows in the hub since 2026-12-20. It needs three things on the agent
(see [Beszel: S.M.A.R.T. data](https://beszel.dev/guide/smart-data)):

- the `-alpine` image: the default `henrygd/beszel-agent` image has no `smartctl`, and the list
  stays empty with no error in the log;
- the controller device `/dev/nvme0` (not a partition). Some drives only answer on the namespace:
  map `/dev/nvme0n1:/dev/nvme0` then;
- `cap_add: SYS_RAWIO, SYS_ADMIN`.

```bash
# on pi-1: check from inside the agent
docker exec beszel-agent smartctl --version | head -1   # 7.0 or newer
docker exec beszel-agent smartctl --scan
docker exec beszel-agent smartctl -H /dev/nvme0         # PASSED
```

Update hub and agent together (change both tags in `pi-1/docker/beszel/compose.yml`, commit, then):

```bash
# on pi-1: same tags as in the repo
cd ~/docker/beszel
sed -i 's|:0.19.0|:<new>|g' compose.yml
docker compose pull && docker compose up -d
```
