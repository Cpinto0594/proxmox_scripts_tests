# Secrets inventory (Infisical)

Every credential the homelab uses, per service, with the Infisical path it should live at. Built on
2026-12-21 from the `.env.sample` files, the compose files and these docs. Use it as the checklist
for filling [Infisical](infisical.md).

!!! warning "No values on this page"
    This page lists **names and paths only**. Never paste a value here or anywhere in the repo.

## How to read the tables

- **Path:** `infisical:/<project>/<service>/<secret>`. `<project>` is the Dokploy project folder
  (`homelab`, `tenantos`, `mine`), `<service>` the app, `<secret>` kebab-case. This is the scheme
  the docs already use (e.g. `infisical:/homelab/authentik/secret-key`).
- **Status:**
    - **in docs**: the path already appears on another page. Keep it as is.
    - **new**: proposed here. Fix it on the service's own page too once stored.
- **Stored:** `☐` = not confirmed in Infisical. Change it to `✅` once the secret is in Infisical.
  Nothing on this page was checked against the live Infisical (TODO: tick what's already there).
- **Env var:** what the app reads, so the secret can be injected as-is.

TODO: confirm how `infisical:/homelab/authentik/secret-key` maps onto Infisical's own model
(project `homelab`? environment `prod`? folder `/authentik`? key `secret-key` or the env var name
`AUTHENTIK_SECRET_KEY`?). Using the env var name as the key makes injection simpler (see
[Adding a secret](#adding-a-secret)).

```mermaid
flowchart LR
    offline[Offline copy<br/>password manager / paper] --> inf[Infisical<br/>docker-dev-1]
    offline --> pve[Proxmox root@pam<br/>break-glass]
    inf --> apps[Every other secret<br/>on this page]
    pve --> inf
```

Infisical runs on `docker-dev-1`, a VM on the cluster. Whatever is needed to bring the cluster and
Infisical back can't be **only** in Infisical, so the first section also needs an offline copy.

## 1. Bootstrap secrets (Infisical + offline copy)

These are needed to start Infisical or to reach the cluster when Infisical is down. Keep a copy
outside the homelab (TODO: record where the offline copy is kept, see [Infisical](infisical.md)).

| Secret | Used in | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|---|
| Infisical encryption key | Infisical | `ENCRYPTION_KEY` | **offline only** (Infisical can't decrypt itself without it) | new | ☐ |
| Infisical JWT signing secret | Infisical | `AUTH_SECRET` | **offline only** | new | ☐ |
| Infisical Postgres password | Infisical's bundled Postgres 14 | `POSTGRES_PASSWORD` | **offline only** | new | ☐ |
| Infisical Redis password | Infisical's Redis (`--requirepass` in `compose.yml`) | `REDIS_PASSWORD` | **offline only** | new | ☐ |
| Infisical admin login | `infisical.home.capilabs.dev` | — | **offline only** + account recovery codes | new | ☐ |
| Proxmox `root@pam` password | Proxmox UI/console, break-glass when authentik is down | — | `infisical:/homelab/proxmox/root-password` + offline | new | ☐ |
| Proxmox `root@pam` 2FA recovery keys | Proxmox (TOTP on `root@pam`) | — | `infisical:/homelab/proxmox/root-2fa-recovery` + offline | new | ☐ |
| Owner's admin SSH private key | SSH to every node (`PasswordAuthentication no` on the Proxmox nodes) | — | offline only (TODO: decide whether to keep a copy in Infisical) | new | ☐ |

Notes:

- `infisical/.env.sample` has no `REDIS_PASSWORD` and `REDIS_URL=redis://redis:6379` (no
  password), but `compose.yml` starts Redis with `--requirepass ${REDIS_PASSWORD}`. TODO: check the
  live Dokploy env and fix the sample.
- `root@pam` is a PAM user, so each node has its own password. TODO: confirm whether `pvemaster1`,
  `pvenode1` and `pvenode2` share one; if not, store `root-password-<node>` for each.

## 2. Proxmox, VMs and Kubernetes

| Secret | Used in | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|---|
| Terraform API token `terraform@pve!provider` | Terragrunt (`root.hcl`), see `docs/terraform-user-setup.md` | `PROXMOX_VE_API_TOKEN` | `infisical:/homelab/proxmox/terraform-api-token` | new | ☐ |
| Proxmox OIDC client secret | Proxmox OpenID Connect realm ← authentik app, see [authentik](authentik.md#proxmox-ve-login-openid-connect-realm) | — | `infisical:/homelab/proxmox/oidc-client-secret` | new | ☐ |
| OS login (sudo) on `docker-dev-1`, `docker-worker-1` | Swarm VMs | — | `infisical:/homelab/vms/<vm>-<user>-password` | new | ☐ |
| OS login (sudo) on `pg1`–`pg3` | Patroni VMs | — | `infisical:/homelab/vms/<vm>-<user>-password` | new | ☐ |
| Kubernetes admin kubeconfig | `kubectl` (`/etc/kubernetes/admin.conf`, API `192.168.30.10:6443`) | — | `infisical:/homelab/kubernetes/admin-kubeconfig` | new | ☐ |
| Headlamp login token | Headlamp (MetalLB IP) | — | `infisical:/homelab/kubernetes/headlamp-token` | new | ☐ |

TODO: the VM user names (and whether they have a sudo password at all) aren't documented. Fill in
`<vm>-<user>` or drop the row. TODO: confirm how Headlamp logs in (service-account token vs. OIDC).

## 3. PostgreSQL HA (Patroni)

See the [Patroni guide](patroni-cluster-guide.md). The credentials must be identical on all three
nodes and only apply at first bootstrap.

| Secret | Used in | Env var / field | Infisical path | Status | Stored |
|---|---|---|---|---|---|
| `dbadmin` superuser password | `/etc/patroni/config.yml` (`superuser`), admin `psql` on the VIP | `password` | `infisical:/homelab/patroni/dbadmin-password` | new | ☐ |
| `repl_user` replication password | `/etc/patroni/config.yml` (`replication`) | `password` | `infisical:/homelab/patroni/repl-password` | new | ☐ |
| `databasus_backups` password on the cluster | Databasus backups of the app DBs (planned, see [Databasus](databasus.md)) | `DATABASUS_BACKUP_PASSWORD` | `infisical:/homelab/patroni/databasus-backup-password` | new | ☐ |

App roles on the cluster (`authentik`, …) are listed under their app below.

## 4. Network gear

| Secret | Used in | Infisical path | Status | Stored |
|---|---|---|---|---|
| MikroTik CRS310 `admin` password | `192.168.1.2`, see [MikroTik](../network/mikrotik.md) | `infisical:/homelab/network/mikrotik-admin-password` | in docs | ☐ |
| MikroTik binary backup encryption password | `/system backup save password=…` (if used) | `infisical:/homelab/network/mikrotik-backup-password` | new | ☐ |
| SODOLA switch `carlosp` password | `192.168.1.3` | `infisical:/homelab/network/sodola-admin-password` | in docs | ☐ |
| Comet X KVM admin password | `kvm.home.capilabs.dev` (`192.168.1.79`) | `infisical:/homelab/network/kvm-admin-password` | in docs | ☐ |

## 5. NAS (UGREEN DXP2800)

| Secret | Used in | Infisical path | Status | Stored |
|---|---|---|---|---|
| UGOS admin account password | NAS web UI | `infisical:/homelab/nas/admin-password` | new | ☐ |
| `wol_user` password | SSH + `sudo` on the NAS (it's in UGOS's `admin` group), see [NAS](../platforms/nas.md) | `infisical:/homelab/nas/wol-user-password` | new | ☐ |

TODO: confirm whether the UGOS admin account and `wol_user` are the same account.

## 6. Raspberry Pi (`pi-1`)

| Secret | Used in | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|---|
| `carlosp` sudo password | `pi-1` OS | — | `infisical:/homelab/pi-1/carlosp-password` | new | ☐ |
| Cloudflare DNS API token (Pi's Traefik) | `~/docker/traefik/.env`, `cloudflare` certresolver | `CF_DNS_API_TOKEN` | `infisical:/homelab/traefik-pi/cf-dns-api-token` | new (TODO on [pi-1](../platforms/pi-1.md#traefik)) | ☐ |
| Technitium `admin` password | Technitium cluster console (Primary on `pi-1`, also LXC 108 / 101) | `DNS_ADMIN_PASSWORD` / `ADMIN_PASSWORD` | `infisical:/homelab/technitium/admin-password` | in docs | ☐ |
| Technitium API token | Backup / update API calls, see [Technitium](technitium-dns-lxc.md) | `TOKEN` | `infisical:/homelab/technitium/api-token` | new | ☐ |
| Technitium LXC `root` password | LXC 108, LXC 101 (OS shell) | `ROOT_PASSWORD` | `infisical:/homelab/technitium/lxc-root-password` | in docs | ☐ |
| keepalived VRRP password (max 8 chars) | DNS VIP on all three DNS nodes, see [DNS VIP](technitium-dns-ha.md) | `VRRP_PASS` | `infisical:/homelab/technitium/keepalived-auth-pass` | in docs (TODO: confirm) | ☐ |
| Dockge admin password | `dockge.home.capilabs.dev` | — | `infisical:/homelab/dockge-pi/admin-password` | in docs | ☐ |
| Beszel (pi-1) admin password | `beszel-pi.home.capilabs.dev` | — | `infisical:/homelab/beszel-pi/admin-password` | new | ☐ |
| Beszel (pi-1) agent token | `~/docker/beszel/.env` | `TOKEN` | `infisical:/homelab/beszel-pi/agent-token` | in docs | ☐ |
| Dozzle (pi-1) admin password | `~/docker/dozzle/data/users.yml` | — | `infisical:/homelab/dozzle-pi/admin-password` | new | ☐ |
| UpSnap admin password | `upsnap.home.capilabs.dev` | — | `infisical:/homelab/upsnap/admin-password` | new | ☐ |

If the LXCs got different root passwords, store one per container
(`lxc-root-password-108`, `lxc-root-password-101`). The Beszel agent `KEY` is the hub's **public**
key, not a secret.

## 7. Dokploy / Swarm platform

| Secret | Used in | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|---|
| Dokploy admin login | Dokploy UI (`docker-dev-1:3000`) | — | `infisical:/homelab/dokploy/admin-password` | new | ☐ |
| Dokploy Postgres password | Docker secret `dokploy_postgres_password` (made by `dokploy/install.sh`) | `POSTGRES_PASSWORD_FILE` | `infisical:/homelab/dokploy/postgres-password` | new | ☐ |
| Cloudflare DNS API token (Dokploy Traefik) | `dokploy-traefik`, `cloudflare` certresolver | TODO: confirm (`CF_DNS_API_TOKEN`?) | `infisical:/homelab/traefik-dokploy/cf-dns-api-token` | new | ☐ |
| Cloudflare Tunnel token | [cloudflared](cloudflared.md) | `CLOUDFLARE_TUNNEL_TOKEN` | `infisical:/homelab/cloudflared/tunnel-token` | new (TODO on the page) | ☐ |

TODO: confirm whether `docker-dev-1` and `pi-1` share one Cloudflare DNS token. Separate tokens are
better: revoking one doesn't break the other host's certificates.

## 8. Homelab apps

### authentik

| Secret | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|
| Secret key (never change after first start) | `AUTHENTIK_SECRET_KEY` | `infisical:/homelab/authentik/secret-key` | in docs | ☐ |
| DB role `authentik` password (Patroni VIP) | `PG_PASS` | `infisical:/homelab/authentik/db-password` | in docs | ☐ |
| `akadmin` / bootstrap password | `AUTHENTIK_BOOTSTRAP_PASSWORD` | `infisical:/homelab/authentik/bootstrap-password` | in docs | ☐ |
| SMTP password (Gmail app password) | `EMAIL_PASSWORD` | `infisical:/homelab/authentik/smtp-password` | in docs | ☐ |

### Beszel (Swarm)

| Secret | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|
| OIDC client secret (from authentik) | set in the hub UI | `infisical:/homelab/beszel/oidc-client-secret` | in docs (TODO: confirm) | ☐ |
| PocketBase superuser (`/_/`, break-glass) | — | `infisical:/homelab/beszel/superuser-password` | new | ☐ |
| Agent token, `beszel-agent` (`docker-worker-1`) | `TOKEN` | `infisical:/homelab/beszel/agent-token-worker-1` | new | ☐ |
| Agent token, `beszel-agent-dev1` (`docker-dev-1`) | `TOKEN` | `infisical:/homelab/beszel/agent-token-dev-1` | new | ☐ |

### Forgejo

| Secret | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|
| Postgres password | `POSTGRES_PASSWORD` | `infisical:/homelab/forgejo/db-password` | in docs (example) | ☐ |
| Redis password | `REDIS_PASSWORD` | `infisical:/homelab/forgejo/redis-password` | new | ☐ |
| Admin `configmin` password | — | `infisical:/homelab/forgejo/admin-password` | new | ☐ |
| OIDC client secret (authentik auth source) | set in Forgejo's admin UI | `infisical:/homelab/forgejo/oidc-client-secret` | new | ☐ |
| Runner registration token | `--token` when registering a runner (one-time) | `infisical:/homelab/forgejo/runner-registration-token` | new (optional) | ☐ |
| SMTP password (mailer off today) | `SMTP_PASSWORD` | `infisical:/homelab/forgejo/smtp-password` | new (when enabled) | ☐ |

### Other homelab apps

| App | Secret | Infisical path | Status | Stored |
|---|---|---|---|---|
| [Portainer](portainer.md) | Admin password (root on `docker-dev-1` via `docker.sock`) | `infisical:/homelab/portainer/admin-password` | new | ☐ |
| [Databasus](databasus.md) | Admin login | `infisical:/homelab/databasus/admin-password` | new | ☐ |
| [Databasus](databasus.md) | Backup encryption key / storage credentials | `infisical:/homelab/databasus/<name>` | new (TODO: check what Databasus is configured with) | ☐ |
| [Termix](termix.md) | Admin login (gives SSH to the servers) | `infisical:/homelab/termix/admin-password` | new | ☐ |
| [Termix](termix.md) | SSH keys/passwords saved in Termix's hosts | `infisical:/homelab/termix/<host>-ssh-key` | new (TODO: list them) | ☐ |

### Apps with no secrets

- [Dozzle](dozzle.md) (Swarm): authentik forward auth. Delete the old
  `infisical:/homelab/dozzle/admin-password` once the leftover `users.yml` files are gone.
- [Docs site](docs-site.md), Excalidraw: no login.
- Mailpit (tenant-os): `MP_SMTP_AUTH_ACCEPT_ANY=1`, no UI login. TODO: decide whether the UI needs
  auth (it's on a public hostname).

## 9. tenant-os

| Secret | Used in | Env var | Infisical path | Status | Stored |
|---|---|---|---|---|---|
| Registrar DB `tenantos-master` password | `tenantos/registrardb` (port 54321) | `POSTGRES_PASSWORD` | `infisical:/tenantos/registrar-db/postgres-password` | new | ☐ |
| Registrar DB `databasus_backups` password | `tenantos/registrardb` | `DATABASUS_BACKUP_PASSWORD` | `infisical:/tenantos/registrar-db/databasus-backup-password` | new | ☐ |
| Tenants DB `tenantos-tenant-admin` password | `tenantos/tenantsdb` (port 54322) | `POSTGRES_PASSWORD` | `infisical:/tenantos/tenants-db/postgres-password` | new | ☐ |
| Tenants DB `databasus_backups` password | `tenantos/tenantsdb` | `DATABASUS_BACKUP_PASSWORD` | `infisical:/tenantos/tenants-db/databasus-backup-password` | new | ☐ |

TODO: the tenant-os Redis (`tenantos-tenants-redis-db`) has no compose file in the repo. Check
whether it has a password.

## 10. Planned or not deployed yet

Store these when the app goes live.

| App | Secret | Env var | Infisical path |
|---|---|---|---|
| Immich (TODO: deployed? not in the [catalog](README.md)) | Postgres password (A-Za-z0-9 only) | `DB_PASSWORD` | `infisical:/homelab/immich/db-password` (in docs) |
| Uptime Kuma (`pi-1`, deferred) | Admin password | — | `infisical:/homelab/uptime-kuma/admin-password` |
| Uptime Kuma (`pi-1`, deferred) | Slack webhook URL | — | `infisical:/homelab/uptime-kuma/slack-webhook` (in docs) |
| Pterodactyl Panel | MariaDB user password | `DB_PASSWORD` | `infisical:/mine/pterodactyl/db-password` |
| Pterodactyl Panel | MariaDB root password | `DB_ROOT_PASSWORD` | `infisical:/mine/pterodactyl/db-root-password` |
| Pterodactyl Panel | SMTP password (Gmail app password) | `MAIL_PASSWORD` | `infisical:/mine/pterodactyl/smtp-password` |
| Pterodactyl Wings | Cloudflare DNS token (certbot, `cloudflare.ini`) | `dns_cloudflare_api_token` | `infisical:/mine/pterodactyl/wings-cf-dns-api-token` |
| NUT (`pi-1`, planned) | `upsmon` user password | — | `infisical:/homelab/nut/upsmon-password` |

## 11. External accounts

Logins to services outside the homelab that the homelab depends on. Turn on 2FA and store the
recovery codes.

| Account | Why it matters | Infisical path | Stored |
|---|---|---|---|
| Cloudflare | DNS for `capilabs.dev`, the tunnel, API tokens | `infisical:/homelab/accounts/cloudflare-recovery-codes` | ☐ |
| Domain registrar for `capilabs.dev` (TODO: which one) | The domain itself | `infisical:/homelab/accounts/registrar-recovery-codes` | ☐ |
| Tailscale | Remote access, split DNS, subnet routes | `infisical:/homelab/accounts/tailscale-recovery-codes` | ☐ |
| Tailscale auth key (only when adding a node) | `tailscale up --auth-key` | `infisical:/homelab/accounts/tailscale-auth-key` | ☐ |
| Raspberry Pi ID | Raspberry Pi Connect on `pi-1` | `infisical:/homelab/accounts/raspberry-pi-id` | ☐ |
| Gmail app passwords | SMTP for authentik (and Pterodactyl later) | one per app, under the app's folder (above) | ☐ |

## Deliberately not in Infisical (yet)

- **UpSnap SSH key** (`~/docker/upsnap/ssh/id_ed25519` on `pi-1`): only on the Pi by design; to
  replace it, make a new one and swap the `authorized_keys` lines. TODO from
  [UpSnap](upsnap.md#shutdown): decide whether to keep a copy.
- **Infisical's own keys:** offline only, see [section 1](#1-bootstrap-secrets-infisical-offline-copy).

## Shared passwords to split

The SODOLA switch, Dockge, Beszel (pi-1) and Dozzle (pi-1) all use "the owner's usual homelab
admin password". Store it under each service's own path anyway, and plan to give each a different
password: one leak then exposes one service, and rotating one doesn't mean finding all the others.

## Adding a secret

With the [Infisical CLI](https://infisical.com/docs/cli/overview), against the self-hosted
instance. TODO: confirm the environment slug (`prod`) and that each `<service>` folder exists.

```bash
# once per machine
infisical login --domain https://infisical.home.capilabs.dev/api

# create the folder for a service (once)
infisical secrets folders create --name authentik --path / --env prod --projectId <homelab-project-id>

# store a secret without it landing in shell history
read -rsp 'Value: ' VAL; echo
infisical secrets set "AUTHENTIK_SECRET_KEY=$VAL" --env prod --path /authentik --projectId <homelab-project-id>
unset VAL

# check (prints the value: mind who's looking)
infisical secrets get AUTHENTIK_SECRET_KEY --env prod --path /authentik --projectId <homelab-project-id>
```

Generate new values the same way the service pages do:

```bash
openssl rand -hex 32                     # DB passwords (A-Za-z0-9, safe for Immich)
openssl rand -base64 60 | tr -d '\n'     # long secret keys (authentik)
```

After storing a secret, tick it here and replace any `TODO: confirm the Infisical path` on the
service's own page with the path from this table.
