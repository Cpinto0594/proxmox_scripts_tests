# MikroTik CRS310 (core switch and router)

The lab's core switch. It carries every VLAN, routes between them, and hands out DHCP on VLANs 10–40.
The home router (`192.168.1.1`) stays the internet gateway and VLAN 1's DHCP server.

| | |
|---|---|
| Model | MikroTik CRS310-8G+2S+IN: 8× 2.5G RJ45 (`ether1`–`ether8`), 2× 10G SFP+ (`sfp-sfpplus1`–`2`) |
| RouterOS | TODO: record the version (`/system resource print`) |
| Management | `192.168.1.2` on `bridge` (VLAN 1). Also answers on every VLAN gateway, e.g. `192.168.10.1` |
| Web UI | `http://192.168.1.2` (**http only**: `www-ssl` is off, and 443 is taken by `reverse-proxy`) |
| WinBox | Connect to the **IP** `192.168.1.2`, not the MAC (see [gotchas](../gotchas.md#proxmox-storage-network)) |
| SSH | `ssh admin@192.168.1.2` |
| Admin login | `infisical:/homelab/network/MIKROTIK_ADMIN_USERNAME`, `infisical:/homelab/network/MIKROTIK_ADMIN_PASSWORD` |
| Replaced | A defective TRENDnet TEG-3102WS |

## Where the config comes from

The router was first set up from **`docs/crs310-homelab-vlans (1).rsc`** in this repo. It has changed
since, so the script is **history, not the live config**: don't paste it back into the router. This
page shows each step of the script with the names and values the router has now. Where only the
script says something and nobody has checked the router, the step has a `TODO:`.

| | Original script | Live router (checked) |
|---|---|---|
| Bridge | `bridge1` | `bridge` (renamed by the owner; TODO: record when) |
| VLAN interfaces | `vlan10-mgmt`, `vlan20-storage`, `vlan30-k8s`, `vlan40-apps` | `vlan-10`, `vlan-20`, `vlan-30`, `vlan-40` (2026-12-20) |
| `ether2` | `master1` (HP Pro Mini) | `pvemaster1` (HP Elite Mini 800 G9) |
| `ether4` | reserved (HP Elite Mini 800 G9) | `pvenode2` (HP Pro Mini) |
| `ether6` / `ether7` / `ether8` | general LAN, VLAN 1 | unused / `pi-1` access VLAN 10 / SODOLA trunk (VLAN 1 + 10, 40 tagged) |
| VLAN 10 / 40 members | `bridge1`, `ether2`–`4` tagged | + `ether7` untagged (10), `ether8` tagged (10 and 40) |
| DHCP DNS | `192.168.<vlan>.1`, `1.1.1.1` | `192.168.10.2`, `.3`, `.4` (Technitium, since 2026-12-18) |
| Input firewall | 8 rules, per-interface | 4 rules, `drop in-interface-list=!LAN` (2026-12-20) |

Since 2026-12-21 the live config is exported into the repo as **`network/mikrotik.rsc`**, and
**`network/mikrotik-restore.rsc`** rebuilds the router from scratch. Those two files are the source of
truth; this page explains them. See [Back up the config](#back-up-the-config).

## How it fits together

```mermaid
flowchart LR
    isp[Home router<br/>192.168.1.1<br/>internet gateway, VLAN 1 DHCP] ---|ether1<br/>VLAN 1| br
    subgraph mt[MikroTik CRS310]
        br[bridge<br/>192.168.1.2<br/>vlan-filtering]
        br --- v10[vlan-10<br/>192.168.10.1]
        br --- v20[vlan-20<br/>192.168.20.1]
        br --- v30[vlan-30<br/>192.168.30.1]
        br --- v40[vlan-40<br/>192.168.40.1]
    end
    br ---|ether2–4 trunks<br/>1 untagged, 10–40 tagged| px[Proxmox nodes<br/>vmbr1]
    br ---|ether5<br/>access 20| nas[DXP2800 NAS]
    br ---|ether7<br/>access 10| pi[pi-1]
    br ---|ether8 trunk<br/>1 untagged, 10 + 40 tagged| sodola[SODOLA<br/>onboard NICs, WoL]
```

## Changing the config safely

- **Turn on Safe Mode first** (Ctrl+X in the terminal, or the Safe Mode button in WinBox). If your
  session drops, the router undoes everything done since, so a bad VLAN or firewall change can't lock
  you out for good.
- **Set `untagged=` / `tagged=` lists in full.** `set [find vlan-ids=10] tagged=…` replaces the list. Print
  it first and keep the ports that are already there.
- **Keep a way back in.** WinBox by MAC address bypasses the IP firewall, but from the Mac it didn't
  connect (2026-12-20). A second machine, or a direct cable to a spare port, is the safer fallback.
  Last resort: reset with the button, or Netinstall.
- **Undo** a recent change: `/system history print` lists them, `/undo` reverses the newest.

## 1. Bridge and ports

One bridge, `bridge`, with every port in it. A port's `pvid` puts its untagged frames into that VLAN.
All ports are hardware-offloaded. The full, checked list is the [switch port map](../inventory/hardware.md#switch-port-map).

| Port | Device | PVID | Mode |
|---|---|---|---|
| `ether1` | Uplink to the home router | 1 | access VLAN 1 |
| `ether2` | `pvemaster1` | 1 | trunk: 1 untagged, 10–40 tagged |
| `ether3` | `pvenode1` | 1 | trunk: 1 untagged, 10–40 tagged |
| `ether4` | `pvenode2` | 1 | trunk: 1 untagged, 10–40 tagged |
| `ether5` | UGREEN DXP2800 NAS | 20 | access VLAN 20 |
| `ether6` | unused | 1 | — |
| `ether7` | `pi-1` | 10 | access VLAN 10 |
| `ether8` | SODOLA port 8 | 1 | trunk: 1 untagged, 10 + 40 tagged |
| `sfp-sfpplus1`–`2` | unused | 1 | — |

The script's commands, with the live bridge name:

```bash
# on the MikroTik: original setup (bridge created with vlan-filtering off, turned on in step 3)
/interface bridge add name=bridge vlan-filtering=no comment="main switch bridge"
/interface bridge port
add bridge=bridge interface=ether1 pvid=1  comment="uplink to home router"
add bridge=bridge interface=ether2 pvid=1  comment="pvemaster1 - trunk"
add bridge=bridge interface=ether3 pvid=1  comment="pvenode1 - trunk"
add bridge=bridge interface=ether4 pvid=1  comment="pvenode2 - trunk"
add bridge=bridge interface=ether5 pvid=20 comment="UGREEN DXP2800 NAS - access VLAN20"
```

`ether7` was changed later for `pi-1` (2026-12-18), see [pi-1 → Switch port](../pi-1/network.md#switch-port-mikrotik-ether7):

```bash
/interface bridge port set [find interface=ether7] pvid=10 frame-types=admit-only-untagged-and-priority-tagged
/interface ethernet set ether7 comment="pi-1 (Raspberry Pi 5) - access VLAN 10"
```

Check:

```bash
/interface bridge port print
```

## 2. VLAN table

Which ports carry which VLAN, tagged or untagged. `bridge` itself is tagged on 10–40 so the router's
own VLAN interfaces (step 4) can see that traffic.

```bash
# on the MikroTik: the live table as built up so far
/interface bridge vlan set [find vlan-ids=1]  untagged=bridge,ether1,ether2,ether3,ether4
/interface bridge vlan set [find vlan-ids=10] tagged=bridge,ether2,ether3,ether4,ether8 untagged=ether7
/interface bridge vlan set [find vlan-ids=20] tagged=bridge,ether2,ether3,ether4 untagged=ether5
/interface bridge vlan set [find vlan-ids=30] tagged=bridge,ether2,ether3,ether4
/interface bridge vlan set [find vlan-ids=40] tagged=bridge,ether2,ether3,ether4,ether8
```

- `ether8` on VLAN 40 since 2026-11-27 (SODOLA uplink), on VLAN 10 since 2026-12-19 (Wake-on-LAN from
  `pi-1`, see [UpSnap](../services/upsnap.md)). VLAN 40 on `ether8` is no longer needed by anything on
  the SODOLA. TODO: decide whether to remove it.
- RouterOS also adds dynamic untagged entries for each port's PVID, so `ether7` and `ether5` work
  even without the static `untagged=` entry.
- On a fresh router use `add bridge=bridge vlan-ids=… tagged=… untagged=…` instead of `set`.

Check:

```bash
/interface bridge vlan print
```

## 3. VLAN filtering

Turned on **last**, after the VLAN table is right. Until then the bridge ignores VLANs and forwards
everything; once it's on, a missing table entry cuts that port off.

```bash
/interface bridge set bridge vlan-filtering=yes
```

## 4. VLAN interfaces (L3)

One interface per lab VLAN on top of `bridge`. These are what the router routes between.

```bash
/interface vlan
add name=vlan-10 interface=bridge vlan-id=10 comment="VLAN10-MGMT"
add name=vlan-20 interface=bridge vlan-id=20 comment="VLAN20-NAS"
add name=vlan-30 interface=bridge vlan-id=30 comment="VLAN30-K8S"
add name=vlan-40 interface=bridge vlan-id=40 comment="VLAN40 - APPS"
```

Live on 2026-12-20 (`/interface vlan print`): all four running, MAC `04:F4:1C:0C:60:A2`,
L3 hardware offloading on.

## 5. IP addresses

```bash
/ip address
add address=192.168.1.2/24  interface=bridge  comment="Switch mgmt on existing LAN"
add address=192.168.10.1/24 interface=vlan-10 comment="VLAN-10 - MNT"
add address=192.168.20.1/24 interface=vlan-20 comment="VLAN-20 - NAS"
add address=192.168.30.1/24 interface=vlan-30 comment="VLAN-30 - K8S"
add address=192.168.40.1/24 interface=vlan-40 comment="VLAN40 - APPS"
```

The comments are the ones on the router (`/ip address print`, 2026-11-17). On VLAN 1 the MikroTik
is **not** the gateway: `192.168.1.2` is for management only. See the [IP plan](../inventory/ip-plan.md#vlans).

## 6. Default route

Everything that isn't a lab VLAN goes to the home router.

```bash
/ip route add dst-address=0.0.0.0/0 gateway=192.168.1.1
```

The home router has to know the way back to the lab VLANs. The script only left a note for this
("add a route in the ISP router to allow traffic from my network into .1.2 and the VLANs"):

```text
# on the home router (its own UI): one static route per lab VLAN
192.168.10.0/24 via 192.168.1.2
192.168.20.0/24 via 192.168.1.2
192.168.30.0/24 via 192.168.1.2
192.168.40.0/24 via 192.168.1.2
```

TODO: confirm these routes exist on the home router, and record the router's model.

## 7. NAT

The script masquerades the lab VLANs behind `192.168.1.2` on the way out through `bridge`:

```bash
/ip firewall nat
add chain=srcnat src-address=192.168.10.0/24 out-interface=bridge action=masquerade comment="mgmt -> internet"
add chain=srcnat src-address=192.168.20.0/24 out-interface=bridge action=masquerade comment="storage -> internet"
add chain=srcnat src-address=192.168.30.0/24 out-interface=bridge action=masquerade comment="k8s -> internet"
add chain=srcnat src-address=192.168.40.0/24 out-interface=bridge action=masquerade comment="apps -> internet"
```

`out-interface=bridge` is VLAN 1, so this also applies to lab → home LAN traffic: a VLAN 1 device sees
connections from the lab as coming from `192.168.1.2`. TODO: check the live rules
(`/ip firewall nat print`), and whether masquerading is still needed once the home router has the
static routes from step 6.

## 8. DHCP (VLANs 10–40)

The MikroTik serves DHCP on the four lab VLANs. VLAN 1 gets DHCP from the home router.

```bash
/ip pool
add name=pool-mgmt    ranges=192.168.10.100-192.168.10.200
add name=pool-storage ranges=192.168.20.100-192.168.20.200
add name=pool-k8s     ranges=192.168.30.100-192.168.30.199
add name=pool-apps    ranges=192.168.40.100-192.168.40.199

/ip dhcp-server
add name=dhcp-mgmt    interface=vlan-10 address-pool=pool-mgmt    lease-time=1d disabled=no
add name=dhcp-storage interface=vlan-20 address-pool=pool-storage lease-time=1d disabled=no
add name=dhcp-k8s     interface=vlan-30 address-pool=pool-k8s     lease-time=1d disabled=no
add name=dhcp-apps    interface=vlan-40 address-pool=pool-apps    lease-time=1d disabled=no

/ip dhcp-server network
add address=192.168.10.0/24 gateway=192.168.10.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4
add address=192.168.20.0/24 gateway=192.168.20.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4
add address=192.168.30.0/24 gateway=192.168.30.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4
add address=192.168.40.0/24 gateway=192.168.40.1 dns-server=192.168.10.2,192.168.10.3,192.168.10.4
```

- The DNS servers are the three Technitium servers since 2026-12-18. The script handed out
  `192.168.<vlan>.1`, `1.1.1.1`; a public fallback breaks `*.home.capilabs.dev`, see
  [network → DNS](README.md#dns) and [gotchas](../gotchas.md#proxmox-storage-network).
- Static hosts live outside the pools. See the [IP plan](../inventory/ip-plan.md#static-assignments).
- TODO: confirm the pool ranges and server names on the router (`/ip pool print`, `/ip dhcp-server print`).

## 9. The router's own DNS resolver

```bash
/ip dns set allow-remote-requests=yes servers=1.1.1.1,8.8.8.8
```

Public upstreams on purpose: network gear doesn't depend on the lab's DNS. Nothing points at the
MikroTik's resolver any more. TODO: consider `allow-remote-requests=no`, see [network → DNS](README.md#dns).

## 10. Firewall (input chain)

The input chain protects the router itself (SSH, WinBox, web UI). Traffic **through** the router
(between VLANs) is the forward chain. No forward rules are documented; if there are none, every VLAN
can reach every other. TODO: check with `/ip firewall filter print where chain=forward`.

**Live (2026-12-20):**

```bash
# /ip firewall filter print detail where chain=input
0  chain=input action=accept protocol=icmp
1  chain=input action=accept connection-state=established
2  chain=input action=accept connection-state=related
3  chain=input action=drop in-interface-list=!LAN
```

Only interfaces in the **`LAN` interface list** can manage the router. Anything else can ping it and
nothing more. Which interfaces should be in `LAN`:

| Interface | In `LAN`? | Why |
|---|---|---|
| `bridge` (VLAN 1) | yes | The workstation and the home LAN manage the router from here |
| `vlan-10` | yes | Management VLAN (`pi-1`) |
| `vlan-20`, `vlan-30`, `vlan-40` | no | Storage, Kubernetes and apps don't manage the router |

```bash
/interface list member print
# if one is missing (in Safe Mode):
/interface list member add list=LAN interface=bridge  comment="VLAN 1 home LAN"
/interface list member add list=LAN interface=vlan-10 comment="VLAN 10 mgmt"
```

TODO: record the `LAN` members as they are now.

**What happened on 2026-12-20:** from the workstation (`192.168.1.42`) the router answered ping, but
SSH, WinBox and the web UI timed out on both `192.168.1.2` and `192.168.10.1`. Earlier that day port
22 had answered, and later that evening everything answered again. The address lists and the log had
nothing on the workstation's IP. TODO: record what changed (`/system history print`). The browser's
`ERR_ADDRESS_UNREACHABLE` afterwards was macOS's Local Network permission, not the router
([gotchas](../gotchas.md#proxmox-storage-network)).

**The original script's rules,** for reference (not live). They named each interface instead of using
a list. The last one, `in-interface-list=!all`, matches nothing, so it never dropped anything:

```bash
/ip firewall filter
add chain=input action=accept connection-state=established,related
add chain=input action=accept protocol=icmp
add chain=input action=accept in-interface=bridge1
add chain=input action=accept in-interface=vlan10-mgmt
add chain=input action=drop   in-interface=vlan20-storage comment="no switch mgmt from storage VLAN"
add chain=input action=drop   in-interface=vlan30-k8s     comment="no switch mgmt from k8s VLAN"
add chain=input action=drop   in-interface=vlan40-apps    comment="no switch mgmt from apps VLAN"
add chain=input action=drop   in-interface-list=!all comment="fallback drop - review before enabling"
```

## 11. Services

**Hardened on 2026-12-21** (run by the owner on the router):

```bash
# on the MikroTik
/ip service disable telnet,ftp,api,api-ssl
/ip service set ssh,winbox,www address=192.168.1.0/24,192.168.10.0/24
/ip service print
```

| Service | Port | State | Allowed from |
|---|---|---|---|
| ftp | 21 | **off** (2026-12-21) | — |
| ssh | 22 | on | `192.168.1.0/24`, `192.168.10.0/24` only (2026-12-21) |
| telnet | 23 | **off** (2026-12-21) | — |
| www | 80 | on, the web UI (http only) | `192.168.1.0/24`, `192.168.10.0/24` only (2026-12-21) |
| www-ssl | 443 | off | Would need a certificate, and 443 is taken by `reverse-proxy` |
| reverse-proxy | 443 | on | Anywhere. TODO: find out what uses it, then disable it or limit it the same way |
| winbox | 8291 | on | `192.168.1.0/24`, `192.168.10.0/24` only (2026-12-21) |
| api | 8728 | **off** (2026-12-21) | — |
| api-ssl | 8729 | **off** (2026-12-21) | — |

The `address=` limit is on top of the [input firewall](#10-firewall-input-chain): a client must pass
both. WinBox by **MAC address** doesn't use these IP services, so it still works as a way back in.

### If something can't reach the router any more

Since 2026-12-21, these are refused even though the firewall would let them through:

- **SSH, WinBox or the web UI from any address outside `192.168.1.0/24` and `192.168.10.0/24`.**
  The connection is refused or reset (not a timeout). This includes VLANs 20, 30 and 40 (also blocked
  by the firewall) and any Tailscale client whose traffic reaches the router **without** being
  NATed to a node's LAN address. The Proxmox nodes' subnet routes NAT by default, so the source the
  router sees is the node's own `192.168.1.9x` / `192.168.10.x` address, which is allowed.
- **Anything that uses the RouterOS API** (ports 8728/8729): monitoring or automation tools,
  Home Assistant integrations, Terraform/Ansible RouterOS providers, scripts.
- **FTP** (e.g. uploading a file to the router with an FTP client). Use `scp` instead:
  `scp file.rsc admin@192.168.1.2:`.
- **Telnet.** Use SSH.

Check what's set, then widen the list or turn a service back on (in Safe Mode):

```bash
# on the MikroTik
/ip service print detail
# add a subnet to SSH (set address= replaces the whole list, so repeat the existing ones)
/ip service set ssh address=192.168.1.0/24,192.168.10.0/24,<new-subnet>
# remove the limit entirely
/ip service set ssh address=""
# turn the API back on, limited to one host
/ip service enable api
/ip service set api address=<host-ip>/32
```

## Users

| User | Group | Purpose |
|---|---|---|
| `admin` | full | Owner |

An `upsnap` user (group `wol`) for the NAS wake was planned on 2026-12-20 and dropped on
2026-12-21 for a [static ARP entry](#wake-on-lan-from-the-router); it was never created.

## Wake-on-LAN from the router

The MikroTik has a leg on every lab VLAN, so it can send a magic packet onto any of them. It's the
manual fallback for the Proxmox nodes and the NAS (UpSnap on `pi-1` does the normal wakes):

```bash
/tool wol interface=vlan-10 mac=7c:57:58:5d:a2:e4   # pvemaster1
/tool wol interface=vlan-10 mac=20:88:10:97:b9:44   # pvenode1
/tool wol interface=vlan-10 mac=30:13:8b:81:e4:a8   # pvenode2
/tool wol interface=vlan-20 mac=6C:1F:F7:E2:E7:D6   # NAS (woke it 2026-12-20)
```

### Static ARP entry for the NAS

Added 2026-12-21 so [UpSnap can wake the NAS](../platforms/nas.md#remote-power-onoff) across VLANs.
UpSnap sends the magic packet unicast to `192.168.20.2`. While the NAS is off it doesn't answer ARP,
so without this entry the router drops the packet. With it, the router always knows the NAS's MAC
and sends the packet out `ether5`, where the sleeping NIC picks it up.

```bash
/ip arp add address=192.168.20.2 mac-address=6C:1F:F7:E2:E7:D6 interface=vlan-20
/ip arp print where address=192.168.20.2
# Flags: C - COMPLETE
# 1 C 192.168.20.2  6C:1F:F7:E2:E7:D6  vlan-20  main  permanent
```

No `D` flag means static. Undo: `/ip arp remove [find address=192.168.20.2]`. If the NAS's NIC ever
changes, update the MAC here, or other VLANs can't reach the NAS.

## Back up the config

Three files, for three cases:

| File | What it is | Where | Use it to |
|---|---|---|---|
| `network/mikrotik.rsc` | Live export, no passwords | Repo | See exactly what's on the router; diff after changes |
| `network/mikrotik-restore.rsc` | Hand-checked rebuild script, in a safe order, with comments | Repo | Rebuild a wiped or replacement router (steps in its header) |
| `crs310.backup` | Binary backup, **includes passwords and users** | Router flash only (see TODO below) | Full restore onto the **same** router: `/system backup load name=crs310.backup` |

### Export (done 2026-12-21)

Last run 2026-12-21 00:28 (RouterOS 7.25.3), after the service hardening and the NAS static ARP
entry. Re-run after every change to the router and commit the result:

```bash
# on the MikroTik
/export hide-sensitive file=mikrotik
# on the workstation
scp admin@192.168.1.2:mikrotik.rsc dokploy/compose-files/projects/homelab/docs-zensical/docs/network/mikrotik.rsc
git diff dokploy/compose-files/projects/homelab/docs-zensical/docs/network/mikrotik.rsc
```

Read the export before committing it: `hide-sensitive` hides passwords, but the header still has the
router's serial number. If the diff shows a change, update `mikrotik-restore.rsc` to match.

`/ip service` shows up as `available-from=` in the export (RouterOS 7.25); `address=` in the
commands on this page is accepted for the same setting.

TODO: retire the original script `docs/crs310-homelab-vlans (1).rsc` now that the export exists.

### Binary backup (saved 2026-12-21)

```bash
# on the MikroTik
/system backup save name=crs310
/file print where name~"crs310"
```

Saved 2026-12-21 00:30 as `crs310.backup` (37.8 KiB), on the router's own flash. It has the
passwords and users in it: never commit it.

TODO: copy it off the router (it's lost if the router dies or is reset), e.g. to the NAS, and redo
it after each change:

```bash
# on the workstation (or the NAS)
scp admin@192.168.1.2:crs310.backup ./crs310-$(date +%F).backup
```
