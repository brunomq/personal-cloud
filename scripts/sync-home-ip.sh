#!/usr/bin/env bash
# sync-home-ip.sh — OCI personal cloud: keep the SSH allow-list in sync with a
# DYNAMIC home IP.
#
# WHY: the OCI security list (tofu/network.tf) only allows SSH (22) from
# home_ip_cidr in tofu/terraform.tfvars. Home ISP IPs rotate silently; after a
# rotation SSH times out while HTTPS (via Cloudflare) keeps working.
#
# USAGE:
#   ./scripts/sync-home-ip.sh           # fetch IP, update tfvars + apply if changed
#   ./scripts/sync-home-ip.sh --check   # report only — no changes, no apply
#
# RUN THIS BEFORE ANY external SSH/Ansible/SCP to the VM. Coolify's own SSH
# (localhost server -> host.docker.internal) is VCN-internal and UNAFFECTED.
# tfvars is gitignored by design (no secrets in git); run from the checkout
# that holds the real tfvars.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="$REPO_DIR/tofu"
TFVARS="$TF_DIR/terraform.tfvars"
TARGET="oci_core_security_list.public"
CHECK_ONLY=0
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=1

# tofu lives in ~/bin per the oracle-free-tier-opentofu skill
if ! command -v tofu >/dev/null 2>&1 && [ -x "$HOME/bin/tofu" ]; then
  export PATH="$HOME/bin:$PATH"
fi
command -v tofu >/dev/null 2>&1 || { echo "ERROR: tofu not found on PATH or ~/bin" >&2; exit 1; }

