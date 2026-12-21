# Raspberry Pi 5 management node (`pi-1`)

A small always-on node outside the Proxmox cluster. It keeps DNS, remote access, UPS
shutdown and monitoring running while the Proxmox nodes are down.

!!! note "Status (2026-12-18)"
    Hardware, OS, NVMe boot, network, Raspberry Pi Connect and cooling are done and checked on
    the device. On 2026-12-18 the Pi moved to VLAN 10 (MikroTik `ether7`), first on
    `192.168.10.4`, then the same day to `192.168.10.2`, swapped with LXC 108 (now `.4`), see
    [Network](#network). Technitium is installed and has been the cluster **Primary** since
    2026-12-18. Docker and [Traefik](#traefik) run since 2026-12-18.
    [UpSnap](#upsnap) moved here from `docker-dev-1` on 2026-12-19. [Dockge](#dockge),
    [Beszel](#beszel), [Dozzle](#dozzle) and [Tailscale](#tailscale) run since 2026-12-20. NUT,
    Uptime Kuma and the Technitium backups are deferred (2026-12-20). See [next steps](#next-steps).

## Purpose

```mermaid
flowchart LR
    subgraph pi[pi-1 · 192.168.10.2 · VLAN 10]
        dns[Technitium DNS<br/>cluster Primary]
        ts[Tailscale<br/>subnet router]
        nut[NUT<br/>UPS shutdown]
        kuma[Uptime Kuma<br/>Slack alerts]
        upsnap[UpSnap<br/>Wake-on-LAN]
    end
    dns == cluster sync ==> s[Secondaries<br/>.3 LXC 108 · .4 LXC 101]
    ts -.-> lan[LAN / VLANs]
    nut -.-> ups[Forza BT-601 UPS]
    nut -.shutdown.-> pve[Proxmox nodes]
    kuma -.checks.-> pve
    upsnap == wake / shutdown ==> pve
```

Technitium, UpSnap and Tailscale are running. NUT and Uptime Kuma are deferred.

- **DNS:** the Technitium cluster **Primary** since 2026-12-18, on `192.168.10.2` (the address
  every client uses first), so name resolution and zone edits survive a full Proxmox outage. The
  Secondaries are LXC 108 (`192.168.10.3`) and LXC 101 (`192.168.10.4`), on Proxmox. See
  [DNS migration](#dns-migration) and [Technitium DNS (LXC)](../services/technitium-dns-lxc.md).
- **Remote access:** a [Tailscale](#tailscale) subnet router that keeps working when the cluster
  is off, installed 2026-12-20 (see [subnet routes](../inventory/ip-plan.md#subnet-routes)).
- **UPS:** NUT client or server for UPS-triggered shutdowns of the Proxmox nodes. TODO:
  check whether the Forza BT-601 has a USB data port NUT supports.
- **Monitoring:** Uptime Kuma, outside the cluster so it can report the cluster being down.
  [Beszel](#beszel) (its own hub, separate from the Swarm one) runs here since 2026-12-20 for the
  Pi's own CPU, memory, disk and container stats.
- **Wake-on-LAN:** [UpSnap](../services/upsnap.md) since 2026-12-19, so every Proxmox node can be
  woken (and shut down) while the cluster is off. See [UpSnap](#upsnap).

## Hardware

| Item | Detail |
|---|---|
| Board | Raspberry Pi 5 rev 1.1, 8 GB (RasTech Raspberry Pi 5 8 GB kit: board, Active Cooler, ABS case, screwdriver) |
| HAT | GeeekPi P33 M.2 NVMe M-Key PoE+ HAT, kit with the official Pi 5 Active Cooler and an aluminium case (takes 2230/2242/2260/2280) |
| Case | GeeekPi aluminium case from the P33 kit. TODO: confirm; the RasTech ABS case from the Pi kit should be the spare |
| Storage (boot) | ADATA LEGEND 710 NVMe, 238.5 GB, on the P33. It's not a registered HAT+, so `PCIE_PROBE=1` is required (see [NVMe boot](#nvme-boot)) |
| Storage (extra) | microSD, about 238 GB, ext4, mounted at `/mnt/sdcard`, backups only |
| Cooling | Pi 5 Active Cooler with PWM fan. One came with each kit. TODO: confirm which one is installed |
| Power | CanaKit 45 W USB-C PD supply with PiSwitch (inline on/off switch). Measured 5.18 V on the 5 V rail, `get_throttled` = `0x0` |
| Network | Wired Ethernet, `eth0`, MAC `98:fe:54:19:79:69`, on MikroTik `ether7` (access VLAN 10) |

!!! warning "Power"
    The node is powered over USB-C. The P33 HAT also supports 802.3at PoE+, but **never connect
    USB-C power and PoE at the same time**.

!!! note "PiSwitch"
    Shut down with `sudo shutdown -h now` and wait for the LED and fan to stop before using the
    switch or unplugging. Cutting power while it runs risks filesystem corruption.

## Operating system

| Setting | Value |
|---|---|
| OS | Raspberry Pi OS 13 (Trixie), 64-bit (aarch64), **with desktop** |
| Hostname | `pi-1` |
| Admin user | `carlosp` |
| Timezone | `America/Bogota` |

The desktop image is used so Raspberry Pi Connect can offer screen sharing. The image was
written to the NVMe with Raspberry Pi Imager, with SSH and the user preconfigured.

## NVMe boot

The bootloader configuration lives in the Pi's EEPROM, so it survives reflashing the drive.

```bash
sudo rpi-eeprom-update -a
sudo rpi-eeprom-config --edit
```

```ini
BOOT_ORDER=0xf416
PCIE_PROBE=1
```

- `BOOT_ORDER=0xf416` is read right to left: NVMe (`6`), SD card (`1`), USB (`4`), then retry (`f`).
- `PCIE_PROBE=1` is needed because the P33 isn't an official HAT+.

Check after boot:

```bash
findmnt /                              # expect /dev/nvme0n1p2
lsblk
sudo dmesg | grep -iE "nvme|pcie|error"
```

The ADATA LEGEND 710 was detected cleanly at the default PCIe Gen 2 with no errors. Don't force
Gen 3. Bootloader is up to date (release `default`, 2026-12-02).

## Network

Moved from VLAN 1 (`192.168.1.89`) to VLAN 10 (MGMT) on 2026-12-18. VLAN 10 is where the other
DNS servers live, and it's already on the Tailscale [subnet routes](../inventory/ip-plan.md#subnet-routes).

| Setting | Value |
|---|---|
| Interface | `eth0`, MAC `98:fe:54:19:79:69` |
| Switch port | MikroTik `ether7`, access port on VLAN 10 (see [switch port map](../inventory/hardware.md#switch-port-map)) |
| VLAN / subnet | VLAN 10, `192.168.10.0/24`, untagged on the Pi side |
| IP address | `192.168.10.2/24`, static, set on the Pi (was `192.168.10.4` until 2026-12-18, see [Changing the IP](#changing-the-ip)) |
| Gateway | `192.168.10.1` (MikroTik `vlan-10`) |
| DNS | `1.1.1.1`, `8.8.8.8` (keep as fallback after Technitium is installed) |
| NetworkManager profiles | `eth0-vlan10` (active). `Wired connection 1` is the old VLAN 1 profile (`192.168.1.89`, gateway `192.168.1.1`), kept as a fallback |

```mermaid
flowchart LR
    pi[pi-1 · eth0<br/>192.168.10.2<br/>untagged] -- cable --> e7[MikroTik ether7<br/>PVID 10 · untagged VLAN 10]
    e7 --> gw[vlan-10<br/>192.168.10.1]
    gw --> other[VLANs 1/20/30/40<br/>internet]
```

- With public resolvers, `*.home.capilabs.dev` resolves to Cloudflare, not Traefik (see
  [gotchas](../gotchas.md#proxmox-storage-network)). Use Technitium for anything that calls a
  homelab hostname.

### Switch port (MikroTik `ether7`)

An access port: the Pi sends and receives plain, untagged frames. `pvid=10` puts the frames that
come in into VLAN 10; the untagged entry on VLAN 10 strips the tag on the way out to the Pi.

```
/interface bridge vlan print where vlan-ids=10
/interface bridge port set [find interface=ether7] pvid=10 frame-types=admit-only-untagged-and-priority-tagged
/interface bridge vlan set [find vlan-ids=10] untagged=ether7
/interface ethernet set ether7 comment="pi-1 (Raspberry Pi 5) - access VLAN 10"
```

`set untagged=` replaces the list: check the first command's output and keep any port already on it.
RouterOS also adds a dynamic untagged entry for a port's PVID, so the static one mostly makes the
config visible.

Check the Pi is the device on that port (the `E` entry on VID 10; the `L` entries are the switch's
own MAC):

```
/interface bridge port print where pvid=10
/interface bridge host print where on-interface=ether7
```

```bash
ip link show eth0 | awk '/ether/ {print $2}'    # on the Pi: 98:fe:54:19:79:69
```

### NetworkManager profiles

One device can have several profiles, but only one is active at a time: bringing one up takes the
other down. Create the VLAN 10 profile without autoconnect:

```bash
sudo nmcli con add type ethernet ifname eth0 con-name eth0-vlan10 \
  autoconnect no \
  ipv4.method manual ipv4.addresses 192.168.10.2/24 \
  ipv4.gateway 192.168.10.1 ipv4.dns "1.1.1.1 8.8.8.8"
```

Switch to it with a timed rollback, then change the switch port **straight away**. Until both
sides are on VLAN 10 the Pi is unreachable:

```bash
sudo systemd-run --on-active=300 --unit=netrevert nmcli con up "Wired connection 1"
sudo nmcli con up eth0-vlan10
# set ether7 to VLAN 10 on the MikroTik (above), reconnect via 192.168.10.2, then:
sudo systemctl stop netrevert.timer
```

Make it the profile used at boot:

```bash
sudo nmcli con mod eth0-vlan10 connection.autoconnect yes connection.autoconnect-priority 10
sudo nmcli con mod "Wired connection 1" connection.autoconnect no
nmcli -f NAME,AUTOCONNECT,AUTOCONNECT-PRIORITY,DEVICE con show
```

Go back to VLAN 1 (also set `ether7` back to `pvid=1 frame-types=admit-all` and remove it from
VLAN 10's untagged list):

```bash
sudo nmcli con mod "Wired connection 1" connection.autoconnect yes
sudo nmcli con mod eth0-vlan10 connection.autoconnect no
sudo nmcli con up "Wired connection 1"
```

!!! tip "Avoid locking yourself out"
    - The rollback timer only undoes the Pi's side. If it fires after the switch port is already
      on VLAN 10, the Pi is cut off again: undo the switch side too.
    - Make the MikroTik change in Safe Mode (Ctrl+X in the terminal), so it rolls back if your
      session to the switch drops.
    - Check the cable is in the port you configured (`/interface bridge host print where
      on-interface=ether7`). On 2026-12-18 the Pi was in the wrong port, so nothing answered.

### Changing the IP

On 2026-12-18 the Pi moved from `192.168.10.4` to `192.168.10.2`, swapped with LXC 108
(Technitium). Neither can take the other's address while it's in use, so it went in three
moves: LXC 108 `.2` → `.50` (temporary), Pi `.4` → `.2`, LXC 108 `.50` → `.4`. Later the same
day LXC 108 ended up on `.3` and LXC 101 on `.4` (see [DNS migration](#dns-migration)).

On the Pi, over SSH. Check the new address is free (no replies expected):

```bash
ping -c2 -W1 192.168.10.2
sudo arping -c2 -I eth0 192.168.10.2
```

Arm a rollback to the old address in 5 minutes, then change it. The SSH session drops:

```bash
sudo systemd-run --on-active=300 --unit=iprevert sh -c 'nmcli con mod eth0-vlan10 ipv4.addresses 192.168.10.4/24 && nmcli con up eth0-vlan10'
sudo nmcli con mod eth0-vlan10 ipv4.addresses 192.168.10.2/24 && sudo nmcli con up eth0-vlan10
```

From the workstation, drop the old host key for that IP (it belonged to LXC 108) and reconnect:

```bash
ssh-keygen -R 192.168.10.2
ssh carlosp@192.168.10.2
```

On the Pi, cancel the rollback and check:

```bash
sudo systemctl stop iprevert.timer
ip -4 addr show eth0 && ip route && ping -c2 192.168.10.1
```

On the Proxmox node, move LXC 108. Copy its current `net0` and change only `ip=`:

```bash
pct config 108 | grep net0
pct set 108 --net0 name=eth0,bridge=vmbr1,ip=192.168.10.4/24,gw=192.168.10.1,tag=10,firewall=0
```

TODO: confirm the exact `net0` options LXC 108 had, and whether it needed `pct reboot 108`.
A Technitium cluster node's IP is stored in the cluster, so after changing it also run
**Edit Node** on that node (Administration → Cluster → self node), see
[DNS migration](#dns-migration).

### Recovery

- If the Pi becomes unreachable after a network change, connect a monitor and keyboard and run
  `sudo nmcli con up "Wired connection 1"` (or fix the profile with `nmcli`).
- Raspberry Pi Connect doesn't help when the Pi has no working gateway: it needs Raspberry Pi's
  cloud service.
- A reboot brings up whichever profile has `autoconnect yes`. Power-cycle with the PiSwitch only as
  a last resort.
- Editing the NetworkManager profile from Windows through WSL (`wsl --mount`) didn't work: the
  USB card reader is reported as removable media. Reflashing, a Linux machine or a local console
  are more reliable.

## Remote access

- **SSH** with a key.
- **Raspberry Pi Connect** (`rpi-connect`) for a remote shell and screen sharing. Screen sharing
  needs the desktop session running (autologin) and the full `rpi-connect` package, not
  `rpi-connect-lite`.

```bash
rpi-connect on
loginctl enable-linger
rpi-connect signin
rpi-connect status
```

Status checked: signed in, screen sharing and remote shell both allowed.

Connect depends on Raspberry Pi's cloud service and on a working gateway and DNS, so it's a
convenience, not the main access path. [Tailscale](#tailscale) (since 2026-12-20) is the primary
path. SSH also works over the Tailscale subnet route `192.168.10.0/24`.

### Tailscale

Installed on the Pi on 2026-12-20, so remote access keeps working while the Proxmox nodes are off
(until then only the Proxmox nodes were subnet routers).

```bash
# on pi-1: check
tailscale status
tailscale debug prefs | grep -A5 AdvertiseRoutes
```

## Cooling

The fan is temperature controlled and off at idle. Checked under a short stress test:

| State | Observation |
|---|---|
| Idle | 38.4 °C, fan off (0 RPM) |
| About 54 °C | step 1, about 1077 RPM |
| About 61 °C | step 2, about 3505 RPM |

```bash
vcgencmd measure_temp
cat /sys/class/thermal/cooling_device0/cur_state
cat /sys/devices/platform/cooling_fan/hwmon/hwmon*/fan1_input
vcgencmd get_throttled        # 0x0 = no throttling or undervoltage
```

Optional, to start the fan earlier in a warm room, add to `/boot/firmware/config.txt`:

```ini
dtparam=fan_temp0=40000
dtparam=fan_temp0_speed=75
```

## Extra storage (microSD)

The microSD is a single ext4 partition labelled `sdcard`, mounted at `/mnt/sdcard`. It's for
backups and non-critical files only, not logs, databases or container volumes.

```bash
sudo blkid /dev/mmcblk0p1
sudo mkdir -p /mnt/sdcard
echo 'UUID=19fc31fa-95e2-4562-a91c-57d97b7b2c20  /mnt/sdcard  ext4  defaults,noatime,nofail  0  2' | sudo tee -a /etc/fstab
sudo systemctl daemon-reload
sudo mount -a
```

`nofail` lets the Pi boot with the card removed. Unmount before removing it:
`sudo umount /mnt/sdcard`.

!!! note "No recovery card"
    There is no recovery SD card. If the NVMe fails to boot, flash a card from a PC with
    Raspberry Pi Imager.

## Maintenance

```bash
sudo apt update && sudo apt full-upgrade -y
sudo rpi-eeprom-update -a
sudo apt install -y unattended-upgrades
sudo timedatectl set-timezone America/Bogota
```

## DNS migration

!!! success "Done 2026-12-18"
    `pi-1` (`192.168.10.2`) is the cluster **Primary**. Secondaries: LXC 108 on `192.168.10.3`
    (`dns2`) and LXC 101 on `192.168.10.4` (`dns3`). All three answer DNS and serve the console
    on `:5380` (checked 2026-12-18). The steps below are the plan as written; TODO: note what was
    done differently (how LXC 108 got to `.3`, where LXC 101 came from, and the step 5 TODOs).


Goal: `pi-1` becomes the Technitium cluster Primary and the first resolver clients use. Technitium
clustering can move the Primary role: join the new node as a Secondary, then use
**Promote To Primary** on it (Administration → Cluster, the node's own menu). Promotion removes the
old Primary from the cluster. Source:
[Technitium blog, clustering](https://blog.technitium.com/2025/11/understanding-clustering-and-how-to.html).

```mermaid
flowchart LR
    z[Swap IPs<br/>pi-1 .2 · LXC 108 .4<br/>done 2026-12-18] --> a[Back up LXC 108<br/>+ vzdump 108]
    a --> b[Same Technitium<br/>version on all nodes]
    b --> c[Install on pi-1]
    c --> d[Join as Secondary]
    d --> e[Promote To Primary]
    e --> g[LXC 108: rejoin<br/>or remove]
```

0. **Done 2026-12-18:** swap the IPs so the Pi has `192.168.10.2`, the address clients already
   use first (see [Changing the IP](#changing-the-ip)). LXC 108 moved to `192.168.10.4` through a
   temporary `.50`. Because of this, DHCP, the Proxmox nodes, Tailscale split DNS and Traefik
   don't need re-pointing after the promotion.
1. Back up the current Primary (API backup, see
   [Technitium DNS (LXC)](../services/technitium-dns-lxc.md#migrating-rebuilding-a-server))
   and snapshot LXC 108:

    ```bash
    vzdump 108 --storage backups_nas --mode snapshot
    ```

2. Upgrade LXC 108 and `192.168.10.3` so every node runs the same version:

    ```bash
    pct exec 108 -- bash -c 'curl -sSfL https://download.technitium.com/dns/install.sh | bash'
    ```

3. Install Technitium on the Pi. TODO: confirm the installer supports arm64 on Trixie.

    ```bash
    curl -sSfL https://download.technitium.com/dns/install.sh | sudo bash
    systemctl status dns
    dig @127.0.0.1 example.com +short
    ```

4. Join the cluster from the Pi's console (`http://192.168.10.2:5380`): Administration → Cluster
   → Join, Primary URL `https://192.168.10.4:53443/` (LXC 108), a Primary admin login, "Ignore Certificate
   Validation Errors" while the cluster uses its self-signed certificate. Joining overwrites the
   Pi's settings. The node name must be a subdomain of the cluster domain.
5. Promote the Pi (its own node menu → **Promote To Primary**). TODO: check whether this works
   with LXC 108 still running (otherwise `pct stop 108` first), and whether `192.168.10.3` follows
   the new Primary by itself (otherwise *Edit Node* on it).
6. Nothing to re-point: clients already use `192.168.10.2` first. (The Traefik failover in
   `dokploy/traefik/dynamic/technitium.yml` was by IP too; since 2026-12-19 it no longer
   includes the Pi, see [Technitium DNS (LXC)](../services/technitium-dns-lxc.md#web-console-through-traefik).)
   Check that `192.168.10.2` answers:

    ```bash
    dig @192.168.10.2 example.com +short
    ```
7. LXC 108: rejoin it as a Secondary (its config gets overwritten), or destroy it once the new
   setup has run for a few days.
8. Test: stop the Proxmox side (or `pct stop 108`) and check lookups and the
   `dns.home.capilabs.dev` console still work.

## Docker

Installed with Docker's script (Engine, CLI, Compose plugin), `carlosp` in the `docker` group.
TODO: confirm these are the exact commands that were run.

```bash
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker $USER          # log out and back in
sudo systemctl enable --now docker
docker run --rm hello-world
```

**Memory limits don't apply.** Raspberry Pi OS boots with the memory cgroup off, so a compose
`memory:` limit prints `Your kernel does not support memory limit capabilities or the cgroup is not
mounted. Limitation discarded.` and the container runs without it (CPU limits still work). Seen
with [UpSnap](#upsnap) on 2026-12-19. To turn it on (needs a reboot; DNS clients fall back to `.3`
and `.4` meanwhile):

```bash
cat /sys/fs/cgroup/cgroup.controllers            # no "memory" = off
sudo cp /boot/firmware/cmdline.txt /boot/firmware/cmdline.txt.bak
sudo sed -i '1 s/$/ cgroup_enable=memory/' /boot/firmware/cmdline.txt
cat /boot/firmware/cmdline.txt                   # still ONE line
sudo reboot
```

After it, recreate containers with a limit
(`docker compose up -d --force-recreate`) and check `docker inspect <name> --format '{{.HostConfig.Memory}}'`.

## Traefik

Reverse proxy for services on the Pi, set up 2026-12-18. A plain Docker Compose stack, not
Dokploy. The static config and compose file live only on the Pi, not in this repo. Dynamic route
files written in this repo are under `pi-1/docker/traefik/config/dynamic/` (so far `upsnap.yml`).

| Item | Detail |
|---|---|
| Folder | `~/docker/traefik/` on `pi-1` |
| Image | `traefik:v3.6.25`, the same version as `dokploy-traefik` on `docker-dev-1` |
| Ports | 80, 443 (tcp+udp, HTTP/3), 8080 (dashboard, LAN / Tailscale only) |
| Docker network | `proxy`, external: `docker network create proxy` once |
| Certificates | `cloudflare` certresolver, DNS challenge, `CF_DNS_API_TOKEN` in `~/docker/traefik/.env`. TODO: Infisical path of the token |
| Dashboard | `https://traefik-pi.home.capilabs.dev` (Technitium A record → `192.168.10.2`), `http://192.168.10.2:8080/dashboard/` |
| API | `http://192.168.10.2:8080/api/http/routers/<name>@file` (router status and errors) |
| Logs | `~/docker/traefik/logs/traefik.log` (`log.filePath: /var/log/traefik/traefik.log`, level `INFO`). **Not** in `docker compose logs`, which stays empty |
| File routes | `config/dynamic/` in the repo copy (`pi-1/docker/traefik/config/dynamic/`): `middlewares.yml` (`secure-headers`), `dashboard.yml`, `upsnap.yml` ([UpSnap](#upsnap)), `technitium.yml` (`dns`, `dns1`–`dns3` consoles), `kvm.yml` (`kvm-local`) |

```
~/docker/traefik/
├── docker-compose.yml
├── .env                    # CF_DNS_API_TOKEN (chmod 600)
├── config/
│   ├── traefik.yml         # static: entrypoints, providers, certresolver, logs
│   └── dynamic/            # file provider, reloads on save
│       ├── middlewares.yml # secure-headers
│       ├── dashboard.yml   # traefik-pi.home.capilabs.dev -> api@internal
│       └── upsnap.yml      # upsnap.home.capilabs.dev -> 192.168.10.2:8090 (from the repo)
├── certs/acme.json         # chmod 600
└── logs/                   # traefik.log, access.log
```

The static config copies Dokploy's Traefik on `docker-dev-1`: the same entrypoints (`web`,
`websecure` with HTTP/3) and the same `cloudflare` resolver. Labels and file-provider routes written
for `docker-dev-1` work here; only the Docker network differs (`proxy`, not `dokploy-network`).
TODO: diff against the live `/etc/dokploy/traefik/traefik.yml` on `docker-dev-1`, which isn't in the repo.

The resolver part of `config/traefik.yml`:

```yaml
certificatesResolvers:
  cloudflare:
    acme:
      storage: /certs/acme.json
      dnsChallenge:
        provider: cloudflare
        resolvers:
          - "1.1.1.1:53"
          - "1.0.0.1:53"
        propagation:
          delayBeforeChecks: 60s
          disableChecks: true
```

`storage` must be an absolute path **inside the container** on a mounted volume (`./certs` →
`/certs`). On 2026-12-19 every route on the Pi (`dashboard`, `technitium-*`, `kvm-local`,
`upsnap-local`) served Traefik's self-signed default certificate, because the resolvers pointed at
files that didn't exist in the container:

```
ERR The ACME resolve is skipped ... open /config/certs/acme.json: no such file or directory resolver=cloudflare
ERR Router uses a nonexistent certificate resolver certificateResolver=cloudflare routerName=upsnap-local@file
```

After the path was fixed the `cloudflare` resolver issued `upsnap.home.capilabs.dev` within a
minute. The repo copy of `config/traefik.yml` has `storage: /certs/acme.json` (`./certs` is
mounted at `/certs`).

`config/traefik.yml` also had a second resolver, `letsencrypt` (HTTP-01 on `web`, copied from
Dokploy's config), referenced on line 18 as `certResolver: letsencrypt`. Its
storage file doesn't exist either, so it logs `The ACME resolve is skipped ... resolver=letsencrypt`
and `HTTP challenge is not enabled ... acme-http@internal`. It can't work for `home.capilabs.dev`
names anyway: HTTP-01 needs Let's Encrypt to reach the Pi on port 80 from the internet. The plan is
to set line 18 to `cloudflare` and delete the `letsencrypt` block:

```bash
cd ~/docker/traefik
cp config/traefik.yml config/traefik.yml.bak
grep -rn 'letsencrypt' config/                                     # only traefik.yml
sed -i '18s/certResolver: letsencrypt/certResolver: cloudflare/' config/traefik.yml
nano +31 config/traefik.yml                                        # delete the letsencrypt: block
docker compose restart traefik
sleep 10 && sudo tail -20 logs/traefik.log | grep -E 'ERR|WRN'     # expect nothing
```

Both resolvers use Let's Encrypt as the CA; they only differ in
the challenge (`cloudflare` = DNS-01, works for LAN-only names; `letsencrypt` = HTTP-01, needs
port 80 open from the internet).

Check the resolvers and the certificates:

```bash
sudo grep -iE 'acme|resolver|certificate' ~/docker/traefik/logs/traefik.log | tail -20
for h in upsnap traefik-pi dns kvm; do
  printf '%-12s ' $h
  echo | openssl s_client -connect 192.168.10.2:443 -servername $h.home.capilabs.dev 2>/dev/null \
    | openssl x509 -noout -issuer 2>/dev/null || echo "no cert"
done                                                               # all Let's Encrypt
```

`disableChecks` is required: without it the first certificate failed with
`recursive nameservers: NS 1.1.1.1:53 did not return the expected TXT record` (see
[gotchas](../gotchas.md#raspberry-pi)). Let's Encrypt validates against Cloudflare's nameservers,
so Traefik's own pre-check isn't needed.

App labels follow the [local-only pattern](dokploy-swarm.md#traefik-labels) with the Pi's network,
plus a Technitium A record for the app's name → `192.168.10.2`:

```yaml
labels:
  - traefik.enable=true
  - traefik.docker.network=proxy
  - traefik.http.routers.<name>-local.rule=Host(`<name>.home.capilabs.dev`)
  - traefik.http.routers.<name>-local.entrypoints=websecure
  - traefik.http.routers.<name>-local.tls.certresolver=cloudflare
  - traefik.http.routers.<name>-local.service=<name>
  - traefik.http.services.<name>.loadbalancer.server.port=<port>
networks:
  proxy:
    external: true
```

| You edit | Then |
|---|---|
| `config/dynamic/*.yml` | nothing, it reloads |
| `config/traefik.yml` | `docker compose restart traefik` |
| `docker-compose.yml` or `.env` | `docker compose up -d` |

A host-network container (like [UpSnap](#upsnap)) isn't on `proxy`, so labels can't reach it. Use a
file route in `config/dynamic/` pointing at `http://192.168.10.2:<port>` instead.

Check from the Pi. The Pi's own DNS is public (`1.1.1.1`, `8.8.8.8`), so `home.capilabs.dev` names
resolve to Cloudflare there: force the address. `curl -I` gets `405` from the dashboard (no `HEAD`);
use a `GET`:

```bash
curl -sS -L -o /dev/null -w '%{http_code}\n' \
  --resolve traefik-pi.home.capilabs.dev:443:192.168.10.2 \
  https://traefik-pi.home.capilabs.dev/dashboard/        # 200
echo | openssl s_client -connect 192.168.10.2:443 -servername traefik-pi.home.capilabs.dev 2>/dev/null \
  | openssl x509 -noout -issuer -dates                    # Let's Encrypt
```

## UpSnap

[UpSnap](../services/upsnap.md) (Wake-on-LAN and SSH shutdown for the Proxmox nodes) runs here
since 2026-12-19, moved from Dokploy on `docker-dev-1`, so it keeps working while the cluster is
off and can wake `pvemaster1` too.

| Item | Detail |
|---|---|
| Folder | `~/docker/upsnap/` (`compose.yml`, `.env`, `data/`, `ssh/`), from `pi-1/docker/upsnap/` in the repo |
| Network | `network_mode: host`, `192.168.10.2:8090` |
| URL | `https://upsnap.home.capilabs.dev`, route `config/dynamic/upsnap.yml` in Traefik |
| Wake path | broadcast `192.168.10.255` → MikroTik `ether7` → `ether8` → SODOLA ports 1–3 (access VLAN 10) |

## Dockge

[Dockge](../services/dockge.md) is the web UI for the stacks in `~/docker/`. Deployed 2026-12-20,
version `1.5.0`. Chosen over Dokploy, which would add Postgres, Redis, Swarm and a
second Traefik on 80/443 to the DNS server (see [why](../services/dockge.md#why-dockge-not-dokploy)).

| Item | Detail |
|---|---|
| Folder | `~/docker/dockge/` (`compose.yml`, `.env`, `data/`), from `pi-1/docker/dockge/` in the repo |
| Stacks dir | `/home/carlosp/docker`, mounted at the same path in the container |
| URL | `https://dockge.home.capilabs.dev` (Traefik labels); fallback `ssh -L 5001:127.0.0.1:5001 carlosp@192.168.10.2` |

Edits made in the UI change only the Pi's copy: copy them back to `pi-1/docker/<stack>/` and commit.

## Beszel

A separate [Beszel](../services/beszel.md) hub and agent for the Pi, deployed 2026-12-20. It's
independent of the Swarm Beszel (`beszel.home.capilabs.dev`): its own hub, data, users and alerts,
so the Pi's dashboard and alerts keep working while the cluster is off. Login is Beszel's own,
not authentik (authentik runs on the cluster).

| Item | Detail |
|---|---|
| Folder | `~/docker/beszel/` (`compose.yml`, `.env`, `hub_data/`, `agent_data/`, `socket/`), from `pi-1/docker/beszel/` in the repo |
| Version | `henrygd/beszel:0.19.0`, `henrygd/beszel-agent:0.19.0-alpine` (same version as the Swarm Beszel; keep hub and agent equal). The agent uses the `-alpine` variant because only it includes `smartctl` for S.M.A.R.T. |
| URL | `https://beszel-pi.home.capilabs.dev` (Traefik labels, router `beszel-pi-local`) |
| Fallback | `ssh -L 8091:127.0.0.1:8091 carlosp@192.168.10.2`, then `http://localhost:8091` |
| Hub ↔ agent | System `pi-1`, host `/beszel_socket/beszel.sock` (unix socket in `./socket`); the agent also connects to the hub on `127.0.0.1:8091`. Nothing listens on the LAN (`192.168.10.2:8090` is UpSnap) |
| Agent | host network (real NIC stats), `docker.sock` read-only for per-container stats |
| Disks | root (NVMe) and `sdcard` (`/mnt/sdcard/.beszel` → `/extra-filesystems/sdcard`) |
| Login | Beszel's own admin user; password is the owner's usual homelab admin password (not written here) |
| Secrets | Agent `KEY`/`TOKEN` in `~/docker/beszel/.env` (chmod 600) on the Pi, token in `infisical:/homelab/beszel-pi/agent-token` |
| Alerts | Hub → Settings → Notifications |

```mermaid
flowchart LR
    user[Browser<br/>LAN / Tailscale] -->|beszel-pi.home.capilabs.dev| traefik[Traefik<br/>pi-1]
    traefik -->|proxy network :8090| hub[beszel-hub]
    hub -->|unix socket ./socket| agent[beszel-agent<br/>host network]
    agent -.->|WebSocket 127.0.0.1:8091| hub
    agent -->|docker.sock ro| docker[Docker Engine]
```

**NVMe health (S.M.A.R.T.)** shows in the hub since 2026-12-20. It needs three things on the agent
(see [Beszel: S.M.A.R.T. data](https://beszel.dev/guide/smart-data)):

- the `-alpine` image: the default `henrygd/beszel-agent` image has no `smartctl`, and the list
  stays empty with no error in the log;
- the controller device `/dev/nvme0` (not a partition). Some drives only answer on the namespace:
  map `/dev/nvme0n1:/dev/nvme0` then;
- `cap_add: SYS_RAWIO, SYS_ADMIN`.

```bash
# on pi-1: check from inside the agent
docker exec beszel-agent smartctl --version | head -1   # 7.0 or newer
docker exec beszel-agent smartctl --scan
docker exec beszel-agent smartctl -H /dev/nvme0         # PASSED
```

Update hub and agent together (change both tags in `pi-1/docker/beszel/compose.yml`, commit, then):

```bash
# on pi-1: same tags as in the repo
cd ~/docker/beszel
sed -i 's|:0.19.0|:<new>|g' compose.yml
docker compose pull && docker compose up -d
```

## Dozzle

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

## Next steps

1. ~~Soak test: a few cold boots, then check `dmesg` for NVMe errors.~~ Done 2026-12-20.
2. ~~Confirm the network checks in [Network](#network).~~ Done 2026-12-20.
3. ~~[DNS migration](#dns-migration): install Technitium, join the cluster, promote to
   Primary.~~ Done 2026-12-18.
4. ~~Install Tailscale and advertise the subnet routes.~~ Done 2026-12-20.
5. Configure NUT against the UPS. Deferred 2026-12-20.
6. Install Uptime Kuma with Slack alerts. Deferred 2026-12-20.
7. Back up the Technitium configuration to `/mnt/sdcard` and to the NAS. Deferred 2026-12-20.

Tracked in [open items](../open-items.md).
