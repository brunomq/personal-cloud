# ☁️ Personal Cloud on Oracle Always Free — OpenTofu · Ansible · K3s · ArgoCD

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE) [![Last commit](https://img.shields.io/github/last-commit/brunomq/personal-cloud)](https://github.com/brunomq/personal-cloud/commits/master)

> A **$0/month** production platform on Oracle Cloud's Always Free tier: an ARM VM
> provisioned with **OpenTofu**, hardened and configured with **Ansible**, running a
> single-node **K3s** cluster with **ArgoCD app-of-apps GitOps**, cert-manager
> DNS-01 TLS, a Cloudflare WAF in front, and a Prometheus/Grafana monitoring stack.

> **Sanitization note:** this is a public, sanitized copy of a real running
> environment. Domains, IPs and identifiers were replaced with placeholders
> (`example.com`, `<your-vm-public-ip>`). Secrets never lived in the repo in the
> first place: `terraform.tfvars`, `inventory.yml` and keys are gitignored by
> design, and app secrets are created imperatively in the cluster.

## Architecture

```
 GitHub repo (this)
      │
      ▼
  ┌───────────────┐   OpenTofu   ┌─────────────────────────────────┐
  │  tofu/        │ ───────────► │ OCI: VCN / subnet / security    │
  │  remote state │              │ list — VM.Standard.A1.Flex ARM  │
  │  (Obj. Store) │              │ 2 OCPU / 12 GB + 150 GB volume  │
  └───────────────┘              └───────────────┬─────────────────┘
                                                 ▼
                          ansible/playbook.yml   base hardening, ufw, fail2ban,
                                                 unattended-upgrades, swap, Docker
                          ansible/k3s.yml        single-node K3s (server)
                                                 ▼
                          ArgoCD (app-of-apps, directory.recurse)
                          gitops/base/
                            ├── vaultwarden/          (Deployment, Svc, Ingress, PVC)
                            ├── uptime-kuma/          (Deployment, Svc, Ingress, PVC)
                            ├── arxiv-morning-brew/   (Deployment, Svc, Ingress)
                            ├── monitoring/           Prometheus, Grafana,
                            │                         node-exporter, kube-state-metrics
                            └── cert-manager/         letsencrypt-prod (DNS-01 via CF)
                                                 ▼
                          Cloudflare: DNS (proxied) + WAF + Access
```

## What this demonstrates

- **IaC with remote state** — OpenTofu on OCI with an S3-compatible Object Storage
  backend; network, reserved IP, instance and data volume as code
- **Idempotent configuration management** — Ansible hardening (key-only SSH, ufw,
  fail2ban, unattended-upgrades), Docker with log rotation, swap, block-volume
  mount by UUID
- **GitOps** — ArgoCD app-of-apps over `gitops/base` (`prune` + `selfHeal`);
  every workload change is a reviewed git commit
- **TLS automation** — cert-manager DNS-01 via the Cloudflare API (HTTP-01 is
  impossible behind an Access-gated origin)
- **Edge security** — Cloudflare WAF ruleset (bot suppression, AI-crawler blocking,
  signature lists) + Cloudflare Access in front of every app; see
  [`docs/WAF-RULES-REVIEW.md`](docs/WAF-RULES-REVIEW.md)
- **Cost discipline** — everything fits inside Oracle Always Free
  (2 OCPU / 12 GB ARM, 200 GB storage); idle-reclaim mitigated with real traffic
  and uptime monitoring
- **Small-cluster operations** — persistent volumes on `local-path`, zero-downtime
  K3s version upgrades, backup rotation

## Repo layout

```
tofu/           OpenTofu: network, compute, security list, remote state
ansible/        playbook.yml (base), k3s.yml (cluster), inventory, group_vars
gitops/         ArgoCD Application + base manifests (apps, monitoring, cert-manager)
scripts/        sync-home-ip.sh — keeps the SSH allow-list in step with a dynamic
                home IP (see Operations)
docs/           adding apps, WAF rules review, public status page runbook
```

## Deploy it yourself

Prerequisites: an OCI tenancy (Always Free works), `tofu`, `ansible`, `kubectl`,
and a Cloudflare zone if you want DNS/TLS.

```bash
# 1. Cloud resources
cd tofu
cp terraform.tfvars.example terraform.tfvars    # fill: compartment, region,
                                                #       home IP /32, SSH pubkey path
tofu init && tofu plan && tofu apply

# 2. Base hardening + K3s
cd ../ansible
cp inventory.yml.example inventory.yml          # fill: VM public IP
ansible-playbook -i inventory.yml playbook.yml
ansible-playbook -i inventory.yml k3s.yml

# 3. GitOps
# point gitops/Application.yaml at YOUR repo URL, then:
kubectl apply -f gitops/Application.yaml
kubectl -n argocd get applications          # sync status
kubectl -n apps get deploy,pods,ingress     # workloads coming up

# 4. DNS (Cloudflare, proxied) → <app>.example.com → your reserved IP
```

## Operations

- **Dynamic home IP:** the OCI security list only admits SSH from one /32. When
  your ISP rotates the address, run `scripts/sync-home-ip.sh` — it fetches the
  current egress IP, updates `terraform.tfvars` (gitignored) and applies the
  security-list change, with the `tofu plan` as the authoritative drift check.
- **Drift:** `tofu plan -detailed-exitcode` in `tofu/` — anything non-zero exit
  means reality diverged from code.
- **Backups:** OCI block-volume backups (5 free) — rotate them; restore procedure
  is a documented runbook in the private original.
- **CI:** the original deployment used GitHub Actions; this public copy ships the
  code and keeps the pipeline wiring out of scope on purpose.

## Security notes

- No secrets in git: `*.tfvars` (except the Cloudflare edge allow-list),
  `inventory.yml`, keys and PEMs are all gitignored.
- SSH: key-only, no password auth, admin user with passwordless sudo (NOPASSWD)
  scoped to the box.
- All app traffic passes Cloudflare (WAF + Access); the origin admits only
  Cloudflare and the operator's IP.
- One deliberate exception: the **public status page**
  (`status.example.com`, see [`docs/status-page.md`](docs/status-page.md))
  bypasses Access so anyone can see up/down without logging in.
