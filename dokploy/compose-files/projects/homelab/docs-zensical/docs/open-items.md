# Open items

## Problems

### Swarm: stale advertise address on `docker-dev-1`
- `docker-dev-1` advertises a stale address internally (matching none of its interfaces) instead of `192.168.40.10`; `docker-worker-1` drops to `Down` after manager-side events.
- `swarm init --force-new-cluster --advertise-addr` didn't take (known bug).
- Candidate fix: `docker swarm leave --force` + fresh `docker swarm init --advertise-addr 192.168.40.10`, then rejoin worker. **On hold** — requires redeploying every Dokploy stack. Decision pending.
- TODO: inventory of stacks/secrets/networks to back up before doing it.

### Headlamp unreachable via Tailscale on mobile data
- Works on WiFi/LAN. MetalLB hands out IPs from 192.168.30.210–250 (VLAN 30).
- Fix in progress: advertise VLANs 10/30/40 from both Proxmox hosts, approve the routes, add split DNS. Close this item once Headlamp and a `*.home.capilabs.dev` app load from a phone on mobile data.

## Planned work
- [ ] Patroni HAProxy: add `option tcplog`, `timeout client 30m`, `timeout server 30m` to `listen postgres_primary` on `pg1`–`pg3` (stock 50 s timeouts drop idle connections). See [guide 3.6](services/patroni-cluster-guide.md#36-haproxy-all-three).
- [ ] Regenerate SSH host keys on `pg1`–`pg3`: all three share one key (cloned VMs). See [gotchas](gotchas.md#vms-disks).
- [ ] Patroni cluster is now the main Postgres: review hardening (TLS, `scram-sha-256` in `pg_hba`, Databasus backups of each app DB, monitoring). TODO: check what is already done.
- [ ] Move Forgejo / Portainer logins to [authentik](services/authentik.md) SSO (OIDC where the app supports it, otherwise [forward auth](services/authentik-forward-auth.md)). Dozzle is done; Beszel is set up (below).
- [ ] Beszel OIDC: confirm login on the public and local URLs, record the scope-mapping option and authentik hostnames used, then set `DISABLE_PASSWORD_AUTH=true`. See [Beszel](services/beszel.md#authentication-authentik-oidc).
- [ ] Dozzle SSO: confirm the public provider/login (`dozzle.homelab.capilabs.dev`), bind an admin group to the Dozzle applications, delete the old `users.yml` on both nodes. See [Dozzle](services/dozzle.md#authentication-authentik-sso).
- [ ] Fill the `TODO:`s on the new app pages: Termix stack name / deployed? ([Termix](services/termix.md)), `forgejo-runner2` on `docker-dev-1` ([Forgejo](services/forgejo.md#runners)), cloudflared compose uses `infra-network` but declares `dokploy-network` ([Cloudflare Tunnel](services/cloudflared.md)).
- [ ] Wake-on-LAN (configured on all nodes 2026-11-27, NICs on VLAN 40, wake from power-off works on each node; NICs moved to VLAN 10 on 2026-12-19): record the exact BIOS setting names, and paste each node's `/etc/network/interfaces` and check output (the docs were written from the planned change). See [Wake-on-LAN](network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics).
- [ ] SODOLA switch: ports and MACs recorded (2026-11-27, see [SODOLA port map](inventory/hardware.md#sodola-port-map)). VLANs set 2026-11-27 (ports 1–3 access VLAN 40, port 8 / `ether8` trunk with VLAN 40 tagged), changed 2026-12-19 (ports 1–3 access VLAN 10, VLAN 10 added to the uplink). Still to do: record what's on ports 4–7, and decide whether to trunk VLANs 10–40 so the onboard NICs work for failback (test WoL with tagged frames first).
- [ ] Future enhancement: active-backup bond (USB 2.5G primary, onboard 1G standby) under `vmbr1` on each Proxmox host, for automatic NIC failover. Needs the SODOLA port and uplink trunked for VLANs 10–40 first. See [active-backup bond](network/usb-2.5g-adapters.md#future-enhancement-active-backup-bond).
- [ ] ZFS replication + HA for node maintenance: buy one enterprise SATA SSD per node (Samsung PM893 / PM883, 960 GB or larger), create pool `tank` on each, cap the ARC, move guest disks off `local-lvm`, add replication jobs and HA resources. Check first: a free 2.5" bay in each node, guests with CPU type `host`, passthrough devices. See [ZFS replication + HA](platforms/proxmox-replication-ha.md).
- [ ] MariaDB Galera ×3 + MaxScale.
- [ ] Comet X KVM: record which host is on each port, its switch port and power source, static vs DHCP, the DNS record and cert for `kvm.home.capilabs.dev`, whether the OptiPlex console works through it, remote access (VLAN 1 isn't on Tailscale),. See [hardware](inventory/hardware.md#remote-management-kvm).
- [ ] NAS remote power (working since 2026-12-21), left to do: test a wake after a power loss; measure and record UpSnap's wake and shutdown timeouts; record the UGOS WoL menu path and power-recovery setting; check whether a UGOS update or the SSH toggle wipes `/etc/ssh/sshd_config.d/50-upsnap.conf`, `nas-power`, the sudo rule or `authorized_keys` (without the drop-in the UpSnap key gets a full shell); decide whether `wol_user` can leave UGOS's `admin` group. See [NAS → Remote power on/off](platforms/nas.md#remote-power-onoff).
- [ ] MikroTik (2026-12-20): retire `docs/crs310-homelab-vlans (1).rsc` (live export in `network/mikrotik.rsc` and restore script `network/mikrotik-restore.rsc` since 2026-12-21); copy the binary backup `crs310.backup` (saved 2026-12-21) off the router, e.g. to the NAS; record the `LAN` interface-list members and why management was cut off on 2026-12-20; find out what uses the `reverse-proxy` service (443) and disable or limit it (telnet, ftp and the API were turned off and ssh/winbox/www limited by address on 2026-12-21). See [MikroTik CRS310](network/mikrotik.md).
- [ ] UPS automated shutdown: planned with NUT on [`pi-1`](pi-1/README.md). TODO: check the Forza BT-601 has a USB data port NUT supports.
- [ ] [`pi-1`](pi-1/README.md) deferred (2026-12-20): NUT for UPS shutdown, Uptime Kuma with Slack alerts.
- [ ] [Backrest](pi-1/backrest.md) on `pi-1` (2026-12-23): keep both repository passwords offline. Later: back up the other `~/docker` stacks, add an offsite copy and a check that notices when the Pi itself is down.
- [ ] Infisical (loaded 2026-12-21, see [secrets inventory](services/infisical-secrets.md)): store the rows still marked ☐ (Proxmox 2FA recovery and Terraform API token, MikroTik backup password, Technitium API token and VRRP password, Forgejo runner token and SMTP, account recovery codes, registrar login, Tailscale auth key); keep the bootstrap secrets offline and record where; document `PROXMOX_VE_CERT_ISSUER_TOKEN` and `HOMELAB_IDENTITY_SECRET`; delete `/Authentic` (after checking it matches `/authentik`) and the empty `/FOLDERNAME` folders; upgrade the server past `v0.135.0` so the CLI can be unpinned from 0.43.133.
- [ ] Databasus: back up the Infisical database ([steps](services/databasus.md#example-infisical)) and test a restore; check that the tenant-os backups succeed, since `init-db-script.sh` grants no access to sequences, then fix both copies ([details](services/databasus.md#the-older-init-db-scriptsh)).
- [ ] Long term: replace mini PCs with servers.
