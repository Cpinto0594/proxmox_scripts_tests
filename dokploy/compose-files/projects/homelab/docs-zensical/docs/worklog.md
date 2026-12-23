# Work log

Chronological record of work done on the homelab and this repo, newest first.
Each entry: what changed, why, files touched, and follow-ups. Keep the detailed
"how" on the relevant topic page and link to it from here.

---

## 2026-12-23 — Daily Technitium backups with Backrest on `pi-1`

**What:**

- New stack `pi-1/docker/backrest/`: Backrest 1.15.1 behind the Pi's Traefik, with a hook script that
  exports the Technitium config through its API before each backup. The script was tested against a
  fake API (good token, bad token, server down); the owner deployed the stack and configured the
  repositories and plans on the Pi.
- Two restic repositories: microSD (14 daily) and NAS over NFS (14 daily, 8 weekly, 6 monthly). NFS
  is mounted on demand at `/mnt/nas/restic-backups`.
- Read-only ACL for `carlosp` on the export folder, tested in a container.
- Settings, folders, retention, restore and troubleshooting: [Backrest](pi-1/backrest.md).

**Why:** the Secondaries replicate mistakes, so they aren't a backup. NFS over SFTP because the NAS
already serves it and UGOS restricts SSH. Running as a non-root NAS user was tried and dropped by the
owner.

**Files:** `pi-1/docker/backrest/` (`compose.yml`, `.env.sample`, `scripts/technitium-export.sh`),
`docs-zensical/zensical.toml`, `docs-zensical/docs/pi-1/backrest.md` (new), `pi-1/README.md`,
`platforms/nas.md`, `services/README.md`, `services/infisical-secrets.md`,
`services/technitium-dns-lxc.md`, `gotchas.md`, `open-items.md`, `worklog.md`. Outside the repo: NFS
share on the NAS, `/etc/fstab` on `pi-1`, Technitium API token and A record.

**Follow-ups:**

- [x] Both plans run, the Slack alert and a restore from the NAS work, and the NAS is on at 03:30
  (confirmed by the owner).
- [ ] Store the new secrets in Infisical and keep both repository passwords offline.
- [x] Record the NFS export path (`/volume1/restic_backups`).

---

## 2026-12-21 — Databasus backup role documented

**What:**

