# Trade-offs and limitations

Where this platform falls short, and why I accepted those costs. Good prep for
interview questions about HA, backups and secret management.

## One node is one point of failure

The cluster is a single K3s node, so the control plane and the workloads share
the same ARM VM. If the VM or K3s goes down, everything on it goes down, and
there is no second node for the scheduler to use. The Always Free tier is one VM
(2 OCPU, 12 GB) and a real HA control plane wants at least three nodes. With a
second A1 instance I could join it and switch to embedded etcd, or move to a
managed control plane.

The instance also lives in a single region and availability domain, so there is
no multi-zone redundancy at all.

## Backups are manual and the restore is untested

Backups are manual because Oracle Cloud's Always Free tier does not offer
backup policies for block volumes. I take them from the console and rotate
through the five free slots by hand. Nothing is scheduled, nothing is copied
off-site, and I have not run a restore drill for this public copy. The recovery
plan is: rebuild with OpenTofu and Ansible, let ArgoCD sync, attach the volume
snapshot, and take the application secrets back out of my password manager.

Those secrets are the weak spot. I create them imperatively inside the cluster,
which keeps them out of a public repo but also means GitOps does not describe
the full cluster: a rebuild needs a human with the passwords. SOPS + age or
Sealed Secrets would close the gap. `terraform.tfvars`, `inventory.yml` and the
SSH keys are gitignored for the same reason, so losing the workstation copies
means recreating them.

## Cloudflare protects the origin and ties it down

Every app hostname goes through Cloudflare for DNS, WAF and Access, and the OCI
security list only admits Cloudflare's ranges and my current home IP. That is a
good deal for a homelab: nothing talks to the origin directly. The cost is
coupling. If Cloudflare is down, a WAF rule is wrong, or the API token is lost,
the apps and the cert-manager DNS-01 renewals stop working. The public status
page is the one hostname I deliberately let through Access.

The home IP is dynamic, and the security list allows a single /32. When the ISP
rotates the address, SSH stops working until I run `scripts/sync-home-ip.sh`,
which goes through the OCI API so it still works when SSH cannot.

## Monitoring watches itself

Prometheus and Grafana run on the same node they monitor, and Uptime Kuma's
status page is served from there too. When the node dies I lose the dashboards
and the status page along with it, so nothing outside tells me the box is gone.
A hosted check pointed at the status page would fix that.

## Security choices that fit one person

A single admin user with passwordless sudo is fine on a personal box with
key-only SSH and an IP allow-list. I would not copy it to a shared host. This
public copy has no secret scanner, no policy engine and no image admission
control, and workload images are pinned by tag rather than digest.

## Small and ARM-only

2 OCPU and 12 GB is enough for Vaultwarden, Uptime Kuma and a small digest app,
but not for anything CPU-heavy, and every image needs an arm64 build. etcd shares
the CPU and disk with the workloads, so a burst of image pulls shows up as API
latency. There is no autoscaling or HPA since one node cannot make use of them
anyway.