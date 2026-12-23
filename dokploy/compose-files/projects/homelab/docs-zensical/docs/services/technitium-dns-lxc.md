# Technitium DNS in an LXC

How to create a Technitium DNS Server in its own Proxmox LXC, using the
script in this repo: `scripts/proxmox/create-technitium-lxc.sh`.

The cluster Secondaries (LXC 108 on `pvemaster1`, `192.168.10.3`, and LXC 101, `192.168.10.4`) run the
same way: native install in an LXC, not Docker, so DNS doesn't depend on the
Swarm stack. See [network → DNS](../network/README.md#dns).

!!! note "Status"
    The script was checked with `bash -n`, `shellcheck`, and a dry run using
    stand-ins for the Proxmox commands (2026-11-08). TODO: first real run on a
    Proxmox node. Update this note with the date and node once it has run.

## What the script does

```mermaid
flowchart TD
    A[Pre-flight checks<br/>root, pct, jq on the node - installed if missing,<br/>IP/GW given,<br/>CTID free in cluster, IP not answering ping] --> B[Ask for hostname, domain,<br/>admin + root passwords,<br/>container image (Debian/Ubuntu list)<br/>download image if missing]
    B --> C[pct create<br/>unprivileged, nesting=1, onboot, startup order=1<br/>vmbr1 + VLAN tag]
    C --> D[Wait for network]
    D --> R[Set root password<br/>chpasswd over stdin]
    R --> E[apt upgrade + curl, jq, dnsutils]
    E --> F[Official installer<br/>download.technitium.com/dns/install.sh]
    F --> G[API: login admin/admin<br/>change admin password]
    G --> H[API: settings/set<br/>domain, forwarders, recursion, blocking]
    H --> I{RESTORE_BACKUP set?}
    I -- yes --> J[API: settings/restore]
    I -- no --> K
    J --> K[Smoke test: dig example.com @127.0.0.1]
```

- Technitium installs to `/opt/technitium/dns`, config is in `/etc/dns`, the
  systemd unit is `dns.service`.
- The container is **unprivileged** with `nesting=1` (needed by systemd in
  Debian 12 containers). It has `onboot=1` and `startup order=1`, so DNS
  starts before the other guests on that node.
- The admin and root passwords go to the container over stdin (the root one
  through `chpasswd`, not `pct create --password`), so they never show up in a
  process list or in shell history (as long as you let the script prompt for
  them).

## Prerequisites

- Root shell on the Proxmox node that should host the container.
- `jq` on the node (the script reads the Technitium API replies with it). Proxmox
  doesn't ship it, so the script runs `apt-get install jq` if it's missing.
- A **free IP** for the container, and the VLAN gateway. All Proxmox nodes have
  `vmbr1` VLAN-aware and trunking VLANs 10/20/30/40
  ([proxmox.md](../platforms/proxmox.md#networking)), so `VLAN=10` works on any node.
- Outbound internet from that VLAN (Debian mirrors, `download.technitium.com`).
- TODO: confirm the VLAN 10 gateway. It is still `TODO` in the
  [IP plan](../inventory/ip-plan.md#vlans). The examples below assume `192.168.10.1`.

## Run it

Copy the script to the node (or clone this repo there):

```bash
scp scripts/proxmox/create-technitium-lxc.sh root@192.168.1.90:/root/
```

```bash
chmod +x /root/create-technitium-lxc.sh
```

On the node, create a test/secondary server on a free VLAN 10 address
(it asks for the hostname, the Technitium domain, the admin password, the
container root password and the container image):

```bash
IP=192.168.10.8/24 GATEWAY=192.168.10.1 ./create-technitium-lxc.sh
```

With your SSH key, a fixed ID, and the backup from the current server restored:

```bash
CTID=109 IP=192.168.10.8/24 GATEWAY=192.168.10.1 \
SSH_KEY_FILE=/root/.ssh/authorized_keys \
RESTORE_BACKUP=/root/technitium-backup.zip \
./create-technitium-lxc.sh
```

`./create-technitium-lxc.sh --help` lists every option.

### Prompts

Anything you don't pass as a variable is asked for. Press **Enter** to take the
default in brackets:

```text
Container hostname [technitium-dns-2]:
Technitium DNS server domain [dns2.home.capilabs.dev]:
New Technitium admin password:
Repeat password:
New container root password:
Repeat password:
Available container images:
   1) debian-12-standard_12.2-1_amd64.tar.zst
   2) debian-12-standard_12.7-1_amd64.tar.zst  (default)
   3) debian-13-standard_13.1-1_amd64.tar.zst
   4) ubuntu-24.04-standard_24.04-2_amd64.tar.zst
Container image - number or name [debian-12-standard_12.7-1_amd64.tar.zst]:
```

- The defaults are for a **second** server, so accepting them never copies the
  original server's identity (`technitium-dns` / `dns.home.capilabs.dev`). Since
  2026-12-18 `dns2` (LXC 108) and `dns3` (LXC 101) are taken too, so type new names,
  e.g. `technitium-dns-4` / `dns4.home.capilabs.dev`.
- Both passwords (Technitium `admin` and the container's `root`) have no
  default and must be at least 8 characters.
- The image list is whatever `pveam available` offers, limited to Debian and
  Ubuntu (the script installs packages with `apt`). Type a number or the full
  name; anything else asks again. The default is the newest match for
  `TEMPLATE_PATTERN`. The list above is an example — the real one depends on
  the node.
- Without a terminal (e.g. from Ansible) nothing is asked: hostname, domain and
  image use their defaults, and `ADMIN_PASSWORD` and `ROOT_PASSWORD` must be set:

    ```bash
    IP=192.168.10.8/24 GATEWAY=192.168.10.1 \
    ADMIN_PASSWORD='…' ROOT_PASSWORD='…' \
    ./create-technitium-lxc.sh
    ```

### Options

| Variable | Default | Notes |
|---|---|---|
| `IP` | **required** | CIDR, e.g. `192.168.10.8/24` (first free VLAN 10 address, see the [IP plan](../inventory/ip-plan.md#infrastructure)) |
| `GATEWAY` | **required** | VLAN gateway |
| `CTID` | next free ID | Checked against the whole cluster |
| `CT_HOSTNAME` | prompted, `technitium-dns-2` | Letters, digits, `-` |
| `BRIDGE` / `VLAN` | `vmbr1` / `10` | `VLAN=` (empty) for untagged |
| `CORES` / `MEMORY` / `SWAP` | `1` / `512` / `512` | Same size as LXC 108 |
| `DISK_GB` / `STORAGE` | `10` / `local-lvm` | |
| `TEMPLATE` | prompted, newest `TEMPLATE_PATTERN` match | Container image, e.g. `debian-12-standard_12.7-1_amd64.tar.zst`. Debian/Ubuntu only; `ostype` is set to match |
| `TEMPLATE_STORAGE` / `TEMPLATE_PATTERN` | `local` / `debian-12-standard` | Where images are stored / which one is the default |
| `NAMESERVER` | `1.1.1.1` | The container's **own** resolver (not itself, so installs/updates work even if Technitium is down) |
| `SEARCHDOMAIN` / `TIMEZONE` | `home.capilabs.dev` / `America/Bogota` | |
| `SSH_KEY_FILE` | none | Public key(s) for `root` |
| `ROOT_SSH_PASSWORD` | `1` | `1` lets `root` log in over SSH with `ROOT_PASSWORD` (`PermitRootLogin yes` in `/etc/ssh/sshd_config.d/10-root-password-login.conf`). `0` keeps the template default: keys only |
| `TAGS` | `dns;infra` | Proxmox tags |
| `DNS_SERVER_DOMAIN` | prompted, `dns2.home.capilabs.dev` | Technitium's own FQDN. Use a different one per server |
| `FORWARDERS` / `FORWARDER_PROTOCOL` | `1.1.1.1,8.8.8.8` / `Udp` | |
| `RECURSION` | `AllowOnlyForPrivateNetworks` | |
| `ENABLE_BLOCKING` / `BLOCK_LIST_URLS` | `true` / none | |
| `ADMIN_PASSWORD` | prompted (hidden, asked twice), no default | Min. 8 chars. Stored at `infisical:/homelab/technitium/ADMIN_PASSWORD` (user: `ADMIN_USERNAME`) |
| `ROOT_PASSWORD` | prompted (hidden, asked twice), no default | Container OS `root` password. Min. 8 chars, no newline. Stored at `infisical:/homelab/technitium/ROOT_PASSWORD` (user: `ROOT_USERNAME`) |
| `RESTORE_BACKUP` | none | Technitium backup `.zip` to restore |
| `FORCE` | `0` | `1` skips the "IP already answers ping" check |

The DNS defaults match the old Docker setup in
`dokploy/compose-files/projects/homelab/technitium/compose.yml`.

## After install

1. **Check it answers** from another machine on the LAN:

    ```bash
    dig @192.168.10.8 example.com +short
    ```

2. Open the console at `http://<ip>:5380` and log in as `admin`.
3. **Add a record in Proxmox docs**: add the container to the
   [VMs and LXCs table](../platforms/proxmox.md#vms-and-lxcs) and the
   [IP plan](../inventory/ip-plan.md#infrastructure).
4. If it should serve `*.home.capilabs.dev`, recreate (or restore) the
   `home.capilabs.dev` zone pointing at Traefik.
5. To use it as a **second DNS server**, add its IP to DHCP / the clients and
   to Tailscale split DNS (admin console → DNS → `home.capilabs.dev`).
6. Put its web console behind Traefik — see below.

## Logins

The container and the Technitium web console have separate logins:

| What | User | Password |
| --- | --- | --- |
| LXC container (OS shell) | `root` (default user of the Debian/Ubuntu template; the script creates no other user) | The `ROOT_PASSWORD` given to the script |
| Technitium web console (`:5380`) | `admin` | The `ADMIN_PASSWORD` given to the script, or the one from a restored backup |

Open a root shell from the Proxmox node that hosts the container (no password
needed):

```bash
pct enter <CTID>
```

The Proxmox web UI **Console** tab logs in as `root` with `ROOT_PASSWORD`.

SSH as `root` works with `ROOT_PASSWORD` (the script's default, `ROOT_SSH_PASSWORD=1`, since
2026-12-19), or with a key if the script was run with `SSH_KEY_FILE`:

```bash
ssh root@<ip>
```

Containers created before 2026-12-19 (LXC 101, LXC 108) keep the template default,
`PermitRootLogin prohibit-password`: `root` gets `Permission denied` with the right password.
Enable password login on the Proxmox node that hosts the container:

```bash
pct exec <CTID> -- bash -c 'printf "PermitRootLogin yes\nPasswordAuthentication yes\n" > /etc/ssh/sshd_config.d/10-root-password-login.conf && sshd -t && systemctl restart ssh'
```

Or add a key instead (from the workstation, through the node):

```bash
cat ~/.ssh/id_rsa.pub | ssh root@<node> "pct exec <CTID> -- bash -c 'mkdir -p /root/.ssh && chmod 700 /root/.ssh && cat >> /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys'"
```

After an IP change, clear the old host key on the workstation first:
`ssh-keygen -R <ip>` (see [gotchas](../gotchas.md#raspberry-pi)).

Containers created before the script asked for `ROOT_PASSWORD` (2026-12-18) have
no root password. Set one inside `pct enter`:

```bash
passwd
```

Store it in Infisical at `infisical:/homelab/technitium/ROOT_PASSWORD` (one per LXC,
`ROOT_PASSWORD_108` / `ROOT_PASSWORD_101`, if they differ).

## Web console through Traefik

The consoles are published by a Traefik **dynamic file**, `technitium.yml`, on the `websecure`
entrypoint with certificates from the `cloudflare` resolver. The **same file** is installed on
both Traefiks (the two repo copies are identical); edit both copies and install them on both:

| Traefik | Installed at | Repo copy | Role |
|---|---|---|---|
| `pi-1` | `~/docker/traefik/config/dynamic/technitium.yml` | `pi-1/docker/traefik/config/dynamic/technitium.yml` | **Active**: the A records point here |
| `docker-dev-1` | `/etc/dokploy/traefik/dynamic/technitium.yml` | `dokploy/traefik/dynamic/technitium.yml` | Standby |

The Technitium A records for `dns`, `dns1`, `dns2` and `dns3.home.capilabs.dev` decide which one
gets the traffic: `192.168.10.2` (`pi-1`). To switch to `docker-dev-1`, repoint them to
`192.168.40.10`. Never give a name both IPs: browsers can hang on the dead one.

```bash
# from the repo root: check the two copies still match
diff pi-1/docker/traefik/config/dynamic/technitium.yml dokploy/traefik/dynamic/technitium.yml && echo same
# pi-1 (active)
scp pi-1/docker/traefik/config/dynamic/technitium.yml carlosp@192.168.10.2:~/docker/traefik/config/dynamic/
# docker-dev-1 (standby)
scp dokploy/traefik/dynamic/technitium.yml docker-dev-1:/tmp/
ssh -t docker-dev-1 'sudo install -m 0644 /tmp/technitium.yml /etc/dokploy/traefik/dynamic/technitium.yml && rm /tmp/technitium.yml'
```

Traefik reloads the folder on its own. Errors show in `~/docker/traefik/logs/traefik.log` on the
Pi (not in `docker compose logs`) and in `docker logs --since 2m dokploy-traefik` on `docker-dev-1`.

| Name | Goes to | Use it for |
|---|---|---|
| `dns.home.capilabs.dev` | `dns1` (Primary); `dns2` while it's down; `dns3` while both are down | Everyday use, zone edits |
| `dns1.home.capilabs.dev` | `http://192.168.10.2:5380` — `pi-1`, cluster **Primary** | Zone edits |
| `dns2.home.capilabs.dev` | `http://192.168.10.3:5380` — LXC 108 on `pvemaster1`, **Secondary** | Checking that replica |
| `dns3.home.capilabs.dev` | `http://192.168.10.4:5380` — LXC 101 on `pvenode1`, **Secondary** | Checking that replica |

```mermaid
flowchart LR
    b[Browser] --> t[Traefik on pi-1 · active<br/>docker-dev-1 · standby]
    t -- dns1 healthy --> p[dns1 · Primary<br/>pi-1 · 192.168.10.2]
    t -. dns1 down .-> s[dns2 · Secondary<br/>LXC 108 · 192.168.10.3<br/>read-only zones]
    t -. dns1 and dns2 down .-> l[dns3 · Secondary<br/>LXC 101 · 192.168.10.4<br/>read-only zones]
    p == cluster sync ==> s
    p == cluster sync ==> l
```

The shared service is a **failover**, not a round-robin load balancer:

```yaml
http:
  services:
    technitium:
      failover:
        service: technitium-dns1               # Primary: pi-1 (10.2)
        fallback: technitium-secondaries
    technitium-secondaries:
      failover:
        service: technitium-dns2               # Secondary: LXC 108 (10.3)
        fallback: technitium-dns3              # Secondary: LXC 101 (10.4)
    technitium-dns1:
      loadBalancer:
        healthCheck: {path: /, interval: 10s, timeout: 3s}
        servers:
          - url: "http://192.168.10.2:5380"
    # technitium-dns2 / technitium-dns3: the same, on 192.168.10.3 / 192.168.10.4
```

- **Zone edits** work only on the Primary (`dns1`, or `dns` while the Primary is up). After a
  failover to a Secondary, zones are read-only.
- **Why failover, not load-balance:** a session stays on one server. Technitium sessions
  are per server, so round-robin would log you out on every switch.
- **Health checks** (`GET /` every 10 s on each server) are what let the failovers notice a
  server is down. Without them the failover never switches.
- **During a failover** you log in again (sessions are per server).
- `failover` works only in the **file** provider (Traefik v2.6+), which is what this is.

This covers only the **web console**. DNS queries (port 53) don't go through
Traefik (for DNS failover see [network → DNS](../network/README.md#dns) and the optional [Technitium DNS VIP](technitium-dns-ha.md)); clients get redundancy by having several server IPs as DNS servers (DHCP,
Tailscale split DNS), and every server answers queries.

Test the failover from the LAN:

```bash
curl -sI https://dns.home.capilabs.dev | head -1
```

On `pi-1` (only in a maintenance window; DNS clients use `.3` and `.4` meanwhile):

```bash
sudo systemctl stop dns
```

Within ~10 s `dns.home.capilabs.dev` should show `dns2`'s console. Then:

```bash
sudo systemctl start dns
```

## Migrating / rebuilding a server

To replace a Technitium LXC with a fresh one, keeping its config. For a **Secondary**
it's simpler to create a fresh container and *Join* it to the cluster (joining
overwrites its config anyway), then remove the old one.

1. Take a backup from the Primary, or use the latest daily one from
   [Backrest](../pi-1/backrest.md#restore) (API token from the console →
   Administration → Sessions → Create Token):

    ```bash
    TOKEN="<api token>"   # don't commit it
    curl -s -H "Authorization: Bearer $TOKEN" \
      "http://192.168.10.2:5380/api/settings/backup?zones=true&allowedZones=true&blockedZones=true&dnsSettings=true&logSettings=true&authConfig=true&apps=true&scopes=true" \
      -o technitium-backup.zip
    ```

2. Create the new container on a **temporary** IP with `RESTORE_BACKUP=...`.
3. Check it resolves your local zones:

    ```bash
    dig @<temporary-ip> technitium.home.capilabs.dev +short
    ```

4. Cut over: stop the old container, then move the new one to the old one's IP:

    ```bash
    pct stop <oldid>
    pct set <newid> --net0 name=eth0,bridge=vmbr1,tag=10,ip=<old-ip>/24,gw=192.168.10.1,firewall=0
    pct reboot <newid>
    ```

5. Once you're happy, remove the old container (`pct destroy <oldid>`), and update the docs.

!!! warning
    The restore uses `authConfig=true`, so after it the admin password is the
    one **from the backup**, not the `ADMIN_PASSWORD` you gave the script.
    `dnsSettings=true` also brings back the old `dnsServerDomain`, forwarders
    and blocking settings.

## Clustering

Technitium (v14+) can cluster servers: one **Primary**, the rest **Secondary**.
Settings, allowed/blocked lists, apps and users sync from the Primary, and zones
are spread to all nodes through a cluster catalog zone.

| Port | Used for | State after the script |
|---|---|---|
| 53443/tcp | HTTPS API between nodes: join, heartbeat, config sync | **Not listening** — HTTPS is off by default. Cluster init/join turns it on with a self-signed certificate |
| 53/tcp, 53/udp | Zone transfers (AXFR/IXFR) and NOTIFY for the cluster's secondary zones | Open (DNS) |
| 5380/tcp | Web console over HTTP | Open |

Nothing filters these: the script sets `firewall=0` on the container's NIC (the
Proxmox firewall doesn't apply), the Debian image has no firewall, and two servers
on VLAN 10 are on the same subnet, so no MikroTik routing is involved.

To build a cluster (web console → Administration → Cluster):

1. On the server that should be **Primary**: *Initialize*, with a cluster domain
   (e.g. `dns.home.capilabs.dev` — it **can't be changed later**) and the IP the
   other nodes reach it on. This creates the cluster zone and the
   `cluster-catalog` zone.
2. On each **Secondary**: *Join*, with the Primary's HTTPS URL
   (`https://<primary-ip>:53443/`), its IP, and a Primary admin login. Tick
   "ignore certificate errors" only while it uses the self-signed certificate.

!!! warning
    Joining **overwrites** the Secondary's Allowed, Blocked, Apps, Settings and
    Administration config with the Primary's. Join fresh servers, or take a
    backup first.

### Current cluster

| Role | Server | Console | Zones |
|---|---|---|---|
Since 2026-12-18 (see [pi-1 → DNS migration](../pi-1/dns.md#dns-migration)):

| Role | Server | Console | Zones |
|---|---|---|---|
| **Primary** | [`pi-1`](../pi-1/README.md) (Raspberry Pi 5, native install), `192.168.10.2` | `dns1.home.capilabs.dev` | Read/write — make every change here |
| **Secondary** | LXC 108 on `pvemaster1`, `192.168.10.3` (the Primary until 2026-12-18) | `dns2.home.capilabs.dev` | Read-only replica |
| **Secondary** | LXC 101 on `pvenode1`, `192.168.10.4` | `dns3.home.capilabs.dev` | Read-only replica |

Check every server answers (should print the same address from each):

```bash
for ip in 192.168.10.2 192.168.10.3 192.168.10.4; do nslookup dns2.home.capilabs.dev $ip | tail -2; done
```

On a Secondary, zones are synced from the Primary and **can't be edited** there.
That's why the shared console name fails over instead of load-balancing (see
[Web console through Traefik](#web-console-through-traefik)).

TODO: whether the web service uses a real certificate or the self-signed one the cluster set
up.

### Moving the Primary role

In a Secondary's console, Administration → Cluster, its own node's menu has **Promote To Primary**.
It turns that node into the Primary and removes the current Primary from the cluster. Technitium
describes it for decommissioning a Primary, or for one that has failed. Node IPs should stay fixed;
if one has to change, use **Edit Node**. The cluster domain can't be changed without deleting the
cluster. Source:
[Technitium blog, clustering](https://blog.technitium.com/2025/11/understanding-clustering-and-how-to.html).
Done on 2026-12-18 to move the Primary from LXC 108 to `pi-1`. TODO: record whether the old
Primary had to be stopped first, and whether the other Secondary followed the new Primary by itself.

## Upgrading Technitium

Technitium upgrades in place: re-running the official installer replaces the binaries
in `/opt/technitium/dns` and **keeps the config in `/etc/dns`** (zones, settings,
cluster membership). Keep every cluster node on the same version.

| Node | Role | Where to run the upgrade | Safety net |
|---|---|---|---|
| LXC 108, `192.168.10.3` (`dns2`) | Secondary | `pvemaster1` (`pct exec 108`) | `pct snapshot 108` |
| LXC 101, `192.168.10.4` (`dns3`) | Secondary | `pvenode1` (`pct exec 101`) | `pct snapshot 101` |
| `pi-1`, `192.168.10.2` (`dns1`) | **Primary** | on the Pi | API backup `.zip` |

### 1. Is there an update?

The console shows a banner when one is available. From a shell (API token from
Administration → Sessions → Create Token; don't commit it):

```bash
TOKEN="<api token>"
curl -s -H "Authorization: Bearer $TOKEN" http://192.168.10.2:5380/api/user/checkForUpdate | jq .response
```

`updateAvailable`, `currentVersion`, `updateVersion` and `changeLogLink` tell you
what's coming. **Read the changelog** for breaking changes before upgrading,
especially anything about clustering.

### 2. Order: Secondaries first, then the Primary

Upgrade the **Secondaries** (LXC 108, then LXC 101) first, check each, then the
**Primary** (`pi-1`). If the new version misbehaves, the Primary is still on the old
version, still serving DNS and still accepting zone edits. Keep the gap short so the
cluster doesn't run mixed versions for long.

TODO: confirm Technitium has no rule about upgrade order for clusters (check the
changelog / release notes when upgrading).

### 3a. Secondaries (LXC 108, LXC 101)

Run on the Proxmox node that hosts the container. Example for `108`; repeat with
`101` on its node.

Snapshot first (instant on `local-lvm`, which is where the containers live). For a
copy off the node, also `vzdump 108 --storage backups_nas --mode snapshot`.

```bash
pct snapshot 108 pre-upgrade-$(date +%Y%m%d) --description "before Technitium upgrade"
```

Upgrade:

```bash
pct exec 108 -- bash -c 'curl -sSfL https://download.technitium.com/dns/install.sh | bash'
```

Check the service and DNS:

```bash
pct exec 108 -- systemctl is-active dns
dig @192.168.10.3 example.com +short
dig @192.168.10.3 dns1.home.capilabs.dev +short
```

### 3b. Primary (`pi-1`)

There's no snapshot on the Pi, so take a full Technitium backup first (same call as
in [Migrating / rebuilding a server](#migrating-rebuilding-a-server)) and keep it on
the microSD:

```bash
# on pi-1
TOKEN="<api token>"
curl -s -H "Authorization: Bearer $TOKEN" \
  "http://192.168.10.2:5380/api/settings/backup?zones=true&allowedZones=true&blockedZones=true&dnsSettings=true&logSettings=true&authConfig=true&apps=true&scopes=true" \
  -o /mnt/sdcard/technitium-backup-$(date +%Y%m%d).zip
ls -l /mnt/sdcard/technitium-backup-*.zip          # not a few bytes
```

Upgrade and check:

```bash
curl -sSfL https://download.technitium.com/dns/install.sh | sudo bash
systemctl is-active dns
dig @192.168.10.2 example.com +short
dig @192.168.10.2 dns1.home.capilabs.dev +short
```

### 4. After all three

Open each console (`dns1`, `dns2`, `dns3`) and check the version in the footer. On the
Primary, check Administration → Cluster shows every node healthy.

The DNS service restarts during the install, so that server stops answering for a few
seconds. Every lab client lists `.2`, `.3` and `.4`, so it falls back to another server.

### 5. Clean up

Once all servers have run fine for a few days, delete the LXC snapshots (they grow as
the disk changes):

```bash
pct listsnapshot 108
pct delsnapshot 108 pre-upgrade-YYYYMMDD
```

### Rolling back

**A Secondary (LXC):** roll the container back to its snapshot, then resync it from the
Primary (Administration → Cluster → Resync):

```bash
pct stop 108
pct rollback 108 pre-upgrade-YYYYMMDD
pct start 108
```

**The Primary (`pi-1`):** there's no snapshot, and the installer always installs the
latest version. TODO: work out how to reinstall the previous version on the Pi (or
promote a Secondary that is still on it, see [Moving the Primary role](#moving-the-primary-role)),
then restore the backup `.zip` from `/mnt/sdcard` in the console (TODO: confirm the menu path).

!!! warning
    A rollback also rolls back **config**, not just the version: zone edits made on
    the Primary after the snapshot or backup are lost.

## Troubleshooting

| Symptom | Check |
|---|---|
| "can't resolve download.technitium.com" | Wrong `GATEWAY`/`VLAN`, or the VLAN has no internet. `pct exec <id> -- ip a; ip r` |
| Web service didn't come up | `pct exec <id> -- systemctl status dns` and `journalctl -u dns` |
| Port 53 already in use | Something else in the container listens on 53: `pct exec <id> -- ss -lntup 'sport = :53'` |
| `ID ... already used in the cluster` | Pick another `CTID` or leave it unset |
