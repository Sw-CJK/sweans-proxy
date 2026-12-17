# sweans-proxy

The one web server on the Sweans Hostinger VPS (`srv2201752.hstgr.cloud`, `2.25.183.35`). It is an application of its own (listed in Docker Manager), cloned to `/opt/sweans-proxy` on the VPS: Caddy on ports 80/443, giving every app its HTTPS certificate and routing each domain to its app over the shared Docker network `edge`.

```
visitor ─https─▶ sweans-proxy (Caddy :80/:443)
                    │  network "edge"
                    ├──▶ sweans-engage:8080        engage.sweans.com
                    └──▶ sweans-cart-upsell:3000   upsell.sweans.com, srv2201752.hstgr.cloud
```

| File | Purpose |
|---|---|
| `Caddyfile` | Global settings; imports every file in `sites/` |
| `sites/<app>.caddy` | One file per app: its domain → its alias on `edge` |
| `Dockerfile` | Bakes the config into the image and validates it at build time |
| `docker-compose.yml` | Caddy, ports 80/443, certificate volume, `edge` network |

The config is baked into the image and validated at build time, so a typo fails the build and never takes the live sites down.

## Why it is not deployed with "Compose from URL"

This repo is private. Docker Manager always clones with the VPS key `/root/.ssh/id_ed25519`, which is already the deploy key of `sweans-merge-future-leads`, and GitHub allows a deploy key on one repo only. So the VPS has a second key just for this repo (`/root/.ssh/sweans_proxy`, read-only deploy key here), used through the SSH alias `github-sweans-proxy`, and the proxy runs from its clone in `/opt/sweans-proxy`.

## First deployment

VPS terminal:

```bash
# 1. The shared network
docker network inspect edge >/dev/null 2>&1 || docker network create edge

# 2. A key for this repo only (add the printed public key to GitHub → this repo → Settings → Deploy keys, read-only)
[ -f ~/.ssh/sweans_proxy ] || ssh-keygen -t ed25519 -N "" -C "sweans-proxy-vps" -f ~/.ssh/sweans_proxy
grep -q 'Host github-sweans-proxy' ~/.ssh/config 2>/dev/null || printf '\nHost github-sweans-proxy\n  HostName github.com\n  User git\n  IdentityFile ~/.ssh/sweans_proxy\n  IdentitiesOnly yes\n' >> ~/.ssh/config
cat ~/.ssh/sweans_proxy.pub

# 3. After the key is added on GitHub:
git clone git@github-sweans-proxy:Sw-CJK/sweans-proxy.git /opt/sweans-proxy
```

4. Ports 80/443 must be free: move cart-upsell off its own Caddy first (see "Moving off cart-upsell's Caddy").
5. Start it: `cd /opt/sweans-proxy && docker compose up -d --build`

## Updating (after any change to this repo)

```bash
cd /opt/sweans-proxy && git pull && docker compose up -d --build
```

The new config is validated during the build; if it is broken the build stops and the running Caddy keeps serving. When it is fine, Caddy is recreated: every site blinks for a few seconds, certificates are kept in the `caddy-data` volume.

## Adding an app

1. **The app's compose file:** the web service joins `edge` with a unique alias and publishes no ports:
   ```yaml
   services:
     web:
       networks:
         default:
         edge:
           aliases: [myapp]      # unique; never app, web, db, api
   networks:
     edge:
       external: true
   ```
2. **Cloudflare DNS (sweans.com):** `A  myapp → 2.25.183.35`, **DNS only** (grey cloud).
3. **This repo:** add `sites/myapp.caddy`, commit, push:
   ```
   myapp.sweans.com {
   	encode zstd gzip
   	reverse_proxy myapp:3000
   }
   ```
4. **Update sweans-proxy** on the VPS (the `git pull` command above).

Removing an app: delete its file in `sites/`, push, update.

## Moving off cart-upsell's Caddy (one time, a few seconds of downtime)

Until now `sweans-cart-upsell` ran its own Caddy (`/opt/sweans-cart-upsell/deploy/`). `sites/cart-upsell.caddy` here already routes `upsell.sweans.com, srv2201752.hstgr.cloud` → `sweans-cart-upsell:3000`.

1. **cart-upsell's compose** (`CART_UPSELL_MOVE_TO_PROXY.md` in that project): `caddy` service removed, `app` joins `edge` as `sweans-cart-upsell`. Then in `/opt/sweans-cart-upsell/deploy`: `docker compose up -d app`. Its old Caddy keeps serving meanwhile (compose no longer manages it, but leaves it running).
2. **Build the proxy while the old Caddy still serves:** `cd /opt/sweans-proxy && docker compose build`
3. **Swap** (the only downtime):
   ```bash
   docker stop sweans-cart-upsell-caddy-1 && docker rm sweans-cart-upsell-caddy-1 && cd /opt/sweans-proxy && docker compose up -d
   ```
4. **Check:** `https://upsell.sweans.com` and `https://engage.sweans.com` answer with valid certificates (new certificates are issued within a minute). `docker logs sweans-proxy-caddy-1` shows no errors.

Rollback: `cd /opt/sweans-proxy && docker compose down`, restore cart-upsell's backed-up compose file and Caddyfile, then `docker compose up -d` in its `deploy/` folder.

## Rules

- Keep every app's DNS record grey-cloud (DNS only): Caddy needs to reach Let's Encrypt directly, and apps read the visitor IP from Caddy's `X-Forwarded-For`. Caddy replaces any `X-Forwarded-For` a visitor sends, so it cannot be faked.
- Never delete the `sweans-proxy_caddy-data` volume: it holds the certificates.
- Nothing else on the VPS publishes ports 80/443.
