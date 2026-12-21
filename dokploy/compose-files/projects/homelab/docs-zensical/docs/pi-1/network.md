# Network and remote access (`pi-1`)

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
day LXC 108 ended up on `.3` and LXC 101 on `.4` (see [DNS migration](dns.md#dns-migration)).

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
[DNS migration](dns.md#dns-migration).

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
