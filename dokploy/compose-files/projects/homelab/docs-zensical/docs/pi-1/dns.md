# DNS (`pi-1` as Technitium Primary)

`pi-1` runs Technitium natively and is the DNS cluster **Primary**. How a node is built and run: [Technitium DNS (LXC)](../services/technitium-dns-lxc.md). The VIP: [Technitium DNS VIP](../services/technitium-dns-ha.md).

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
   use first (see [Changing the IP](network.md#changing-the-ip)). LXC 108 moved to `192.168.10.4` through a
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
