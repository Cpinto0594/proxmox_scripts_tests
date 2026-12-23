# Infisical (secrets)

Secrets manager for the homelab. Every secret referenced in these docs as `infisical:/…` lives here.
The full list of what's stored, with paths, is the [secrets inventory](infisical-secrets.md).
Paths are `infisical:/<project>/<folder>/<KEY>` in the `prod` environment; projects `homelab`,
`tenantos` and `mine`.

| | |
|---|---|
| Compose | `dokploy/compose-files/projects/homelab/infisical/compose.yml` |
| Dokploy app | Compose · `homelab-infisical-kfplct` |
| Node | `docker-dev-1` |
| Images | `infisical/infisical:v0.135.0-postgres`, `postgres:14-alpine`, `redis:7-alpine` |
| URLs | `https://infisical.homelab.capilabs.dev` (public, tunnel), `https://infisical.home.capilabs.dev` (local) |
| Host port | `9003` → `8080` |
| Data | binds `/mnt/docker-storage/infisical/pg_data`, `/mnt/docker-storage/infisical/redis_data` |
| Config | `.env` from `.env.sample` (`ENCRYPTION_KEY`, `AUTH_SECRET`, DB and Redis credentials, `SITE_URL`) |

The Traefik labels here are the reference dual-router pattern (public `web` router + local
`websecure` router with the `cloudflare` cert resolver), see
[Dokploy / Swarm](../platforms/dokploy-swarm.md).

## CLI version

Use CLI **0.43.133** (`sudo apt-get install -y --allow-downgrades infisical=0.43.133 && sudo apt-mark hold infisical`).
Newer CLIs read secrets from `/api/v4/secrets`, which server `v0.135.0` doesn't have (404). See
[gotchas](../gotchas.md#infisical) and [Adding a secret](infisical-secrets.md#adding-a-secret).
TODO: upgrade the server image, then unpin the CLI.

TODO: `ENCRYPTION_KEY` and `AUTH_SECRET` can't be stored in Infisical itself. Record where the
offline copy is kept.

TODO: document how apps pull their secrets from Infisical (env injection vs. CLI vs. Dokploy env).

## Backups

Back up the `infisical` database with [Databasus](databasus.md#example-infisical). The secrets in the
dump are encrypted: **without `ENCRYPTION_KEY` a backup can't be decrypted**, so keep the key offline
and apart from the dumps. Restore to the same Infisical version the dump came from.

TODO: create the backup role, add the database to Databasus and test a restore.
