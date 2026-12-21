# Hardware and OS (`pi-1`)

The board, boot drive, cooling and OS of the [Raspberry Pi management node](README.md).

## Hardware

| Item | Detail |
|---|---|
| Board | Raspberry Pi 5 rev 1.1, 8 GB (RasTech Raspberry Pi 5 8 GB kit: board, Active Cooler, ABS case, screwdriver) |
| HAT | GeeekPi P33 M.2 NVMe M-Key PoE+ HAT, kit with the official Pi 5 Active Cooler and an aluminium case (takes 2230/2242/2260/2280) |
| Case | GeeekPi aluminium case from the P33 kit. TODO: confirm; the RasTech ABS case from the Pi kit should be the spare |
| Storage (boot) | ADATA LEGEND 710 NVMe, 238.5 GB, on the P33. It's not a registered HAT+, so `PCIE_PROBE=1` is required (see [NVMe boot](#nvme-boot)) |
| Storage (extra) | microSD, about 238 GB, ext4, mounted at `/mnt/sdcard`, backups only |
| Cooling | Pi 5 Active Cooler with PWM fan. One came with each kit. TODO: confirm which one is installed |
| Power | CanaKit 45 W USB-C PD supply with PiSwitch (inline on/off switch). Measured 5.18 V on the 5 V rail, `get_throttled` = `0x0` |
| Network | Wired Ethernet, `eth0`, MAC `98:fe:54:19:79:69`, on MikroTik `ether7` (access VLAN 10) |

!!! warning "Power"
    The node is powered over USB-C. The P33 HAT also supports 802.3at PoE+, but **never connect
    USB-C power and PoE at the same time**.

!!! note "PiSwitch"
    Shut down with `sudo shutdown -h now` and wait for the LED and fan to stop before using the
    switch or unplugging. Cutting power while it runs risks filesystem corruption.

## Operating system

| Setting | Value |
|---|---|
| OS | Raspberry Pi OS 13 (Trixie), 64-bit (aarch64), **with desktop** |
| Hostname | `pi-1` |
| Admin user | `carlosp` |
| Timezone | `America/Bogota` |

The desktop image is used so Raspberry Pi Connect can offer screen sharing. The image was
written to the NVMe with Raspberry Pi Imager, with SSH and the user preconfigured.

## NVMe boot

The bootloader configuration lives in the Pi's EEPROM, so it survives reflashing the drive.

```bash
sudo rpi-eeprom-update -a
sudo rpi-eeprom-config --edit
```

```ini
BOOT_ORDER=0xf416
PCIE_PROBE=1
```

- `BOOT_ORDER=0xf416` is read right to left: NVMe (`6`), SD card (`1`), USB (`4`), then retry (`f`).
- `PCIE_PROBE=1` is needed because the P33 isn't an official HAT+.

Check after boot:

```bash
findmnt /                              # expect /dev/nvme0n1p2
lsblk
sudo dmesg | grep -iE "nvme|pcie|error"
```

The ADATA LEGEND 710 was detected cleanly at the default PCIe Gen 2 with no errors. Don't force
Gen 3. Bootloader is up to date (release `default`, 2026-12-02).

## Cooling

The fan is temperature controlled and off at idle. Checked under a short stress test:

| State | Observation |
|---|---|
| Idle | 38.4 °C, fan off (0 RPM) |
| About 54 °C | step 1, about 1077 RPM |
| About 61 °C | step 2, about 3505 RPM |

```bash
vcgencmd measure_temp
cat /sys/class/thermal/cooling_device0/cur_state
cat /sys/devices/platform/cooling_fan/hwmon/hwmon*/fan1_input
vcgencmd get_throttled        # 0x0 = no throttling or undervoltage
```

Optional, to start the fan earlier in a warm room, add to `/boot/firmware/config.txt`:

```ini
dtparam=fan_temp0=40000
dtparam=fan_temp0_speed=75
```

## Extra storage (microSD)

The microSD is a single ext4 partition labelled `sdcard`, mounted at `/mnt/sdcard`. It's for
backups and non-critical files only, not logs, databases or container volumes.

```bash
sudo blkid /dev/mmcblk0p1
sudo mkdir -p /mnt/sdcard
echo 'UUID=19fc31fa-95e2-4562-a91c-57d97b7b2c20  /mnt/sdcard  ext4  defaults,noatime,nofail  0  2' | sudo tee -a /etc/fstab
sudo systemctl daemon-reload
sudo mount -a
```

`nofail` lets the Pi boot with the card removed. Unmount before removing it:
`sudo umount /mnt/sdcard`.

!!! note "No recovery card"
    There is no recovery SD card. If the NVMe fails to boot, flash a card from a PC with
    Raspberry Pi Imager.

## Maintenance

```bash
sudo apt update && sudo apt full-upgrade -y
sudo rpi-eeprom-update -a
sudo apt install -y unattended-upgrades
sudo timedatectl set-timezone America/Bogota
```
