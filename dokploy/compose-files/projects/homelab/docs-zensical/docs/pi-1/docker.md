# Docker (`pi-1`)

Installed with Docker's script (Engine, CLI, Compose plugin), `carlosp` in the `docker` group.
TODO: confirm these are the exact commands that were run.

```bash
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker $USER          # log out and back in
sudo systemctl enable --now docker
docker run --rm hello-world
```

**Memory limits don't apply.** Raspberry Pi OS boots with the memory cgroup off, so a compose
`memory:` limit prints `Your kernel does not support memory limit capabilities or the cgroup is not
mounted. Limitation discarded.` and the container runs without it (CPU limits still work). Seen
with [UpSnap](README.md#upsnap) on 2026-12-19. To turn it on (needs a reboot; DNS clients fall back to `.3`
and `.4` meanwhile):

```bash
cat /sys/fs/cgroup/cgroup.controllers            # no "memory" = off
sudo cp /boot/firmware/cmdline.txt /boot/firmware/cmdline.txt.bak
sudo sed -i '1 s/$/ cgroup_enable=memory/' /boot/firmware/cmdline.txt
cat /boot/firmware/cmdline.txt                   # still ONE line
sudo reboot
```

After it, recreate containers with a limit
(`docker compose up -d --force-recreate`) and check `docker inspect <name> --format '{{.HostConfig.Memory}}'`.