- Reusable steps to create the read-only `databasus_backups` role, with Infisical as the example, in
  [Databasus](services/databasus.md#add-a-backup-user-to-a-database). Documentation only: the role
  hasn't been created and nothing was run on a server.
- Located `init-db-script.sh` (`tenantos/registrardb/` and `tenantos/tenantsdb/`) and noted that it
  grants no access to sequences, which can make `pg_dump` fail.

**Why:** Infisical's database isn't listed among the Databasus backups, and future databases need the
same role.

**Files:** `docs-zensical/docs/services/databasus.md`, `services/infisical.md`,
`services/infisical-secrets.md`, `open-items.md`, `worklog.md`.

**Follow-ups:**

- [ ] Create the role on `infisical-db`, add it to Databasus and test a restore.
- [ ] Check the tenant-os backups and fix both `init-db-script.sh` copies.

---

## 2026-12-21 — Homelab credentials loaded into Infisical

**What:**

- **Credentials stored (by the owner)** from the [secrets inventory](services/infisical-secrets.md)
  with a throwaway seed script (not in the repo: it held the values). Projects `homelab`,
  `tenantos`, `mine`; environment `prod`; one folder per service under `/`.
- **Path scheme settled:** `infisical:/<project>/<folder>/<KEY>`. The key is the env var the app
  reads; otherwise the name in `UPPER_SNAKE`. Usernames were added next to every password
  (`<PREFIX>_USERNAME`, or the app's env var such as `PG_USER` / `POSTGRES_USER`).
- **Docs updated to the real paths.** The inventory now lists the username and secret path of every
  credential and what's stored (key names checked against Infisical on 2026-12-21, values never
  read). The old kebab-case paths (`infisical:/homelab/authentik/secret-key`, …) were replaced on
  every page that used them.
- **CLI version problem found:** CLI 0.46.3 failed with `CallGetRawSecretsV3 Unsuccessful response`.
  CLI 0.43.134+ calls `/api/v4/secrets`, which server `v0.135.0` doesn't have (404). Found by testing
  downloaded CLI versions against the server; 0.43.133 is the last one that uses the old route. The
  owner installed 0.43.133 and loaded the secrets with it.

**Why:** the docs referenced Infisical paths that didn't exist yet; now every credential has a real
path, so pages can point to it instead of "the owner's usual password".

**Files:** `docs-zensical/docs/services/infisical-secrets.md`, `services/infisical.md`,
`gotchas.md`, `open-items.md`, `README.md`, `inventory/hardware.md`, `network/mikrotik.md`,
`services/authentik.md`, `services/beszel.md`, `services/cloudflared.md`, `services/databasus.md`,
`services/dockge.md`, `services/dozzle.md`, `services/forgejo.md`,
`services/technitium-dns-ha.md`, `services/technitium-dns-lxc.md`, `pi-1/beszel.md`,
`pi-1/traefik.md`, `worklog.md`. Changes outside the repo: Infisical (folders and secrets), CLI
pinned to 0.43.133 on the owner's workstation.

**Follow-ups:**

- [ ] Store the rows still marked ☐ in the inventory.
- [ ] Document `PROXMOX_VE_CERT_ISSUER_TOKEN` and `HOMELAB_IDENTITY_SECRET`.
- [ ] Delete `/Authentic` (after checking it matches `/authentik`) and the empty `/FOLDERNAME`
  folders.
- [ ] Upgrade the Infisical server, then unpin the CLI.
- [ ] Delete the seed script and the test CLI downloads from the workstation.

---

## 2026-12-21 — MikroTik services hardened; restore script

**What:**

- **Router services hardened (run by the owner on the MikroTik):**

    ```bash
    /ip service disable telnet,ftp,api,api-ssl
    /ip service set ssh,winbox,www address=192.168.1.0/24,192.168.10.0/24
    ```

    SSH, WinBox and the web UI now only answer from VLAN 1 and VLAN 10; telnet, FTP and the RouterOS
    API are off. `reverse-proxy` (443) was left as is.
- **Restore script** `network/mikrotik-restore.rsc` built from the live `/export terse`
  (2026-12-20 23:27, RouterOS 7.25.3) and follow-up prints, to rebuild the router after a wipe.
  Includes the service hardening and the NAS static ARP entry (added after the export).
- **Backups taken (run by the owner, 2026-12-21):** export `/export hide-sensitive file=mikrotik`
  (00:28), copied into the repo as `network/mikrotik.rsc`. It matches `mikrotik-restore.rsc`.
  Binary backup `/system backup save name=crs310` (00:30, `crs310.backup`, 37.8 KiB), still only on
  the router's flash.

**Why:** close the plain-text and unused management services, and keep the router's management to
the home LAN and the management VLAN. The restore script is the backup if the router has to be reset.

**If something breaks later:** a tool that can't reach the router over SSH, WinBox, the web UI or the
API is most likely hitting this change. See [MikroTik → If something can't reach the router any more](network/mikrotik.md#if-something-cant-reach-the-router-any-more).

**Files:** `docs-zensical/docs/network/mikrotik.md` (section 11, "Back up the config"),
`docs-zensical/docs/network/mikrotik-restore.rsc` (new), `docs-zensical/docs/network/mikrotik.rsc` (new, export), `docs-zensical/docs/gotchas.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/worklog.md`. Change on the device (not in the repo): MikroTik `/ip service`.

**Follow-ups:**

- [ ] Find out what uses `reverse-proxy` (443) on the router; disable it or limit it by address.
- [ ] Copy `crs310.backup` off the router (NAS?); retire `docs/crs310-homelab-vlans (1).rsc`.
- [ ] Bring the rest of `mikrotik.md`, `hardware.md` and `pi-1.md` in line with the 2026-12-20 export
  (firewall, `LAN` list, `ether7` empty, pi-1 on SODOLA port 4, `ether6` = KVM).

---

## 2026-12-21 — NAS wake and shutdown from UpSnap working

**What:**

- **Wake-on-LAN debugged (2026-12-20).** On the NAS: NIC `eth0`, MAC `6c:1f:f7:e2:e7:d6`,
  `Wake-on: g`. The router's ARP entry had the same MAC. UGOS has no `tcpdump`, so a `python3`
  raw-socket sniffer on the NAS confirmed the router's `/tool wol interface=vlan-20` frame arrives
  (EtherType `0x0842` from `04:f4:1c:0c:60:a2`). With the real MAC, `/tool wol` woke the NAS from a
  clean shutdown. The first failure was most likely a mistyped MAC (not proven).
- **Shutdown key on the NAS (2026-12-20).** UpSnap's existing key (`upsnap-shutdown`) added to
  `wol_user`'s `authorized_keys` with `restrict,from="192.168.10.2",command="/usr/local/sbin/nas-power"`;
  wrapper `/usr/local/sbin/nas-power` (`check` / `poweroff`), sudo rule `/etc/sudoers.d/nas-power`
  for the one `systemd-run … poweroff` command; NAS host key added to `~/docker/upsnap/ssh/known_hosts`
  on `pi-1`.
- **UGOS `ForceCommand` found and overridden (2026-12-20).** The first `check` test returned
  `/bin/bash: line 1: check: command not found`: UGOS's `sshd_config` line 123 sets
  `ForceCommand /etc/ssh/force_command.sh`, which beats the key's `command=` and runs any command for
  `admin` users, so the key had a full shell. Fixed with `/etc/ssh/sshd_config.d/50-upsnap.conf`
  (`Match User wol_user Address 192.168.10.2` → `ForceCommand /usr/local/sbin/nas-power`), checked
  with `sshd -T -C`, applied with `systemctl reload ssh`. From `pi-1`: `check` → `ok DXP2800-305D`,
  `hostname` → `denied: hostname`.
- **Wake path changed (2026-12-21).** The planned `upsnap` user on the MikroTik (SSH relay for
  `/tool wol`) was dropped, as was a relay through the Proxmox nodes (`etherwake` on `vmbr1.20`):
  the owner didn't want a router user or the nodes involved. Neither was applied. Instead one static
  ARP entry on the MikroTik, `192.168.20.2 → 6C:1F:F7:E2:E7:D6` on `vlan-20` (status `permanent`),
  and UpSnap's built-in wake with netmask `255.255.255.255`, so the magic packet goes unicast to the
  NAS and the router can deliver it while the NAS is off.
- **UpSnap device `nas` added (2026-12-21):** `192.168.20.2`, `6C:1F:F7:E2:E7:D6`, netmask
  `255.255.255.255`, no wake command, shutdown over SSH as `wol_user`. Owner tested shutdown and
  wake from UpSnap: both worked.

**Why:** remote power on/off for the NAS from UpSnap, like the Proxmox nodes, without a user on the
router or a dependency on the nodes.

**Files:** `docs-zensical/docs/platforms/nas.md` (section rewritten from plan to as-built),
`docs-zensical/docs/network/mikrotik.md`, `docs-zensical/docs/services/upsnap.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/inventory/hardware.md`,
`docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/worklog.md`. Changes on devices (not in the repo): NAS (`nas-power`, sudoers
rule, `authorized_keys`, sshd drop-in), MikroTik (static ARP entry), `pi-1` (`known_hosts`), UpSnap
(device `nas`).

**Follow-ups:**

- [ ] Wake after a power loss; measure the wake and shutdown timeouts and record the values set in UpSnap.
- [ ] After each UGOS update: check the sshd drop-in, `nas-power`, the sudo rule and `authorized_keys` survived.
- [ ] Record the UGOS WoL menu path and power-recovery setting; decide whether `wol_user` can leave `admin`.

---

## 2026-12-20 — MikroTik CRS310 config page; NAS SSH on; WoL first try failed

**What:**

- New page [MikroTik CRS310](network/mikrotik.md), built from the original setup script
  `docs/crs310-homelab-vlans (1).rsc`, step by step, rewritten with the router's live names (`bridge`,
  `vlan-10`–`vlan-40`, renamed from `bridge1` / `vlan10-mgmt` …) and current values: port map,
  VLAN table, DHCP DNS (Technitium), the live 4-rule input firewall (`drop in-interface-list=!LAN`),
  services, users, WoL, backup/export. A table lists where the script and the router differ.
  Unchecked steps (home-router routes, NAT, pools, forward chain, `LAN` members) are `TODO:`.
  Added to the nav under Network. The short live-config notes on [network](network/README.md) moved there.
- [NAS](platforms/nas.md): SSH on (port 22, host key fingerprint recorded; UGOS runs on Debian 12).
  The first Wake-on-LAN test from the MikroTik (`/tool wol interface=vlan-20`) didn't wake it; the
  checks to find out why are on the page. Step 4 now says `vlan-10` must be in the router's `LAN` list.
- Router management was cut off from the workstation for a while: ping worked, SSH/WinBox/web timed
  out (input rule `drop in-interface-list=!LAN`). It came back later; cause not found yet. After that,
  the browser's `ERR_ADDRESS_UNREACHABLE` and WinBox-by-MAC's `Device not responding` were the Mac,
  not the router: macOS Local Network permission, and connect WinBox by IP ([gotchas](gotchas.md#proxmox-storage-network)).

**Why:** setting up the NAS's remote power on/off from UpSnap; the router's config was only in an
out-of-date script.

**Files:** `docs-zensical/docs/network/mikrotik.md` (new), `docs-zensical/zensical.toml`,
`docs-zensical/docs/network/README.md`, `docs-zensical/docs/platforms/nas.md`,
`docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] NAS WoL: `ether5` link while off, `Wake-on:` on the NAS NIC, tcpdump during `/tool wol`.
- [ ] MikroTik: export the live config to `docs/network/mikrotik.rsc`, record `LAN` members and the
      lockout cause, the `TODO:`s on the page, service hardening.

---

## 2026-12-20 — Old UpSnap Dokploy files kept as a backup

**What:** kept `dokploy/compose-files/projects/homelab/upsnap/compose.yml` and
`dokploy/traefik/dynamic/upsnap.yml` in the repo instead of deleting them, and added a "RETIRED,
backup only" header to both pointing at the live copies in `pi-1/docker/`. The
[UpSnap migration](services/upsnap.md#migration-to-pi-1) cleanup step and the services table now say so.

**Why:** owner's choice, as a fallback in case UpSnap has to go back to `docker-dev-1`.

**Files:** `dokploy/compose-files/projects/homelab/upsnap/compose.yml`,
`dokploy/traefik/dynamic/upsnap.yml`, `docs-zensical/docs/services/upsnap.md`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/worklog.md`

---

## 2026-12-20 — Technitium consoles: docs match the Traefik config

**What:** rewrote [Web console through Traefik](services/technitium-dns-lxc.md#web-console-through-traefik)
to match `technitium.yml`, which is identical on both Traefiks (owner confirmed; the repo copies
`pi-1/docker/traefik/config/dynamic/technitium.yml` and `dokploy/traefik/dynamic/technitium.yml`
match). `pi-1`'s Traefik is active (the `dns`, `dns1`–`dns3` A records point to `192.168.10.2`),
`docker-dev-1`'s is the standby. `dns` fails over Primary → `dns2` → `dns3`; `dns1` is routed
again. The failover test now stops `dns` on `pi-1`.

**Why:** the page still described the 2026-12-19 state (consoles on `docker-dev-1`, `dns1` not
routed).

**Files:** `docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/worklog.md`

---

## 2026-12-20 — pi-1 pending items closed

**What:** the owner reported the remaining `pi-1` items done and they were removed from
[open items](open-items.md): finishing the UpSnap move, the Traefik resolver cleanup, the Dockge,
Beszel and Dozzle follow-ups, the `cgroup_enable=memory` decision, the Technitium cluster check and
the DNS failover test. The `pi-1` item now only lists the deferred work (NUT, Uptime Kuma,
Technitium backups). Filled in from the repo's copies of the Pi's config: the Traefik `storage:`
path, the list of dynamic route files, and LXC 101's node (`pvenode1`). Removed the matching
`TODO:`s from `pi-1`, Dockge, UpSnap, Technitium, the IP plan and the services table.

**Files:** `docs-zensical/docs/open-items.md`, `docs-zensical/docs/platforms/pi-1.md`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/services/dockge.md`,
`docs-zensical/docs/services/upsnap.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Deferred: NUT, Uptime Kuma, Technitium backups ([open items](open-items.md)).

---

## 2026-12-20 — pi-1: Dozzle and Tailscale running; NUT, Uptime Kuma, backups deferred

**What:** the owner deployed the Pi's own [Dozzle](platforms/pi-1.md#dozzle) from
`pi-1/docker/dozzle/` (`dozzle-pi.home.capilabs.dev`, own `users.yml` login) and installed
[Tailscale](platforms/pi-1.md#tailscale) on `pi-1` as a subnet router. NUT, Uptime Kuma and the
Technitium config backups are deferred for now. Documented on `pi-1` (status, purpose, remote
access, new Dozzle and Tailscale sections, next steps), the Dozzle page, the services table, the
IP plan's subnet routes and open items.

**Why:** log viewing and remote access that don't depend on the Proxmox cluster.

**Files:** `docs-zensical/docs/platforms/pi-1.md`, `docs-zensical/docs/services/dozzle.md`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Dozzle: version (pin `latest`), username, password in Infisical, Technitium record.
- [ ] Tailscale: record the install, the advertised routes, approval, key expiry.

---

## 2026-12-20 — Beszel hub + agent deployed on pi-1 (0.19.0)

**What:** the owner deployed the Pi's own [Beszel](platforms/pi-1.md#beszel) from
`pi-1/docker/beszel/` (hub and agent `0.19.0`, the same as the Swarm Beszel). System `pi-1` is
added with host `/beszel_socket/beszel.sock`; the UI is `https://beszel-pi.home.capilabs.dev`
through the Pi's Traefik, with `127.0.0.1:8091` as an SSH-tunnel fallback. Documented on
`pi-1`, in the services table and on the Beszel page. Also fixed the Dockge row's version column
in the services table (`1` → `1.5.0`).

NVMe S.M.A.R.T. first showed an empty list: the default agent image has no `smartctl`. Switched
the agent to `henrygd/beszel-agent:0.19.0-alpine` (the hub stays `henrygd/beszel:0.19.0`); the
NVMe health then showed in the hub.

**Why:** monitoring for the Pi that doesn't depend on the Proxmox cluster (the Swarm Beszel and
its authentik login go down with it).

**Files:** `pi-1/docker/beszel/compose.yml`, `docs-zensical/docs/platforms/pi-1.md`,
`docs-zensical/docs/services/beszel.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Admin username, agent token in Infisical, Technitium record, Slack notifications
  ([open items](open-items.md)).
- [ ] Record whether the Pi uses `/dev/nvme0` or `/dev/nvme0n1` for the S.M.A.R.T. mapping.

---

## 2026-12-20 — Technitium upgrade procedure brought onto main, updated for the current cluster

**What:** the 2026-11-09 upgrade procedure (commit `ce3db52`, only on branch
`claude/jolly-dirac-k3u8ch`) conflicted with `main`, where the page had been rewritten for the
2026-12-18 cluster. Merged both into
[Upgrading Technitium](services/technitium-dns-lxc.md#upgrading-technitium) and updated it:
Secondaries LXC 108 (`.3`) and LXC 101 (`.4`) first with `pct snapshot`, then the Primary `pi-1`
(`.2`) with an API backup `.zip` to `/mnt/sdcard` instead of a snapshot, then checks on all three.
Rollback split into LXC (snapshot + resync) and Pi (TODO).

**Why:** the branch version assumed the old two-node cluster (Primary LXC 108, one Secondary).

**Files:** `docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Record LXC 101's Proxmox node in the upgrade table.
- [ ] Work out a rollback for the Primary on `pi-1` (reinstalling an older version).
- [ ] On the first real upgrade, check the release notes for any cluster upgrade-order rule.

---

## 2026-12-20 — Dockge deployed on pi-1 (1.5.0), admin login recorded

**What:**

- [Dockge](services/dockge.md) deployed on [`pi-1`](platforms/pi-1.md#dockge) by the owner;
  the running version is `1.5.0` (from `/app/package.json` in the container).
- Pinned the image to `louislam/dockge:1.5.0` (was the major tag `1`) and rewrote the
  [Update](services/dockge.md#update) steps for a pinned tag.
- Recorded the admin login: username `cpinto0594@gmail.com`, password is the owner's usual
  homelab admin password (not written in the repo).
- Marked Dockge deployed on its page, on `pi-1`, in the services table and in open items.

**Why:** a pinned tag means a redeploy or `docker compose pull` can't change the version without a
commit. The login had to be written down somewhere other than the Pi.

**Files:** `pi-1/docker/dockge/compose.yml`, `docs-zensical/docs/services/dockge.md`,
`docs-zensical/docs/platforms/pi-1.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] On the Pi, set the same tag in `~/docker/dockge/compose.yml` (`louislam/dockge:1.5.0`).
- [ ] Store the password in `infisical:/homelab/dockge-pi/admin-password`.
- [ ] Confirm the Technitium record and the [Check](services/dockge.md#check) results
  ([open items](open-items.md)).

---

## 2026-12-20 — Plan: remote power on/off for the UGREEN DXP2800 NAS

**What:** checked whether the NAS can be shut down and woken remotely (yes) and wrote the plan on a
new [NAS](platforms/nas.md) page. Shutdown: UpSnap's existing key over SSH, limited on the NAS to a
forced-command wrapper (`nas-power`) and a one-command sudoers rule. Wake: UGOS Pro Wake-on-LAN, sent
by the MikroTik (`/tool wol interface=vlan-20`) because the NAS is on VLAN 20 and UpSnap on VLAN 10;
UpSnap triggers it through a custom wake command over SSH to a restricted `upsnap` RouterOS user.
Alternatives (a VLAN 20 leg on `pi-1`, a directed broadcast via static ARP) are listed and not chosen.
Nothing is configured yet.

**Why:** the NAS was the only lab device with no remote power control, and it's needed for powering
the whole lab down and up from UpSnap (off: nodes → NAS; on: NAS → nodes).

**Files:** `docs-zensical/docs/platforms/nas.md` (new), `docs-zensical/zensical.toml`,
`docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/services/upsnap.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Carry out the plan, steps 0–6 ([open items](open-items.md)).
- [ ] Record the NAS MAC, UGOS Pro version, admin user and the WoL menu path on the NAS page.
- [ ] Check whether UGOS Pro updates keep the wrapper, sudoers rule and `authorized_keys`.

---

## 2026-12-20 — Dockge compose for pi-1 (stacks UI)

**What:** wrote a Docker Compose stack for [Dockge](services/dockge.md) on
[`pi-1`](platforms/pi-1.md#dockge): one container that manages the existing stacks in `~/docker/`
in place (`DOCKGE_STACKS_DIR=/home/carlosp/docker`, mounted at the same path inside the container).
Routed by the Pi's Traefik at `dockge.home.capilabs.dev` (labels, `secure-headers@file`), with
`127.0.0.1:5001` as an SSH-tunnel fallback for when Traefik is down. Not deployed yet.

**Why:** a UI to manage the Pi's containers without SSH. Dokploy was ruled out for the Pi: it adds
Postgres, Redis, Docker Swarm and its own Traefik on 80/443 (already used by the Pi's Traefik) to the
DNS Primary, and as a remote server of the Dokploy on `docker-dev-1` it can't manage the Pi while
the cluster is off. Dockge has no database and leaves the compose files where they are.

**Files:** `pi-1/docker/dockge/compose.yml`, `pi-1/docker/dockge/.env.sample` (new),
`docs-zensical/docs/services/dockge.md` (new), `docs-zensical/zensical.toml`,
`docs-zensical/docs/platforms/pi-1.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Deploy, Technitium record, admin user, check the existing stacks show as running, pin the
  version ([open items](open-items.md)).

---

## 2026-12-19 — UpSnap moved from Dokploy to pi-1; Wake-on-LAN on VLAN 10; pi-1 Traefik resolver fix

**What:**

- [UpSnap](services/upsnap.md) now runs on [`pi-1`](platforms/pi-1.md#upsnap) as a plain Docker
  Compose stack in `~/docker/upsnap/` (host network, `192.168.10.2:8090`), routed by the Pi's
  Traefik through a file route (`upsnap.yml`). Data (PocketBase) and the shutdown SSH key were copied
  from `docker-dev-1`.
- Wake-on-LAN moved to VLAN 10: SODOLA ports 1–3 (onboard NICs) access VLAN 10, VLAN 10 added to
  SODOLA port 8 and MikroTik `ether8`. UpSnap devices use the nodes' VLAN 10 IPs
  (`192.168.10.5`–`.7`), the SSH key's `from=` is `192.168.10.2`, and `known_hosts` is rebuilt for
  the VLAN 10 IPs.
- Traefik on `pi-1`: every route served the self-signed default certificate because both ACME
  resolvers pointed at storage files that didn't exist inside the container. Fixed the `cloudflare`
  resolver's path; it then issued `upsnap.home.capilabs.dev`. The unused HTTP-01 `letsencrypt`
  resolver still logs errors (to be removed).

**Why:** on `docker-dev-1` (a VM on `pvemaster1`) UpSnap went down with the cluster and could never
wake `pvemaster1`. On the Pi it survives a full Proxmox outage. VLAN 10 instead of a VLAN 40 leg on
the Pi (macvlan + `ether7` trunk) keeps the Pi single-VLAN and the container on the same
host-network design; every node already has a VLAN 10 address for ping and SSH.

**Checked:** `upsnap-local@file` router `enabled`; certificate issued by Let's Encrypt
(2026-12-20 04:36 UTC); `pvemaster1` and `pvenode1` VLAN 10 host keys match their VLAN 40 ones;
`192.168.10.7` (`pvenode2`) didn't answer `ssh-keyscan`.

**Files:** `pi-1/docker/upsnap/compose.yml`, `pi-1/docker/upsnap/.env.sample`,
`pi-1/docker/traefik/config/dynamic/upsnap.yml` (new),
`docs-zensical/docs/services/upsnap.md`, `docs-zensical/docs/platforms/pi-1.md`,
`docs-zensical/docs/network/usb-2.5g-adapters.md`, `docs-zensical/docs/network/README.md`,
`docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Confirm the switch changes, `from=`, the `check` test on all three nodes, the device IPs, the
  Technitium record, and a wake from power-off including `pvemaster1`
  ([open items](open-items.md)).
- [ ] Clean up `docker-dev-1` (Dokploy app, `/etc/dokploy/traefik/dynamic/upsnap.yml`,
  `/mnt/docker-storage/upsnap`) and `git rm` the old `dokploy/.../upsnap/` and
  `dokploy/traefik/dynamic/upsnap.yml`.
- [ ] `pi-1` Traefik: remove the `letsencrypt` resolver, record the fixed `storage:` path.
- [ ] `pi-1`: decide on `cgroup_enable=memory` (memory limits are ignored).

---

## 2026-12-19 — Traefik on docker-dev-1: Technitium Primary (pi-1) removed

**What:** Removed `192.168.10.2` (`dns1`, `pi-1`) from `dokploy/traefik/dynamic/technitium.yml`:
the `technitium-dns1-local` router (`dns1.home.capilabs.dev`), the `technitium-dns1` service and
the nested `technitium-secondaries` failover. `dns.home.capilabs.dev` now goes to `dns2`
(LXC 108), and to `dns3` (LXC 101) while `dns2` is down.

**Why:** the Primary is a Raspberry Pi, not an LXC, and is no longer published through
`docker-dev-1`'s Traefik.

**Effect:** every name in this file now reaches a Secondary, where zones are read-only. Zone
edits go through the Primary's console (`http://192.168.10.2:5380`).

**Files:** `dokploy/traefik/dynamic/technitium.yml`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/platforms/pi-1.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Decide where `dns1.home.capilabs.dev` is served (e.g. a route on `pi-1`'s Traefik) and
  point its Technitium record there; until then it has no route on `docker-dev-1`.
- [ ] Apply on `docker-dev-1` together with the rename (entry below).

---

## 2026-12-19 — Traefik: technitium-lxc.yml renamed to technitium.yml

**What:** Renamed `dokploy/traefik/dynamic/technitium-lxc.yml` to `technitium.yml` and its routers
and services after the console hostnames: `technitium-lxc` → `technitium`,
`technitium-lxc-secondaries` → `technitium-secondaries`, `technitium-lxc-1/2/3` →
`technitium-dns1/2/3`. Hostnames, IPs, failover order and health checks are unchanged.

**Why:** since 2026-12-18 the Primary (`.2`) is `pi-1`, a Raspberry Pi, not an LXC, so the old
names were misleading.

**Files:** `dokploy/traefik/dynamic/technitium.yml` (renamed),
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/platforms/pi-1.md`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/services/upsnap.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Install `technitium.yml` on `docker-dev-1` and delete `technitium-lxc.yml` there in the same step
  (commands on [Technitium DNS (LXC)](services/technitium-dns-lxc.md#web-console-through-traefik)).
- [ ] Check `dns`, `dns1`, `dns2`, `dns3.home.capilabs.dev` load afterwards.

---

## 2026-12-19 — Technitium LXC script: root SSH password login

**What:** `create-technitium-lxc.sh` has a new `ROOT_SSH_PASSWORD` option (default `1`). It writes
`/etc/ssh/sshd_config.d/10-root-password-login.conf` (`PermitRootLogin yes`,
`PasswordAuthentication yes`) in the new container, checks it with `sshd -t` and restarts `ssh`.
`0` keeps the template default (keys only). Documented the manual fix for existing containers.

**Why:** SSH to LXC 101 (`192.168.10.4`) failed with `Permission denied (publickey,password)`:
the Debian template defaults to `PermitRootLogin prohibit-password` and the container had no key,
so `root` couldn't log in with its password. Keys would need adding on every workstation.

**Files:** `scripts/proxmox/create-technitium-lxc.sh`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Not tested yet: run the script once (or the manual command on LXC 101 / LXC 108) and check `ssh root@<ip>` with the password.

---

## 2026-12-18 — Docker and Traefik on pi-1

**What:** Installed Docker on `pi-1` and set up Traefik v3.6.25 in `~/docker/traefik/` (plain Docker
Compose). Its static config copies Dokploy's Traefik on `docker-dev-1`: entrypoints `web`/`websecure`,
HTTP/3 and the `cloudflare` DNS-challenge certresolver. The dashboard is at
`https://traefik-pi.home.capilabs.dev` with a Let's Encrypt certificate (checked: dashboard `200`
over HTTPS; TODO: confirm the issuer with the `openssl` check on the pi-1 page). The `whoami` test
container was removed afterwards (TODO: confirm). Config files stay on the Pi.

**Why:** to put services that run on the Pi behind Traefik with the same labels and certificates as
`docker-dev-1`, independent of the Proxmox cluster.

**Issues:** the first certificate failed Traefik's DNS propagation pre-check against 1.1.1.1; fixed
with `propagation.disableChecks` (see [gotchas](gotchas.md#raspberry-pi)). From the Pi itself,
`home.capilabs.dev` names resolve to Cloudflare, because the Pi uses public DNS.

**Files:** `docs-zensical/docs/platforms/pi-1.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Diff the Pi's `config/traefik.yml` against the live `/etc/dokploy/traefik/traefik.yml` on `docker-dev-1`.
- [ ] Store the Cloudflare DNS token in Infisical and record the path on [pi-1](platforms/pi-1.md#traefik).
- [ ] Back up `~/docker/traefik/` (config + `certs/acme.json`) to `/mnt/sdcard` and the NAS.

---

## 2026-12-18 — Planned: ZFS replication + HA for node maintenance

**What:** Wrote [ZFS replication + HA](platforms/proxmox-replication-ha.md). The plan is a pool
`tank` on one enterprise SATA SSD per node (PM893 / PM883 or similar, 960 GB or larger, single disk,
no mirror). Every guest replicates to both other nodes every 5 minutes, and the guests are under HA.
The page also covers the ARC cap (4 GiB), moving disks off `local-lvm`, keeping clustered guests
apart with HA rules, and the maintenance-mode procedure. It recommends leaving the HA
`shutdown_policy` on `conditional`, because the whole lab is sometimes shut down. Nothing applied
yet.

**Why:** to shut one node down for maintenance and have its guests move to the other nodes and come
back afterwards. The cluster already has 3 votes, so no QDevice is needed. `local-lvm` can't be
replicated, so the disks have to move to ZFS.

**Files:** `docs-zensical/docs/platforms/proxmox-replication-ha.md` (new), `docs-zensical/zensical.toml`,
`docs-zensical/docs/platforms/proxmox.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Confirm a free 2.5" bay in each node (and whether the 480/512 GB SSDs already use them).
- [ ] Check guests for CPU type `host` and passthrough devices.
- [ ] Verify the PVE 9.2 HA resource-affinity rule (UI name and CLI) and record it on the page.

---

## 2026-12-18 — DNS clients: every lab client uses all three Technitium servers

**What:** Pointed every lab client at `192.168.10.2`, `192.168.10.3`, `192.168.10.4`:

- **MikroTik DHCP** (VLANs 10–40): was `192.168.10.2`, `1.1.1.1`, gateway. Now `.2`, `.3`, `.4`
  (`/ip dhcp-server network set [find] dns-server=...`). Recorded that the MikroTik runs DHCP on
  VLANs 10–40.
- **Tailscale:** split DNS `home.capilabs.dev` was `.3`, `.4`; global nameserver was `.2` with
  **Override DNS servers on**. Now split DNS `.2`, `.3`, `.4`, no global nameservers, override off.
- **Proxmox nodes:** `.2`, `.3`, `1.1.1.1` → `.2`, `.3`, `.4` (`pvesh set /nodes/<node>/dns`).
- **VMs:** all lab VMs set to the three servers (done by the owner, confirmed 2026-12-18).
- **Home router (VLAN 1): unchanged on purpose.** The lab is sometimes shut down completely, and
  the house must keep working, so home devices keep the router's DNS and reach
  `*.home.capilabs.dev` only through Tailscale split DNS.
- MikroTik's own resolver (`8.8.8.8`, `1.1.1.1`, `allow-remote-requests: yes`) left as is.
- The [keepalived VIP](services/technitium-dns-ha.md) is now optional (it would only remove the
  timeout wait while `.2` is down); page status and client steps updated.

**Why:** with `.2` down, Tailscale devices lost all DNS (global override on `.2` only), and DHCP
and Proxmox clients fell back to `1.1.1.1`, which answers `*.home.capilabs.dev` with Cloudflare's
addresses.

**Files:** `docs-zensical/docs/network/README.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/services/technitium-dns-ha.md`, `docs-zensical/docs/services/technitium-dns-lxc.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/gotchas.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Failover test: `sudo systemctl stop dns` on `pi-1`, check a VM, a Proxmox node and a
  Tailscale device, then start it again.
- [ ] Optional: `allow-remote-requests=no` on the MikroTik resolver once no host uses a
  `192.168.x.1` resolver.

---

## 2026-12-18 — Planned: keepalived VIP for Technitium DNS

**What:** Wrote [Technitium DNS VIP](services/technitium-dns-ha.md): a VRRP virtual IP
`192.168.10.10` (ID 53, unicast) shared by `pi-1` (priority 150), LXC 108 (100) and LXC 101 (50).
Each node checks its own Technitium (`home.capilabs.dev` SOA answered NOERROR) every 2 s and
drops the VIP after two failures. The page covers install, config, the failover test, pointing
clients at the VIP, troubleshooting and rollback. Nothing applied yet. `192.168.10.10` didn't
answer ping on 2026-12-18 and is reserved in the IP plan as planned.

**Why:** with `pi-1` (`.2`) down, Tailscale split DNS (only `.2`) stops resolving
`*.home.capilabs.dev`, and clients with a backup resolver wait for a timeout on every lookup. The
servers themselves keep answering; only the clients' single address is the problem.

**Files:** `docs-zensical/docs/services/technitium-dns-ha.md` (new), `docs-zensical/zensical.toml`,
`docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/network/README.md`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Quick win now: add `192.168.10.3` to Tailscale split DNS.
- [ ] Apply the VIP, test failover, then point clients at it. Check keepalived works in the
  unprivileged LXCs, and whether Technitium needs the VIP as an explicit local end point.
- [ ] Find out which device runs DHCP per VLAN and where each VM sets its resolvers.

---

## 2026-12-18 — Technitium: `pi-1` is the Primary; LXC 108 on `.3`, LXC 101 on `.4`

**What:** The DNS migration is done. Technitium cluster layout now:

| Role | Server | IP | Console |
|---|---|---|---|
| Primary | `pi-1` (Raspberry Pi 5) | `192.168.10.2` | `dns1.home.capilabs.dev` |
| Secondary | LXC 108 (`pvemaster1`) | `192.168.10.3` | `dns2.home.capilabs.dev` |
| Secondary | LXC 101 (TODO: node) | `192.168.10.4` | `dns3.home.capilabs.dev` |

Checked from the workstation: all three answer `dig example.com` and serve the console on `:5380`.
Traefik: routing is by IP and was already `.2` → `.3` → `.4`, so only the comments in
`technitium-lxc.yml` changed (no URL change). Docs moved from "planned" to "done": the `pi-1`
"DNS migration (planned)" heading is now "DNS migration" (anchor `#dns-migration`, links updated).
The script examples now use `192.168.10.8` instead of the taken `.3`.

**Why:** a physical Primary outside the Proxmox cluster keeps DNS and zone edits working when
Proxmox is down. Keeping the Primary on `.2` meant no client re-pointing.

**Files:** `docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/README.md`,
`docs-zensical/docs/network/README.md`, `docs-zensical/docs/platforms/proxmox.md`,
`docs-zensical/docs/platforms/pi-1.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/services/authentik.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`,
`dokploy/traefik/dynamic/technitium-lxc.yml`

**Follow-ups:**

- [ ] LXC 101: node, resources, and whether it's the old `.3` Secondary or a new container from
  the script (if the script, record its first real run on the Technitium page).
- [ ] Check every node's Administration → Cluster lists the Primary at `.2` and the Secondaries at
  `.3` and `.4`.
- [ ] Note on `pi-1` → DNS migration what was done differently from the plan.
- [ ] Copy `technitium-lxc.yml` to Traefik on `docker-dev-1` (only comments changed since the last
  copy, if that one was applied).
- [ ] Add `192.168.10.4` as a resolver where clients take a third one.

---

## 2026-12-18 — IP swap: `pi-1` is now `192.168.10.2`, LXC 108 (Technitium) is `192.168.10.4`

**What:** Swapped the addresses of `pi-1` and LXC 108 (Technitium cluster Primary). LXC 108 went
`192.168.10.2` → `192.168.10.50` (temporary) → `192.168.10.4`; `pi-1` went `192.168.10.4` →
`192.168.10.2` (NetworkManager profile `eth0-vlan10`, with a 5-minute rollback timer). Commands
are on [pi-1 → Changing the IP](platforms/pi-1.md#changing-the-ip).

**Why:** `192.168.10.2` is the first DNS server everywhere (DHCP, Proxmox nodes, Tailscale split
DNS, Traefik `dns1`). With the Pi on `.2`, promoting it to Technitium Primary needs no client
re-pointing, and the first resolver no longer depends on a Proxmox node being up.

**Docs updated:** IP plan, overview diagram, network (Tailscale, DNS), Proxmox VM/LXC table,
services table, Technitium (Traefik table/diagram/YAML, backup and rebuild commands, current
cluster), `pi-1` (status, network, new "Changing the IP" section, DNS migration: step 0 done,
Primary URL for the join is now `.4`, step 6 re-pointing no longer needed), open items, gotchas.
Traefik file: comments only. The routing is by IP, so `.2` → `.3` → `.4` becomes Pi → Secondary →
LXC 108 once the Pi is promoted.

**Files:** `docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/README.md`,
`docs-zensical/docs/network/README.md`, `docs-zensical/docs/platforms/proxmox.md`,
`docs-zensical/docs/platforms/pi-1.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/worklog.md`,
`dokploy/traefik/dynamic/technitium-lxc.yml`

**Follow-ups:**

- [ ] Confirm LXC 108's cluster node IP was changed to `.4` (Edit Node) and `192.168.10.3` lists
  the Primary at `.4`.
- [ ] Install Technitium on `pi-1`. Until then `.2` doesn't answer DNS and clients fall back to
  `.3`, and `dns.home.capilabs.dev` opens the read-only Secondary. Edit zones via `dns3`.
- [ ] Record LXC 108's exact `net0` line and whether it needed a reboot.
- [ ] Reboot test: `pi-1` comes back on `.2`.

---

## 2026-12-18 — Technitium LXC script: required root password; `pi-1` in the Traefik failover

**What:**

- `create-technitium-lxc.sh` now requires `ROOT_PASSWORD`, the container's OS `root` password.
  It's prompted for (hidden, asked twice, min. 8 chars) or read from the environment, and is
  required without a terminal. It's set after the container starts with `chpasswd` over stdin,
  not `pct create --password`, so it never shows up in a process list. Before this, the script
  set no root password: `root` (the template's only user) could only get in through `pct enter`
  or an SSH key, and the Proxmox web UI console didn't work. Checked with `bash -n` only.
  TODO: first real run.
- New [Logins](services/technitium-dns-lxc.md#logins) section: container `root` vs. Technitium
  console `admin`, and how to set a root password on containers created before this change.
- Traefik: `dns.home.capilabs.dev` now fails over Primary (`10.2`) → `dns2` (`10.3`) →
  `pi-1` (`10.4`), through a nested `technitium-lxc-secondaries` failover service. `dns2` got a
  health check so the inner failover can skip it. New router `dns3.home.capilabs.dev` →
  `http://192.168.10.4:5380`.

**Why:** a password-less root left no way in from the Proxmox console and no record of how to
log in to the container. `pi-1` is being added to the Technitium setup and will become the
Primary.

**Files:** `scripts/proxmox/create-technitium-lxc.sh`, `dokploy/traefik/dynamic/technitium-lxc.yml`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Copy `technitium-lxc.yml` to Traefik's dynamic config dir on `docker-dev-1` and check the
  dashboard shows the services without errors.
- [ ] Add a `dns3.home.capilabs.dev` record pointing at Traefik, unless the zone has a wildcard.
- [ ] Set a root password on LXC 108 and the `dns2` container (`pct enter <CTID>`, then `passwd`)
  and store them in Infisical.
- [ ] After `pi-1` is promoted, change the Traefik order. If `pi-1` takes `192.168.10.2` and
  LXC 108 moves to `.4` (being considered), only the comments and names need to change.

---

## 2026-12-18 — `pi-1` moved to VLAN 10; plan to make it the DNS Primary

**What:** Moved [`pi-1`](platforms/pi-1.md) from VLAN 1 (`192.168.1.89`) to VLAN 10:
`192.168.10.4/24`, gateway `192.168.10.1`, on MikroTik `ether7` set up as an access port
(`pvid=10`, `admit-only-untagged-and-priority-tagged`, untagged on VLAN 10, comment
`pi-1 (Raspberry Pi 5) - access VLAN 10`). On the Pi, a second NetworkManager profile
`eth0-vlan10` was added. `Wired connection 1` (the VLAN 1 profile) is kept as a fallback. Checked:
`ether7` is the only PVID 10 port, and the Pi's MAC `98:fe:54:19:79:69` is learned on `ether7`
with VID 10 and matches `ip link show eth0` on the Pi. SSH to `192.168.10.4` works.

Two lockouts along the way: `nmcli con up eth0-vlan10` was run before the switch port was moved,
so the Pi dropped off the network until `ether7` was changed. After that, the Pi was still
unreachable because its cable was in a different MikroTik port. Both are now in
[gotchas](gotchas.md#raspberry-pi).

Also decided: the Technitium cluster Primary moves from LXC 108 (`192.168.10.2`) to `pi-1`. It joins
as a Secondary, then gets **Promote To Primary**, then clients are re-pointed. Wrote the plan on
[pi-1 → DNS migration](platforms/pi-1.md#dns-migration), and how promotion works on
[Technitium DNS (LXC)](services/technitium-dns-lxc.md#moving-the-primary-role), from Technitium's
clustering blog post.

**Why:** VLAN 10 is the infra/DNS VLAN and is already on the Tailscale subnet routes, so the Pi
can serve DNS to every VLAN and the tailnet without extra routes. With the Primary on the Pi, DNS
and zone edits keep working while the Proxmox cluster is down.

**Files:** `docs-zensical/docs/platforms/pi-1.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/network/README.md`,
`docs-zensical/docs/README.md`, `docs-zensical/docs/services/technitium-dns-lxc.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Confirm `eth0-vlan10` autoconnect (priority 10) and `Wired connection 1` autoconnect off; reboot test.
- [ ] Confirm the Pi reaches the other VLANs and the internet from VLAN 10.
- [ ] Confirm VLAN 10's untagged list shows `ether7` as a static entry.
- [ ] Run the [DNS migration](platforms/pi-1.md#dns-migration) (check Technitium arm64/Trixie support first).

---

## 2026-12-18 — SODOLA switch: admin login recorded

**What:** Recorded the SODOLA SL902-SWTGW218AS web UI login (`192.168.1.3`): admin user
`carlosp`, password is the owner's usual homelab admin password. The password itself isn't in the
repo.

**Why:** The login wasn't written down anywhere, and the factory defaults don't apply because the
user was changed.

**Files:** `docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:** store the password in Infisical (e.g.
`infisical:/homelab/network/sodola-admin-password`), still open from the 2026-11-17 entry.

---

## 2026-12-17 — Raspberry Pi 5 management node (`pi-1`) added

**What:** Documented a new device, [`pi-1`](platforms/pi-1.md): a Raspberry Pi 5 (8 GB) on a
GeeekPi P33 M.2 PoE+ HAT, booting Raspberry Pi OS 13 (Trixie, 64-bit, desktop) from an ADATA
LEGEND 710 NVMe (`BOOT_ORDER=0xf416`, `PCIE_PROBE=1`), with a ~238 GB microSD at `/mnt/sdcard`
for backups. Static IP `192.168.1.89` on VLAN 1 (`eth0`, gateway `192.168.1.1`), Raspberry Pi
Connect signed in, fan curve checked under a short stress test, `get_throttled` = `0x0`. Hardware,
OS, NVMe boot, network, Connect and cooling were done and checked on the device by the owner; the
services aren't installed yet. Source: the owner's setup notes
(`raspberry-pi-5-management-node.md`).

**Why:** An always-on node outside the Proxmox cluster, so DNS (Technitium cluster member),
remote access (Tailscale subnet router), UPS shutdown (NUT) and monitoring (Uptime Kuma) keep
working when the cluster is down.

**Files:** `docs-zensical/zensical.toml`, `docs-zensical/docs/platforms/pi-1.md` (new),
`docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/README.md`, `docs-zensical/docs/network/README.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:** see the `pi-1` item in [open items](open-items.md): soak test, DHCP reservation,
Technitium (third cluster member or replacement for the LXC Secondary), Tailscale, NUT, Uptime
Kuma, config backups. TODOs on the page: which case and cooler are installed, MAC and switch
port, whether it's on the UPS, whether it reaches VLANs 10/30/40 through `192.168.1.1`.

---

## 2026-12-02 — UpSnap: shutdown for the Proxmox nodes

**What:** UpSnap can now shut the Proxmox nodes down over SSH. A dedicated ed25519 key lives in
`/mnt/docker-storage/upsnap/ssh` on `docker-dev-1` (with a `known_hosts` from `ssh-keyscan`),
mounted read-only at `/ssh` in the container. On the nodes the key is authorized as
`restrict,from="192.168.40.10",command="/usr/local/sbin/upsnap-ssh"`. The wrapper script only
accepts `check` (prints `ok <hostname>`) and `poweroff` (`systemd-run --on-active=3s systemctl
poweroff`). Each device's shutdown command is
`ssh -i /ssh/id_ed25519 … root@{{ DEVICE_IP }} poweroff`. The `check` test failed at first with
`Identity file /ssh/id_ed25519 not accessible`, because the running container didn't have the new
mount yet. After that was fixed, the setup worked (owner).

**Why:** Shut the nodes down from the same UI that wakes them. The forced-command key avoids
storing a root password in UpSnap (the wiki's `sshpass` example) and limits the key to a power-off.

**Files:** `dokploy/compose-files/projects/homelab/upsnap/compose.yml`,
`docs-zensical/docs/services/upsnap.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:** TODOs on [UpSnap → Shutdown](services/upsnap.md#shutdown): which `authorized_keys`
file is used on the nodes, the shutdown timeout set, whether a real shutdown was tested on each
node, which guests are HA-managed, and whether to keep the key in Infisical.

---

## 2026-11-27 — UpSnap added; onboard WoL NICs moved to VLAN 40

**What:** Added [UpSnap](services/upsnap.md), a Wake-on-LAN dashboard, on `docker-dev-1` as a
Dokploy Compose app (type **Docker Compose**, `network_mode: host`, listening on
`192.168.40.10:8090`). Traefik routes `upsnap.home.capilabs.dev` to it through a new file-provider
config (`dokploy/traefik/dynamic/upsnap.yml`), because labels can't route to a host-network
container. Local only, no public router.

UpSnap's network scan found nothing: scanning `192.168.1.0/24` from VLAN 40 sees hosts but no
MACs (ARP doesn't cross the router), so the nodes were added by hand with their onboard-NIC MACs.
Waking then worked from the MikroTik (`/tool wol`) but not from UpSnap, because the magic packet is
a broadcast and the MikroTik doesn't forward it from VLAN 40 into VLAN 1. A static-ARP relay on the
MikroTik was considered and dropped; instead the onboard NICs were moved into VLAN 40:

- MikroTik `ether8`: added as tagged on VLAN 40 (PVID 1 unchanged). Equivalent command:
  `/interface bridge vlan set [find vlan-ids=40] tagged=bridge,ether2,ether3,ether4,ether8`.
- SODOLA port 8: Trunk, Native VLAN 1, Trunk vlan 1 + 40. It was briefly set to Access VLAN 40,
  which mixes VLAN 1 into 40; corrected.
- SODOLA ports 1–3: Access VLAN 40.
- UpSnap devices use the nodes' VLAN 40 addresses so the wake goes to `192.168.40.255`.

The three nodes are in UpSnap with their VLAN 40 addresses (`192.168.40.5`–`.7`), and a wake from
power-off worked on each node. Dokploy app `Upsnap`; image kept on the `:5` tag; Technitium record
`upsnap.home.capilabs.dev` exists; `LOCAL_DOMAIN` kept in `.env.sample` as a note. `pvemaster1` can't be woken from UpSnap
(it hosts `docker-dev-1`); use `/tool wol interface=vlan-40` on the MikroTik. The `etherwake`
examples now use `vmbr1.40`.

**Why:** Wake the Proxmox nodes from a web UI instead of the MikroTik CLI.

**Files:** `dokploy/compose-files/projects/homelab/upsnap/compose.yml`,
`dokploy/compose-files/projects/homelab/upsnap/.env.sample`, `dokploy/traefik/dynamic/upsnap.yml`,
`docs-zensical/zensical.toml`, `docs-zensical/docs/services/upsnap.md` (new),
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/network/usb-2.5g-adapters.md`,
`docs-zensical/docs/network/README.md`, `docs-zensical/docs/inventory/hardware.md`,
`docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

MikroTik VLAN 40 configured list checked: `tagged=ether2,ether3,ether4,bridge,ether8`.

**Follow-ups:** the BIOS setting names (see [open items](open-items.md)).

---

## 2026-11-27 — `pvemaster1` upgraded to 32 GB RAM

**What:** Second 16 GB DDR5 module added to `pvemaster1` (HP Elite Mini 800 G9), from 16 GB to
32 GB. All three nodes now have 32 GB.

**Why:** `pvemaster1` was the tight node (10.4 of 15 GB in use) and couldn't take another node's
guests on failure.

**Files:** `docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/platforms/proxmox.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:** confirm usable RAM and speed on the host and refresh the capacity table:

```bash
free -g
dmidecode -t memory | grep -E "Size|Speed" | grep -v "No Module"
pvesh get /cluster/resources --type node
```

---

## 2026-11-27 — Onboard NICs set up for Wake-on-LAN (all nodes)

**What:** The owner cabled and enabled `pvemaster1`'s onboard 1G NIC (`eno1`). It was first set
up with `192.168.1.100/24` and a second `gateway` on `vmbr0`. Reviewing the interfaces file found
two problems: two interfaces on the same /24 (one default route survives, ARP flux, traffic can
quietly use the 1G link), and the Wake-on-LAN `post-up` attached to `vmbr1.40`. The NIC is only
for Wake-on-LAN, so the owner applied the fix: no IP or gateway on `vmbr0`, and
`post-up ethtool -s eno1 wol g` under `auto eno1`. The onboard 1G ports are cabled to the SODOLA
switch, not the MikroTik. Documented the new config, a
[Wake-on-LAN](network/usb-2.5g-adapters.md#wake-on-lan-onboard-nics) section (check,
BIOS, `etherwake` test), the SODOLA cabling, and what it means for failback. Also added two
gotchas.

**Why:** Wake `pvemaster1` remotely from power-off. The USB adapter can't be relied on for that.

**Files:** `docs-zensical/docs/network/usb-2.5g-adapters.md`, `docs-zensical/docs/network/README.md`,
`docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/inventory/hardware.md`,
`docs-zensical/docs/platforms/proxmox.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

Also documented an active-backup bond (USB primary, onboard standby) as a
[future enhancement](network/usb-2.5g-adapters.md#future-enhancement-active-backup-bond): the
config, the switch-side VLAN changes, apply and test steps, and caveats. Not applied.

Recorded the SODOLA cabling from the owner: onboard NICs on SODOLA ports 1–3 (`pvemaster1`
`7c:57:58:5d:a2:e4`, `pvenode1` `20:88:10:97:b9:44`, `pvenode2` `30:13:8b:81:e4:a8`), and the
SODOLA uplink from its port 8 to MikroTik `ether8`. Added a
[SODOLA port map](inventory/hardware.md#sodola-port-map), updated the MikroTik port map (`ether8`),
and filled the port and MAC placeholders in the WoL and bond sections.

Reworked the [Compute](inventory/hardware.md#compute) table in the hardware inventory. It now
has one row per host (model, CPU, RAM, role) and a separate
[Network interfaces](inventory/hardware.md#network-interfaces) table with one row per NIC
(interface, chipset/driver, MAC, switch port, use). The notes below each table are now bullets in
the same style.

The owner then applied the same fix on `pvenode1` and `pvenode2`: no IP on `vmbr0`, and
`post-up ethtool -s nic0 wol g` under `auto nic0`. Rewrote their config tabs from the pasted files
plus that change, and made the Wake-on-LAN section cover all three nodes (MACs, SODOLA ports,
BIOS, `etherwake` per node). Recorded that `pvenode2` now has a `vmbr0` fallback and its adapter
shows as `enx6c1ff7cd73e3`. Closed the "re-document pvenode1/pvenode2" open item.

**Follow-ups:** paste the applied `/etc/network/interfaces` and the check output (the doc was
written from the planned change), check the VLANs on the SODOLA ports and `ether8`, set the BIOS and test a
wake from power-off on each node (see [open items](open-items.md)). Couldn't
verify live: SSH from the workstation to `192.168.1.90` was refused (no key).

---

## 2026-11-27 — GL.iNet Comet X KVM added to the inventory (docs)

**What:** Added the GL.iNet Comet X (GL-RM4PE) quad-port IP KVM to the hardware inventory (new
[Remote management (KVM)](inventory/hardware.md#remote-management-kvm) section) and to the
[IP plan](inventory/ip-plan.md#infrastructure): `192.168.1.79` on VLAN 1, web UI at
`kvm.home.capilabs.dev`. Specs taken from GL.iNet's product page. Noted that VLAN 1 isn't on the
Tailscale routes, so the KVM can't be reached remotely as things stand.

**Why:** New device in the homelab; it gives remote console/BIOS access to the Proxmox nodes.

**Files:** `docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:** port-to-host mapping, switch port and power source, static vs DHCP, the DNS
record and certificate, OptiPlex EDID through the KVM, remote access, and the admin password in
Infisical (see [open items](open-items.md)). Couldn't verify anything live: from the workstation
(WSL), `kvm.home.capilabs.dev` resolved through public DNS and `192.168.1.79` didn't answer ping.

---

## 2026-11-25 — Apps dropdown in the docs nav (docs)

**What:** Added an **Apps** section under Services in the sidebar, one entry per app with a
compose file in `dokploy/compose-files/projects/homelab/` (GitLab left out, it's retired).
Wrote the missing app pages from the compose files: Forgejo, Infisical, Portainer, Databasus,
Cloudflare Tunnel, Docs site, Termix. Linked them from the [service catalog](services/README.md)
and added a Termix row there.

**Why:** Easier to find an app's page as the number of services grows.

**Files:** `docs-zensical/zensical.toml`, `docs-zensical/docs/services/{forgejo,infisical,portainer,databasus,cloudflared,docs-site,termix}.md` (new),
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:** the new pages carry `TODO:`s, mainly: Termix stack name and whether it's
deployed, `forgejo-runner2` on `docker-dev-1`, Infisical paths for the app secrets, the
`infra-network` mismatch in the cloudflared compose file, and the missing `init-db-script.sh`
for Databasus. `technitium/compose.yml` is unused (Technitium runs in LXC 108); the nav entry
points to the LXC page.

---

## 2026-11-20 — Beszel login through authentik OIDC (docs)

**What:** Documented the Beszel ↔ authentik OpenID Connect setup on a new [Beszel](services/beszel.md)
page: the custom `email` scope mapping that sends `email_verified: true`, the OAuth2/OpenID
provider and application, the OpenID Connect provider in PocketBase (`/_/`), user creation
(`USER_CREATION=true`, already in `compose.yml`) and `DISABLE_PASSWORD_AUTH`, plus checks. Added
notes for this homelab: register a redirect URI for both Beszel hostnames, and use the public
authentik host for the Auth URL (and for the token/userinfo URLs unless `docker-worker-1`
resolves through Technitium).

**Why:** Part of moving app logins to authentik. authentik 2025.10+ sends `email_verified: false`
by default, which Beszel rejects, so the setup has a non-obvious step.

**Files:** `docs-zensical/docs/services/beszel.md` (new), `docs-zensical/zensical.toml`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/services/authentik.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/open-items.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:** confirm login on both URLs, record the scope-mapping option and authentik
hostnames used, store the client secret in Infisical, then set `DISABLE_PASSWORD_AUTH=true`
(see [open items](open-items.md)).

---

## 2026-11-21 — Dozzle login through authentik forward auth

**What:** Replaced Dozzle's `simple` auth (`users.yml` on each node) with authentik SSO. Traefik
forward auth goes through authentik's embedded outpost, and Dozzle runs with
`DOZZLE_AUTH_PROVIDER=forward-proxy` and reads the `X-Authentik-*` headers. Added
`dokploy/traefik/dynamic/authentik-fw.yml` (middlewares `authentik`, `forwarded-https` and service
`authentik-outpost`) and installed it in `/etc/dokploy/traefik/dynamic/` on `docker-dev-1`. Put
`authentik@file` on both Dozzle routers, added `dozzle-outpost-public` / `dozzle-outpost-local` for
`/outpost.goauthentik.io/*`, and created the `dozzle-local` proxy provider + application. Login
on `https://dozzle.home.capilabs.dev` works.

Problems on the way:

- The first version of the Traefik file carried the placeholder routers from authentik's docs
  example (`default-router` → `http://ip.internal`, outpost URL with the path doubled). Removed.
- `authentik-outpost@file does not exist`: the server copy of the file was older than the repo.
- The app URL showed authentik's 404 page because the application wasn't in the Embedded Outpost.
  Adding it fixed the login.
- `context canceled` on the forward-auth call was the browser aborting requests. Traefik reaches
  authentik fine through both the service VIP and `tasks.<service>`.

**Why:** No per-node `users.yml` to keep in sync on a global service, and one login for the
homelab. First step of moving app logins to authentik.

**Files:** `dokploy/traefik/dynamic/authentik-fw.yml`,
`dokploy/compose-files/projects/homelab/dozzle/compose.yml`,
`docs-zensical/docs/services/authentik-forward-auth.md` (new),
`docs-zensical/docs/services/dozzle.md`, `docs-zensical/docs/services/authentik.md`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/zensical.toml`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Create or confirm the `dozzle-public` provider/application, and test a login on `https://dozzle.homelab.capilabs.dev`.
- [ ] Bind an admin group to the Dozzle applications.
- [ ] Delete the old `users.yml` from `/mnt/docker-storage/dozzle/` on both nodes.
- [ ] Pin the Dozzle image to a version tag.

---

## 2026-11-17 — MikroTik addresses and VLAN gateways

**What:** Filled in the VLAN 10–40 gateways in the IP plan from `/ip address print` on the
MikroTik: `192.168.10.1`, `.20.1`, `.30.1`, `.40.1` on `vlan-10`–`vlan-40`. `192.168.1.2` is a
static address on `bridge`, used only for management; VLAN 1's gateway stays the home router
(`192.168.1.1`). Added the full address table to the IP plan and a pointer from the switch port map.

**Why:** The gateways were `TODO` in the IP plan.

**Files:** `docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/inventory/hardware.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] The switch labels VLAN 10 `MNT`, the docs call it `MGMT`. Pick one.

---

## 2026-11-17 — Second Technitium DNS server (Secondary) in the inventory

**What:** Recorded the Technitium cluster Secondary at `192.168.10.3`. Checked from the
workstation: it answers DNS and serves the web console on :5380, same as the Primary. Added it to
the IP plan, the Proxmox guest table (placeholder row), the network DNS section and the
Technitium page (current cluster, console table), and removed the "TODO: real IP" notes there.
Couldn't read the CTID / node: SSH to the nodes was refused (no key) and `pvenode2` timed out.

**Why:** The Secondary was running but its address wasn't documented.

**Files:** `docs-zensical/docs/inventory/ip-plan.md`, `docs-zensical/docs/platforms/proxmox.md`,
`docs-zensical/docs/network/README.md`, `docs-zensical/docs/services/technitium-dns-lxc.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Fill in the Secondary's CTID, node and resources (`pct list` on each node).
- [ ] Remove the `# TODO: set to the second server's real IP` comment in `dokploy/traefik/dynamic/technitium-lxc.yml` (the IP is right).
- [ ] Add `192.168.10.3` as the second resolver in DHCP and Tailscale split DNS, if not already.

---

## 2026-11-17 — Network device IPs: SODOLA switch and MikroTik

**What:** Documented a new network device: SODOLA SL902-SWTGW218AS managed switch, management
IP `192.168.1.3` (VLAN 1). Also recorded the MikroTik CRS310-8G+2S+IN management IP,
`192.168.1.2` (VLAN 1). Added both to the hardware inventory, the IP plan (infrastructure static
assignments) and the network layout.

**Why:** Keep the inventory complete; the network devices' management IPs weren't written down.

**Files:** `docs-zensical/docs/inventory/hardware.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/network/README.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Confirm the switch's port layout, role, and the MikroTik port it uplinks to (then update the [switch port map](inventory/hardware.md#switch-port-map)).
- [ ] Document its VLAN config and connected devices.
- [ ] Store the SODOLA and MikroTik admin passwords in Infisical.
- [x] Record the MikroTik's IPs on VLANs 10–40 and fill the gateway `TODO`s in the IP plan (done, see the entry above).

---

## 2026-11-14 — Dozzle: `No users.yaml or users.yml file found`

**What:** Dozzle (v11.4.3) exited at startup with `fatal No users.yaml or users.yml file found`.
The stack uses `DOZZLE_AUTH_PROVIDER=simple`, which needs `/data/users.yml`. `/data` is a local bind
mount (`/mnt/docker-storage/dozzle`) and the service is `global`, so each node needs its own copy.
Added a Dozzle page with the generate and install-on-every-node steps, a gotcha about global
services with bind mounts, a nav entry, and a comment in the compose file.

**Why:** Dozzle replica crash-looping.

**Files:** `dozzle/compose.yml`, `docs-zensical/zensical.toml`, `docs-zensical/docs/services/dozzle.md` (new),
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/gotchas.md`, `docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Generate `users.yml`, install it on `docker-dev-1` and `docker-worker-1`, force-update the service.
- [ ] Later: move Dozzle to authentik forward-auth (already in open-items) and drop `users.yml`.

---

## 2026-11-13 — Proxmox OpenID login to authentik fails with TLS alert 40

**What:** Logging in to Proxmox through the new authentik OpenID realm failed with `ureq request
failed - native-tls: ... ssl/tls alert handshake failure ... SSL alert number 40`. Reproduced: via
`1.1.1.1`, `authentik.home.capilabs.dev` resolves to Cloudflare (`104.21.11.163`, `172.67.166.108`,
wildcard under `capilabs.dev`), and a TLS handshake there with that SNI gets alert 40. Cloudflare
has no certificate for `*.home.capilabs.dev`. Through Technitium the name resolves to Traefik
(`192.168.40.10`) with a valid Let's Encrypt certificate. So `pveproxy` on the node is resolving
through a public DNS server, not Technitium. Documented the Proxmox realm setup, the check and the fix.

**Why:** Proxmox SSO via authentik.

**Files:** `docs-zensical/docs/services/authentik.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Add `192.168.40.10 authentik.home.capilabs.dev` to `/etc/hosts` on `pvemaster1`, `pvenode1`, `pvenode2`, then retry the login. Chosen over pointing node DNS at Technitium because Technitium (LXC 108) runs on `pvemaster1`, which would be a circular dependency.
- [ ] TODO: record each node's current `/etc/resolv.conf` in [Proxmox](platforms/proxmox.md).

---

## 2026-11-13 — authentik DB role limited to its own database

**What:** The authentik DB setup only ran `REVOKE ALL ON DATABASE authentik FROM PUBLIC`, which
keeps other roles out of `authentik` but leaves `authentik` able to connect to every other database
through the default `PUBLIC` `CONNECT` grant. Added a cluster-wide, re-runnable loop that revokes
`CONNECT` from `PUBLIC` on all databases, a pre-check query (owners, ACLs, who is connected), and
verification commands. The role is now created with explicit `NOSUPERUSER NOCREATEDB NOCREATEROLE
NOREPLICATION NOBYPASSRLS`.

**Why:** Owner wants the `authentik` role to see only the authentik database.

**Files:** `docs-zensical/docs/services/authentik.md`, `docs-zensical/docs/gotchas.md`,
`docs-zensical/docs/worklog.md`

**Follow-ups:**

- [ ] Run the pre-check, then the revoke loop on the cluster. Re-run the loop whenever a new app DB is added.
- [ ] Optional: per-role `pg_hba` lines (TODO in the authentik page), after checking where Patroni keeps `pg_hba`.

---

## 2026-11-13 — Patroni client port is 54321, not 5000

**What:** Connecting to the Patroni VIP on `:5000` failed with `Connection refused`. A probe of
VLAN 40 showed `:5000` refused on the VIP and all three nodes, while `:5432` was open and Patroni's
`/primary` returned 200 on `pg1` only (cluster healthy, `pg1` leader). The owner's
`/etc/haproxy/haproxy.cfg` has `bind *:54321`, and `:54321` is open on the VIP and every node. The
docs had said 5000 everywhere. Corrected the port across the docs and the authentik stack.

Also found in the same config: Ubuntu's stock `defaults` set `timeout client/server 50000` (50 s),
which drops idle pooled Postgres connections. The guide now sets 30 min in the `listen` block. All
three `pg` VMs present the same SSH host key (cloned without regenerating).

**Why:** authentik's DB setup (and every future app) has to use the right port. VIP `:5432` isn't a
safe fallback because it goes to whichever node holds the VIP, not the Patroni leader.

**Files:** `docs-zensical/docs/services/patroni-cluster-guide.md` (port, HAProxy block with
timeouts + `tcplog`, config check, two troubleshooting rows), `docs-zensical/docs/services/authentik.md`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/gotchas.md`, `docs-zensical/docs/open-items.md`, `docs-zensical/docs/worklog.md`
(port in the entry below), `authentik/compose.yml` (header comment), `authentik/.env.sample`
(`PG_PORT=54321`)

**Follow-ups:**

- [ ] Apply the HAProxy timeout/`tcplog` change on `pg1`–`pg3` and reload.
- [ ] Regenerate SSH host keys on `pg1`–`pg3`.
- [ ] Set `PG_PORT=54321` in the authentik Dokploy environment.
- [ ] If anything outside VLAN 40 needs the DB, the MikroTik rule must allow `54321`, not 5000.

---

## 2026-11-13 — authentik compose stack (SSO)

**What:** Added a Swarm-type compose stack for authentik 2026.8.5 at
`dokploy/compose-files/projects/homelab/authentik/` (`compose.yml` + `.env.sample`):
`authentik-server` (Traefik public + local routers on `:9000`) and `authentik-worker`, pinned to
`docker-worker-1` with bind volumes under `/mnt/docker-storage/authentik/`. **External database**:
no bundled Postgres. `PG_HOST`/`PG_PORT` default to the Patroni VIP `192.168.40.120:54321`, and the
role/DB are created by hand. New page [authentik](services/authentik.md) with deploy steps.

**Why:** One login for the homelab apps instead of a separate account in each.

**Choices:** External DB because authentik recommends running Postgres separately from its example stack, and the cluster gives HA and shared backups. No Redis (removed upstream in 2025.10). `shm_size` replaced by a tmpfs on `/dev/shm`
(Swarm ignores `shm_size`). Worker has no `docker.sock` and doesn't run as root. Public router
forces `X-Forwarded-Proto=https`, since Traefik sees cloudflared's traffic as plain HTTP.

**Also:** The Patroni cluster (`pg1`–`pg3`, VIP `192.168.40.120:54321`) is up and is now the main Postgres cluster (owner confirmed). Moved it from *Planned* to *Outside Docker* in the catalog, added its IPs to the IP plan, and put a status line on the guide.

**Tested:** `docker compose config` passes. Not deployed.

**Files:** `dokploy/compose-files/projects/homelab/authentik/compose.yml`,
`dokploy/compose-files/projects/homelab/authentik/.env.sample`,
`docs-zensical/docs/services/authentik.md`, `docs-zensical/docs/services/README.md`,
`docs-zensical/docs/open-items.md`, `docs-zensical/docs/inventory/ip-plan.md`,
`docs-zensical/docs/services/patroni-cluster-guide.md`, `docs-zensical/zensical.toml`

**Follow-ups:**

- [ ] Create the `authentik` role + DB on the cluster, check `max_connections`.
- [ ] Create the dirs on `docker-worker-1`, put the secrets in Infisical, deploy from Dokploy (Swarm type).
- [ ] Cloudflare tunnel route + Technitium record for the two names.
- [ ] Confirm the public name gives `https://` issuer/redirect URLs.
- [ ] Check `docker-worker-1` RAM (6 GB, already runs Forgejo) once it's running.
- [ ] Add the authentik DB to Databasus.

---

## 2026-11-09 — Technitium upgrade procedure (documented)

**What:** Expanded *Upgrading Technitium* on
[Technitium DNS in an LXC](services/technitium-dns-lxc.md#upgrading-technitium) into a
procedure for the cluster: check for updates (`/api/user/checkForUpdate`), read the
changelog, upgrade the Secondary first and then the Primary, `pct snapshot` before each,
re-run the official installer (keeps `/etc/dns`), verify, delete snapshots later, and how
to roll back (and that a rollback loses later zone edits).

**Files:** `docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:**

- [ ] Fill in the Secondary's CTID on the page.
- [ ] On the first real upgrade, check the release notes for any cluster upgrade-order rule.

---

## 2026-11-09 — Shared console name: failover instead of load balancing

**What:** `dns.home.capilabs.dev` in `dokploy/traefik/dynamic/technitium-lxc.yml` is now a
Traefik **failover** service: always the Primary (`192.168.10.2`, health check on `/`
every 10 s), and the Secondary only while the Primary is down. Removed the round-robin
load balancer and sticky cookie from the entry below. `dns1`/`dns2` direct names kept.
Recorded the current cluster on the docs page: LXC 108 is **Primary**, `dns2` is a
**Secondary** (read-only replica).

**Why:** The two servers are clustered and `dns2` is a Secondary, so it can't edit zones.
Load-balancing would send some sessions there.

**Tested:** YAML parses. Not loaded into a real Traefik (couldn't run Traefik here).

**Files:** `dokploy/traefik/dynamic/technitium-lxc.yml`,
`docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:**

- [ ] Apply on `docker-dev-1`, check the Traefik dashboard shows `technitium-lxc` as a failover service without errors.
- [ ] Fill in the Secondary's CTID / node / IP (placeholder `192.168.10.3`) and the cluster domain.
- [ ] Test failover in a maintenance window (`pct stop 108`).

---

## 2026-11-09 — One name for both Technitium consoles (Traefik load balancer)

**What:** `dns.home.capilabs.dev` now load-balances both Technitium consoles in
`dokploy/traefik/dynamic/technitium-lxc.yml`, with a sticky cookie (`technitium_node`,
because login sessions are per server) and a health check on `/` (failover; you log in
again on the other server). Direct names `dns1` (→ `192.168.10.2`) and `dns2` (→ second
server) kept for reaching one server. Replaces the earlier "separate route only" entry
below. Documented in
[Web console through Traefik](services/technitium-dns-lxc.md#web-console-through-traefik).

**Note:** only the console is load-balanced; DNS on port 53 isn't behind Traefik.
Unclustered servers have separate configs, so changes via the shared name hit only one.

**Files:** `dokploy/traefik/dynamic/technitium-lxc.yml`,
`docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:**

- [ ] Apply the file on `docker-dev-1` (replaces the current single-server `technitium-lxc` service).
- [ ] Add A records for `dns1`/`dns2` unless `home.capilabs.dev` has a wildcard.
- [ ] Decide on clustering so both consoles show the same config.

---

## 2026-11-09 — Traefik route for the second Technitium console

**What:** Added `dns2.home.capilabs.dev` → `http://192.168.10.3:5380` as its own
router + service next to the existing `dns.home.capilabs.dev` one, and put the
Traefik dynamic config in the repo for the first time
(`dokploy/traefik/dynamic/technitium-lxc.yml`). Documented in
[Technitium DNS in an LXC → Web console through Traefik](services/technitium-dns-lxc.md#web-console-through-traefik).

**Why separate, not a second URL in the same load balancer:** Technitium sessions are
per server; round-robin would keep logging you out and hide which server you edit.

**Files:** `dokploy/traefik/dynamic/technitium-lxc.yml`,
`docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:**

- [ ] Copy the new router/service into Traefik's dynamic config on `docker-dev-1`.
- [ ] Set the real IP of the second server (placeholder `192.168.10.3`).
- [ ] Confirm the dynamic config path on `docker-dev-1` and whether `home.capilabs.dev`
  has a wildcard record (else add an A record for `dns2`).

---

## 2026-11-08 — Technitium clustering ports (documented)

**What:** Checked whether a server built by `create-technitium-lxc.sh` is ready for
Technitium clustering. Nothing filters the ports (`firewall=0` on the NIC, no firewall
in the image, same VLAN). The cluster port 53443/tcp (HTTPS API) isn't listening until
HTTPS is turned on, which cluster init/join does automatically with a self-signed
certificate. No script change. Added a *Clustering* section (ports, steps, warning that
joining overwrites the Secondary's config) to
[Technitium DNS in an LXC](services/technitium-dns-lxc.md#clustering).

**Source:** Technitium `APIDOCS.md` (cluster init / initJoin calls).

**Files:** `docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:**

- [ ] Decide whether to cluster the production server with a second one, and whether
  to use a real certificate for the web service first.

---

## 2026-11-08 — Technitium LXC script: install jq on the node if missing

**What:** `scripts/proxmox/create-technitium-lxc.sh` checks for `jq` on the Proxmox
node during pre-flight and installs it with `apt-get` if it isn't there (retrying
after `apt-get update`). It stops with a clear message if the install fails.

**Why:** The script parses the Technitium API responses with `jq` on the node, and
Proxmox VE doesn't include `jq` by default — the first real run would have failed
at the login step.

**Tested:** `shellcheck` and the stand-in test run: jq missing (installed once),
jq present (no install), install failing (clear error).

**Files:** `scripts/proxmox/create-technitium-lxc.sh`,
`docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:** none new.

---

## 2026-11-08 — Technitium LXC script: prompt defaults and image picker

**What:** In `scripts/proxmox/create-technitium-lxc.sh`:

- Pressing Enter at a prompt takes the default: `technitium-dns-2` for the
  hostname, `dns2.home.capilabs.dev` for the Technitium domain. The password still
  has no default.
- New prompt for the **container image** (`TEMPLATE`): a numbered list of the
  Debian/Ubuntu templates from `pveam available`; enter a number, a name, or Enter
  for the newest `TEMPLATE_PATTERN` match. Invalid answers ask again. `--ostype`
  follows the chosen image (debian/ubuntu).
- Without a terminal, hostname/domain/image use their defaults; only
  `ADMIN_PASSWORD` must be set.

**Why:** Faster runs (Enter through the prompts), and a way to pick e.g. Debian 13
or Ubuntu without editing the script.

**Tested:** `shellcheck` and the stand-in Proxmox test run (Enter for everything,
pick by number, by name, invalid input, no terminal).

**Files:** `scripts/proxmox/create-technitium-lxc.sh`,
`docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:** none new.

---

## 2026-11-08 — Technitium LXC script: prompt for hostname and domain

**What:** `scripts/proxmox/create-technitium-lxc.sh` now asks for `CT_HOSTNAME` and
`DNS_SERVER_DOMAIN` (as well as the admin password) when they aren't set, instead of
defaulting to `technitium-dns` / `dns.home.capilabs.dev`. The hostname is validated.
Without a terminal, all three must be passed as variables.

**Why:** The old defaults were the production server's identity, so a second server
could copy them by accident. (A first attempt made them hard-required; reverted in
favour of prompting.)

**Files:** `scripts/proxmox/create-technitium-lxc.sh`,
`docs-zensical/docs/services/technitium-dns-lxc.md`

**Follow-ups:** none new.

---

## 2026-11-08 — Technitium DNS LXC install script

**What:** Script to create a Technitium DNS Server in a new Proxmox LXC, so the
DNS server (LXC 108) can be rebuilt or a second one added in one command.

- `scripts/proxmox/create-technitium-lxc.sh`: creates an unprivileged Debian 12
  LXC on `vmbr1` + VLAN tag, runs the official Technitium installer, then uses the
  Technitium HTTP API to change the admin password, apply DNS settings (same
  defaults as the old Docker compose) and optionally restore a backup `.zip`.
- New page [Technitium DNS in an LXC](services/technitium-dns-lxc.md): usage,
  options, post-install, migration/cut-over of LXC 108, upgrades, troubleshooting.
- Linked from Services, Network → DNS, and the site nav.
- Fixed the "Database Clusters" nav entry in `zensical.toml` (newline inside an
  inline table, invalid TOML 1.0). Site builds clean with `zensical build`.

**Why:** LXC 108 was set up by hand and nothing recorded how to rebuild it.

**Tested:** `bash -n`, `shellcheck`, and a dry run with stand-ins for
`pct`/`pveam`/`pvesh`. Not yet run on a real Proxmox node.

**Files:** `scripts/proxmox/create-technitium-lxc.sh`,
`docs-zensical/docs/services/technitium-dns-lxc.md`, `docs-zensical/zensical.toml`,
`docs-zensical/docs/services/README.md`, `docs-zensical/docs/network/README.md`, `README.md`

**Follow-ups:**

- [ ] First real run on a Proxmox node; update the status note on the page.
- [ ] Confirm the VLAN 10 gateway (still `TODO` in the IP plan).
- [ ] Confirm the Infisical path for the Technitium admin password.

---

## 2026-11-08 — Documentation workflow

**What:** Set up a rule that every piece of work gets documented.

- Added `CLAUDE.md` at the repo root with documentation conventions so every
  AI-assisted session updates the docs as part of the change.
- Added this work log page and linked it in the site nav.

**Files:** `CLAUDE.md`, `docs-zensical/docs/worklog.md`, `docs-zensical/zensical.toml`

**Follow-ups:** none.
