# Adding an app (ArgoCD GitOps)

The cluster is reconciled by ArgoCD from `gitops/base/` (app-of-apps,
`directory.recurse: true`, sync policy `prune` + `selfHeal`). To add an app:

## 1. Create the manifests

`gitops/base/<app>/` with:

- `deployment.yaml` — image, env, resource requests/limits
- `service.yaml` — ClusterIP on the app's real listen port
- `pvc.yaml` — only if the app needs persistence (storage class: `local-path`)
- `ingress.yaml` — copy an existing app's ingress as the template

## 2. Commit to `master`

```bash
git add gitops/base/myapp
git commit -m "feat(gitops): add myapp"
git push origin master
```

ArgoCD picks the change up on its next poll and syncs. No kubectl needed for
the happy path.

## 3. DNS + TLS

- Cloudflare: proxied (orange) record `<app>.example.com` → your reserved IP.
- TLS: reuse the `letsencrypt-prod` ClusterIssuer (cert-manager, DNS-01 via the
  Cloudflare API — see `gitops/base/cert-manager/issuer.yaml`) and annotate the
  Ingress:

```yaml
metadata:
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
spec:
  tls:
    - hosts: [ "myapp.example.com" ]
      secretName: myapp-tls
```

## 4. Verify

```bash
kubectl -n apps get deploy,pods,ingress
kubectl -n apps describe ingress myapp      # check the TLS secret got issued
curl -sI https://myapp.example.com/         # expect 200 (through Cloudflare)
```

## Gotchas (each one cost real debugging time)

- **HTTP-01 is impossible behind Cloudflare Access** — the origin answers with a
  302 login redirect that Let's Encrypt cannot follow. Use DNS-01.
- **PVCs use `local-path`** — data lives on the node; include it in backups and
  avoid delete/recreate cycles that orphan the volume.
- **The WAF blocks legacy/HTTP-1.0–1.1 non-browser clients** (deliberate scanner
  suppression — see `docs/WAF-RULES-REVIEW.md`). If you add external HTTP/1.1
  probes, add a user-agent exemption for them.
- **Cloudflare Access gates every app** (email OTP for humans, service tokens for
  machine clients) — the WAF is defense-in-depth, not the primary gate.
- **App secrets never go in git** — `kubectl -n apps create secret generic ...`
  (or a sealed-secrets/SOPS workflow if you want them declarative).
