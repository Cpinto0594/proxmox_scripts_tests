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
| `ADMIN_PASSWORD` | prompted (hidden, asked twice), no default | Min. 8 chars. Store it in Infisical, e.g. `infisical:/homelab/technitium/admin-password` (TODO: confirm path) |
| `ROOT_PASSWORD` | prompted (hidden, asked twice), no default | Container OS `root` password. Min. 8 chars, no newline. Store it in Infisical, e.g. `infisical:/homelab/technitium/lxc-root-password` (TODO: confirm path) |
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

Store it in Infisical, e.g. `infisical:/homelab/technitium/lxc-root-password`
(TODO: confirm path).

## Web console through Traefik

The consoles are published through Dokploy's Traefik on `docker-dev-1`, on the
`websecure` entrypoint with certificates from the `cloudflare` resolver. The config
is a Traefik **dynamic file**; the repo copy is
`dokploy/traefik/dynamic/technitium.yml` (named `technitium-lxc.yml` until 2026-12-19,
when the Primary was no longer an LXC).

Install it on `docker-dev-1`, and remove the old file in the same step: both files define
routers for the same hostnames, and Traefik would pick one at random while both exist.

```bash
scp dokploy/traefik/dynamic/technitium.yml docker-dev-1:/tmp/
ssh -t docker-dev-1 'sudo install -m 0644 /tmp/technitium.yml /etc/dokploy/traefik/dynamic/technitium.yml \
  && sudo rm -f /etc/dokploy/traefik/dynamic/technitium-lxc.yml && rm /tmp/technitium.yml \
  && ls /etc/dokploy/traefik/dynamic/'
```

Traefik reloads the folder on its own. Check `docker logs --since 2m dokploy-traefik` for
errors, and the dashboard for the `technitium@file` failover service.

