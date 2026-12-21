# Dozzle (`pi-1`)

A separate [Dozzle](../services/dozzle.md) for the Pi's container logs, deployed 2026-12-20. Not
connected to the Swarm Dozzle, and it uses Dozzle's own login (`users.yml`), not authentik, so it
works while the cluster is off.

| Item | Detail |
|---|---|
| Folder | `~/docker/dozzle/` (`compose.yml`, `.env`, `data/users.yml`), from `pi-1/docker/dozzle/` in the repo |
| Image | `amir20/dozzle:latest` |
| URL | `https://dozzle-pi.home.capilabs.dev` (Traefik labels, router `dozzle-pi-local`) |
| Login | `DOZZLE_AUTH_PROVIDER=simple`, user in `data/users.yml` (chmod 600); password is the owner's usual homelab admin password (not written here) |
| Actions | `DOZZLE_ENABLE_ACTIONS=false` (no start/stop from the UI) |

Change or add a user (the password is typed, not kept in shell history):

```bash
# on pi-1
cd ~/docker/dozzle
read -s -p "Dozzle password: " DOZZLE_PW; echo
docker run --rm amir20/dozzle:latest generate \
  --name "Admin" --email admin@home.capilabs.dev --password "$DOZZLE_PW" admin > data/users.yml
unset DOZZLE_PW; chmod 600 data/users.yml
docker compose restart dozzle
```
