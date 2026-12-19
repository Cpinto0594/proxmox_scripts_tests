# Technitium DNS: virtual IP with keepalived

One DNS address for every client, `192.168.10.10`, that moves between the three
Technitium servers. If `pi-1` goes down, a Secondary takes over the address in a few
seconds, and clients don't notice.

!!! note "Status: optional, not applied (2026-12-18)"
    On 2026-12-18 every lab client got all three servers (`.2`, `.3`, `.4`): MikroTik DHCP,
    Tailscale split DNS, the Proxmox nodes and the VMs (see
    [network → DNS](../network/README.md#dns)). Lookups now survive any one server being down,
    so this VIP is no longer needed for that. What it would still add: no timeout wait on
    clients that keep asking `.2` first while it's down. Nothing on this page has been applied.
    Commands are written for the current layout, see
    [Technitium DNS (LXC) → Current cluster](technitium-dns-lxc.md#current-cluster).

## Why

Every Technitium server answers DNS on its own. When the Primary (`.2`) is down, the
Secondaries keep serving the zones they've synced and keep forwarding public names. The
problem was the clients (as of 2026-12-18, before they got all three servers):

- **Tailscale** had `.2` as the only global nameserver with override on, so with `.2` down
  every tailnet device lost all DNS. Fixed: split DNS only, `.2`, `.3`, `.4`.
- **Clients with a second resolver** still ask `.2` first on every lookup and wait for a
  timeout (5 s by default on Linux without systemd-resolved) before trying `.3`. Things work,
  but slowly. This is what the VIP still solves.

A DNS load balancer (e.g. dnsdist) would just be a new single point of failure. A virtual IP
(VRRP) shared by the DNS servers themselves isn't: the address never goes away, it only
moves. The [Postgres cluster](patroni-cluster-guide.md) already uses keepalived the same way
(`192.168.40.120`).

## Design

```mermaid
flowchart LR
    c[Clients<br/>DHCP · Tailscale split DNS<br/>Proxmox nodes · VMs] --> vip((VIP<br/>192.168.10.10))
    vip -- normally --> pi[pi-1 · .2<br/>Primary<br/>priority 150]
    vip -. pi-1 down .-> l108[LXC 108 · .3<br/>Secondary<br/>priority 100]
    vip -. both down .-> l101[LXC 101 · .4<br/>Secondary<br/>priority 50]
    pi <-. VRRP unicast .-> l108
    pi <-. VRRP unicast .-> l101
    l108 <-. VRRP unicast .-> l101
```

| Node | Real IP | keepalived priority | Holds the VIP |
|---|---|---|---|
| `pi-1` | `192.168.10.2` | 150 | Normally |
| LXC 108 | `192.168.10.3` | 100 | When `pi-1` is down or its DNS check fails |
| LXC 101 | `192.168.10.4` | 50 | When both others are down |

- **VIP:** `192.168.10.10/24` on VLAN 10 (free on 2026-12-18: no ping reply, not in the IP plan).
- **VRRP:** `virtual_router_id 53`, unicast between the three real IPs (no multicast, which
  is the safer choice inside containers and across the Proxmox bridge). The Postgres VIP uses
  ID 51 on VLAN 40, a different network, so they don't clash.
- **Health check:** every 2 s each node asks its own Technitium for the `home.capilabs.dev` SOA.
  The zone is local on all three, so the check doesn't depend on the internet. Two failures in
  a row put the node in FAULT and it drops the VIP. Two successes bring it back.
- **Preemption** (keepalived's default): when `pi-1` recovers, it takes the VIP back.
- The node IPs don't change, so the Technitium cluster and the Traefik console failover
  ([Web console through Traefik](technitium-dns-lxc.md#web-console-through-traefik)) are
  not affected. The cluster Primary is still `pi-1`; the VIP only decides who answers
  queries on `.10`.

## Before you start

- **Unprivileged LXC:** LXC 108 (and probably 101) is unprivileged. keepalived needs to add an
  address to the container's own `eth0` and send VRRP packets. This usually works in an
  unprivileged container, but TODO: confirm on LXC 108. If keepalived logs `Operation not
  permitted`, see [Troubleshooting](#troubleshooting).
- **Technitium listens on all addresses** (`0.0.0.0:53`, the default under Settings →
  General → DNS Server Local End Points), so it answers on the VIP without changes. TODO:
  confirm on each node.
- **VRRP password:** 8 characters max, the same on all three nodes. Store it in Infisical,
  e.g. `infisical:/homelab/technitium/keepalived-auth-pass` (TODO: confirm path). VRRP's
  password is a sanity check against mistakes, not real security.

## 1. Install (all three nodes)

On `pi-1`:

```bash
sudo apt update && sudo apt install -y keepalived bind9-dnsutils
```

On LXC 108 and LXC 101 (from their Proxmox node, or `pct enter <CTID>` and drop `pct exec`):

```bash
pct exec 108 -- bash -c 'apt-get update && apt-get install -y keepalived bind9-dnsutils'
```

## 2. Health-check script (all three nodes)

As root (`sudo -i` on the Pi, `pct enter <CTID>` on the LXCs):

```bash
cat > /usr/local/bin/check-technitium.sh <<'EOF'
#!/bin/sh
# Healthy = the local Technitium answers NOERROR for a zone it hosts.
dig +time=1 +tries=1 @127.0.0.1 home.capilabs.dev SOA | grep -q 'status: NOERROR'
EOF
chmod 755 /usr/local/bin/check-technitium.sh
/usr/local/bin/check-technitium.sh && echo healthy || echo UNHEALTHY
```

## 3. keepalived config (all three nodes)

Run as root on each node, with that node's values:

| Node | `PRIO` | `SELF` | `PEERS` |
|---|---|---|---|
| `pi-1` | `150` | `192.168.10.2` | `192.168.10.3 192.168.10.4` |
| LXC 108 | `100` | `192.168.10.3` | `192.168.10.2 192.168.10.4` |
| LXC 101 | `50` | `192.168.10.4` | `192.168.10.2 192.168.10.3` |

Example for `pi-1`; change the first line on the other nodes. The password is asked for, so it
doesn't end up in shell history:

```bash
PRIO=150 SELF=192.168.10.2 PEERS="192.168.10.3 192.168.10.4"
read -rsp 'VRRP password (max 8 chars): ' VRRP_PASS; echo

cat > /etc/keepalived/keepalived.conf <<EOF
global_defs {
    router_id $(hostname)
    enable_script_security
    script_user root
}

vrrp_script chk_technitium {
    script "/usr/local/bin/check-technitium.sh"
    interval 2
    timeout 3
    fall 2
    rise 2
}

vrrp_instance DNS_VIP {
    state BACKUP
    interface eth0
    virtual_router_id 53
    priority ${PRIO}
    advert_int 1
    unicast_src_ip ${SELF}
    unicast_peer {
$(for p in $PEERS; do echo "        $p"; done)
    }
    authentication {
        auth_type PASS
        auth_pass ${VRRP_PASS}
    }
    virtual_ipaddress {
        192.168.10.10/24 dev eth0
    }
    track_script {
        chk_technitium
    }
}
EOF
chmod 600 /etc/keepalived/keepalived.conf
unset VRRP_PASS
```

- All nodes start as `BACKUP`; the highest priority wins the election, so `pi-1` becomes
  MASTER without hard-coding it.
- `virtual_router_id`, the password and the VIP must match on all three.

## 4. Start and check

On each node, `pi-1` first:

```bash
systemctl enable --now keepalived
journalctl -u keepalived -n 20 --no-pager
```

Only `pi-1` should hold the VIP:

```bash
ip -4 addr show eth0 | grep 192.168.10.10
```

From another machine on the LAN or over Tailscale:

```bash
dig @192.168.10.10 example.com +short
dig @192.168.10.10 dns.home.capilabs.dev +short
```

`dig` printing `reply from unexpected source` means Technitium answers from its real IP
instead of the VIP, see [Troubleshooting](#troubleshooting).

## 5. Failover test

In a maintenance window. Keep a query loop running from another machine:

```bash
while true; do printf '%s ' "$(date +%T)"; dig @192.168.10.10 dns.home.capilabs.dev +short +time=1 +tries=1 || echo FAIL; sleep 1; done
```

On `pi-1`, stop Technitium. Within about 4–5 s the VIP should move to LXC 108:

```bash
sudo systemctl stop dns
```

```bash
pct exec 108 -- ip -4 addr show eth0
```

Start it again; the VIP goes back to `pi-1`:

```bash
sudo systemctl start dns
```

Also try `sudo systemctl stop keepalived` on `pi-1`, and a full reboot of the Pi.

## 6. Point clients at the VIP

Only after step 5 passes. Keep a real server as a second resolver, so a keepalived mistake
doesn't take DNS down:

- **Tailscale:** admin console → DNS → split DNS for `home.capilabs.dev`: `192.168.10.10`, then
  `192.168.10.3`. Keep the global override off.
- **MikroTik DHCP** (VLANs 10–40):

    ```bash
    /ip dhcp-server network set [find] dns-server=192.168.10.10,192.168.10.3,192.168.10.4
    ```

- **Proxmox nodes** (each node):

    ```bash
    pvesh set /nodes/$(hostname)/dns --search capilabs.dev --dns1 192.168.10.10 --dns2 192.168.10.3 --dns3 192.168.10.4
    pvesh get /nodes/$(hostname)/dns
    ```

- **VMs with static DNS:** change `192.168.10.2` to `192.168.10.10` in each one's network
  config (netplan or `/etc/resolv.conf`).
- **Not** the home router (VLAN 1): it stays off the lab DNS on purpose, see
  [network → DNS](../network/README.md#dns).

## Troubleshooting

- **VIP on more than one node** (split brain): the nodes can't hear each other. Check VRRP
  (IP protocol 112) isn't filtered, the `unicast_peer` lists, and that the password and
  `virtual_router_id` match:

    ```bash
    journalctl -u keepalived -f
    tcpdump -ni eth0 vrrp
    ```

- **`Operation not permitted` in an LXC** when adding the VIP or opening the VRRP socket: the
  unprivileged container lacks a capability. TODO: record the fix once seen. Options: leave
  keepalived only on `pi-1` and the LXC that works, or adjust the container's config on the
  Proxmox node.
- **`reply from unexpected source`:** Technitium replies from the real IP. Add
  `192.168.10.10:53` to Settings → General → DNS Server Local End Points next to `0.0.0.0:53`.
  Nodes that don't hold the VIP then need `net.ipv4.ip_nonlocal_bind=1` to bind it. TODO: check
  whether this is needed at all.
- **The VIP stays on `pi-1` while its DNS is broken:** run the check script by hand; it must
  exit non-zero when `dns` is stopped.

## Rollback

Point clients back at `192.168.10.2`, `.3`, `.4` (step 6 in reverse), then on each node:

```bash
systemctl disable --now keepalived
```
