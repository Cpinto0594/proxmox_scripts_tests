# Backrest (`pi-1`)

[Backrest](https://github.com/garethgeorge/backrest) is a web UI for `restic`: scheduled, encrypted
backups with history. On the Pi it backs up the Technitium DNS config every day, to the microSD and to
the NAS. The Secondaries aren't a backup: a zone deleted by mistake is deleted on them too.

!!! note "Status (2026-12-23)"
    Running on `pi-1`. Confirmed by the owner: both plans run, a failed backup alerts Slack, and a
    [restore](#restore) from the NAS works.

| Item | Detail |
|---|---|
| Folder | `~/docker/backrest/` (`compose.yml`, `.env`, `scripts/`, `config/`, `data/`, `cache/`), from `pi-1/docker/backrest/` in the repo |
| Image | `ghcr.io/garethgeorge/backrest:v1.15.1` (includes `restic` and `curl`), runs as root |
| URL | `https://backrest.home.capilabs.dev` (Traefik labels); fallback `ssh -L 9898:127.0.0.1:9898 carlosp@192.168.10.2` |
| Login | Backrest's own, not authentik, so it works while the cluster is off |
| Instance ID | `pi-1`. Don't change it: Backrest uses it to recognise its own snapshots |

Whoever can log in can run commands in the container, so it's local only (no Cloudflare Tunnel route).

## How it works

```mermaid
flowchart LR
    dns[Technitium API<br/>192.168.10.2:5380] -->|export hook,<br/>before each backup| zip[technitium.zip<br/>microSD, not encrypted]
    zip -->|03:00 · technitium-sd| sd[repo sdcard<br/>microSD]
    zip -->|03:30 · technitium-nas| nas[repo nas<br/>DXP2800 over NFS]
```

| Copy | Protects against |
|---|---|
| microSD | Bad edits, or Proxmox and the NAS being off |
| NAS | The Pi or its microSD dying |

## Folders

Backrest only knows the paths **inside the container**:

| In Backrest | On the Pi | What it holds |
|---|---|---|
| `/sdcard/technitium` | `/mnt/sdcard/backrest/technitium` | The latest export, one plain `technitium.zip`. This is what gets backed up |
| `/sdcard/repo` | `/mnt/sdcard/backrest/repo` | restic repository: the encrypted backup history on the microSD |
| `/repos/nas/restic-backups` | `/mnt/nas/restic-backups` | restic repository: the encrypted backup history on the NAS |

Never edit, rename or delete files inside a repository. Use the snapshots in the UI.

## Repositories

| Field | microSD | NAS |
|---|---|---|
| Repo name | `sdcard` | `nas` |
| Repository URI | `/sdcard/repo` | `/repos/nas/restic-backups` |
| Password | `infisical:/homelab/backrest/SDCARD_REPO_PASSWORD` + offline | `infisical:/homelab/backrest/NAS_REPO_PASSWORD` + offline |
| Env vars / flags | empty | empty |
| Auto unlock | off | off |
| Prune schedule | `0 5 1 * *` (monthly) | `30 5 1 * *` (monthly) |
| Prune max unused | 10% | 10% |
| Check schedule | `0 4 * * 0` (Sundays) | `30 4 * * 0` (Sundays) |
| Check read data | 100% | 100% |
| Slack hook | `CONDITION_ANY_ERROR`, template `{{ .Summary }}` | same |

!!! warning "Without the repository password the backups can't be opened"
    It's a password made up for the repository (`openssl rand -base64 32`), not one for the card or
    the NAS. Backrest's own copy is on the Pi (`config/config.json`) and Infisical runs on the cluster,
    so keep an **offline** copy of both.

## Plans

| Field | microSD plan | NAS plan |
|---|---|---|
| Plan name | `technitium-sd` | `technitium-nas` |
| Repository | `sdcard` | `nas` |
| Paths | `/sdcard/technitium` | `/sdcard/technitium` |
| Schedule (local time) | `0 3 * * *` (daily, 03:00) | `30 3 * * *` (daily, 03:30) |
| Retention, by time period | 14 daily | 14 daily, 8 weekly, 6 monthly |

Both plans need this **Command** hook. Without it, the same old zip is backed up every day:

| Field | Value |
|---|---|
| Condition | `CONDITION_SNAPSHOT_START` |
| Command | `/scripts/technitium-export.sh` |
| Error behavior | `ON_ERROR_FATAL` (a failed export stops the backup and triggers the Slack alert) |

If the NAS is off at 03:30, that night's NAS backup fails. It's normally on then (confirmed 2026-12-23).

### Retention

| Rule | Keeps | Goes back about |
|---|---|---|
| 14 daily | The newest snapshot of each day | 2 weeks |
| 8 weekly | The newest snapshot of each week | 2 months |
| 6 monthly | The newest snapshot of each month | 6 months |

- A snapshot stays if **any** rule wants it, and one can count for several rules: about 24 on the NAS,
  not 28.
- The rules count days that **have** a backup, so old snapshots don't expire while backups are stopped.
- Of several backups on one day, only the newest is kept, including manual ones.
- Removed snapshots free their space at the next **prune**.

## Install

**1. NAS:** shared folder for the backups, exported over NFS to `192.168.10.2` **only**, read/write,
with root left as root (`no_root_squash` / "no mapping"). The IP restriction is what protects the
share, so don't open it to a subnet, and keep it separate from `proxmox_backups`.

**2. Mount it on the Pi**, on demand, so the Pi boots and Backrest starts while the NAS is off:

```bash
sudo apt install -y nfs-common acl
showmount -e 192.168.20.2          # should list /volume1/restic_backups
sudo mkdir -p /mnt/nas/restic-backups
echo '192.168.20.2:/volume1/restic_backups  /mnt/nas/restic-backups  nfs  noauto,x-systemd.automount,x-systemd.idle-timeout=600,x-systemd.mount-timeout=30,soft,timeo=150,retrans=3,_netdev  0  0' | sudo tee -a /etc/fstab
sudo systemctl daemon-reload
sudo systemctl start 'mnt-nas-restic\x2dbackups.automount'   # keep the quotes
sudo touch /mnt/nas/restic-backups/test && findmnt -t nfs,nfs4 && sudo rm /mnt/nas/restic-backups/test
```

The NAS folder has an **underscore** (`restic_backups`), the mount point on the Pi a **hyphen**
(`restic-backups`).

**3. Technitium:** API token (Administration → Sessions → Create Token), stored at
`infisical:/homelab/technitium/TOKEN`, and an A record `backrest.home.capilabs.dev` → `192.168.10.2`.

**4. Deploy:**

```bash
# on the workstation, from the repo root
scp -r pi-1/docker/backrest carlosp@192.168.10.2:~/docker/
```

```bash
# on pi-1
cd ~/docker/backrest
findmnt /mnt/sdcard                # must show the card
sudo mkdir -p /mnt/sdcard/backrest && sudo chmod 700 /mnt/sdcard/backrest
mkdir -p data config cache && chmod 700 config
cp .env.sample .env && chmod 600 .env
nano .env                          # set TECHNITIUM_TOKEN
docker compose up -d
```

Open the URL at once: the first visitor creates the login. Set the instance ID to `pi-1` in
**Settings**.

**5. Check the export and the NAS from inside the container** before creating the repositories. If the
share isn't mounted, the NAS repository could end up on the Pi's own disk:

```bash
docker exec backrest /scripts/technitium-export.sh
docker exec backrest sh -c 'touch /repos/nas/restic-backups/test && rm /repos/nas/restic-backups/test && echo NAS OK'
findmnt -t nfs,nfs4                # the share must be listed
```

**6.** Create the [repositories](#repositories) and [plans](#plans), then click **Backup Now** on each
plan.

## Read-only access to the export

`/mnt/sdcard/backrest` is root-only, because the zip holds Technitium's users and auth config. To let
`carlosp` read the export without `sudo` (tested in a container on 2026-12-23):

```bash
sudo setfacl -m u:carlosp:x /mnt/sdcard/backrest
sudo setfacl -m u:carlosp:rx,d:u:carlosp:r /mnt/sdcard/backrest/technitium
sudo setfacl -m u:carlosp:r /mnt/sdcard/backrest/technitium/technitium.zip
ls -l /mnt/sdcard/backrest/technitium
```

The second line's `d:` entry passes the access on to each new export. It needs the `chmod 640` in
`technitium-export.sh`. `ls /mnt/sdcard/backrest` still says `Permission denied`: open the
`technitium` folder directly. Undo it with:

```bash
sudo setfacl -Rb /mnt/sdcard/backrest/technitium && sudo setfacl -b /mnt/sdcard/backrest
sudo chmod 600 /mnt/sdcard/backrest/technitium/technitium.zip
```

## Restore

- **Latest export:** `/mnt/sdcard/backrest/technitium/technitium.zip`.
- **An older one:** in the UI, open the plan, pick a snapshot, browse to `technitium.zip` and restore
  or download it.
- **The Pi is dead:** on any machine with `restic` that can reach the NAS repository:

    ```bash
    restic -r <path-to-repository> snapshots          # asks for the repository password
    restic -r <path-to-repository> restore latest --target ./restored
    ```

Load the zip into Technitium as described in
[Migrating / rebuilding a server](../services/technitium-dns-lxc.md#migrating-rebuilding-a-server).
Test restores in an isolated LXC: it must not join the cluster or use a live DNS IP.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `instance is a required field in the backrest config` | Set the instance ID in **Settings**, reload, then add the repository again |
| `Unit mnt-nas-restic.automount not found` | The unit is named after the mount path, and a real hyphen becomes `\x2d`: `'mnt-nas-restic\x2dbackups.automount'`, in single quotes |
| `Permission denied` when writing to the NAS | The export squashes root. Set it to `no_root_squash` / "no mapping" |
| `Technitium did not return a zip` | Wrong token, or its user lacks the permission to back up settings |
| The container doesn't start, bind source path missing | The microSD isn't mounted (`findmnt /mnt/sdcard`). On purpose, so backups don't fill the NVMe |
