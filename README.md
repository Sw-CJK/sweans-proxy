# sweans-proxy

The one web server on the Sweans Hostinger VPS (`srv2201752.hstgr.cloud`, `2.25.183.35`). It is a Docker Manager application of its own: Caddy on ports 80/443, giving every app its HTTPS certificate and routing each domain to its app over the shared Docker network `edge`.

```
visitor ─https─▶ sweans-proxy (Caddy :80/:443)
                    │  network "edge"
                    ├──▶ sweans-engage:8080        engage.sweans.com
                    └──▶ sweans-cart-upsell:3000   (cart-upsell's domain)
```

| File | Purpose |
|---|---|
| `Caddyfile` | Global settings; imports every file in `sites/` |
| `sites/<app>.caddy` | One file per app: its domain → its alias on `edge` |
| `Dockerfile` | Bakes the config into the image and validates it at build time |
| `docker-compose.yml` | Caddy, ports 80/443, certificate volume, `edge` network |

The config is baked into the image (Hostinger builds from a temporary clone, so files on disk next to the compose file are not reliable). A broken config fails the build, so a typo never takes the live sites down.

## First deployment

1. VPS terminal, once: `docker network create edge`
2. Ports 80/443 must be free: stop any other web server first (see "Moving off cart-upsell's Caddy").
3. Docker Manager → Compose → **Compose from URL**: this repo, project name `sweans-proxy`.

This repo is **public** on purpose: it holds only domain names and routing (no secrets), and Hostinger always clones with the VPS key `/root/.ssh/id_ed25519`, which is already the deploy key of `sweans-merge-future-leads`. GitHub allows a deploy key on one repo only. Never put passwords, tokens or API keys in this repo.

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
4. **Redeploy sweans-proxy** (delete + Compose from URL again). All sites blink for a few seconds while Caddy restarts; certificates are kept in the `caddy-data` volume.

Removing an app: delete its file in `sites/`, push, redeploy.

## Moving off cart-upsell's Caddy (one time)

Until now `sweans-cart-upsell` ran its own Caddy (`/opt/sweans-cart-upsell/deploy/`). Order, with about a minute of downtime for cart-upsell:

1. `sites/cart-upsell.caddy` exists here with cart-upsell's domain → `sweans-cart-upsell:3000`.
2. cart-upsell's compose: `caddy` service removed, `app` joins `edge` as `sweans-cart-upsell` (see `CART_UPSELL_MOVE_TO_PROXY.md` in that project).
3. Stop cart-upsell's Caddy: `docker stop sweans-cart-upsell-caddy-1 && docker rm sweans-cart-upsell-caddy-1`
4. Deploy `sweans-proxy`, then redeploy cart-upsell so its app joins `edge`.
5. Check both domains answer over HTTPS.

## Rules

- Keep every app's DNS record grey-cloud (DNS only): Caddy needs to reach Let's Encrypt directly, and apps read the visitor IP from Caddy's `X-Forwarded-For`. Caddy replaces any `X-Forwarded-For` a visitor sends, so it cannot be faked.
- Never delete the `sweans-proxy_caddy-data` volume: it holds the certificates.
- Nothing else on the VPS publishes ports 80/443.
