# Proxmox ZFS replication + HA

How to take one Proxmox node down for maintenance without stopping its guests, and have them come
back to it on their own afterwards. Each node gets a local ZFS pool on a SATA SSD. Proxmox
replicates guest disks between the nodes' pools every few minutes, and the HA manager moves the
guests.

!!! note "Status (2026-12-18)"
    **Planned, nothing applied yet.** The SATA SSDs aren't bought. Every guest disk is still on
    `local-lvm` (LVM-thin), which can't be replicated. See [Proxmox → Storage](proxmox.md#storage).

## How it works

```mermaid
flowchart LR
    subgraph m1[pvemaster1]
        t1[(ZFS pool tank<br/>SATA SSD)]
    end
    subgraph n1[pvenode1]
        t2[(ZFS pool tank<br/>SATA SSD)]
    end
    subgraph n2[pvenode2]
        t3[(ZFS pool tank<br/>SATA SSD)]
    end
    t1 <-- "zfs send/receive<br/>every 5 min" --> t2
    t2 <-- "zfs send/receive<br/>every 5 min" --> t3
    t1 <-- "zfs send/receive<br/>every 5 min" --> t3
    ha{{HA manager}} -. moves guests .-> m1 & n1 & n2
```

- **Nothing is shared.** Each node has its own pool, called `tank`, and they all appear in Proxmox as
  one storage ID, `tank`. A guest's config points at its disk by storage ID (`scsi0: tank:vm-100-disk-0`),
  so on any node Proxmox looks for the disk in that node's own `tank` pool.
- **Replication** (`pvesr`) sends ZFS snapshots of each guest's disks to the other nodes. After the
  first full copy it only sends what changed.
- **Planned maintenance:** turning on maintenance mode makes HA live-migrate every guest off the node.
  Because a replica already exists, only the changes since the last sync are copied, and **no data is
  lost**. When maintenance mode is turned off, the guests move back on their own.
- **Unplanned failure** (a node dies): HA fences the node and starts its guests on another node from
  the last replica. **Anything written since the last sync is lost**, which is up to 5 minutes with
  the schedule below.

Why this rather than the other options:

- **`images_nas` (NFS) is already shared.** Guests on it can live-migrate and use HA with no
  replication at all. But the NAS is then a single point of failure for every guest, and disk I/O
  goes over the network to two HDDs.
- **Ceph** is overkill for three mini PCs with one disk each.

## Requirements

