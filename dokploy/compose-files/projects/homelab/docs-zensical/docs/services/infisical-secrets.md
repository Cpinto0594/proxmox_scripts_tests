# Secrets inventory (Infisical)

Every credential the homelab uses, per service, with its path in [Infisical](infisical.md). Built on
2026-12-21 from the `.env.sample` files, the compose files and these docs, then loaded into
Infisical the same day.

!!! warning "No values on this page"
    This page lists **paths only**. Never paste a value here or anywhere in the repo, usernames
    included.

## How to read the tables

- **Path:** `infisical:/<project>/<folder>/<KEY>`, all in the **`prod`** environment.
    - `<project>`: the Infisical project, one per Dokploy project folder: `homelab`, `tenantos`,
      `mine`.
    - `<folder>`: one folder per service, directly under `/` (e.g. `/authentik`).
    - `<KEY>`: the env var the app reads, so `infisical run --path /<folder>` injects it as-is.
      Where there is no env var, the secret's name in `UPPER_SNAKE` (`ROOT_PASSWORD`).
    - Usernames sit next to their password as `<PREFIX>_USERNAME` (`ROOT_USERNAME` +
      `ROOT_PASSWORD`), or under the app's own env var (`PG_USER`, `POSTGRES_USER`,
      `EMAIL_USERNAME`).
