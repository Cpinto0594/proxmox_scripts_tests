# Raspberry Pi 5 management node (`pi-1`)

A small always-on node outside the Proxmox cluster. It keeps DNS, remote access, UPS
shutdown and monitoring running while the Proxmox nodes are down.

!!! note "Status (2026-12-18)"
    Hardware, OS, NVMe boot, network, Raspberry Pi Connect and cooling are done and checked on
    the device. On 2026-12-18 the Pi moved to VLAN 10 (MikroTik `ether7`), first on
    `192.168.10.4`, then the same day to `192.168.10.2`, swapped with LXC 108 (now `.4`), see
    [Network](#network). Technitium is installed and has been the cluster **Primary** since
    2026-12-18. Tailscale, NUT and Uptime Kuma aren't installed yet. See [next steps](#next-steps).

## Purpose

```mermaid
flowchart LR
    subgraph pi[pi-1 · 192.168.10.2 · VLAN 10]
        dns[Technitium DNS<br/>cluster Primary]
        ts[Tailscale<br/>subnet router]
        nut[NUT<br/>UPS shutdown]
        kuma[Uptime Kuma<br/>Slack alerts]
    end
    dns == cluster sync ==> s[Secondaries<br/>.3 LXC 108 · .4 LXC 101]
    ts -.-> lan[LAN / VLANs]
    nut -.-> ups[Forza BT-601 UPS]
    nut -.shutdown.-> pve[Proxmox nodes]
    kuma -.checks.-> pve
```

Technitium is running. The other three are planned.

- **DNS:** the Technitium cluster **Primary** since 2026-12-18, on `192.168.10.2` (the address
  every client uses first), so name resolution and zone edits survive a full Proxmox outage. The
  Secondaries are LXC 108 (`192.168.10.3`) and LXC 101 (`192.168.10.4`), on Proxmox. See
  [DNS migration](#dns-migration) and [Technitium DNS (LXC)](../services/technitium-dns-lxc.md).
- **Remote access:** a Tailscale subnet router that keeps working when the cluster is off.
  Today only the Proxmox nodes advertise routes (see [subnet routes](../inventory/ip-plan.md#subnet-routes)).
- **UPS:** NUT client or server for UPS-triggered shutdowns of the Proxmox nodes. TODO:
  check whether the Forza BT-601 has a USB data port NUT supports.
- **Monitoring:** Uptime Kuma, outside the cluster so it can report the cluster being down.

## Hardware

| Item | Detail |
|---|---|
| Board | Raspberry Pi 5 rev 1.1, 8 GB (RasTech Raspberry Pi 5 8 GB kit: board, Active Cooler, ABS case, screwdriver) |
| HAT | GeeekPi P33 M.2 NVMe M-Key PoE+ HAT, kit with the official Pi 5 Active Cooler and an aluminium case (takes 2230/2242/2260/2280) |
| Case | GeeekPi aluminium case from the P33 kit. TODO: confirm; the RasTech ABS case from the Pi kit should be the spare |
| Storage (boot) | ADATA LEGEND 710 NVMe, 238.5 GB, on the P33. It's not a registered HAT+, so `PCIE_PROBE=1` is required (see [NVMe boot](#nvme-boot)) |
| Storage (extra) | microSD, about 238 GB, ext4, mounted at `/mnt/sdcard`, backups only |
| Cooling | Pi 5 Active Cooler with PWM fan. One came with each kit. TODO: confirm which one is installed |
| Power | CanaKit 45 W USB-C PD supply with PiSwitch (inline on/off switch). Measured 5.18 V on the 5 V rail, `get_throttled` = `0x0`. TODO: confirm it's on the UPS |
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

- TODO: confirm `eth0-vlan10` has `autoconnect yes` and priority `10`, and `Wired connection 1`
  has `autoconnect no` (commands below), then check the Pi comes back on `192.168.10.2` after a reboot.
- TODO: confirm the Pi reaches the other VLANs and the internet from VLAN 10 (`ping 192.168.40.10`,
  `ping 1.1.1.1`).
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

- **SSH** with a key. TODO: disable password login once key login is confirmed
  (`PasswordAuthentication no` in `/etc/ssh/sshd_config.d/`).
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
convenience, not the main access path. Tailscale is planned as the primary path. Since the move
to VLAN 10, SSH also works over the existing Tailscale subnet route (`192.168.10.0/24`).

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
   don't need re-pointing after the promotion. TODO: confirm LXC 108's own cluster node IP was
   changed to `.4` (its console → Administration → Cluster → self node → **Edit Node**) and that
   `192.168.10.3` lists the Primary at `.4`. Until Technitium runs on the Pi, `.2` doesn't
   answer DNS and clients fall back to `.3`.
1. Back up the current Primary (API backup, see
   [Technitium DNS (LXC)](../services/technitium-dns-lxc.md#migrating-rebuilding-the-production-server))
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
   Pi's settings. The node name must be a subdomain of the cluster domain (TODO: cluster domain).
5. Promote the Pi (its own node menu → **Promote To Primary**). TODO: check whether this works
   with LXC 108 still running (otherwise `pct stop 108` first), and whether `192.168.10.3` follows
   the new Primary by itself (otherwise *Edit Node* on it).
6. Nothing to re-point: clients already use `192.168.10.2` first, and the Traefik failover
   (`dokploy/traefik/dynamic/technitium-lxc.yml`) is by IP, so `.2` → `.3` → `.4` becomes
   Pi (Primary) → Secondary → LXC 108 on its own. Check that `192.168.10.2` answers:

    ```bash
    dig @192.168.10.2 example.com +short
    ```
7. LXC 108: rejoin it as a Secondary (its config gets overwritten), or destroy it once the new
   setup has run for a few days.
8. Test: stop the Proxmox side (or `pct stop 108`) and check lookups and the
   `dns.home.capilabs.dev` console still work.

## Next steps

1. Soak test: a few cold boots, then check `dmesg` for NVMe errors.
2. Confirm the network checks in [Network](#network) (autoconnect, reboot, other VLANs, internet).
3. ~~[DNS migration](#dns-migration): install Technitium, join the cluster, promote to
   Primary.~~ Done 2026-12-18.
4. Install Tailscale and advertise the subnet routes (approve them in the admin console).
5. Configure NUT against the UPS.
6. Install Uptime Kuma with Slack alerts.
7. Back up the Technitium configuration to `/mnt/sdcard` and to the NAS.

Tracked in [open items](../open-items.md).
