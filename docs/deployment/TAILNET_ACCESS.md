# StageaStuff access: public production, tailnet-only staging

As of 2027-01-01, **production is public through the main Cloudflare Tunnel**
and **staging is tailnet-only through Caddy CT** (`100.64.0.64`).

Production was briefly made tailnet-only together with staging, which broke
SSR fetches from the non-tailnet coolploy host and made the site unreachable
for clients that are not on the tailnet. Production was restored to the
proxied Cloudflare Tunnel path while staging kept the tailnet-only model.

## Architecture

```
production (public)
  internet client
    -> Cloudflare edge (TLS, proxied CNAME)
    -> main Cloudflare Tunnel 35a4ca2d-4565-4ab9-9601-b9d5c907955c
    -> coolploy 10.30.0.140:5314 (HTTP-only Caddy router)
    -> production containers

staging (tailnet-only)
  tailnet client
    -> public DNS A 100.64.0.64 (DNS-only; no Cloudflare proxy)
    -> Caddy CT 10.30.0.10 / tailnet 100.64.0.64 :443 (Let's Encrypt wildcard)
    -> coolploy 10.30.0.140:5315 (HTTP-only Caddy router)
    -> stagea-staging containers
```

- **Production DNS:** the nine production web records (`stageastuff.com`,
  `www`, `app`, `forum`, `wiki`, `blog`, `shop`, `auth`, `parts`) are proxied
  `CNAME` records pointing at
  `35a4ca2d-4565-4ab9-9601-b9d5c907955c.cfargotunnel.com` (TTL 1, Cloudflare
  proxied).
- **Production tunnel:** main tunnel config version 16 has the nine production
  ingress rules (all → `http://10.30.0.140:5314`) immediately before the
  catch-all `http_status:404`; the 16 other `heff.industries` / `heff.tv`
  rules are unchanged. Cloudflare terminates TLS for production.
- **Staging DNS:** the seven `staging*` records are DNS-only `A` records
  pointing at `100.64.0.64` (Caddy CT's tailnet address). `_dmarc` and the
  apex SPF TXT records remain in Cloudflare DNS.
- **Staging TLS and access control:** Caddy CT obtains `stageastuff.com` and
  `*.stageastuff.com` Let's Encrypt certificates via Cloudflare DNS-01 using
  its existing `/etc/caddy/cloudflare.env` token (the token covers the
  `stageastuff.com` zone). The Caddy CT site block only allows source addresses
  from loopback (how Tailscale userspace networking arrives) and
  `100.64.0.0/10` (tailnet). All other requests, including Cloudflare Tunnel
  connectors and non-tailnet LAN clients, receive
  `403 StageaStuff is tailnet only`.
- **Plain HTTP:** `http://<stageastuff-host>/...` on Caddy CT is redirected to
  HTTPS; the production origin Caddy file also upgrades `CF-Visitor: http`
  requests.
- **Production/staging split:** Caddy CT sends the seven `staging*` hostnames
  to `http://10.30.0.140:5315`; every other `stageastuff.com` host goes to
  `http://10.30.0.140:5314`. Coolploy's own HTTP-only Caddy routers keep the
  per-service Host routing and container reverse proxies.

## Hostnames

Production (public via Cloudflare Tunnel):

- `stageastuff.com` (apex; `www` and `app` redirect to apex)
- `forum.stageastuff.com`, `wiki.stageastuff.com`, `blog.stageastuff.com`
- `shop.stageastuff.com`, `auth.stageastuff.com`, `parts.stageastuff.com`

Staging (tailnet-only via Caddy CT):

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

Production traffic from the Cloudflare Tunnel goes directly to coolploy
`:5314`; it does not pass through Caddy CT.

## Cloudflare Tunnel and Access

- Production uses the main cloudflare tunnel (`35a4ca2d-4565-4ab9-9601-b9d5c907955c`)
  with nine Stagea ingress rules to `http://10.30.0.140:5314`. There is no
  Cloudflare Access policy on these hosts (public site).
- Staging has no tunnel ingress; it is reachable only from the tailnet through
  Caddy CT. Access is enforced by the DNS address (tailnet CGNAT only) plus
  Caddy CT's source-address check.
- The external Saleor backend (`shop.heff.industries`) is separate and remains
  unchanged.

## Container-to-container traffic

The shell uses internal Compose service URLs for SSR API calls, while keeping
the public URLs for browser navigation and result links. This avoids hairpins
through Cloudflare/Caddy and works regardless of which hostnames are public:

| Shell env | Default in Compose |
| :--- | :--- |
| `FORUM_INTERNAL_URL` | `http://forum:4567/` |
| `WIKI_INTERNAL_URL` | `http://wiki/` |
| `BLOG_INTERNAL_URL` | `http://blog:2368/` |
| `AUTH_INTERNAL_URL` | `http://auth:8080` |

## Verify

Production through Cloudflare (from any network):

```bash
dig +short stageastuff.com @1.1.1.1          # Cloudflare proxy IPs (104.x / 172.x)
curl -sS -o /dev/null -w '%{http_code}\n' https://stageastuff.com/healthz   # 200
curl -sSI https://www.stageastuff.com/ | grep -i '^location:'              # https://stageastuff.com/
```

Staging from the tailnet (this repo's operator workstation is `streampc`,
`100.64.0.2`):

```bash
dig +short staging.stageastuff.com @1.1.1.1  # 100.64.0.64
curl -sS -o /dev/null -w '%{http_code}\n' https://staging.stageastuff.com/healthz  # 200
```

From a non-tailnet host (for example coolploy itself):

```bash
# Expected: 403 "StageaStuff is tailnet only" when hitting Caddy CT directly.
curl -sS --resolve staging.stageastuff.com:443:10.30.0.10 \
  https://staging.stageastuff.com/healthz
```

## Rollback

To make staging public: add its seven hostnames to the tunnel ingress
(→ `http://10.30.0.140:5315`) and change its DNS records to proxied tunnel
CNAMEs. To make production
tailnet-only again: change the nine production DNS records to DNS-only
`A 100.64.0.64` and remove its nine tunnel ingress rules (coordinator owns
tunnel edits). To add a new tailnet-only hostname, add a DNS-only
`A 100.64.0.64` record and let the wildcard cert/site block handle TLS and
routing. Pre-change DNS records and tunnel config backups are kept in the
deployment workspace and coordinator backups respectively.
