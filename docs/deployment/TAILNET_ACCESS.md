# StageaStuff tailnet-only access

As of 2027-01-01, **all StageaStuff hostnames are reachable only from the
Headscale tailnet** (production and staging). Cloudflare DNS no longer proxies
these names and the main Cloudflare Tunnel no longer routes them.

## Architecture

```
tailnet client
  -> public DNS A 100.64.0.64 (DNS-only; no Cloudflare proxy)
  -> Caddy CT 10.30.0.10 / tailnet 100.64.0.64 :443 (Let's Encrypt wildcard)
  -> coolploy 10.30.0.140
       production: :5314  (Compose project `stagea`)
       staging:    :5315  (Compose project `stagea-staging`)
```

- **DNS:** all production and staging `stageastuff.com` web records are
  DNS-only `A` records pointing at `100.64.0.64` (Caddy's tailnet address).
  `_dmarc` and the apex SPF TXT records remain in Cloudflare DNS.
- **TLS:** Caddy CT obtains `stageastuff.com` and `*.stageastuff.com` Let's
  Encrypt certificates via Cloudflare DNS-01 using its existing
  `/etc/caddy/cloudflare.env` token (the token covers the `stageastuff.com`
  zone). TLS terminates at Caddy CT, not Cloudflare.
- **Access control:** the Caddy CT site block only allows source addresses
  from loopback (how Tailscale userspace networking arrives) and
  `100.64.0.0/10` (tailnet). All other requests, including Cloudflare Tunnel
  connectors and non-tailnet LAN clients, receive `403 StageaStuff is tailnet
  only`.
- **Plain HTTP:** `http://<stageastuff-host>/...` on Caddy CT is redirected to
  HTTPS.
- **Production/staging split:** Caddy CT sends the seven `staging*` hostnames
  to `http://10.30.0.140:5315`; every other `stageastuff.com` host goes to
  `http://10.30.0.140:5314`. Coolploy's own HTTP-only Caddy routers keep the
  per-service Host routing and container reverse proxies.

## Hostnames

Production (all tailnet-only):

- `stageastuff.com` (apex; `www` and `app` redirect to apex)
- `forum.stageastuff.com`, `wiki.stageastuff.com`, `blog.stageastuff.com`
- `shop.stageastuff.com`, `auth.stageastuff.com`, `parts.stageastuff.com`

Staging (all tailnet-only):

- `staging.stageastuff.com`
- `staging-forum.stageastuff.com`, `staging-wiki.stageastuff.com`,
  `staging-blog.stageastuff.com`
- `staging-shop.stageastuff.com`, `staging-auth.stageastuff.com`,
  `staging-parts.stageastuff.com`

## Caddy CT configuration

The canonical edge config lives on Caddy CT (`10.30.0.10`) at
`/etc/caddy/Caddyfile`. The StageaStuff site block uses the same global
Cloudflare DNS-01 token as `*.heff.industries` / `*.heff.tv`:

```caddyfile
stageastuff.com, *.stageastuff.com {
    encode gzip

    @not_tailnet {
        not remote_ip 127.0.0.0/8 ::1 ::ffff:127.0.0.1 100.64.0.0/10
    }
    handle @not_tailnet {
        respond "StageaStuff is tailnet only" 403
    }

    @stagea_staging host staging.stageastuff.com staging-forum.stageastuff.com staging-wiki.stageastuff.com staging-blog.stageastuff.com staging-shop.stageastuff.com staging-auth.stageastuff.com staging-parts.stageastuff.com
    handle @stagea_staging {
        header Strict-Transport-Security "max-age=31536000; includeSubDomains"
        reverse_proxy 10.30.0.140:5315 {
            header_up Host {host}
            header_up X-Forwarded-Proto https
        }
    }

    handle {
        header Strict-Transport-Security "max-age=31536000; includeSubDomains"
        reverse_proxy 10.30.0.140:5314 {
            header_up Host {host}
            header_up X-Forwarded-Proto https
        }
    }
}
```

The `(app_routes)` snippet also upgrades `http://stageastuff.com` and
`http://*.stageastuff.com` to HTTPS on Caddy CT's `:80` listener.

## Cloudflare Tunnel and Access

- Cloudflare Access is not used for StageaStuff; access is enforced by the
  DNS address (tailnet CGNAT only) plus Caddy CT's source-address check.
- The old staging and production tunnel ingress rules for these hosts have
  been removed from the main `cine-homelab` tunnel; the catch-all stays
  `http_status:404`.
- Because DNS is DNS-only, Cloudflare edge/WAF/Access no longer sees these
  hostnames. The external Saleor backend (`shop.heff.industries`) is separate
  and remains unchanged.

## Container-to-container traffic

Coolploy itself is not a tailnet node, so containers cannot reach the public
StageaStuff hostnames (they resolve to `100.64.0.64`). The shell therefore uses
internal Compose service URLs for SSR API calls, while keeping the public URLs
for browser navigation and result links:

| Shell env | Default in Compose |
| :--- | :--- |
| `FORUM_INTERNAL_URL` | `http://forum:4567/` |
| `WIKI_INTERNAL_URL` | `http://wiki/` |
| `BLOG_INTERNAL_URL` | `http://blog:2368/` |
| `AUTH_INTERNAL_URL` | `http://auth:8080` |

This keeps the site independent of tailnet availability from inside Docker.

## Verify

From a machine on the tailnet (this repo's operator workstation is
`streampc`, `100.64.0.2`):

```bash
dig +short stageastuff.com @1.1.1.1          # 100.64.0.64
curl -sS -o /dev/null -w '%{http_code}\n' https://stageastuff.com/healthz   # 200
curl -sS -o /dev/null -w '%{http_code}\n' https://staging.stageastuff.com/healthz  # 200
curl -sSI http://stageastuff.com/healthz | grep -i '^location:'             # https://...
```

From a non-tailnet host (for example coolploy itself):

```bash
# Expected: 403 "StageaStuff is tailnet only" when hitting Caddy CT directly,
# or no route to 100.64.0.64 when using the DNS name.
curl -sS --resolve staging.stageastuff.com:443:10.30.0.10 \
  https://staging.stageastuff.com/healthz
```

## Rollback

The pre-change DNS records are saved in the deployment workspace
(`cfdns-before-tailnet.json` and `stagea-hosts.txt`), and Caddy CT keeps a
timestamped `/etc/caddy/Caddyfile.bak-*pre-stagea-tailnet` backup. To make a
host public again: restore its proxied tunnel CNAME, re-add the tunnel ingress
rule (or point DNS at a public origin), and remove/limit the Caddy CT site
block. To add a new StageaStuff hostname, add a DNS-only `A 100.64.0.64`
record and let the wildcard cert/site block handle TLS and routing.