# --- Auto-load OCI/backend credentials from E:\OCI\OCID.txt (never printed) ---
# Format is an OCI-CLI-style INI: [DEFAULT] + key=value lines. Values may be
# base64 ending in '=' (pitfall #2) and files may be CRLF — use -f2- + tr -d '\r'.
load_creds() {
  local f="${OCID_CREDS_FILE:-}"
  [ -z "$f" ] && for cand in "$HOME/OCI/OCID.txt" "$HOME/.oci/OCID.txt"; do
    [ -f "$cand" ] && { f="$cand"; break; }
  done
  [ -z "$f" ] && { echo "ERROR: OCID_CREDS_FILE not set and no OCID.txt found" >&2; exit 1; }
  local key value
  # || [ -n "$line" ]: file's LAST line may lack a trailing newline — read
  # returns non-zero at EOF even though it read a partial line.
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      \[*\]|''|'#') continue ;;
      *=*)
        key="${line%%=*}"
        value="${line#*=}"
        value="$(printf '%s' "$value" | tr -d '\r')"
        case "$key" in
          user)        [ -z "${OCI_USER_OCID:-}" ]      && export OCI_USER_OCID="$value" ;;
          fingerprint) [ -z "${OCI_FINGERPRINT:-}" ]    && export OCI_FINGERPRINT="$value" ;;
          tenancy)     [ -z "${OCI_TENANCY_OCID:-}" ]   && export OCI_TENANCY_OCID="$value" ;;
          region)      [ -z "${OCI_REGION:-}" ]         && export OCI_REGION="$value" ;;
          access_key)  [ -z "${AWS_ACCESS_KEY_ID:-}" ]  && export AWS_ACCESS_KEY_ID="$value" ;;
          secret_key)  [ -z "${AWS_SECRET_ACCESS_KEY:-}" ] && export AWS_SECRET_ACCESS_KEY="$value" ;;
          key_file)
            if [ -z "${OCI_PRIVATE_KEY_PATH:-}" ]; then
              local dir="$(dirname "$f")"
              # Resolve a key_file that's a bare filename / missing .pem
              # (pitfall #13): normalize backslashes, then search next to the
              # creds file using the basename stem.
              [[ "$value" =~ ^[A-Za-z]: ]] && value="${value//\\//}"
              local stem="${value##*/}"            # basename (may already end .pem)
              if ! [ -f "$value" ]; then
                [ -f "$dir/$stem" ] && value="$dir/$stem"
                [ -f "$dir/$stem.pem" ] && value="$dir/$stem.pem"
              fi
              [ -f "$value" ] || { echo "ERROR: key_file '$value' not found (pitfall #13)" >&2; exit 1; }
              # git-bash path -> Windows path (Go-based provider can't read /e/...)
              if command -v cygpath >/dev/null 2>&1 && [[ "$value" == /* ]]; then
                value="$(cygpath -m "$value")"
              fi
              export OCI_PRIVATE_KEY_PATH="$value"
            fi
            ;;
        esac
        ;;
    esac
  done < "$f"
  # Sanity: everything required must be present
  local missing=""
  for v in OCI_USER_OCID OCI_FINGERPRINT OCI_TENANCY_OCID OCI_REGION OCI_PRIVATE_KEY_PATH AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY; do
    [ -z "${!v:-}" ] && missing="$missing $v"
  done
  [ -n "$missing" ] && { echo "ERROR: missing creds in $f:$missing" >&2; exit 1; }
  echo "(creds loaded from $f)"
}
load_creds

fetch_public_ip() {
  local ip=""
  for url in "https://api.ipify.org" "https://ifconfig.me" "https://icanhazip.com" "https://checkip.amazonaws.com"; do
    ip="$(curl -s --max-time 8 "$url" 2>/dev/null | tr -d '[:space:]' || true)"
    if [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      echo "$ip"
      return 0
    fi
  done
  return 1
}

current="$(grep -E '^home_ip_cidr' "$TFVARS" | sed -E 's/.*"([0-9.]+)\/32".*/\1/')"
if [[ -z "$current" || ! "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "ERROR: cannot parse home_ip_cidr from $TFVARS" >&2
  exit 1
fi

echo "Current configured IP: $current"
new="$(fetch_public_ip)" || { echo "ERROR: could not determine public IP (offline/VPN?)" >&2; exit 1; }
echo "Current egress IP:     $new"

if [[ "$new" == "$current" ]]; then
  echo "OK: tfvars IP matches egress — verifying APPLIED state next (tfvars can drift from OCI if a previous apply failed)..."
else
  echo ""
  echo "!! HOME IP CHANGED: $current -> $new"
  if [[ "$CHECK_ONLY" == "1" ]]; then
    echo "(--check mode: not updating tfvars or applying. Run without --check.)"
    exit 0
  fi
  # Update tfvars (gitignored, never committed)
  today="$(date +%F)"
  sed -i.bak -E "s|^home_ip_cidr[[:space:]]*=.*|home_ip_cidr       = \"$new/32\" # updated $today - current egress IP|" "$TFVARS"
  rm -f "$TFVARS.bak"
  echo "Updated $TFVARS -> home_ip_cidr = $new/32"
fi

# The AUTHORITATIVE check is the plan: OCI's applied rule vs tfvars. tfvars can
# already match while OCI still has the old rule (e.g. a previous apply failed).
echo ""
echo "Planning (target: $TARGET) ..."
plan_out="$(cd "$TF_DIR" && tofu plan -target="$TARGET" -input=false -no-color 2>&1)"
echo "$plan_out" | tail -20

if echo "$plan_out" | grep -q "No changes"; then
  echo "OK: security list already in sync with tfvars ($new/32)."
  exit 0
fi

if [[ "$CHECK_ONLY" == "1" ]]; then
  echo "(--check mode: drift detected — a run without --check would apply the change.)"
  exit 0
fi

echo ""
echo "Applying ..."
(cd "$TF_DIR" && tofu apply -target="$TARGET" -input=false -auto-approve)

echo ""
echo "DONE: SSH allow-list now permits $new/32."
echo "Next: ssh -o StrictHostKeyChecking=accept-new ubuntu@<public-ip>"