- **Stored:** `✅` = the key exists in Infisical (key names checked on 2026-12-21, see
  [Check what's stored](#check-whats-stored)). `☐` = not stored yet.

Example: authentik's secret key is `infisical:/homelab/authentik/AUTHENTIK_SECRET_KEY`, which is
project `homelab`, environment `prod`, folder `/authentik`, key `AUTHENTIK_SECRET_KEY`.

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

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| Infisical encryption key | Infisical `ENCRYPTION_KEY` | — | **offline only** (Infisical can't decrypt itself without it) | offline: TODO |
| Infisical JWT signing secret | Infisical `AUTH_SECRET` | — | **offline only** | offline: TODO |
| Infisical Postgres password | Infisical's bundled Postgres 14 | — | **offline only** | offline: TODO |
| Infisical Redis password | Infisical's Redis (`--requirepass` in `compose.yml`) | — | **offline only** | offline: TODO |
| Infisical admin login | `infisical.home.capilabs.dev` | **offline only** | **offline only** + account recovery codes | offline: TODO |
| Proxmox `root@pam` | Proxmox UI/console, break-glass when authentik is down | `infisical:/homelab/proxmox/ROOT_USERNAME` | `infisical:/homelab/proxmox/ROOT_PASSWORD` + offline | ✅ |
| Proxmox `root@pam` 2FA recovery keys | Proxmox (TOTP on `root@pam`) | — | `infisical:/homelab/proxmox/ROOT_2FA_RECOVERY` + offline | ☐ |
| Owner's admin SSH private key | SSH to every node (`PasswordAuthentication no` on the Proxmox nodes) | — | offline only (TODO: decide whether to keep a copy at `infisical:/homelab/ssh/ADMIN_SSH_PRIVATE_KEY`) | ☐ |

Notes:

- `infisical/.env.sample` has no `REDIS_PASSWORD` and `REDIS_URL=redis://redis:6379` (no
  password), but `compose.yml` starts Redis with `--requirepass ${REDIS_PASSWORD}`. TODO: check the
  live Dokploy env and fix the sample.
- `root@pam` is a PAM user, so each node has its own password. One `ROOT_PASSWORD` is stored. TODO:
  confirm `pvemaster1`, `pvenode1` and `pvenode2` share it; if not, add
  `ROOT_PASSWORD_PVEMASTER1`, `ROOT_PASSWORD_PVENODE1`, `ROOT_PASSWORD_PVENODE2`.

## 2. Proxmox, VMs and Kubernetes

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| Terraform API token `terraform@pve!provider` | Terragrunt (`root.hcl`, env `PROXMOX_VE_API_TOKEN`), see `docs/terraform-user-setup.md` | — (in the token) | `infisical:/homelab/proxmox/PROXMOX_VE_API_TOKEN` | ☐ |
| Proxmox cert issuer token | TODO: document what it's for (ACME DNS token for the nodes' certificates?) | — | `infisical:/homelab/proxmox/PROXMOX_VE_CERT_ISSUER_TOKEN` | ✅ |
| Proxmox OIDC client | Proxmox OpenID Connect realm ← authentik app, see [authentik](authentik.md#proxmox-ve-login-openid-connect-realm) | `infisical:/homelab/proxmox/OIDC_CLIENT_ID` | `infisical:/homelab/proxmox/OIDC_CLIENT_SECRET` | ✅ |
| OS login (sudo) on `docker-dev-1` | Swarm manager VM | `infisical:/homelab/vms/DOCKER_DEV_1_USERNAME` | `infisical:/homelab/vms/DOCKER_DEV_1_PASSWORD` | ✅ |
| OS login (sudo) on `docker-worker-1` | Swarm worker VM | `infisical:/homelab/vms/DOCKER_WORKER_1_USERNAME` | `infisical:/homelab/vms/DOCKER_WORKER_1_PASSWORD` | ✅ |
| OS login (sudo) on `pg1` | Patroni VM | `infisical:/homelab/vms/PG1_USERNAME` | `infisical:/homelab/vms/PG1_PASSWORD` | ✅ |
| OS login (sudo) on `pg2` | Patroni VM | `infisical:/homelab/vms/PG2_USERNAME` | `infisical:/homelab/vms/PG2_PASSWORD` | ✅ |
| OS login (sudo) on `pg3` | Patroni VM | `infisical:/homelab/vms/PG3_USERNAME` | `infisical:/homelab/vms/PG3_PASSWORD` | ✅ |
| Kubernetes admin kubeconfig | `kubectl` (`/etc/kubernetes/admin.conf`, API `192.168.30.10:6443`) | — | `infisical:/homelab/kubernetes/ADMIN_KUBECONFIG` | ✅ |
| Headlamp login token | Headlamp (MetalLB IP) | — | `infisical:/homelab/kubernetes/HEADLAMP_TOKEN` | ✅ |

TODO: confirm how Headlamp logs in (service-account token vs. OIDC).

## 3. PostgreSQL HA (Patroni)

See the [Patroni guide](patroni-cluster-guide.md). The credentials must be identical on all three
nodes and only apply at first bootstrap.

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| Superuser | `/etc/patroni/config.yml` (`superuser`), admin `psql` on the VIP | `infisical:/homelab/patroni/DBADMIN_USERNAME` | `infisical:/homelab/patroni/DBADMIN_PASSWORD` | ✅ |
| Replication user | `/etc/patroni/config.yml` (`replication`) | `infisical:/homelab/patroni/REPL_USERNAME` | `infisical:/homelab/patroni/REPL_PASSWORD` | ✅ |
| Databasus backup role on the cluster | Databasus backups of the app DBs (planned, see [Databasus](databasus.md)) | `infisical:/homelab/patroni/DATABASUS_BACKUP_USERNAME` | `infisical:/homelab/patroni/DATABASUS_BACKUP_PASSWORD` | ✅ |

App roles on the cluster (`authentik`, …) are listed under their app below.

## 4. Network gear

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| MikroTik CRS310 admin | `192.168.1.2`, see [MikroTik](../network/mikrotik.md) | `infisical:/homelab/network/MIKROTIK_ADMIN_USERNAME` | `infisical:/homelab/network/MIKROTIK_ADMIN_PASSWORD` | ✅ |
| MikroTik binary backup encryption | `/system backup save password=…` (if used) | — | `infisical:/homelab/network/MIKROTIK_BACKUP_PASSWORD` | ☐ |
| SODOLA switch admin | `192.168.1.3` | `infisical:/homelab/network/SODOLA_ADMIN_USERNAME` | `infisical:/homelab/network/SODOLA_ADMIN_PASSWORD` | ✅ |
| Comet X KVM admin | `kvm.home.capilabs.dev` (`192.168.1.79`) | `infisical:/homelab/network/KVM_ADMIN_USERNAME` | `infisical:/homelab/network/KVM_ADMIN_PASSWORD` | ✅ |

## 5. NAS (UGREEN DXP2800)

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| UGOS admin account | NAS web UI | `infisical:/homelab/nas/ADMIN_USERNAME` | `infisical:/homelab/nas/ADMIN_PASSWORD` | ✅ |
| `wol_user` | SSH + `sudo` on the NAS (it's in UGOS's `admin` group), see [NAS](../platforms/nas.md) | `infisical:/homelab/nas/WOL_USER_USERNAME` | `infisical:/homelab/nas/WOL_USER_PASSWORD` | ✅ |

## 6. Raspberry Pi (`pi-1`)

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| OS login (sudo) | `pi-1` OS | `infisical:/homelab/pi-1/CARLOSP_USERNAME` | `infisical:/homelab/pi-1/CARLOSP_PASSWORD` | ✅ |
| Cloudflare DNS API token (Pi's Traefik) | `~/docker/traefik/.env` (`CF_DNS_API_TOKEN`), `cloudflare` certresolver, see [Traefik](../pi-1/traefik.md) | — | `infisical:/homelab/traefik-pi/CF_DNS_API_TOKEN` | ✅ |
| Technitium admin | Technitium cluster console (Primary on `pi-1`, also LXC 108 / 101); env `DNS_ADMIN_PASSWORD` / `ADMIN_PASSWORD` | `infisical:/homelab/technitium/ADMIN_USERNAME` | `infisical:/homelab/technitium/ADMIN_PASSWORD` | ✅ |
| Technitium API token | Backup / update API calls (`TOKEN`), see [Technitium](technitium-dns-lxc.md); [Backrest](../pi-1/backrest.md) `.env` (`TECHNITIUM_TOKEN`) | — | `infisical:/homelab/technitium/TOKEN` | ☐ |
| Technitium LXC `root` | LXC 108, LXC 101 (OS shell), env `ROOT_PASSWORD` | `infisical:/homelab/technitium/ROOT_USERNAME` | `infisical:/homelab/technitium/ROOT_PASSWORD` | ✅ |
| keepalived VRRP password (max 8 chars) | DNS VIP on all three DNS nodes (`VRRP_PASS`), see [DNS VIP](technitium-dns-ha.md) | — | `infisical:/homelab/technitium/VRRP_PASS` | ☐ |
| Dockge admin | `dockge.home.capilabs.dev` | `infisical:/homelab/dockge-pi/ADMIN_USERNAME` | `infisical:/homelab/dockge-pi/ADMIN_PASSWORD` | ✅ |
| Beszel (pi-1) admin | `beszel-pi.home.capilabs.dev` | `infisical:/homelab/beszel-pi/ADMIN_USERNAME` | `infisical:/homelab/beszel-pi/ADMIN_PASSWORD` | ✅ |
| Beszel (pi-1) agent token | `~/docker/beszel/.env` (`TOKEN`) | — | `infisical:/homelab/beszel-pi/PI_AGENT_TOKEN` | ✅ |
| Dozzle (pi-1) admin | `~/docker/dozzle/data/users.yml` | `infisical:/homelab/dozzle-pi/ADMIN_USERNAME` | `infisical:/homelab/dozzle-pi/ADMIN_PASSWORD` | ✅ |
| UpSnap admin | `upsnap.home.capilabs.dev` | `infisical:/homelab/upsnap/ADMIN_USERNAME` | `infisical:/homelab/upsnap/ADMIN_PASSWORD` | ✅ |
| Backrest admin | `backrest.home.capilabs.dev` | `infisical:/homelab/backrest/ADMIN_USERNAME` | `infisical:/homelab/backrest/ADMIN_PASSWORD` | ☐ |
| Backrest microSD repository | [Backrest](../pi-1/backrest.md) repo `sdcard` | — | `infisical:/homelab/backrest/SDCARD_REPO_PASSWORD` + offline | ☐ |
| Backrest NAS repository | [Backrest](../pi-1/backrest.md) repo `nas` | — | `infisical:/homelab/backrest/NAS_REPO_PASSWORD` + offline | ☐ |
| Backrest Slack webhook | Failure alerts on both repos | — | `infisical:/homelab/backrest/SLACK_WEBHOOK_URL` | ☐ |

If the LXCs got different root passwords, store one per container (`ROOT_PASSWORD_108`,
`ROOT_PASSWORD_101`). The Beszel agent `KEY` is the hub's **public** key, not a secret.

## 7. Dokploy / Swarm platform

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| Dokploy admin | Dokploy UI (`docker-dev-1:3000`) | `infisical:/homelab/dokploy/ADMIN_USERNAME` | `infisical:/homelab/dokploy/ADMIN_PASSWORD` | ✅ |
| Dokploy Postgres | Docker secret `dokploy_postgres_password` (made by `dokploy/install.sh`) | `infisical:/homelab/dokploy/POSTGRES_USER` | `infisical:/homelab/dokploy/POSTGRES_PASSWORD` | ✅ |
| Cloudflare DNS API token (Dokploy Traefik) | `dokploy-traefik`, `cloudflare` certresolver (TODO: confirm the env var is `CF_DNS_API_TOKEN`) | — | `infisical:/homelab/traefik-dokploy/CF_DNS_API_TOKEN` | ✅ |
| Cloudflare Tunnel token | [cloudflared](cloudflared.md) (`CLOUDFLARE_TUNNEL_TOKEN`) | — | `infisical:/homelab/cloudflared/CLOUDFLARE_TUNNEL_TOKEN` | ✅ |

TODO: confirm whether `docker-dev-1` and `pi-1` share one Cloudflare DNS token. Separate tokens are
better: revoking one doesn't break the other host's certificates.

## 8. Homelab apps

### authentik

| Credential | Username path | Secret path | Stored |
|---|---|---|---|
| Secret key (never change after first start) | — | `infisical:/homelab/authentik/AUTHENTIK_SECRET_KEY` | ✅ |
| DB role on the Patroni VIP | `infisical:/homelab/authentik/PG_USER` | `infisical:/homelab/authentik/PG_PASS` | ✅ |
| `akadmin` / bootstrap login | `infisical:/homelab/authentik/AUTHENTIK_BOOTSTRAP_USERNAME` | `infisical:/homelab/authentik/AUTHENTIK_BOOTSTRAP_PASSWORD` | ✅ |
| SMTP (Gmail app password) | `infisical:/homelab/authentik/EMAIL_USERNAME` | `infisical:/homelab/authentik/EMAIL_PASSWORD` | ✅ |

There is also an older folder `/Authentic` holding a second `AUTHENTIK_SECRET_KEY`. `/authentik` is
the one to use. TODO: check the two values match, then delete `/Authentic`.

### Beszel (Swarm)

| Credential | Username path | Secret path | Stored |
|---|---|---|---|
| OIDC client (from authentik), set in the hub UI | `infisical:/homelab/beszel/OIDC_CLIENT_ID` | `infisical:/homelab/beszel/OIDC_CLIENT_SECRET` | ✅ |
| PocketBase superuser (`/_/`, break-glass) | `infisical:/homelab/beszel/SUPERUSER_USERNAME` | `infisical:/homelab/beszel/SUPERUSER_PASSWORD` | ✅ |
| Agent token, `beszel-agent` (`docker-worker-1`), env `TOKEN` | — | `infisical:/homelab/beszel/AGENT_TOKEN_WORKER_1` | ✅ |
| Agent token, `beszel-agent-dev1` (`docker-dev-1`), env `TOKEN` | — | `infisical:/homelab/beszel/AGENT_TOKEN_DEV_1` | ✅ |
| Agent `KEY` (public key, not a secret) | — | `infisical:/homelab/beszel/AGENT_PUBLIC_KEY_WORKER_1`, `infisical:/homelab/beszel/AGENT_PUBLIC_KEY_DEV_1` | ✅ |

### Forgejo

| Credential | Username path | Secret path | Stored |
|---|---|---|---|
| Postgres | `infisical:/homelab/forgejo/POSTGRES_USER` | `infisical:/homelab/forgejo/POSTGRES_PASSWORD` | ✅ |
| Redis (no user) | — | `infisical:/homelab/forgejo/REDIS_PASSWORD` | ✅ |
| Admin | `infisical:/homelab/forgejo/ADMIN_USERNAME` | `infisical:/homelab/forgejo/ADMIN_PASSWORD` | ✅ |
| OIDC client (authentik auth source, set in Forgejo's admin UI) | `infisical:/homelab/forgejo/OIDC_CLIENT_ID` | `infisical:/homelab/forgejo/OIDC_CLIENT_SECRET` | ✅ |
| Runner registration token (one-time `--token`, optional) | — | `infisical:/homelab/forgejo/RUNNER_REGISTRATION_TOKEN` | ☐ |
| SMTP (mailer off today) | `infisical:/homelab/forgejo/SMTP_USER` | `infisical:/homelab/forgejo/SMTP_PASSWORD` | ☐ |

### Other homelab apps

| App | Credential | Username path | Secret path | Stored |
|---|---|---|---|---|
| [Portainer](portainer.md) | Admin (root on `docker-dev-1` via `docker.sock`) | `infisical:/homelab/portainer/ADMIN_USERNAME` | `infisical:/homelab/portainer/ADMIN_PASSWORD` | ✅ |
| [Databasus](databasus.md) | Admin | `infisical:/homelab/databasus/ADMIN_USERNAME` | `infisical:/homelab/databasus/ADMIN_PASSWORD` | ✅ |
| [Databasus](databasus.md) | Backup encryption key / storage credentials | — | `infisical:/homelab/databasus/<KEY>` (TODO: check what Databasus is configured with) | ☐ |
| [Infisical](infisical.md) | Databasus backup role on Infisical's Postgres | — (`databasus_backups`) | `infisical:/homelab/infisical/DATABASUS_BACKUP_PASSWORD` | ☐ |
| [Termix](termix.md) | Admin (gives SSH to the servers) | `infisical:/homelab/termix/ADMIN_USERNAME` | `infisical:/homelab/termix/ADMIN_PASSWORD` | ✅ |
| [Termix](termix.md) | SSH keys/passwords saved in Termix's hosts | `infisical:/homelab/termix/<HOST>_SSH_USERNAME` | `infisical:/homelab/termix/<HOST>_SSH_KEY` (TODO: list them) | ☐ |

### Apps with no secrets

- [Dozzle](dozzle.md) (Swarm): authentik forward auth. It had a password while it used
  `users.yml`; that was never moved to Infisical and goes away with the leftover files.
- [Docs site](docs-site.md), Excalidraw: no login.
- Mailpit (tenant-os): `MP_SMTP_AUTH_ACCEPT_ANY=1`, no UI login. TODO: decide whether the UI needs
  auth (it's on a public hostname).

## 9. tenant-os (project `tenantos`)

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| Registrar DB admin | `tenantos/registrardb` (port 54321) | `infisical:/tenantos/registrar-db/POSTGRES_USER` | `infisical:/tenantos/registrar-db/POSTGRES_PASSWORD` | ✅ |
| Registrar DB backup role | `tenantos/registrardb`, Databasus | `infisical:/tenantos/registrar-db/DATABASUS_BACKUP_USERNAME` | `infisical:/tenantos/registrar-db/DATABASUS_BACKUP_PASSWORD` | ✅ |
| Tenants DB admin | `tenantos/tenantsdb` (port 54322) | `infisical:/tenantos/tenants-db/POSTGRES_USER` | `infisical:/tenantos/tenants-db/POSTGRES_PASSWORD` | ✅ |
| Tenants DB backup role | `tenantos/tenantsdb`, Databasus | `infisical:/tenantos/tenants-db/DATABASUS_BACKUP_USERNAME` | `infisical:/tenantos/tenants-db/DATABASUS_BACKUP_PASSWORD` | ✅ |

The project also holds the tenant-os apps' own config, which was there before this inventory:

| Folder | Keys |
|---|---|
| `infisical:/tenantos/backend/` | `TENANT_OS_DATABASE_URL`, `TENANT_OS_PRISMA_DATABASE_URL`, `TENANT_OS_REDIS_URL`, `TENANT_OS_JWT_ACCESS_SECRET`, `TENANT_OS_JWT_REFRESH_SECRET` |
| `infisical:/tenantos/registrar/` | `ADMIN_API_TOKEN`, `DB_URL`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, `FORGEJO_DISPATCH_TOKEN`, `INFISICAL_CLIENT_ID`, `INFISICAL_CLIENT_SECRET`, `INFISICAL_PROJECT_ID`, `TENANTS_AUTH_JWT_SECRET`, `TENANT_DB_ADMIN_URL`, `TENANT_DB_ADMIN_USER`, `TENANT_DB_ADMIN_PASSWORD`, `TENANT_DB_HOST`, `TENANT_DEPLOY_BACKEND_IMAGE`, `TENANT_DEPLOY_REDIS_URL`, `TENANT_DEPLOY_UI_IMAGE` |
| `infisical:/tenantos/carlos-1/` | empty. TODO: a per-tenant folder made by the registrar? |

TODO: the tenant-os Redis (`tenantos-tenants-redis-db`) has no compose file in the repo. Check
whether it has a password.

## 10. Pterodactyl (project `mine`)

Stored ahead of the deployment.

| Credential | Used in | Username path | Secret path | Stored |
|---|---|---|---|---|
| MariaDB user | Panel (`DB_USERNAME` / `DB_PASSWORD`) | `infisical:/mine/pterodactyl/DB_USERNAME` | `infisical:/mine/pterodactyl/DB_PASSWORD` | ✅ |
| MariaDB root | Panel (`DB_ROOT_PASSWORD`) | — (`root`) | `infisical:/mine/pterodactyl/DB_ROOT_PASSWORD` | ✅ |
| SMTP (Gmail app password) | Panel (`MAIL_USERNAME` / `MAIL_PASSWORD`) | `infisical:/mine/pterodactyl/MAIL_USERNAME` | `infisical:/mine/pterodactyl/MAIL_PASSWORD` | ✅ |
| Cloudflare DNS token | Wings, certbot `cloudflare.ini` (`dns_cloudflare_api_token`) | — | `infisical:/mine/pterodactyl/WINGS_CF_DNS_API_TOKEN` | ✅ |

## 11. Planned or not deployed yet

Store these when the app goes live.

| App | Credential | Username path | Secret path |
|---|---|---|---|
| Immich (TODO: deployed? not in the [catalog](README.md)) | Postgres (password A-Za-z0-9 only) | `infisical:/homelab/immich/DB_USERNAME` | `infisical:/homelab/immich/DB_PASSWORD` |
| Uptime Kuma (`pi-1`, deferred) | Admin | `infisical:/homelab/uptime-kuma/ADMIN_USERNAME` | `infisical:/homelab/uptime-kuma/ADMIN_PASSWORD` |
| Uptime Kuma (`pi-1`, deferred) | Slack webhook URL | — | `infisical:/homelab/uptime-kuma/SLACK_WEBHOOK` |
| NUT (`pi-1`, planned) | `upsmon` user | `infisical:/homelab/nut/UPSMON_USERNAME` | `infisical:/homelab/nut/UPSMON_PASSWORD` |

## 12. External accounts

Logins to services outside the homelab that the homelab depends on. Turn on 2FA and store the
recovery codes.

| Account | Why it matters | Username path | Secret path | Stored |
|---|---|---|---|---|
| Cloudflare | DNS for `capilabs.dev`, the tunnel, API tokens | `infisical:/homelab/accounts/CLOUDFLARE_USERNAME` ✅ | `infisical:/homelab/accounts/CLOUDFLARE_RECOVERY_CODES` | ☐ codes |
| Domain registrar for `capilabs.dev` (TODO: which one) | The domain itself | `infisical:/homelab/accounts/REGISTRAR_USERNAME` | `infisical:/homelab/accounts/REGISTRAR_RECOVERY_CODES` | ☐ |
| Tailscale | Remote access, split DNS, subnet routes | `infisical:/homelab/accounts/TAILSCALE_USERNAME` ✅ | `infisical:/homelab/accounts/TAILSCALE_RECOVERY_CODES` | ☐ codes |
| Tailscale auth key (only when adding a node) | `tailscale up --auth-key` | — | `infisical:/homelab/accounts/TAILSCALE_AUTH_KEY` | ☐ |
| Raspberry Pi ID | Raspberry Pi Connect on `pi-1` | `infisical:/homelab/accounts/RASPBERRY_PI_ID_USERNAME` | `infisical:/homelab/accounts/RASPBERRY_PI_ID_PASSWORD` | ✅ |
| Gmail app passwords | SMTP for authentik and Pterodactyl | under each app's folder (above) | under each app's folder (above) | ✅ |

## Other keys in Infisical

Found on 2026-12-21, not part of the inventory above:

- `infisical:/homelab/HOMELAB_IDENTITY_SECRET` (root of the project). TODO: document what it is
  (a machine identity's client secret?) and give it a folder.
- An empty `/FOLDERNAME` folder in `homelab`, `tenantos` and `mine`, most likely left by a copied
  example command. TODO: delete it.
- `infisical:/homelab/Authentic/`: see [authentik](#authentik).

## Deliberately not in Infisical (yet)

- **UpSnap SSH key** (`~/docker/upsnap/ssh/id_ed25519` on `pi-1`): only on the Pi by design; to
  replace it, make a new one and swap the `authorized_keys` lines. TODO from
  [UpSnap](upsnap.md#shutdown): decide whether to keep a copy.
- **Infisical's own keys:** offline only, see [section 1](#1-bootstrap-secrets-infisical-offline-copy).

## Shared passwords to split

The SODOLA switch, Dockge, Beszel (pi-1) and Dozzle (pi-1) all use "the owner's usual homelab
admin password". Each has its own path anyway; plan to give each a different password: one leak
then exposes one service, and rotating one doesn't mean finding all the others.

## Adding a secret

With the [Infisical CLI](https://infisical.com/docs/cli/overview), against the self-hosted
instance.

!!! warning "Pin the CLI to 0.43.133"
    The server runs `infisical/infisical:v0.135.0-postgres`. CLI **0.43.134 and newer** read secrets
    from `/api/v4/secrets`, which this server doesn't have: `secrets set` / `get` / `export` then
    fail with `unable to retrieve secrets [err=CallGetRawSecretsV3 Unsuccessful response` and
    `404 Route GET:/api/v4/secrets ... not found`. Folder commands still work, which hides the
    cause. 0.43.133 and older don't see a login made by a newer CLI, so log in again after the
    downgrade. Unpin once the server is upgraded. See [gotchas](../gotchas.md#infisical).

```bash
# once per machine
sudo apt-get install -y --allow-downgrades infisical=0.43.133
sudo apt-mark hold infisical
infisical login --domain https://infisical.home.capilabs.dev/api

# project IDs: Infisical UI -> project -> Project Settings -> Project ID
PROJECT_ID=<homelab-project-id>

# create the folder for a service (once; says "created" even if it exists)
infisical secrets folders create --name authentik --path / --env prod --projectId "$PROJECT_ID"

# store a secret without it landing in shell history
read -rsp 'Value: ' VAL; echo
infisical secrets set "AUTHENTIK_SECRET_KEY=$VAL" --env prod --path /authentik --projectId "$PROJECT_ID" >/dev/null
unset VAL

# a file as the value (kubeconfig, SSH key). TODO: confirm the @file syntax works in 0.43.133
infisical secrets set "ADMIN_KUBECONFIG=@$HOME/.kube/config" --env prod --path /kubernetes --projectId "$PROJECT_ID" >/dev/null
```

`secrets set` prints the stored values in a table, hence the `>/dev/null`.

Generate new values the same way the service pages do:

```bash
openssl rand -hex 32                     # DB passwords (A-Za-z0-9, safe for Immich)
openssl rand -base64 60 | tr -d '\n'     # long secret keys (authentik)
```

After storing a secret, add or tick its row here.

## Check what's stored

Lists the key names in every folder of a project, without printing any value (needs `jq`):

```bash
PROJECT_ID=<homelab-project-id>
for f in "" $(infisical secrets folders get --env prod --path / --projectId "$PROJECT_ID" \
    | awk -F'│' 'NR>3 && NF>2 {gsub(/ /,"",$2); if($2!="") print $2}'); do
  echo "/$f: $(infisical export --format=json --env prod --path "/$f" --projectId "$PROJECT_ID" \
    | jq -r '.[].key' | sort | tr '\n' ' ')"
done
```
