# Sweans shared web server: one Caddy for every app on the VPS.
# The config is baked into the image, so it lives in this repo, not on the server.
FROM caddy:2-alpine
COPY Caddyfile /etc/caddy/Caddyfile
COPY sites /etc/caddy/sites
RUN caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
