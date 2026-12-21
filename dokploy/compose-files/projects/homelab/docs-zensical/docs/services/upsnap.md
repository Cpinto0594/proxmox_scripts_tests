# UpSnap (Wake-on-LAN)

Web dashboard to wake, ping and shut down devices. Used to wake the Proxmox nodes from power-off
through their onboard NICs, see [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics).
Also wakes and shuts down the NAS (since 2026-12-21). The NAS is on VLAN 20, so its wake is sent
unicast through the router, see [NAS → Remote power on/off](../platforms/nas.md#remote-power-onoff).

| | |
|---|---|
| Compose | `pi-1/docker/upsnap/compose.yml` (+ `.env.sample`) → `~/docker/upsnap/` on `pi-1` |
| Deploy | Plain Docker Compose on [`pi-1`](../platforms/pi-1.md) (not Dokploy), `docker compose up -d` |
| Node | `pi-1` (Raspberry Pi 5, `192.168.10.2`, VLAN 10), since 2026-12-19. Was on `docker-dev-1` (Dokploy app `Upsnap`) |
| Image | `ghcr.io/seriousm4x/upsnap:5` (major-version tag, multi-arch, arm64 on the Pi) |
| Network | `network_mode: host`, listens on `192.168.10.2:8090` only (`UPSNAP_LISTEN`) |
| URL | `https://upsnap.home.capilabs.dev` (local + Tailscale only, no public router). Technitium A record → `192.168.10.2` |
| Traefik | `pi-1`'s Traefik, file provider: `pi-1/docker/traefik/config/dynamic/upsnap.yml` → `~/docker/traefik/config/dynamic/upsnap.yml` |
| Data | bind `~/docker/upsnap/data` → `/app/pb_data` (PocketBase) |
| Shutdown key | bind `~/docker/upsnap/ssh` → `/ssh` (read-only): `id_ed25519`, `known_hosts`. See [Shutdown](#shutdown) |
| Auth | UpSnap's own login. The admin account came over with the data |

Set up on `docker-dev-1` and confirmed waking a node on 2026-11-27. Shutdown over SSH added
2026-12-02. Moved to `pi-1` on 2026-12-19, see [Migration to pi-1](#migration-to-pi-1).

!!! note "Status of the move (2026-12-19)"
    Checked: UpSnap runs on `pi-1`, Traefik's `upsnap-local@file` router is `enabled`, and the
    `cloudflare` resolver issued the Let's Encrypt certificate for `upsnap.home.capilabs.dev`.
    The SSH host keys of `pvemaster1` and `pvenode1` on VLAN 10 match the ones trusted on VLAN 40.


## How it fits together

```mermaid
flowchart LR
    user[Browser<br/>LAN / Tailscale] -->|upsnap.home.capilabs.dev| traefik[Traefik<br/>pi-1]
    traefik -->|file provider<br/>http://192.168.10.2:8090| upsnap[UpSnap<br/>host network<br/>pi-1 · VLAN 10]
    upsnap -->|magic packet<br/>UDP broadcast 192.168.10.255| mt[MikroTik<br/>ether7 → VLAN 10]
    mt -->|ether8 ↔ port 8<br/>VLAN 10 tagged| sodola[SODOLA]
    sodola -->|ports 1–3<br/>access VLAN 10| nics[Onboard NICs<br/>pvemaster1 / pvenode1 / pvenode2]
    upsnap -.->|shutdown: SSH, key in /ssh<br/>forced command upsnap-ssh| hosts[Proxmox hosts<br/>192.168.10.5–.7]
```

## Why it's deployed this way

- **On `pi-1`, outside the cluster.** On `docker-dev-1` (a VM on `pvemaster1`) UpSnap went down
  with `pvemaster1` and couldn't wake it, or anything else once the whole cluster was off. The Pi
  stays up, so UpSnap can now wake every node, `pvemaster1` included.
- **Host networking.** Magic packets are L2 broadcasts, and the ping and network scan use raw ICMP
  and nmap, so UpSnap needs the host's network stack.
- **Traefik route in a file, not labels.** A host-network container isn't on the Pi's `proxy`
  network, so Traefik labels can't reach it. The file route points at the host address directly.
- **Bound to `192.168.10.2` only,** not `0.0.0.0`. The address in `UPSNAP_LISTEN` (`.env`) and the
  URL in `upsnap.yml` must match.
- **The onboard NICs are on VLAN 10, the Pi's own VLAN.** A broadcast doesn't cross a router, so the
  sender and the NICs must share an L2 segment. On `docker-dev-1` that was VLAN 40; with UpSnap on
  the Pi, SODOLA ports 1–3 moved to VLAN 10 instead of giving the Pi a VLAN 40 leg. Every node
  already has a VLAN 10 address (`vmbr1.10`, `192.168.10.5`–`.7`), used for ping and SSH. See
  [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) and
  [gotchas](../gotchas.md#proxmox-storage-network).

## Deploy

```bash
# on pi-1
mkdir -p ~/docker/upsnap/{data,ssh}
ss -ltnp | grep 8090                                   # must be free
# copy compose.yml and .env (from .env.sample) into ~/docker/upsnap/
# copy pi-1/docker/traefik/config/dynamic/upsnap.yml into ~/docker/traefik/config/dynamic/
cd ~/docker/upsnap && docker compose pull && docker compose up -d
docker compose ps                                      # healthy after about 15 s
curl -fs http://192.168.10.2:8090/api/health && echo
```

1. Technitium record `upsnap.home.capilabs.dev` → `192.168.10.2` (`pi-1`'s Traefik).
2. Open `https://upsnap.home.capilabs.dev`. On a fresh install, create the admin account.

`LOCAL_DOMAIN` in `.env.sample` isn't read by the compose file: the host name lives in
`upsnap.yml`. It's kept as a record of the app's domain. Change both together.

`docker compose up` prints `Your kernel does not support memory limit capabilities or the cgroup
is not mounted. Limitation discarded.` Raspberry Pi OS ships with the memory cgroup off, so the
`memory: 128M` limit isn't applied (the CPU limit is). See
[pi-1 → Docker](../platforms/pi-1.md#docker).

Check the route and certificate (the Pi's own DNS is public, so force the address):

```bash
# on pi-1
curl -s http://192.168.10.2:8080/api/http/routers/upsnap-local@file | python3 -m json.tool | grep -E '"status"|error'
curl -sS -o /dev/null -w '%{http_code}\n' \
  --resolve upsnap.home.capilabs.dev:443:192.168.10.2 https://upsnap.home.capilabs.dev/      # 200
echo | openssl s_client -connect 192.168.10.2:443 -servername upsnap.home.capilabs.dev 2>/dev/null \
  | openssl x509 -noout -issuer -dates                                                      # Let's Encrypt
```

## Devices

The three Proxmox nodes are added by hand (**New device → manual**). The IP changed from VLAN 40 to
VLAN 10 with the move to `pi-1`; the MACs didn't change.

| Device | IP (ping / status / SSH) | MAC (onboard NIC) | Netmask |
|---|---|---|---|
| `pvemaster1` | `192.168.10.5` (was `192.168.40.5`) | `7c:57:58:5d:a2:e4` | `255.255.255.0` |
| `pvenode1` | `192.168.10.6` (was `192.168.40.6`) | `20:88:10:97:b9:44` | `255.255.255.0` |
| `pvenode2` | `192.168.10.7` (was `192.168.40.7`) | `30:13:8b:81:e4:a8` | `255.255.255.0` |
| `nas` (DXP2800) | `192.168.20.2` (VLAN 20, routed) | `6C:1F:F7:E2:E7:D6` (its only NIC) | `255.255.255.255` |

- **The NAS is different:** it's on VLAN 20, so a broadcast from `pi-1` can't reach it. The netmask
  `255.255.255.255` makes UpSnap send the magic packet to `192.168.20.2` itself; the router routes
  it, and a [static ARP entry](../network/mikrotik.md#static-arp-entry-for-the-nas) lets it deliver
  it while the NAS is off. Its shutdown command logs in as `wol_user`, not `root`. Full setup:
  [NAS → Remote power on/off](../platforms/nas.md#remote-power-onoff).

- The **IP** is the node's VLAN 10 host address (`vmbr1.10`, on the USB adapter). UpSnap pings it
  for status and works out the wake address from IP + netmask (`192.168.10.255`), so it must be on
  the same VLAN as the onboard NICs.
- The **MAC** is the onboard NIC's (the one with WoL on), not the USB adapter's. Don't copy the
  nodes' MACs from the MikroTik ARP table or a scan: on VLAN 10 those are the USB adapters.
- **Network scan:** `UPSNAP_SCAN_RANGE=192.168.10.0/24`. nmap only learns MACs on UpSnap's own
  segment, and for the nodes it finds the USB adapters' MACs, so keep adding the nodes by hand.

Wake from the MikroTik as a fallback (when the Pi is down):

```bash
# on the MikroTik
/tool wol interface=vlan-10 mac=7c:57:58:5d:a2:e4   # pvemaster1
/tool wol interface=vlan-10 mac=20:88:10:97:b9:44   # pvenode1
/tool wol interface=vlan-10 mac=30:13:8b:81:e4:a8   # pvenode2
```

To check a scan by hand:

```bash
# on pi-1
docker exec upsnap nmap -sn 192.168.10.0/24 --host-timeout 500ms
```

## Test a wake

With the node still running, capture on its onboard NIC and press wake in UpSnap:

```bash
# on pvenode1 / pvenode2 (nic0), or pvemaster1 (eno1)
tcpdump -ni nic0 -e udp port 9
```

A frame from the Pi (`98:fe:54:19:79:69`) to `ff:ff:ff:ff:ff:ff` means the path works. Then power
the node off and wake it for real. Wake from power-off worked on each node from `docker-dev-1` on
VLAN 40 (owner, 2026-11-27). TODO: record the same test from `pi-1` on VLAN 10.

## Shutdown

UpSnap shuts a device down by running its **Shutdown command** inside the container
(`/bin/sh -c`), then pinging the device once a second until it stops answering. The image ships
`ssh` and `sshpass`. Instead of the wiki's `sshpass -p <root password>` example, UpSnap has its
own SSH key, and on the nodes that key can only run a small wrapper script: it can power the node
off and do nothing else. Set up 2026-12-02, moved to `pi-1` on 2026-12-19 (same key).

```mermaid
sequenceDiagram
    participant U as UpSnap (pi-1)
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
  `upsnap-ssh`, and only from `pi-1` (`192.168.10.2`). No shell, no port forwarding. A leaked key
  can shut a node down but do nothing else.
- **A `check` command.** Every connection with a forced-command key runs the script, so without a
  harmless command there's no way to test the key without powering the node off.
- **`systemd-run --on-active=3s` instead of `shutdown -h now`.** UpSnap reports the shutdown as
  failed if the command exits non-zero. If the node started going down while the SSH session was
  still open, `ssh` would exit 255 when the connection dropped. The delay lets the session end
  cleanly first.
- **Key and `known_hosts` read-only in `/ssh`,** with explicit `-i` / `UserKnownHostsFile` and
  `StrictHostKeyChecking=yes`, so nothing depends on root's home inside the container.

### 1. Key and known_hosts on pi-1

The key was generated on `docker-dev-1` on 2026-12-02 and copied to the Pi with the data. To make a
new one:

```bash
# on pi-1
cd ~/docker/upsnap
sudo ssh-keygen -t ed25519 -N '' -C upsnap-shutdown -f ssh/id_ed25519
sudo cat ssh/id_ed25519.pub       # for step 3
```

`known_hosts` is stored **per IP**, so it must list the nodes' VLAN 10 addresses. A host key belongs
to the host, not the address, so the VLAN 40 entries can be reused with only the IP changed. This
trusts no new key, and works while a node is off:

```bash
# on pi-1: from a known_hosts written for 192.168.40.x
sudo sed 's/^192\.168\.40\./192.168.10./' ssh/known_hosts.vlan40 | sudo tee ssh/known_hosts
sudo cat ssh/known_hosts          # 3 lines: 192.168.10.5 / .6 / .7
```

Or scan the nodes (all three must be up; `-q` keeps the `# host:22 SSH-2.0-…` comment lines out of
the file):

```bash
ssh-keyscan -q -t ed25519 192.168.10.5 192.168.10.6 192.168.10.7 | sudo tee ssh/known_hosts
```

TODO: record which of the two built the live file (on 2026-12-19 the scan got no answer from
`192.168.10.7`), and whether `ssh/known_hosts.vlan40` was deleted.

The private key isn't in Infisical. It only lives in `~/docker/upsnap/ssh` on `pi-1` (and in
`/mnt/docker-storage/upsnap/ssh` on `docker-dev-1` until that's cleaned up). To replace it,
generate a new one and swap the `authorized_keys` line. TODO: decide whether to keep a copy in
Infisical.

The container runs as root, so a root-owned key with mode 600 is readable.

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
echo 'restrict,from="192.168.10.2",command="/usr/local/sbin/upsnap-ssh" ssh-ed25519 AAAA...key... upsnap-shutdown' >> /etc/pve/priv/authorized_keys
```

The move to `pi-1` only changed `from=` (it was `192.168.40.10`, `docker-dev-1`):

```bash
# on a Proxmox node
cp /etc/pve/priv/authorized_keys /root/authorized_keys.bak
sed -i 's/from="192.168.40.10",command="\/usr\/local\/sbin\/upsnap-ssh"/from="192.168.10.2",command="\/usr\/local\/sbin\/upsnap-ssh"/' /etc/pve/priv/authorized_keys
grep upsnap-shutdown /etc/pve/priv/authorized_keys      # from="192.168.10.2"
```

If `/root/.ssh/authorized_keys` links to `/etc/pve/priv/authorized_keys`, one edit covers all three
nodes. If it doesn't, change `/root/.ssh/authorized_keys` on each node. TODO: record which one
applies on these nodes.

### 4. Test without shutting down

```bash
# on pi-1
for ip in 192.168.10.5 192.168.10.6 192.168.10.7; do
  docker exec upsnap ssh -i /ssh/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=/ssh/known_hosts \
    -o StrictHostKeyChecking=yes -o ConnectTimeout=5 root@$ip check
done
# expected: ok pvemaster1 / ok pvenode1 / ok pvenode2
```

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
setup worked from `docker-dev-1` (owner, 2026-12-02). TODO: record whether a real shutdown from
UpSnap was tested on each node.

### Before shutting nodes down

- **Quorum.** With two of three nodes off, the Proxmox cluster loses quorum (`/etc/pve` read-only
  on the survivor), and so does Patroni if its members are spread across the nodes. Shut down in a
  planned order.
- **HA.** With the default HA shutdown policy (`conditional`), a power-off stops HA-managed guests
  and other nodes take them over; they aren't frozen. TODO: list which guests are HA-managed.
- **`pvemaster1` is no longer special.** UpSnap runs on `pi-1`, so shutting `pvemaster1` down
  doesn't stop UpSnap, and UpSnap can wake it again.

## Migration to pi-1

Done 2026-12-19, from the Dokploy app `Upsnap` on `docker-dev-1` (VLAN 40). The order, kept so it
can be repeated or rolled back. Wake from the old app stops working at the switch step.

1. **Stop the old app** (Dokploy → `Upsnap` → Stop) and pack its data on `docker-dev-1`:

    ```bash
    sudo tar -C /mnt/docker-storage/upsnap -czpf /tmp/upsnap.tgz data ssh
    ```

2. **Copy to the Pi** through the workstation, and unpack:

    ```bash
    # on pi-1
    mkdir -p ~/docker/upsnap && cd ~/docker/upsnap
    sudo tar -xzpf /tmp/upsnap.tgz -C ~/docker/upsnap
    sudo chmod 600 ssh/id_ed25519
    sudo mv ssh/known_hosts ssh/known_hosts.vlan40    # rebuilt for VLAN 10 in Shutdown step 1
    rm /tmp/upsnap.tgz                                # contains the private key: delete every copy
    ```

3. **Onboard NICs to VLAN 10:**
    - MikroTik: `ether8` tagged on VLAN 10 (keep the existing list, see
      [switch port map](../inventory/hardware.md#switch-port-map)).
    - SODOLA: port 8 Trunk vlan `1,10,40`; ports 1–3 Access VLAN 10.
4. **SSH:** rebuild `known_hosts` for the VLAN 10 IPs ([Shutdown step 1](#1-key-and-known_hosts-on-pi-1)),
   change `from=` to `192.168.10.2` ([step 3](#3-authorize-the-key)), run the
   [`check` test](#4-test-without-shutting-down).
5. **Start** on the Pi and add the Traefik route ([Deploy](#deploy)).
6. **DNS:** Technitium A record `upsnap.home.capilabs.dev`: `192.168.40.10` → `192.168.10.2`.
7. **Devices:** change the three IPs in UpSnap to `192.168.10.5`–`.7` ([Devices](#devices)).
8. **Test a wake** ([Test a wake](#test-a-wake)).
9. **Clean up** once it works:

    ```bash
    # on docker-dev-1
    sudo rm /etc/dokploy/traefik/dynamic/upsnap.yml
    sudo rm -rf /mnt/docker-storage/upsnap               # after a while, it's the backup
    ```

    Delete the `Upsnap` app in Dokploy. In the repo, the old files
    (`dokploy/compose-files/projects/homelab/upsnap/`, `dokploy/traefik/dynamic/upsnap.yml`) are
    **kept as a backup** and marked retired in their headers; don't deploy them.
    Optional: take VLAN 40 off SODOLA port 8 and `ether8` (nothing else on the SODOLA uses it).

**Rollback:** SODOLA ports 1–3 back to Access VLAN 40;
`cp /root/authorized_keys.bak /etc/pve/priv/authorized_keys` on a node; `docker compose down` on
the Pi; Technitium record back to `192.168.40.10`; start `Upsnap` in Dokploy. The old app still has
its own copy of the data with the `192.168.40.x` device IPs.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Scan finds nothing / no MACs | Scan range is on another VLAN | Add devices manually, see [Devices](#devices) |
| MikroTik `/tool wol` wakes the node, UpSnap doesn't | Device IP isn't on the onboard NICs' VLAN, so the broadcast goes elsewhere | Use the node's VLAN 10 IP in UpSnap; check SODOLA ports 1–3 are access VLAN 10 and `ether8` / port 8 carry VLAN 10 |
| `Identity file /ssh/id_ed25519 not accessible` + `No ED25519 host key is known` | `/ssh` is empty in the container | `docker inspect upsnap --format '{{range .Mounts}}{{.Source}} -> {{.Destination}}{{"\n"}}{{end}}'`; check `~/docker/upsnap/ssh` |
| `No ED25519 host key is known` only | `known_hosts` has no line for that IP (stored per IP: VLAN 40 lines don't match VLAN 10) | Rebuild it, [step 1](#1-key-and-known_hosts-on-pi-1) |
| `Permission denied (publickey)` | Key line missing from the node's `authorized_keys`, or `from=` isn't `192.168.10.2` | [Step 3](#3-authorize-the-key) |
| NAS: `check` prints `/bin/bash: line 1: check: command not found` | UGOS's `ForceCommand` overrides the key's `command=` | [NAS → step 4](../platforms/nas.md#step-4-override-ugoss-forcecommand-for-upsnap) |
| UpSnap: `<name> not offline after N seconds` | Node still pingable at the shutdown timeout (stopping guests takes long) | Raise **Shutdown timeout**; the node usually finishes on its own |
| 404 on `upsnap.home…` | `upsnap.yml` not in `~/docker/traefik/config/dynamic/`, or `UPSNAP_LISTEN` and the file's URL differ | Check the router API (see [Deploy](#deploy)), compare the two addresses |
| Self-signed certificate on `upsnap.home…` | Traefik has no working cert resolver, or the cert is still being issued (60 s delay) | `sudo grep -iE 'acme|resolver' ~/docker/traefik/logs/traefik.log`, see [pi-1 → Traefik](../platforms/pi-1.md#traefik) |
| `Your kernel does not support memory limit capabilities` on `up` | Memory cgroup off on Raspberry Pi OS | Harmless; see [pi-1 → Docker](../platforms/pi-1.md#docker) |
