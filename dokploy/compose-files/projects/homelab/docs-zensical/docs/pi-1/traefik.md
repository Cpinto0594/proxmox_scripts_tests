# Traefik (`pi-1`)

Reverse proxy for services on the Pi, set up 2026-12-18. A plain Docker Compose stack, not
Dokploy. The static config and compose file live only on the Pi, not in this repo. Dynamic route
files written in this repo are under `pi-1/docker/traefik/config/dynamic/` (so far `upsnap.yml`).

| Item | Detail |
|---|---|
| Folder | `~/docker/traefik/` on `pi-1` |
| Image | `traefik:v3.6.25`, the same version as `dokploy-traefik` on `docker-dev-1` |
| Ports | 80, 443 (tcp+udp, HTTP/3), 8080 (dashboard, LAN / Tailscale only) |
| Docker network | `proxy`, external: `docker network create proxy` once |
| Certificates | `cloudflare` certresolver, DNS challenge, `CF_DNS_API_TOKEN` in `~/docker/traefik/.env`, stored at `infisical:/homelab/traefik-pi/CF_DNS_API_TOKEN` |
| Dashboard | `https://traefik-pi.home.capilabs.dev` (Technitium A record → `192.168.10.2`), `http://192.168.10.2:8080/dashboard/` |
| API | `http://192.168.10.2:8080/api/http/routers/<name>@file` (router status and errors) |
| Logs | `~/docker/traefik/logs/traefik.log` (`log.filePath: /var/log/traefik/traefik.log`, level `INFO`). **Not** in `docker compose logs`, which stays empty |
| File routes | `config/dynamic/` in the repo copy (`pi-1/docker/traefik/config/dynamic/`): `middlewares.yml` (`secure-headers`), `dashboard.yml`, `upsnap.yml` ([UpSnap](README.md#upsnap)), `technitium.yml` (`dns`, `dns1`–`dns3` consoles), `kvm.yml` (`kvm-local`) |

```
~/docker/traefik/
├── docker-compose.yml
├── .env                    # CF_DNS_API_TOKEN (chmod 600)
├── config/
│   ├── traefik.yml         # static: entrypoints, providers, certresolver, logs
│   └── dynamic/            # file provider, reloads on save
│       ├── middlewares.yml # secure-headers
│       ├── dashboard.yml   # traefik-pi.home.capilabs.dev -> api@internal
│       └── upsnap.yml      # upsnap.home.capilabs.dev -> 192.168.10.2:8090 (from the repo)
├── certs/acme.json         # chmod 600
└── logs/                   # traefik.log, access.log
```

The static config copies Dokploy's Traefik on `docker-dev-1`: the same entrypoints (`web`,
`websecure` with HTTP/3) and the same `cloudflare` resolver. Labels and file-provider routes written
for `docker-dev-1` work here; only the Docker network differs (`proxy`, not `dokploy-network`).
TODO: diff against the live `/etc/dokploy/traefik/traefik.yml` on `docker-dev-1`, which isn't in the repo.

The resolver part of `config/traefik.yml`:

```yaml
certificatesResolvers:
  cloudflare:
    acme:
      storage: /certs/acme.json
      dnsChallenge:
        provider: cloudflare
        resolvers:
          - "1.1.1.1:53"
          - "1.0.0.1:53"
        propagation:
          delayBeforeChecks: 60s
          disableChecks: true
```

`storage` must be an absolute path **inside the container** on a mounted volume (`./certs` →
`/certs`). On 2026-12-19 every route on the Pi (`dashboard`, `technitium-*`, `kvm-local`,
`upsnap-local`) served Traefik's self-signed default certificate, because the resolvers pointed at
files that didn't exist in the container:

```
ERR The ACME resolve is skipped ... open /config/certs/acme.json: no such file or directory resolver=cloudflare
ERR Router uses a nonexistent certificate resolver certificateResolver=cloudflare routerName=upsnap-local@file
```

After the path was fixed the `cloudflare` resolver issued `upsnap.home.capilabs.dev` within a
minute. The repo copy of `config/traefik.yml` has `storage: /certs/acme.json` (`./certs` is
mounted at `/certs`).

`config/traefik.yml` also had a second resolver, `letsencrypt` (HTTP-01 on `web`, copied from
Dokploy's config), referenced on line 18 as `certResolver: letsencrypt`. Its
storage file doesn't exist either, so it logs `The ACME resolve is skipped ... resolver=letsencrypt`
and `HTTP challenge is not enabled ... acme-http@internal`. It can't work for `home.capilabs.dev`
names anyway: HTTP-01 needs Let's Encrypt to reach the Pi on port 80 from the internet. The plan is
to set line 18 to `cloudflare` and delete the `letsencrypt` block:

```bash
cd ~/docker/traefik
cp config/traefik.yml config/traefik.yml.bak
grep -rn 'letsencrypt' config/                                     # only traefik.yml
sed -i '18s/certResolver: letsencrypt/certResolver: cloudflare/' config/traefik.yml
nano +31 config/traefik.yml                                        # delete the letsencrypt: block
docker compose restart traefik
sleep 10 && sudo tail -20 logs/traefik.log | grep -E 'ERR|WRN'     # expect nothing
```

Both resolvers use Let's Encrypt as the CA; they only differ in
the challenge (`cloudflare` = DNS-01, works for LAN-only names; `letsencrypt` = HTTP-01, needs
port 80 open from the internet).

Check the resolvers and the certificates:

```bash
sudo grep -iE 'acme|resolver|certificate' ~/docker/traefik/logs/traefik.log | tail -20
for h in upsnap traefik-pi dns kvm; do
  printf '%-12s ' $h
  echo | openssl s_client -connect 192.168.10.2:443 -servername $h.home.capilabs.dev 2>/dev/null \
    | openssl x509 -noout -issuer 2>/dev/null || echo "no cert"
done                                                               # all Let's Encrypt
```

`disableChecks` is required: without it the first certificate failed with
`recursive nameservers: NS 1.1.1.1:53 did not return the expected TXT record` (see
[gotchas](../gotchas.md#raspberry-pi)). Let's Encrypt validates against Cloudflare's nameservers,
so Traefik's own pre-check isn't needed.

App labels follow the [local-only pattern](../platforms/dokploy-swarm.md#traefik-labels) with the Pi's network,
plus a Technitium A record for the app's name → `192.168.10.2`:

```yaml
labels:
  - traefik.enable=true
  - traefik.docker.network=proxy
  - traefik.http.routers.<name>-local.rule=Host(`<name>.home.capilabs.dev`)
  - traefik.http.routers.<name>-local.entrypoints=websecure
  - traefik.http.routers.<name>-local.tls.certresolver=cloudflare
  - traefik.http.routers.<name>-local.service=<name>
  - traefik.http.services.<name>.loadbalancer.server.port=<port>
networks:
  proxy:
    external: true
```

| You edit | Then |
|---|---|
| `config/dynamic/*.yml` | nothing, it reloads |
| `config/traefik.yml` | `docker compose restart traefik` |
| `docker-compose.yml` or `.env` | `docker compose up -d` |

A host-network container (like [UpSnap](README.md#upsnap)) isn't on `proxy`, so labels can't reach it. Use a
file route in `config/dynamic/` pointing at `http://192.168.10.2:<port>` instead.

Check from the Pi. The Pi's own DNS is public (`1.1.1.1`, `8.8.8.8`), so `home.capilabs.dev` names
resolve to Cloudflare there: force the address. `curl -I` gets `405` from the dashboard (no `HEAD`);
use a `GET`:

```bash
curl -sS -L -o /dev/null -w '%{http_code}\n' \
  --resolve traefik-pi.home.capilabs.dev:443:192.168.10.2 \
  https://traefik-pi.home.capilabs.dev/dashboard/        # 200
echo | openssl s_client -connect 192.168.10.2:443 -servername traefik-pi.home.capilabs.dev 2>/dev/null \
  | openssl x509 -noout -issuer -dates                    # Let's Encrypt
```
