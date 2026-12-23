# Raspberry Pi 5 management node (`pi-1`)

A small always-on node outside the Proxmox cluster. It keeps DNS, remote access, UPS
shutdown and monitoring running while the Proxmox nodes are down.

!!! note "Status (2026-12-18)"
    Hardware, OS, NVMe boot, network, Raspberry Pi Connect and cooling are done and checked on
    the device. On 2026-12-18 the Pi moved to VLAN 10 (MikroTik `ether7`), first on
    `192.168.10.4`, then the same day to `192.168.10.2`, swapped with LXC 108 (now `.4`), see
    [Network](network.md). Technitium is installed and has been the cluster **Primary** since
    2026-12-18. Docker and [Traefik](traefik.md) run since 2026-12-18.
    [UpSnap](#upsnap) moved here from `docker-dev-1` on 2026-12-19. [Dockge](#dockge),
    [Beszel](beszel.md), [Dozzle](dozzle.md) and [Tailscale](network.md#tailscale) run since 2026-12-20. NUT
    and Uptime Kuma are deferred (2026-12-20). [Backrest](backrest.md) backs up Technitium since
    2026-12-23. See [next steps](#next-steps).

| Page | What's in it |
|---|---|
| [Hardware and OS](hardware.md) | Board, HAT, NVMe boot, cooling, microSD, OS, maintenance |
| [Network and remote access](network.md) | VLAN 10, MikroTik `ether7`, NetworkManager profiles, IP change, Raspberry Pi Connect, Tailscale |
| [DNS (Technitium Primary)](dns.md) | How the Pi became the Technitium cluster Primary |
| [Docker](docker.md) | Docker install, memory cgroup |
| [Traefik](traefik.md) | The Pi's reverse proxy, certificates, label pattern |
| [Beszel (pi-1)](beszel.md) | The Pi's own monitoring hub + agent |
| [Dozzle (pi-1)](dozzle.md) | The Pi's own log viewer |
| [Backrest](backrest.md) | Daily backups of the Technitium config to the microSD and the NAS |
| [Dockge](../services/dockge.md) | Web UI for the Pi's compose stacks |
| [UpSnap](../services/upsnap.md) | Wake-on-LAN and SSH shutdown for the Proxmox nodes and the NAS |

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
  [DNS migration](dns.md#dns-migration) and [Technitium DNS (LXC)](../services/technitium-dns-lxc.md).
- **Remote access:** a [Tailscale](network.md#tailscale) subnet router that keeps working when the cluster
  is off, installed 2026-12-20 (see [subnet routes](../inventory/ip-plan.md#subnet-routes)).
- **UPS:** NUT client or server for UPS-triggered shutdowns of the Proxmox nodes. TODO:
  check whether the Forza BT-601 has a USB data port NUT supports.
- **Monitoring:** Uptime Kuma, outside the cluster so it can report the cluster being down.
  [Beszel](beszel.md) (its own hub, separate from the Swarm one) runs here since 2026-12-20 for the
  Pi's own CPU, memory, disk and container stats.
- **Wake-on-LAN:** [UpSnap](../services/upsnap.md) since 2026-12-19, so every Proxmox node can be
  woken (and shut down) while the cluster is off. See [UpSnap](#upsnap).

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

## Next steps

1. ~~Soak test: a few cold boots, then check `dmesg` for NVMe errors.~~ Done 2026-12-20.
2. ~~Confirm the network checks in [Network](network.md).~~ Done 2026-12-20.
3. ~~[DNS migration](dns.md#dns-migration): install Technitium, join the cluster, promote to
   Primary.~~ Done 2026-12-18.
4. ~~Install Tailscale and advertise the subnet routes.~~ Done 2026-12-20.
5. Configure NUT against the UPS. Deferred 2026-12-20.
6. Install Uptime Kuma with Slack alerts. Deferred 2026-12-20.
7. ~~Back up the Technitium configuration to `/mnt/sdcard` and to the NAS.~~ [Backrest](backrest.md), done
   2026-12-23, alert and restore tested.

Tracked in [open items](../open-items.md).