| Requirement | Status in this cluster |
|---|---|
| Quorum with one node down | OK: 3 nodes, 3 votes, quorum 2 ([Proxmox → Quorum](proxmox.md#quorum)). No QDevice needed |
| A ZFS pool with the **same name** on every node | To do: [step 2](#2-create-the-zfs-pool-on-every-node) |
| Every disk of a guest on ZFS storage | To do: disks are on `local-lvm`, [step 4](#4-move-guest-disks-to-zfs) |
| Room for all guests on two nodes | OK: 30.5 GB of RAM allocated out of 93 GB ([capacity](proxmox.md#capacity-and-placement)) |
| No USB or PCI passthrough, no attached local ISO | TODO: check each guest's **Hardware** tab |
| A CPU type that can live-migrate between an i7-12700T and an i5-13500T (not `host`) | TODO: check with the command below |

```bash
# any node: guests whose CPU type is "host" can't live-migrate safely between different CPUs
grep -H '^cpu:' /etc/pve/nodes/*/qemu-server/*.conf
# no "cpu:" line = Proxmox default (x86-64-v2-AES), which is fine
```

To change a guest's CPU type, go to **VM → Hardware → Processors → Type** (for example `x86-64-v3`).
The guest has to be stopped and started again for the change to apply.

## 1. Buy the SSDs

Use one **enterprise SATA SSD with power-loss protection (PLP)** per node. ZFS and VM disks send many
sync writes, and a drive with PLP confirms them from its protected cache. A consumer drive has to
write to flash first, so sync writes slow down a lot, and the drive wears out sooner.

| Pick | Notes |
|---|---|
| **Samsung PM893 / PM883** | First choice. About 1.3 drive writes per day; used PM883s are easy to find |
| Micron 5400 PRO / 5300 PRO (MAX for heavier writes) | Same class |
| Solidigm D3-S4520 / Intel D3-S4510 | Same class; S4510s are common used |
| Kingston DC600M | When you want it new with a warranty |

Avoid QLC drives (Samsung QVO, Crucial BX500) and drives without their own DRAM cache.

- **Size:** every node stores a copy of every replicated guest. Disks today add up to about 410 GB
  (50 + 50 + 50 + 150 + 100 + 10). With snapshots and ZFS's preference to stay below about 80% full,
  get **960 GB or 1.92 TB**.
- **Used drives:** check SMART before trusting one: `smartctl -a /dev/sdX`. Look at
  `Wear_Leveling_Count` on Samsung, or `Percent_Lifetime_Remain` on Micron and Intel. Skip drives
  with reallocated sectors or less than about 85% life left.
- **One drive per node, no mirror.** Each mini PC takes one 2.5" SATA drive, so the pool is a single
  disk. Copies of the data on the other two nodes cover a failed drive. TODO: confirm each node's
  free 2.5" bay. `lvm_thinpool_ssd480_node1` and `lvm_thinpool_ssd512_node2` may already use the
  bays on `pvenode1` and `pvenode2`. Both pools are empty, so those SSDs could be wiped and used
  instead.

## 2. Create the ZFS pool on every node

Find the disk's stable name on each node:

```bash
ls -l /dev/disk/by-id/ | grep -v part
```

=== "Web UI"

    1. **pvemaster1 → Disks → ZFS → Create: ZFS**. Name `tank`, RAID level `Single Disk`,
       compression `lz4`, ashift `12`, select the SSD, **leave "Add Storage" checked**.
    2. **pvenode1** and **pvenode2**: the same, with the same name `tank`, but **uncheck
       "Add Storage"**, because the storage entry already exists.
    3. **Datacenter → Storage → tank → Edit**: leave **Nodes** empty (it then means all nodes), and set
       content to `Disk image, Container`.

=== "Shell"

    ```bash
    # on EACH node, with that node's disk
    wipefs -a /dev/disk/by-id/ata-SAMSUNG_MZ7L3960HCJR-XXXXX   # erases the disk
    zpool create -o ashift=12 tank /dev/disk/by-id/ata-SAMSUNG_MZ7L3960HCJR-XXXXX
    zfs set compression=lz4 atime=off tank

    # ONCE, on any node: add the storage for the whole cluster
    pvesm add zfspool tank --pool tank --content images,rootdir --sparse 1
    ```

Check it:

```bash
zpool status tank
pvesm status | grep tank      # run on every node: tank should be active
```

## 3. Limit ZFS memory (ARC)

ZFS uses free RAM as a read cache (the ARC). On a pool created after a non-ZFS install, OpenZFS can
take up to half the RAM by default. On 32 GB nodes cap it at 4 GiB:

```bash
# on every node
echo "options zfs zfs_arc_max=4294967296" > /etc/modprobe.d/zfs.conf
update-initramfs -u -k all
echo 4294967296 > /sys/module/zfs/parameters/zfs_arc_max   # applies now, no reboot needed

# check
arc_summary | grep -A2 "ARC size"
```

## 4. Move guest disks to ZFS

Replication only works when **every** disk of the guest is on ZFS. Disks on the shared `images_nas`
are skipped, but a disk on `local-lvm` makes the job fail. Moving a disk works while the guest runs.

```bash
# VM: one line per disk (scsi0, scsi1, …); --delete 1 removes the old copy on local-lvm
qm disk move 100 scsi0 tank --delete 1

# LXC: the container must be stopped for its root disk
pct shutdown 108
pct move-volume 108 rootfs tank --delete 1
pct start 108
```

**VM → Hardware → select disk → Disk Action → Move Storage** does the same in the web UI.

Leave the templates (900, 901) where they are; they don't need replication.

## 5. Add replication jobs

**Replicate every guest to both other nodes.** HA can then move a guest to either node and always
find a recent copy there. The 960 GB or larger SSD from step 1 has room for this.

=== "Web UI"

    **VM → Replication → Add**: target the first other node, schedule `*/5`. Add a second job for the
    other node.

=== "Shell"

    ```bash
    # job ID = <vmid>-<n>; run on the guest's current node
    pvesr create-local-job 100-0 pvenode1 --schedule '*/5'
    pvesr create-local-job 100-1 pvenode2 --schedule '*/5'

    # optional: cap the bandwidth (MB/s) so the first full copy doesn't fill the 2.5G link
    pvesr create-local-job 104-0 pvenode1 --schedule '*/5' --rate 150
    ```

The first run copies the whole disk (150 GB at about 250 MB/s is roughly 10 minutes). Check it:

```bash
pvesr status          # on the guest's node: last sync, duration, state per job
```

When a guest migrates, Proxmox turns its replication jobs around by itself: the new node becomes
the source.

## 6. Put the guests under HA

=== "Web UI"

    **Datacenter → HA → Resources → Add**, pick the guest, request state `started`.

=== "Shell"

    ```bash
    ha-manager add vm:100 --state started
    ha-manager add ct:108 --state started
    ha-manager add vm:110 --state stopped   # stopped guests can be HA resources too
    ha-manager status
    ```

### Keep clustered guests apart

Some guests are already redundant inside the application: the Kubernetes nodes, Technitium (LXC 108
and 101) and Patroni (`pg1`–`pg3`). HA must not put two members of the same group on one node, or
that node becomes a single point of failure. Proxmox VE 9 has **HA rules** for this:
**Datacenter → HA → Rules → Add → Resource Affinity**, choose the group's guests and **Keep Separate**.

TODO: verify the rule's name and options in the PVE 9.2 UI, and the CLI equivalent
(`ha-manager rules add resource-affinity …`), then record them here.

With three nodes, a group of three (like `pg1`–`pg3`) has nowhere else to go during maintenance.
The member on the node being emptied then stays where it is and is stopped with the node, which the
application cluster already handles. TODO: confirm how HA treats a rule it can't satisfy during
maintenance.

## Taking a node down for maintenance

```bash
# 1. empty the node: HA live-migrates its guests to the other two
ha-manager crm-command node-maintenance enable pvenode1

# 2. wait until no HA guest is left on it
watch ha-manager status

# 3. shut it down and do the work
ssh root@192.168.1.91 poweroff

# 4. power it on again (UpSnap / Wake-on-LAN), then wait for it to rejoin
pvecm status

# 5. turn maintenance off: the guests move back to where they were
ha-manager crm-command node-maintenance disable pvenode1
```

- **Containers restart** instead of live-migrating, so LXC 108 is down for a few seconds. DNS
  clients still have the other two servers.
- **Replication jobs to the stopped node show errors** until it's back, and then catch up with an
  incremental sync. That's expected.
- **Guests not under HA** don't move. Migrate them by hand
  (`qm migrate <vmid> <node> --online`), or with the node's **Bulk Migrate** in the web UI.

### Shutdown policy: leave it on `conditional`

**Datacenter → Options → HA Settings → shutdown_policy** can be set to `migrate`, so a normal
shutdown empties the node by itself. Leave it on the default `conditional`, because the whole lab is
sometimes shut down on purpose, including from [UpSnap](../services/upsnap.md#before-shutting-nodes-down).
With `migrate`, each node would try to push its guests onto nodes that are about to go down too.
Use maintenance mode for single-node maintenance instead.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Replication job fails with an error about storage | A disk of the guest is still on `local-lvm` | [Step 4](#4-move-guest-disks-to-zfs) for every disk: `qm config <vmid> \| grep -E '^(scsi\|virtio\|sata\|ide)'` |
| Migration fails: storage `tank` not available | The pool is missing or named differently on the target | `zpool list` on the target; the name must be `tank` |
| Live migration fails or the guest crashes after it | CPU type `host` across different CPUs | Change the CPU type, see [Requirements](#requirements) |
| After a node failure, HA can't start a guest on a node | No replica on that node | Replicate to both other nodes ([step 5](#5-add-replication-jobs)) |
| Node RAM is full after setting up ZFS | ARC not capped | [Step 3](#3-limit-zfs-memory-arc) |