Since 2026-12-19 this file routes only the two **Secondaries** (the LXCs). The Primary
(`dns1`, [`pi-1`](../platforms/pi-1.md), `192.168.10.2`) was removed from it. TODO: record where
`dns1.home.capilabs.dev` is served now (for example `pi-1`'s own Traefik) and point its
Technitium record there.

| Name | Goes to | Use it for |
|---|---|---|
| `dns.home.capilabs.dev` | `dns2`; `dns3` while `dns2` is down | Viewing zones, logs and stats |
| `dns2.home.capilabs.dev` | `http://192.168.10.3:5380` — LXC 108, cluster **Secondary** | Checking that replica |
| `dns3.home.capilabs.dev` | `http://192.168.10.4:5380` — LXC 101, cluster **Secondary** | Checking that replica |

```mermaid
flowchart LR
    b[Browser] --> t[Traefik on docker-dev-1<br/>dns.home.capilabs.dev]
    t -- dns2 healthy --> s[dns2 · Secondary<br/>LXC 108 · 192.168.10.3<br/>read-only zones]
    t -. dns2 down .-> l[dns3 · Secondary<br/>LXC 101 · 192.168.10.4<br/>read-only zones]
    p[dns1 · Primary<br/>pi-1 · 192.168.10.2<br/>not in this file] == cluster sync ==> s
    p == cluster sync ==> l
```

The shared service is a **failover**, not a round-robin load balancer:

```yaml
http:
  services:
    technitium:
      failover:
        service: technitium-dns2               # Secondary: LXC 108 (10.3)
        fallback: technitium-dns3              # Secondary: LXC 101 (10.4)
    technitium-dns2:
      loadBalancer:
        healthCheck:
          path: /
          interval: 10s
          timeout: 3s
        servers:
          - url: "http://192.168.10.3:5380"
    technitium-dns3:
      loadBalancer:
        servers:
          - url: "http://192.168.10.4:5380"
```

- **Zones are read-only through every name here.** Both targets are Secondaries, so make
  zone changes on the Primary's console (`http://192.168.10.2:5380`).
- **Why failover, not load-balance:** a session stays on one server. Technitium sessions
  are per server, so round-robin would log you out on every switch.
- **Health check** (`GET /` every 10 s, on `dns2`): it lets the failover notice `dns2` is
  down and move to `dns3`. Without it the failover never switches.
- **During a failover** you log in again (sessions are per server).
- Needs Traefik v2.6+ (Dokploy ships v3). `failover` works only in the **file**
  provider, which is what this is. TODO: check the Traefik dashboard shows the service
  without errors after applying.

This covers only the **web console**. DNS queries (port 53) don't go through
Traefik (for DNS failover see [network → DNS](../network/README.md#dns) and the optional [Technitium DNS VIP](technitium-dns-ha.md)); clients get redundancy by having several server IPs as DNS servers (DHCP,
Tailscale split DNS), and every server answers queries.

The names must resolve to Traefik. If `home.capilabs.dev` has a wildcard
(`*.home.capilabs.dev` → Traefik) nothing else is needed; otherwise add A records for
`dns`, `dns2` and `dns3` pointing at `docker-dev-1` (`192.168.40.10`). TODO: confirm whether the
zone uses a wildcard.

Test the failover from the LAN:

```bash
curl -sI https://dns.home.capilabs.dev | head -1
```

On the Proxmox node hosting LXC 108 (only in a maintenance window):

```bash
pct exec 108 -- systemctl stop dns
```

Within ~10 s `dns.home.capilabs.dev` should show `dns3`'s console. Then:

```bash
pct exec 108 -- systemctl start dns
```

## Migrating / rebuilding a server

To replace a Technitium LXC with a fresh one, keeping its config. For a **Secondary**
it's simpler to create a fresh container and *Join* it to the cluster (joining
overwrites its config anyway), then remove the old one.

1. Take a backup from the Primary (API token from the console →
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
Since 2026-12-18 (see [pi-1 → DNS migration](../platforms/pi-1.md#dns-migration)):

| Role | Server | Console | Zones |
|---|---|---|---|
| **Primary** | [`pi-1`](../platforms/pi-1.md) (Raspberry Pi 5, native install), `192.168.10.2` | `dns1.home.capilabs.dev` | Read/write — make every change here |
| **Secondary** | LXC 108 on `pvemaster1`, `192.168.10.3` (the Primary until 2026-12-18) | `dns2.home.capilabs.dev` | Read-only replica |
| **Secondary** | LXC 101, `192.168.10.4` (TODO: node) | `dns3.home.capilabs.dev` | Read-only replica |

Check every server answers (should print the same address from each):

```bash
for ip in 192.168.10.2 192.168.10.3 192.168.10.4; do nslookup dns2.home.capilabs.dev $ip | tail -2; done
```

TODO: check each node's Administration → Cluster page lists the Primary at `.2` and the
Secondaries at `.3` and `.4` (fix with **Edit Node** if not).

On a Secondary, zones are synced from the Primary and **can't be edited** there.
That's why the shared console name fails over instead of load-balancing (see
[Web console through Traefik](#web-console-through-traefik)).

TODO: cluster domain, and whether the web service uses a real certificate or the
self-signed one the cluster set up.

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

Re-running the official installer upgrades in place and keeps `/etc/dns`. Keep every
cluster node on the same version.

On the Primary (`pi-1`):

```bash
curl -sSfL https://download.technitium.com/dns/install.sh | sudo bash
```

On each Secondary LXC, from its Proxmox node (108, and 101 on its node):

```bash
pct exec 108 -- bash -c 'curl -sSfL https://download.technitium.com/dns/install.sh | bash'
```

Take a Proxmox backup or snapshot of an LXC first (`vzdump 108 --storage backups_nas --mode snapshot`).

## Troubleshooting

| Symptom | Check |
|---|---|
| "can't resolve download.technitium.com" | Wrong `GATEWAY`/`VLAN`, or the VLAN has no internet. `pct exec <id> -- ip a; ip r` |
| Web service didn't come up | `pct exec <id> -- systemctl status dns` and `journalctl -u dns` |
| Port 53 already in use | Something else in the container listens on 53: `pct exec <id> -- ss -lntup 'sport = :53'` |
| `ID ... already used in the cluster` | Pick another `CTID` or leave it unset |
