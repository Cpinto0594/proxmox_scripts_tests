# Network

## Layout

- **Core:** [MikroTik CRS310-8G+2S+IN](mikrotik.md) (management IP `192.168.1.2`) does switching, VLANs, and inter-VLAN routing. VLAN plan in [ip-plan.md](../inventory/ip-plan.md).
- **Secondary switch:** SODOLA SL902-SWTGW218AS (managed), management IP `192.168.1.3` on VLAN 1. Uplink: SODOLA port 8 ↔ MikroTik `ether8`. Ports 1–3 take the Proxmox hosts' onboard 1G NICs (`pvemaster1`, `pvenode1`, `pvenode2`), used for [Wake-on-LAN](usb-2.5g-adapters.md#wake-on-lan-onboard-nics), on access VLAN 10 (VLAN 40 until 2026-12-19); port 8 is a trunk (VLAN 1 untagged, 10 and 40 tagged). See the [SODOLA port map](../inventory/hardware.md#sodola-port-map). TODO: what else hangs off it.
- **Proxmox hosts:** each node's USB 2.5G adapter ([write-up](usb-2.5g-adapters.md)) backs `vmbr1`, a VLAN-aware bridge trunking VLANs 10/20/30/40. Management IP and per-VLAN host IPs live on `vmbr1`. `vmbr0`/`nic0` stay configured with no IP as a fallback.
- **MikroTik config:** step by step, with the live names and the firewall, on [MikroTik CRS310](mikrotik.md). The old setup script `docs/crs310-homelab-vlans (1).rsc` no longer matches the router.

## External exposure

```mermaid
flowchart LR
    user((User)) --> cfedge[Cloudflare edge<br/>TLS terminates here]
    cfedge --> tunnel[cloudflared<br/>Dokploy Compose service]
    tunnel --> traefik[dokploy-traefik:80<br/>entrypoint: web]
    traefik --> svc[container]
```

- **Pattern B:** Cloudflare Tunnel → Dokploy Traefik → container.
- Public services live under `*.homelab.capilabs.dev` (dedicated subdomain — no more flattening for wildcard SSL).
- Local-only access under `*.home.capilabs.dev`, resolved by Technitium to Traefik directly, TLS via Traefik's `cloudflare` certresolver (DNS challenge). See the label pattern in [dokploy-swarm.md](../platforms/dokploy-swarm.md#traefik-labels).
- Options evaluated for exposure: WireGuard, Tailscale, Headscale, Cloudflare Tunnel.

## Tailscale

