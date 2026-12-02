# UpSnap (Wake-on-LAN)

Web dashboard to wake, ping and (optionally) shut down devices. Used to wake the Proxmox nodes from
power-off through their onboard NICs, see [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics).

| | |
|---|---|
| Compose | `dokploy/compose-files/projects/homelab/upsnap/compose.yml` (+ `.env.sample`) |
| Dokploy app | `Upsnap` · Compose Type **Docker Compose** (not Swarm) |
| Node | `docker-dev-1` |
| Image | `ghcr.io/seriousm4x/upsnap:5` (major-version tag, kept as is) |
| Network | `network_mode: host`, listens on `192.168.40.10:8090` only (`UPSNAP_LISTEN`) |
| URL | `https://upsnap.home.capilabs.dev` (local + Tailscale only, no public router) |
| Traefik | File provider: `dokploy/traefik/dynamic/upsnap.yml` → `/etc/dokploy/traefik/dynamic/upsnap.yml` |
| Data | bind `/mnt/docker-storage/upsnap/data` → `/app/pb_data` (PocketBase) |
| Shutdown key | bind `/mnt/docker-storage/upsnap/ssh` → `/ssh` (read-only): `id_ed25519`, `known_hosts`. See [Shutdown](#shutdown) |
| Auth | UpSnap's own login. The admin account is created on the first visit |

Set up and confirmed waking a node on 2026-11-27. Shutdown over SSH added 2026-12-02.

## How it fits together

```mermaid
flowchart LR
    user[Browser<br/>LAN / Tailscale] -->|upsnap.home.capilabs.dev| traefik[Traefik<br/>docker-dev-1]
    traefik -->|file provider<br/>http://192.168.40.10:8090| upsnap[UpSnap<br/>host network<br/>docker-dev-1]
    upsnap -->|magic packet<br/>UDP broadcast 192.168.40.255| mt[MikroTik<br/>VLAN 40]
    mt -->|ether8 ↔ port 8<br/>VLAN 40 tagged| sodola[SODOLA]
    sodola -->|ports 1–3<br/>access VLAN 40| nics[Onboard NICs<br/>pvemaster1 / pvenode1 / pvenode2]
    upsnap -.->|shutdown: SSH, key in /ssh<br/>forced command upsnap-ssh| hosts[Proxmox hosts<br/>192.168.40.5–.7]
```

## Why it's deployed this way

- **Host networking, so plain Docker Compose.** Magic packets are L2 broadcasts, and the ping and
  network scan use raw ICMP and nmap, so UpSnap needs the host's network stack. Swarm ignores
  `network_mode: host` next to `deploy:`, so this follows the "needs host networking" branch in
  [Dokploy / Swarm](../platforms/dokploy-swarm.md#choosing-how-to-deploy-something).
- **Traefik route in a file, not labels.** A host-network container has no IP on
  `dokploy-network`. For such a container Traefik's Docker provider guesses `host.docker.internal`
  or `127.0.0.1`, and inside the `dokploy-traefik` container neither is the host. The file route
  points at the host address directly, like `technitium-lxc.yml`.
- **Bound to `192.168.40.10` only,** not `0.0.0.0`, so it isn't served on every interface of
  `docker-dev-1`. The address in `UPSNAP_LISTEN` (`.env`) and the URL in `upsnap.yml` must match.
- **The onboard NICs are on VLAN 40, UpSnap's own VLAN.** A broadcast doesn't cross a router, so a
  magic packet sent from VLAN 40 never reached the NICs while they were on VLAN 1. Moving SODOLA
  ports 1–3 to VLAN 40 puts UpSnap and the NICs on the same L2 network. See
  [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) and
  [gotchas](../gotchas.md#proxmox-storage-network).

## Deploy

```bash
# on docker-dev-1
sudo mkdir -p /mnt/docker-storage/upsnap/data
sudo mkdir -p /mnt/docker-storage/upsnap/ssh          # shutdown key, see Shutdown below
ss -ltnp | grep 8090                                  # must be free
sudo cp upsnap.yml /etc/dokploy/traefik/dynamic/      # from dokploy/traefik/dynamic/
```

1. In Dokploy, create a Compose app with Compose Type **Docker Compose** and point it at
   `upsnap/compose.yml`. Copy `.env.sample` into the app's environment.
2. Add a Technitium record `upsnap.home.capilabs.dev` → Traefik (`192.168.40.10`). It exists
   (confirmed 2026-11-27).
3. Open `https://upsnap.home.capilabs.dev` and create the admin account.

`LOCAL_DOMAIN` in `.env.sample` isn't read by the compose file: the host name lives in
`upsnap.yml`. It's kept on purpose, as a record of the app's domain. Change both together.

## Devices

**Network scan doesn't work for VLAN 1.** The scan needs each device's MAC, and nmap only learns
MACs (ARP) on UpSnap's own segment. Scanning `192.168.1.0/24` from VLAN 40 lists hosts as up but
with no MAC, so UpSnap shows nothing. Scanning `192.168.40.0/24` works. The three Proxmox nodes were added by
hand (**New device → manual**), 2026-11-27:

| Device | IP (ping / status) | MAC (onboard NIC) | Netmask |
|---|---|---|---|
| `pvemaster1` | `192.168.40.5` | `7c:57:58:5d:a2:e4` | `255.255.255.0` |
| `pvenode1` | `192.168.40.6` | `20:88:10:97:b9:44` | `255.255.255.0` |
| `pvenode2` | `192.168.40.7` | `30:13:8b:81:e4:a8` | `255.255.255.0` |

- The **IP** is the node's VLAN 40 host address (`vmbr1.40`). UpSnap pings it for status, and
  works out the wake address from IP + netmask, so it must be on VLAN 40 to send to
  `192.168.40.255`.
- The **MAC** is the onboard NIC's (the one with WoL on), not the USB adapter's. Don't copy the
  nodes' MACs from the MikroTik ARP table: those are the USB adapters.
- **`pvemaster1` is listed for its status only.** It hosts `docker-dev-1`, so UpSnap is down
  whenever `pvemaster1` is and can't wake it. Wake it from the MikroTik:

```bash
# on the MikroTik
/tool wol interface=vlan-40 mac=7c:57:58:5d:a2:e4
```

To check a scan by hand (no `MAC Address:` lines = the device is on another VLAN):

```bash
# on docker-dev-1
docker exec upsnap nmap -sn 192.168.40.0/24 --host-timeout 500ms
```

## Test a wake

With the node still running, capture on its onboard NIC and press wake in UpSnap:

```bash
# on pvenode2 (nic0) or pvenode1 (nic0)
tcpdump -ni nic0 -e udp port 9
```

A frame to `ff:ff:ff:ff:ff:ff` means the path works. Then power the node off and wake it for real.
A wake from power-off worked on each node (owner, 2026-11-27).

## Shutdown

UpSnap shuts a device down by running its **Shutdown command** inside the container
(`/bin/sh -c`), then pinging the device once a second until it stops answering. The image ships
`ssh` and `sshpass`. Instead of the wiki's `sshpass -p <root password>` example, UpSnap has its
own SSH key, and on the nodes that key can only run a small wrapper script: it can power the node
off and do nothing else. Set up 2026-12-02.

```mermaid
sequenceDiagram
    participant U as UpSnap (docker-dev-1)
    participant N as Proxmox node (sshd)
    participant W as /usr/local/sbin/upsnap-ssh
    U->>N: ssh -i /ssh/id_ed25519 root@IP poweroff
    N->>W: forced command, SSH_ORIGINAL_COMMAND=poweroff
    W->>N: systemd-run --on-active=3s systemctl poweroff
    W-->>U: "powering off", exit 0
    Note over N: 3 s later: guests stop, node powers off
    U->>N: ping every 1 s until no reply (shutdown timeout)
```

**Why it's built this way:**

- **Forced command, `restrict`, `from=`.** Whatever command is sent, the key only ever runs
  `upsnap-ssh`, and only from `docker-dev-1` (`192.168.40.10`). No shell, no port forwarding. A
  leaked key can shut a node down but do nothing else.
- **A `check` command.** Every connection with a forced-command key runs the script, so without a
  harmless command there's no way to test the key without powering the node off.
- **`systemd-run --on-active=3s` instead of `shutdown -h now`.** UpSnap reports the shutdown as
  failed if the command exits non-zero. If the node started going down while the SSH session was
  still open, `ssh` would exit 255 when the connection dropped. The delay lets the session end
  cleanly first.
- **Key and `known_hosts` read-only in `/ssh`,** with explicit `-i` / `UserKnownHostsFile` and
  `StrictHostKeyChecking=yes`, so nothing depends on root's home inside the container.

### 1. Key and known_hosts on docker-dev-1

```bash
# on docker-dev-1
sudo mkdir -p /mnt/docker-storage/upsnap/ssh
sudo ssh-keygen -t ed25519 -N '' -C upsnap-shutdown -f /mnt/docker-storage/upsnap/ssh/id_ed25519
sudo sh -c 'ssh-keyscan -t ed25519 192.168.40.5 192.168.40.6 192.168.40.7 > /mnt/docker-storage/upsnap/ssh/known_hosts'
sudo cat /mnt/docker-storage/upsnap/ssh/known_hosts          # one line per node; empty = node unreachable
sudo cat /mnt/docker-storage/upsnap/ssh/id_ed25519.pub       # for step 3
```

The private key isn't in Infisical. It only lives in this folder on `docker-dev-1`; to replace
it, generate a new one and swap the `authorized_keys` line. TODO: decide whether to keep a copy in
Infisical.

The compose file mounts the folder read-only (`/mnt/docker-storage/upsnap/ssh:/ssh:ro`). The
container runs as root, so a root-owned key with mode 600 is readable.

### 2. Wrapper script on each Proxmox node

```bash
# on pvemaster1, pvenode1, pvenode2
cat > /usr/local/sbin/upsnap-ssh <<'EOF'
#!/bin/sh
# Forced command for UpSnap's key. Only "check" and "poweroff" are allowed.
case "$SSH_ORIGINAL_COMMAND" in
  check)    echo "ok $(hostname)" ;;
  poweroff) systemd-run --on-active=3s /bin/systemctl poweroff >/dev/null && echo "powering off" ;;
  *)        echo "denied: $SSH_ORIGINAL_COMMAND" >&2; exit 1 ;;
esac
EOF
chmod 755 /usr/local/sbin/upsnap-ssh
```

### 3. Authorize the key

```bash
# on a Proxmox node
ls -l /root/.ssh/authorized_keys   # usually a link to /etc/pve/priv/authorized_keys (cluster-wide)
echo 'restrict,from="192.168.40.10",command="/usr/local/sbin/upsnap-ssh" ssh-ed25519 AAAA...key... upsnap-shutdown' >> /etc/pve/priv/authorized_keys
```

If `/root/.ssh/authorized_keys` links to `/etc/pve/priv/authorized_keys`, one edit covers all three
nodes. If it doesn't, add the line to `/root/.ssh/authorized_keys` on each node. TODO: record which
one applies on these nodes.

### 4. Test without shutting down

```bash
# on docker-dev-1
docker exec upsnap ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts \
  -o StrictHostKeyChecking=yes -o ConnectTimeout=5 root@192.168.40.6 check
# expected: ok pvenode1
```

Repeat with `.5` and `.7`.

### 5. UpSnap device settings

On each node's device in UpSnap, **Shutdown**:

- **Shutdown command** (the same for all three; UpSnap fills in `{{ DEVICE_IP }}`):

    ```
    ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts -o StrictHostKeyChecking=yes -o ConnectTimeout=5 root@{{ DEVICE_IP }} poweroff
    ```

- **Shutdown timeout:** about 300 s. The default is 120 s. A node keeps answering ping until it has
  stopped its guests, which can take longer. On timeout UpSnap shows an error, but the node keeps
  shutting down. TODO: record the value set.
- **Shutdown cron:** not set. If used, it's 6 fields, seconds first, like `UPSNAP_INTERVAL`.

The power button on the UpSnap home page then shuts the node down. The `check` test passed and the
setup worked (owner, 2026-12-02). TODO: record whether a real shutdown from UpSnap was tested on
each node.

### Before shutting nodes down

- **`pvemaster1` last.** It hosts `docker-dev-1`, so shutting it down also stops UpSnap, and
  UpSnap can't wake it again (wake it from the MikroTik, see [Devices](#devices)).
- **Quorum.** With two of three nodes off, the Proxmox cluster loses quorum (`/etc/pve` read-only
  on the survivor), and so does Patroni if its members are spread across the nodes. Shut down in a
  planned order.
- **HA.** With the default HA shutdown policy (`conditional`), a power-off stops HA-managed guests
  and other nodes take them over; they aren't frozen. TODO: list which guests are HA-managed.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Scan finds nothing | Scan range is on another VLAN, no MACs | Add devices manually, see [Devices](#devices) |
| MikroTik `/tool wol` wakes the node, UpSnap doesn't | Magic packet is crossing a router (device IP on another VLAN) | Use the node's VLAN 40 IP in UpSnap; check SODOLA ports 1–3 are access VLAN 40 |
| `Identity file /ssh/id_ed25519 not accessible` + `No ED25519 host key is known` | `/ssh` is empty in the container: the running container predates the mount (compose change not pushed / not redeployed), or the host folder is empty | `docker inspect upsnap --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'`; redeploy, or run [step 1](#1-key-and-known_hosts-on-docker-dev-1) |
| `No ED25519 host key is known` only | `ssh-keyscan` couldn't reach that node, so `known_hosts` has no line for it | Re-run the `ssh-keyscan` from step 1 |
| `Permission denied (publickey)` | Key line missing from the node's `authorized_keys`, or the connection doesn't come from `192.168.40.10` | [Step 3](#3-authorize-the-key) |
| UpSnap: `<name> not offline after N seconds` | Node still pingable at the shutdown timeout (stopping guests takes long) | Raise **Shutdown timeout**; the node usually finishes on its own |
| 404 / bad gateway on `upsnap.home…` | `upsnap.yml` missing on the server, or `UPSNAP_LISTEN` and the file's URL differ | Re-copy the file, compare the two addresses |
