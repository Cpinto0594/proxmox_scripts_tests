# Databasus (Postgres backups)

Scheduled backups of the Postgres databases.

| | |
|---|---|
| Compose | `dokploy/compose-files/projects/homelab/databasus/compose.yml` |
| Dokploy app | Compose · `homelab-databasus-kd3hwx` |
| Node | `docker-dev-1` |
| Image | `databasus/databasus:latest` |
| URLs | `https://databasus.homelab.capilabs.dev` (public, tunnel), `https://databasus.home.capilabs.dev` (local) |
| Host port | `9002` → `4005`, bound to `${TAILSCALE_IP}` and `${DOCKER_NODE_IP}` (`192.168.40.10`) only |
| Data | bind `/mnt/databasus-data` → `/databasus-data` |
| Limits | 1 CPU / 512 MB (backups spike CPU and RAM while compressing and encrypting) |

## Backed-up databases

- tenant-os Registrar DB and Tenants DB (see the [service catalog](README.md#tenant-os)).
- TODO: add the Infisical database ([steps](#example-infisical)).
- TODO: add the authentik database and the other Patroni app DBs.

## Add a backup user to a database

Create one read-only role, `databasus_backups`, per Postgres **server** (roles are shared by all of
its databases). Needs Postgres 14+ for `pg_read_all_data`, which covers every table, view and
sequence in every schema, including ones created later.

**1. Open `psql` as an admin role.** For a database in a container, on its Docker host:

```bash
docker exec -it <db-container> sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
```

For the Patroni cluster (roles must be created on the primary):

```bash
psql -h 192.168.40.115 -p 5432 -U <admin-role> -d <database>
```

**2. Create the role.** `\password` prompts for the password, so it stays out of the shell and
`psql` history:

```sql
CREATE ROLE databasus_backups LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE;
GRANT pg_read_all_data TO databasus_backups;
\password databasus_backups
```

Store the password in Infisical as `DATABASUS_BACKUP_PASSWORD`, in the folder of the service that
owns the database (see the [secrets inventory](infisical-secrets.md)).

**3. Optional: remove the default write privileges.** Every role can create temp tables, and on
Postgres 14 and older also tables in `public`. Run this in each database to be backed up:

```sql
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE TEMP ON DATABASE :"DBNAME" FROM PUBLIC;   -- psql fills in the connected database
```

!!! warning "This affects every role, not just the backup one"
    An app whose role isn't a superuser or the owner can lose the right to create tables or temp
    tables. Safe for Infisical, whose role is a superuser. Check the app's role first elsewhere.

**4. Test it with a full dump.** It asks for the password and should print `OK`:

```bash
docker exec -it <db-container> sh -c 'pg_dump -h <db-container> -U databasus_backups -d "$POSTGRES_DB" > /dev/null && echo OK'
```

Keep the `-h`: local connections inside the container may not check the password.

**5. Add the database in Databasus**, then run a backup and check that it succeeds. Send backups off
`docker-dev-1` (NAS or offsite): `/mnt/databasus-data` is on the same VM as the databases.

### Example: Infisical

On `docker-dev-1`, with `infisical-db` as `<db-container>`. No published port is needed, since both
containers are on `dokploy-network`.

| Databasus field | Value |
|---|---|
| Host / port | `infisical-db` / `5432` |
| Database | `infisical` |
| User | `databasus_backups` |
| Password | `infisical:/homelab/infisical/DATABASUS_BACKUP_PASSWORD` |
| Version | PostgreSQL 14 |
| SSL | off (traffic stays on the Docker network) |

A restore also needs Infisical's `ENCRYPTION_KEY`, see [Infisical](infisical.md#backups).

### The older `init-db-script.sh`

The tenant-os databases create their backup role with `init-db-script.sh`, in
`dokploy/compose-files/projects/tenantos/registrardb/` and `tenantsdb/`.
`add-databasus-user-to-db.sh` in the Databasus compose dir sets the variables for it. Prefer the
steps above for new databases, because the script:

- grants `SELECT` on tables but **not on sequences**, so `pg_dump` fails if the database has any the
  role can't read. Fix an existing role with `GRANT pg_read_all_data TO databasus_backups;`.
- grants `REPLICATION`, which `pg_dump` backups don't use.

TODO: check that the tenant-os backups succeed, and fix the two scripts.