Installed directly on the host OS (not in containers) on every infrastructure node. IPs and subnet routes are in [ip-plan.md](../inventory/ip-plan.md#tailscale).

- **Proxmox hosts** (`pvemaster1`, `pvenode1`, `pvenode2`) — admin access, and they advertise the VLAN subnet routes for remote access.
- **Swarm nodes** (`docker-dev-1`, `docker-worker-1`) — admin access. No `ufw` on `docker-dev-1`.
- **Planned: [`pi-1`](../platforms/pi-1.md)** (Raspberry Pi 5, `192.168.10.2`) — subnet router that keeps remote access working while the Proxmox nodes are off. Not installed yet.

### Turn off Tailscale DNS on Proxmox nodes

Recommended for a hypervisor. With MagicDNS, all DNS on the node goes through
Tailscale. If Tailscale is down or not up yet at boot, the node can't resolve
anything, which can break `apt`, the Ceph/corosync hostnames you use, and
backups to remote storage.

Run on each Proxmox node. Leave Tailscale on, but have the node use the three
Technitium servers (`192.168.10.2`, `.3`, `.4`) directly. Turning off Tailscale DNS also turns off split DNS for `home.capilabs.dev` on
the node, so pointing it at Technitium keeps `*.home.capilabs.dev` resolving:

```bash
tailscale set --accept-dns=false
pvesh set /nodes/$(hostname)/dns --search capilabs.dev --dns1 192.168.10.2 --dns2 192.168.10.3 --dns3 192.168.10.4
pvesh get /nodes/$(hostname)/dns
```

Check that both local and public names resolve:

```bash
getent hosts docs.home.capilabs.dev
getent hosts deb.debian.org
```

- `192.168.10.2` is the Technitium Primary on [`pi-1`](../platforms/pi-1.md), a
  physical Raspberry Pi outside the Proxmox cluster, so the first resolver
  doesn't depend on a Proxmox node being up. If it's down, lookups fall back to
  `192.168.10.3` (LXC 108), then `192.168.10.4` (LXC 101), after a timeout.
- No public resolver (`1.1.1.1`) as a fallback: it answers `*.home.capilabs.dev`
  with Cloudflare's addresses (see [gotchas](../gotchas.md#proxmox-storage-network)),
  which breaks the OIDC login and anything else on `*.home`. Proxmox allows only
  three DNS servers, and with three Technitium servers (one outside the cluster)
  all three slots go to them. Technitium forwards public queries upstream.

`tailscaled` has to be running for `tailscale set` to work. Otherwise it fails
with `dial unix /var/run/tailscale/tailscaled.sock: connect: no such file or
directory`. Check with `systemctl status tailscaled`.

**Applied** on all three Proxmox nodes (`pvemaster1`, `pvenode1`, `pvenode2`) on 2026-11-27;
resolvers changed from `.2`, `.3`, `1.1.1.1` to `.2`, `.3`, `.4` on 2026-12-18.

### Remote access

How Docker apps and Kubernetes are reached from outside the house:

| What | Path |
|---|---|
| Public apps (`*.homelab.capilabs.dev`) | Cloudflare Tunnel — no Tailscale needed |
| Local apps (`*.home.capilabs.dev`) | Tailscale split DNS → Technitium (`192.168.10.2`, `.3`, `.4`) → subnet route to Traefik on VLAN 40 |
| Kubernetes (Headlamp, ingress, `kubectl`) | Subnet route to VLAN 30 (MetalLB `192.168.30.210–250`, API `192.168.30.10:6443`) |
| Proxmox / Docker hosts (SSH, UIs) | Directly on their Tailscale IPs |

- **Subnet routers:** `pvemaster1`, `pvenode1` and `pvenode2`, all advertising VLANs 10, 30, 40 (`pvemaster1` and `pvenode2` checked 2026-10-27), with IP forwarding enabled.
- **Split DNS** (Tailscale admin console → DNS, since 2026-12-18): `home.capilabs.dev` → `192.168.10.2`, `192.168.10.3`, `192.168.10.4`. **No global nameservers, Override DNS servers off.** Devices keep their own network's DNS for everything else, so a homelab or subnet-route outage only breaks `*.home.capilabs.dev`, not the devices' internet. Before, the global nameserver was `.2` with override on, so every tailnet device lost **all** DNS whenever `.2` was down or unreachable (see [gotchas](../gotchas.md#proxmox-storage-network)).
- VLANs 1 and 20 are deliberately not advertised.

## DNS

- Technitium DNS Server, three-node cluster (since 2026-12-18): **Primary** [`pi-1`](../platforms/pi-1.md) at `192.168.10.2` (read/write), **Secondaries** LXC 108 at `192.168.10.3` and LXC 101 at `192.168.10.4` (read-only replicas). See [current cluster](../services/technitium-dns-lxc.md#current-cluster).
- **Who uses which DNS** (since 2026-12-18). Every lab client lists all three servers, `.2` first, so any one can be down:

    | Clients | Set where | DNS servers |
    |---|---|---|
    | DHCP clients on VLANs 10, 20, 30, 40 | MikroTik `/ip dhcp-server network` | `192.168.10.2`, `.3`, `.4` |
    | Proxmox nodes | `pvesh set /nodes/<node>/dns` ([above](#turn-off-tailscale-dns-on-proxmox-nodes)) | `192.168.10.2`, `.3`, `.4` |
    | Lab VMs | Each VM's network config (netplan / `resolv.conf`) | `192.168.10.2`, `.3`, `.4` on **all** lab VMs (confirmed 2026-12-18) |
    | Tailscale devices | Split DNS for `home.capilabs.dev` only ([above](#remote-access)) | `192.168.10.2`, `.3`, `.4` |
    | Home devices on VLAN 1 | Home router DHCP (`192.168.1.1`) | The router's own (ISP/public). **Not Technitium, on purpose** |
    | MikroTik's own resolver | `/ip dns` | `8.8.8.8`, `1.1.1.1` (network gear doesn't depend on the lab) |
    | Technitium servers themselves | `pi-1` NetworkManager / LXC `nameserver` | `1.1.1.1`, `8.8.8.8` (a DNS server doesn't depend on itself) |

- **VLAN 1 stays off Technitium on purpose:** the whole lab is sometimes shut down, and the rest of the house must keep working. Home devices reach `*.home.capilabs.dev` only through Tailscale split DNS, which doesn't touch any other name. Don't add Technitium to the home router's DHCP.
- Before 2026-12-18 the MikroTik DHCP handed out `192.168.10.2`, `1.1.1.1`, gateway. With `.2` down, clients fell back to Cloudflare and `*.home` names broke. Changed with:

    ```bash
    /ip dhcp-server network set [find] dns-server=192.168.10.2,192.168.10.3,192.168.10.4
    /ip dhcp-server network print
    ```

- The MikroTik still has `allow-remote-requests: yes` on its own resolver (public upstreams). Nothing is pointed at it any more (the gateway was removed from DHCP). TODO: once no static host uses a `192.168.x.1` resolver, consider `/ip dns set allow-remote-requests=no`.
- With `.2` down, Linux clients without systemd-resolved wait for a timeout (5 s default) on each lookup before trying `.3`. `options timeout:1 attempts:2` in `/etc/resolv.conf` shortens it. A [keepalived VIP](../services/technitium-dns-ha.md) would remove the wait completely; it's optional now.
- TODO: failover test — `sudo systemctl stop dns` on `pi-1`, check `getent hosts dns2.home.capilabs.dev` and `getent hosts deb.debian.org` from a VM, a Proxmox node and a Tailscale device, then `sudo systemctl start dns`.
- All three run natively (no Docker), so DNS doesn't depend on the Swarm stack. The Primary used to be LXC 108 (moved off Docker Compose on `docker-dev-1`).
- Build / rebuild / migrate: [Technitium DNS in an LXC](../services/technitium-dns-lxc.md) (script: `scripts/proxmox/create-technitium-lxc.sh`).
- The Primary moved to `pi-1` on 2026-12-18 so DNS and zone edits survive a full Proxmox outage, see [pi-1 → DNS migration](../platforms/pi-1.md#dns-migration).
- TODO: list zones, conditional forwarders and upstream resolvers.

## NFS

- DXP2800 exports NFS on VLAN 20 (`192.168.20.2`), mounted cluster-wide.
