# Hardware inventory

## Compute

| Host | Model | CPU | RAM | Role |
|---|---|---|---|---|
| `pvemaster1` | HP Elite Mini 800 G9 | i7-12700T (12C/20T) | 32 GB DDR5-4800 (2× 16 GB, second module added 2026-11-27) | Proxmox node |
| `pvenode1` | Dell OptiPlex Micro 7010 | i5-13500T | 32 GB DDR4-3200 | Proxmox node |
| `pvenode2` | HP Pro Mini 400 G9 | i5-13500T | 2× 16 GB DDR4 (31 GB usable, dmidecode reports 2667 MT/s) | Proxmox node |
| `pi-1` | Raspberry Pi 5 rev 1.1 | Broadcom BCM2712 (4× Cortex-A76) | 8 GB | Management node outside the cluster (DNS, Tailscale, NUT, Uptime Kuma; planned). See [pi-1](../pi-1/README.md) |

- **Hardware swap:** `pvemaster1` is new hardware running the cloned disk of the old `pvemaster1`. The old machine is now `pvenode2`. See the [hardware swap note](ip-plan.md#proxmox-hosts).
- **RAM:** all three nodes now have 32 GB. `pvemaster1` got its second 16 GB module on 2026-11-27 (it had 16 GB since the hardware swap). TODO: confirm usable RAM and speed on the host (`free -g`, `dmidecode -t memory`). See [capacity and placement](../platforms/proxmox.md#capacity-and-placement).
- **Long term:** replace the mini PCs with real servers (still evaluating).
- **`pi-1`:** boots from an ADATA LEGEND 710 NVMe (238.5 GB) on a GeeekPi P33 M.2 PoE+ HAT, plus a ~238 GB microSD for backups. Powered by a CanaKit 45 W USB-C supply (never USB-C and PoE together). Wired `eth0`, `192.168.10.4` (VLAN 10), MAC `98:fe:54:19:79:69`, MikroTik `ether7`. TODO: whether it's on the UPS. Full build: [Raspberry Pi (pi-1)](../pi-1/README.md).

### Network interfaces

One row per NIC. USB adapter MACs are taken from their `enx<mac>` interface names.

| Host | NIC | Interface | Chipset / driver | MAC | Switch port | Used for |
|---|---|---|---|---|---|---|
| `pvemaster1` | USB 2.5G (UGREEN) | `enx6c1ff7cd71c6` | RTL8156B / `r8152`, link 2500 Mbit/s | `6c:1f:f7:cd:71:c6` | MikroTik `ether2` | `vmbr1`: all host and guest traffic |
| `pvemaster1` | Onboard 1G (Intel) | `eno1` | `e1000e` | `7c:57:58:5d:a2:e4` | SODOLA port 1 | [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics), `vmbr0` fallback, no IP |
| `pvemaster1` | Wi-Fi (Intel) | `wlp0s20f3` | — | — | — | Unused |
| `pvenode1` | USB 2.5G (UGREEN) | `enx6c1ff7cd73a6` | RTL8156B / `r8152` | `6c:1f:f7:cd:73:a6` | MikroTik `ether3` | `vmbr1`: all host and guest traffic |
| `pvenode1` | Onboard 1G | `nic0` | TODO | `20:88:10:97:b9:44` | SODOLA port 2 | [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics), `vmbr0` fallback, no IP |
| `pvenode2` | USB 2.5G (UGREEN) | `enx6c1ff7cd73e3` (was `nic1` on 2026-10-27) | RTL8156B / `r8152`, link 2500 Mbit/s | `6c:1f:f7:cd:73:e3` | MikroTik `ether4` | `vmbr1`: all host and guest traffic |
| `pvenode2` | Onboard 1G | `nic0` | `e1000e` | `30:13:8b:81:e4:a8` | SODOLA port 3 | [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics), `vmbr0` fallback, no IP |
| `pvenode2` | Wi-Fi (Realtek) | — | — | — | — | Unused |

- **Adapter move:** the USB adapter now in `pvemaster1` (`enx6c1ff7cd71c6`) used to be in `pvenode2`.
- **Measured:** iperf3 `pvenode1` ↔ the old `pvemaster1` (HP Pro Mini, now `pvenode2`) over the USB adapters holds ~2.35 Gbit/s sustained. Details: [2.5G USB adapters](../network/usb-2.5g-adapters.md).
- **NIC upgrade path:** `pvenode2` (HP Pro Mini) can take an HP Flex IO V2 2.5GbE module (Intel i225-V) to replace the USB adapter. `pvenode1` has no NIC expansion option, so it stays on USB.
- **More detail:** [2.5G USB adapters](../network/usb-2.5g-adapters.md), [switch port map](#switch-port-map), [SODOLA port map](#sodola-port-map).

## Storage

| Device | Details |
|---|---|
| UGREEN DXP2800 (NAS) | UGOS Pro. 2× 4 TB CMR HDD, RAID 1. WD Red SN700 NVMe installed (TODO: confirm its role). 256 GB M.2 SSD installed and in use as the SSD cache (TODO: confirm read-only or read-write). NFS shared storage for the cluster. MAC `6c:1f:f7:e2:e7:d6`. Woken and shut down from UpSnap since 2026-12-21. See [NAS](../platforms/nas.md). |

## Network

| Device | Details |
|---|---|
| [MikroTik CRS310-8G+2S+IN](../network/mikrotik.md) | Core switch/router, VLANs + inter-VLAN routing. Management IP `192.168.1.2` (VLAN 1). Replaced a defective TRENDnet TEG-3102WS. Admin login: `infisical:/homelab/network/MIKROTIK_ADMIN_USERNAME`, `infisical:/homelab/network/MIKROTIK_ADMIN_PASSWORD`. |
| SODOLA SL902-SWTGW218AS | Managed switch, web UI at `192.168.1.3` (VLAN 1). TODO: confirm port layout (believed 8× 2.5G RJ45 + 1× 10G SFP+), its role, and what's on ports 4–7. VLANs: ports 1–3 access VLAN 40, port 8 trunk (VLAN 1 native, 40 tagged), the rest access VLAN 1 (2026-11-27). Uplink: SODOLA port 8 ↔ MikroTik `ether8`. Ports 1–3: the Proxmox hosts' onboard 1G NICs, see [SODOLA port map](#sodola-port-map). Web UI login: user `carlosp`, password is the owner's usual homelab admin password (not written here), in `infisical:/homelab/network/SODOLA_ADMIN_PASSWORD` (user: `infisical:/homelab/network/SODOLA_ADMIN_USERNAME`). |
| Cabling | Cat5e — confirmed sufficient for 2.5G |
| Workstation | Realtek 2.5GbE NIC |

## Remote management (KVM)

| Device | Details |
|---|---|
| GL.iNet Comet X (GL-RM4PE) | Quad-port IP KVM: 4× HDMI in + 1× HDMI out (local console passthrough), 4× USB-C device ports to the hosts (keyboard/mouse/virtual media), 7× USB-A host ports for peripherals, 4K@30 fps over browser or app. 1× 1 GbE RJ45 with 802.3af/at PoE in; USB-C 5 V/3 A as backup power. No Wi-Fi. IP `192.168.1.79` (VLAN 1), web UI at `https://kvm.home.capilabs.dev`. Admin login: `infisical:/homelab/network/KVM_ADMIN_USERNAME`, `infisical:/homelab/network/KVM_ADMIN_PASSWORD`. |

- **Hosts on the KVM ports:** TODO: record which machine is on HDMI/USB ports 1–4 (presumably `pvemaster1`, `pvenode1`, `pvenode2`, plus one spare).
- **Network and power:** TODO: confirm which switch port it's plugged into, and how it's powered. The MikroTik CRS310 has no PoE out (`ether1` is PoE in only), so it's on USB-C, a PoE injector, or a PoE port on the SODOLA (TODO: check whether the SODOLA has PoE).
- **Address:** TODO: confirm static IP vs DHCP reservation on the home router.
- **DNS:** `kvm.home.capilabs.dev` isn't in the Traefik dynamic config (`dokploy/traefik/dynamic/`), so it's assumed to be a Technitium A record pointing straight at `192.168.1.79`, with the KVM serving its own TLS certificate. TODO: confirm the record and the certificate.
- **EDID:** TODO: check whether the OptiPlex (`pvenode1`) console shows correctly through the KVM. The old HDMI switch had EDID problems with it (see [Peripherals](#peripherals)).

Reach the web UI:

```bash
# from the LAN or over Tailscale (needs split DNS for home.capilabs.dev)
curl -kI https://kvm.home.capilabs.dev
curl -kI https://192.168.1.79
```

VLAN 1 (`192.168.1.0/24`) isn't advertised on Tailscale (see [subnet routes](ip-plan.md#subnet-routes)), so off the LAN the KVM is unreachable unless that changes. TODO: decide on remote access (advertise a /32 route for `192.168.1.79`, or use GL.iNet's own cloud/app access).

## Power

| Device | Details |
|---|---|
| Forza BT-601 UPS | 600 VA, manual shutdown. Est. ~15–25 min at 60–120 W load. TODO: automated shutdown, planned with NUT on [`pi-1`](../pi-1/README.md) (check the UPS has a USB data port NUT supports) |

Utility: Air-e, ~900 COP/kWh. Full stack estimated at ~60 kWh/month.

## Peripherals

- HDMI switch has EDID issues with the OptiPlex Proxmox console. Fix options: TESmart switch with per-port EDID emulation, or an inline EDID emulator dongle. TODO: check whether the [Comet X KVM](#remote-management-kvm) replaces the HDMI switch.

## Switch port map

MikroTik CRS310-8G+2S+IN, single bridge `bridge`, all ports hardware-offloaded.
Source: `/interface bridge port print` and `/interface bridge vlan print` (checked 2026-10-27, all three Proxmox nodes included).

| Port | Device | PVID | Untagged | Tagged | Link |
|---|---|---|---|---|---|
| ether1 | Uplink to home router | 1 | 1 | — | Up |
| ether2 | `pvemaster1` (HP Elite Mini 800 G9), trunk | 1 | 1 | 10, 20, 30, 40 | Up |
| ether3 | `pvenode1` (Dell OptiPlex), trunk | 1 | 1 | 10, 20, 30, 40 | Up |
| ether4 | `pvenode2` (HP Pro Mini), trunk | 1 | 1 | 10, 20, 30, 40 | Up |
| ether5 | UGREEN DXP2800 NAS, access | 20 | 20 | — | Up |
| ether6 | Unused (defconf) | 1 | — | — | Down |
| ether7 | [`pi-1`](../pi-1/README.md) (Raspberry Pi 5), access (2026-12-18). Comment `pi-1 (Raspberry Pi 5) - access VLAN 10` | 10 | 10 | — | Up |
| ether8 | Uplink to SODOLA port 8, trunk (2026-11-27). VLAN 10 tagged for [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) since 2026-12-19; VLAN 40 from the earlier setup | 1 | 1 | 10, 40 | Up |
| sfp-sfpplus1–2 | Unused (defconf) | 1 | — | — | Down |

The bridge itself is tagged on VLANs 10, 20, 30, and 40, so the switch has an L3 interface on each: `vlan-10`–`vlan-40` with `192.168.10.1`–`192.168.40.1`, the gateways for those VLANs. Management is `192.168.1.2` on `bridge` (VLAN 1). Full list in the [IP plan](ip-plan.md#vlans).

`pvemaster1`, `pvenode1` and `pvenode2` are on `ether2`, `ether3` and `ether4`. `ether4` is already in the VLAN table exactly like `ether2`/`ether3` (VLAN 1 untagged, VLANs 10–40 tagged). For reference, the commands that set this up:

```
/interface bridge vlan set [find vlan-ids=1]  untagged=bridge,ether1,ether2,ether3,ether4
/interface bridge vlan set [find vlan-ids=10] tagged=bridge,ether2,ether3,ether4,ether8         # ether8 added 2026-12-19 (WoL from pi-1)
/interface bridge vlan set [find vlan-ids=20] tagged=bridge,ether2,ether3,ether4
/interface bridge vlan set [find vlan-ids=30] tagged=bridge,ether2,ether3,ether4
/interface bridge vlan set [find vlan-ids=40] tagged=bridge,ether2,ether3,ether4,ether8   # ether8 added 2026-11-27 (SODOLA uplink, WoL)
```

`ether7` (2026-12-18) is an access port on VLAN 10 for [`pi-1`](../pi-1/network.md#switch-port-mikrotik-ether7):

```
/interface bridge port set [find interface=ether7] pvid=10 frame-types=admit-only-untagged-and-priority-tagged
/interface bridge vlan set [find vlan-ids=10] untagged=ether7
/interface ethernet set ether7 comment="pi-1 (Raspberry Pi 5) - access VLAN 10"
```

Checked 2026-12-18: `/interface bridge port print where pvid=10` lists only `ether7`, and the Pi's MAC is learned on `ether7` with VID 10. TODO: confirm VLAN 10's untagged list in `/interface bridge vlan print` shows `ether7` as a static entry (not only dynamic).

The port comments on the switch match the current devices: `ether2` was relabelled `pvemaster1 (HP Elite Mini 800 G9) - trunk` on 2026-10-27, after the hardware swap.

## SODOLA port map

SODOLA SL902-SWTGW218AS (`192.168.1.3`). Source: the owner and the switch's VLAN page (web UI: Port vlan type / Access VLAN / Native VLAN / Trunk vlan), 2026-11-27. Ports 1–3 and 8 changed 2026-12-19 for UpSnap on `pi-1`. TODO: confirm on the switch.

| Port | Device | MAC | VLANs | Purpose |
|---|---|---|---|---|
| 1 | `pvemaster1` onboard `eno1` | `7c:57:58:5d:a2:e4` | Access, VLAN 10 (was 40) | [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) |
| 2 | `pvenode1` onboard `nic0` | `20:88:10:97:b9:44` | Access, VLAN 10 (was 40) | [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) |
| 3 | `pvenode2` onboard `nic0` | `30:13:8b:81:e4:a8` | Access, VLAN 10 (was 40) | [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) |
| 4–7, 9 | TODO | — | Access, VLAN 1 | — |
| 8 | Uplink to MikroTik `ether8` | — | Trunk: native VLAN 1, trunk VLANs 1, 10, 40 | Uplink |

Ports 1–3 are on VLAN 10 so [UpSnap](../services/upsnap.md) (on `pi-1`, VLAN 10) can reach the onboard NICs with a broadcast; port 8 keeps VLAN 1 untagged for the switch's own management address. See [Wake-on-LAN](../network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics).

For the onboard NICs to be usable for failback or the [active-backup bond](../network/usb-2.5g-adapters.md#future-enhancement-active-backup-bond), ports 1–3 would have to become trunks (VLAN 1 untagged, 10–40 tagged), and port 8 and MikroTik `ether8` would need VLANs 10, 20, 30 added.
