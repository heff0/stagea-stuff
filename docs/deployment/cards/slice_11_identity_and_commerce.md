# Slice 11 — Identity and Commerce

**Status**: infrastructure implemented in repo (Phase 3) — first-run operator steps and per-service OIDC login migration pending
**Phase 1 go-live**: no  
**Depends on**: [Slice 6 — One-Command Contract](./slice_06_one_command_contract.md), plus **at least two Phase 1 services with real users**

---

## 🎯 1. Overview & Why This Increment

Phase 3 only. Stand up the **Keycloak OIDC IdP** (official `keycloak` image + its database) at `auth.stageastuff.com`, then migrate the forum, wiki, and Shell Edge to OIDC **one service at a time**. Separately, stand up Saleor (Saleor Cloud or self-hosted saleor-platform) and point the storefront at `shop.stageastuff.com`. The **Directus Parts API** is the same phase on the service map (`parts.stageastuff.com`) — add it only when the parts catalogue is actually needed; do not bundle it as a prerequisite for SSO.

Identity migration on an empty platform is pure cost. Saleor roughly doubles the host memory footprint. **Do not begin this slice until at least two Phase 1 services have real users.**

Canonical identity intent: [site-plan.md §3](../../site-plan.md#3-identity-layer). Service map: [production_plan.md §3](../production_plan.md#3-service-map).

---

## 🛠 2. Technical Blueprint (implemented in repo)

| Path | Action (when this slice starts) |
| :--- | :--- |
| `infra/compose.yaml` | **Done** — `auth` (Keycloak 26.8.4) + `auth-db`, `parts` (Directus 12.8.0) + `parts-db`, `shop` (repo `infra/shop.Dockerfile` + pinned submodule build context). No host `ports:` except Caddy. Volumes `auth_db_data`, `parts_db_data`, `parts_uploads`, `parts_extensions`. |
| `infra/Caddyfile` | **Done** — `auth.stageastuff.com`, `shop.stageastuff.com`, `parts.stageastuff.com` (plus the coolploy override Caddyfile). |
| `infra/.env.example` | **Done** — `AUTH_*`, `PARTS_*`, `SHOP_*`, and Saleor public config keys; the file remains the authoritative inventory. |
| `infra/deploy.sh` | **Done** — modules `auth|parts|shop`, required keys, health-wait, summary URLs. |
| `shell/` | **Pending** — point Astro Shell OIDC at the live Keycloak OIDC IdP (`AUTH_*` already named); requires per-service login migration. |
| `forum/`, `wiki/`, `shop/` | **Partial** — forum/wiki run official images and still need OIDC configuration; `shop` is built from the pinned submodule via repo-tracked `infra/shop.Dockerfile` in CI (not on the VPS). |
| `services/auth/`, `services/parts-api/` | **Done** — realm bootstrap seed and local dev compose/READMEs live in the repo. |

Migrate in order: Keycloak up → Shell Edge → forum → wiki (each step independently reversible). Saleor is a separate track, not a blocker for SSO.

---

## 📋 3. MVP Acceptance Criteria

1. **Demo** *(pending)*: one login at `auth.stageastuff.com` carries across the apex and the forum.
2. **Test** *(pending)*: each service's migration to OIDC is independently reversible (feature flag, IdP toggle, or documented rollback to local accounts).
3. Official Keycloak image; no `:latest`; no host ports on Keycloak or its DB. *(Done: `quay.io/keycloak/keycloak:26.8.4`, `auth-db` internal only.)*
4. Shop uses the repo-tracked `infra/shop.Dockerfile` (context: pinned `shop/` submodule) or its CI-published GHCR image, plus external Saleor GraphQL — no Saleor backend containers and no submodule build directly on the VPS. *(Done.)*
5. Directus Parts API uses the official `directus/directus:12.8.0` image and stays on the internal network behind Caddy. *(Done.)*

---

## 🚦 4. 6-Step Feature Loop Checklist

- [x] **1. Scaffold**: `auth` + `auth-db`, `parts` + `parts-db`, `shop` in Compose/Caddy/deploy/backup; DNS for `auth`, `shop`, and `parts`.
- [x] **2. Document**: Link [site-plan.md §3](../../site-plan.md#3-identity-layer) and [shell auth plan](../../shell/auth_plan.md). Do not duplicate the realm/client table.
- [x] **3. MVP Spec**: The five criteria above, plus a written rollback per service.
- [ ] **4. Test**: SSO on Shell + forum; disable OIDC on forum and confirm local login still works. *(Pending migration.)*
- [ ] **5. Implement**: One service at a time. Saleor on its own PR if possible. *(Infra landed; per-service OIDC migration remains.)*
- [ ] **6. Review**: Memory footprint on the 8 GB host; do not start Saleor and Keycloak in the same weekend as a surprise. *(Measured on the 4 GB coolploy host; watch memory.)*

---

## 🚫 5. Explicit Non-Goals

* Starting this slice during Phase 1 or on an empty site.
* Building Keycloak, Saleor, or Directus from **Submodules** / source on the VPS.
* Replacing Caddy or the one-command contract.
* Path-based routing (subdomain-per-service stays).

---

## 🔗 6. Depends On

[Slice 6](./slice_06_one_command_contract.md) and **real users on at least two of: Astro Shell, forum, wiki**. Slices 7–10 should already make the host operable (backups especially) before identity data exists.
