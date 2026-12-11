# Public status page

Uptime Kuma ships a read-only status page designed to be public. This repo
wires the plumbing as code; the page content itself is created once in the
Kuma UI and persisted in its PVC.

## 1. DNS

Add a proxied Cloudflare DNS record: `status.example.com` → your reserved IP
(same target as the other app hostnames). cert-manager provisions TLS via the
`uptime-kuma-status-tls` certificate in
[`gitops/base/uptime-kuma/status-ingress.yaml`](../gitops/base/uptime-kuma/status-ingress.yaml).

## 2. Cloudflare Access bypass (required)

Everything else on this platform sits behind Cloudflare Access — which is
exactly what a *public* status page must escape. In the Cloudflare dashboard:

1. Zero Trust → Access → Applications → **Add an application** → Self-hosted.
2. Application domain: `status.example.com`.
3. Policy: **Bypass** (no identity check), include Everyone.
4. Keep the existing authenticated policies on the other hostnames untouched.

Without this step visitors get a 302 to the Access login instead of the
status page — that is also how you verify the bypass worked (incognito
window should show green/red, never a login prompt).

## 3. Create the page (one-time, in the Kuma UI)

1. Open the private `uptime-kuma.example.com` → Status Pages → **New**.
2. Slug: `all` (served at `status.example.com/status/all/`).
3. Add every monitor you want public (apps, TLS expiry, host ping).
4. Show certificate expiry: on. Search engine indexing: off (your call).

The page definition lives in Kuma's SQLite DB on its PVC, so it survives
pod restarts. If you ever rebuild the volume, repeat this section (5 min).

## 4. Link it

Point the repo README badge / resume at
`https://status.example.com/status/all/` — a live status page is the most
convincing proof the platform is real and operated, not just provisioned.
