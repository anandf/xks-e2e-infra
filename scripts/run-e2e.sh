#!/usr/bin/env bash
#
# Create or delete an ephemeral Kubernetes cluster for e2e tests.
#
#   run-e2e.sh <action> <env> <provider> [flags]
#
# The provider may be given as a module path ("aws/eks", "digitalocean/doks")
# or as the bare platform name ("eks", "doks"). The mapping between the two is
# read from infra-live/_envcommon/*.hcl at runtime, so a new platform needs no
# change here.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIVE_DIR="${REPO_ROOT}/infra-live"
ENVCOMMON_DIR="${LIVE_DIR}/_envcommon"

ACTIONS="create delete plan kubeconfig list"

# ---------------------------------------------------------------- output ---

if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RED=$'\033[31m'; C_YEL=$'\033[33m'; C_GRN=$'\033[32m'; C_DIM=$'\033[2m'; C_OFF=$'\033[0m'
else
  C_RED=""; C_YEL=""; C_GRN=""; C_DIM=""; C_OFF=""
fi

log()  { printf '%s>>>%s %s\n' "$C_GRN" "$C_OFF" "$*" >&2; }
warn() { printf '%swarn:%s %s\n' "$C_YEL" "$C_OFF" "$*" >&2; }
die()  { printf '%serror:%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }
hint() { printf '%s      %s%s\n' "$C_DIM" "$*" "$C_OFF" >&2; }

usage() {
  cat >&2 <<EOF
Usage: $(basename "$0") <action> <env> <provider> [flags]

Actions
  create       provision the cluster and write a kubeconfig
  delete       destroy the cluster and remove its kubeconfig
  plan         show what create would change, without applying
  kubeconfig   re-fetch the kubeconfig for an already-running cluster
  list         show every valid env/provider combination

Environments
  dev test stage   cloud clusters, state in S3 (or on disk, see below)
  local            Podman clusters, always state on disk

Provider
  a module path (aws/eks, digitalocean/doks, local/kind) or the bare
  platform name (eks, doks, kind)

Flags
  -y, --yes    do not prompt for approval (implied when CI is set)
  -h, --help   this message

Environment
  E2E_RUN_ID        isolates concurrent runs; defaults to \$USER, then "local"
  TF_STATE_BUCKET   S3 bucket for state; required for dev/test/stage
  TF_STATE_REGION   region of that bucket
  E2E_STATE_BACKEND "local" puts dev/test/stage state on disk too, which
                    drops the AWS-credential requirement. Risky in CI: lose
                    the state and nothing can destroy the cloud resources.

Examples
  $(basename "$0") create dev aws/eks
  $(basename "$0") create local local/kind
  $(basename "$0") delete stage digitalocean/doks
  $(basename "$0") list
EOF
}

# --------------------------------------------------- platform <-> module ---

declare -A MODULE_OF=()     # platform    -> cloud/service
declare -A PLATFORM_OF=()   # cloud/service -> platform

load_mapping() {
  local f platform module
  [ -d "$ENVCOMMON_DIR" ] || die "not found: $ENVCOMMON_DIR"
  for f in "$ENVCOMMON_DIR"/*.hcl; do
    [ -e "$f" ] || continue
    platform="$(basename "$f" .hcl)"
    module="$(sed -n 's#.*get_repo_root()}/infra-modules/\([^"]*\)".*#\1#p' "$f" | head -1)"
    [ -n "$module" ] || { warn "no module source in $(basename "$f"); skipping"; continue; }
    MODULE_OF["$platform"]="$module"
    PLATFORM_OF["$module"]="$platform"
  done
  [ "${#MODULE_OF[@]}" -gt 0 ] || die "no platforms found in $ENVCOMMON_DIR"
}

# Accepts "aws/eks", "eks", and the Helm variants "aws/eks-apps" / "eks-apps".
# Echoes the leaf unit directory name.
resolve_platform() {
  local want="${1%/}" suffix=""
  case "$want" in
    *-apps) want="${want%-apps}"; suffix="-apps" ;;
  esac
  if [ -n "${PLATFORM_OF[$want]:-}" ]; then echo "${PLATFORM_OF[$want]}${suffix}"; return 0; fi
  if [ -n "${MODULE_OF[$want]:-}" ]; then echo "${want}${suffix}"; return 0; fi
  return 1
}

# "eks-apps" -> "eks"; anything else unchanged.
base_platform() { echo "${1%-apps}"; }

# Printable module path for a unit, e.g. "eks-apps" -> "aws/eks-apps".
# Indexing MODULE_OF directly is an unbound-variable error under `set -u` for
# any key that is not a bare platform, which includes every apps unit.
module_of() {
  local base="${1%-apps}" tag=""
  [ "$base" != "$1" ] && tag="-apps"
  echo "${MODULE_OF[$base]:-$base}${tag}"
}

is_apps_unit() { case "$1" in *-apps) return 0 ;; *) return 1 ;; esac; }

list_units() {
  local env unit platform
  printf '%-8s %-22s %s\n' "ENV" "PROVIDER" "UNIT" >&2
  for env in $(find "$LIVE_DIR" -mindepth 1 -maxdepth 1 -type d ! -name '_*' -printf '%f\n' | sort); do
    for unit in $(find "$LIVE_DIR/$env" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort); do
      [ -f "$LIVE_DIR/$env/$unit/terragrunt.hcl" ] || continue
      local base="${unit%-apps}" tag=""
      [ "$base" != "$unit" ] && tag="-apps"
      platform="${MODULE_OF[$base]:-$base}${tag}"
      printf '%-8s %-22s %s\n' "$env" "$platform" "infra-live/$env/$unit" >&2
    done
  done
}

# -------------------------------------------------------------- preflight ---

have() { command -v "$1" >/dev/null 2>&1; }

need_cmd() {
  local missing=()
  for c in "$@"; do have "$c" || missing+=("$c"); done
  if [ "${#missing[@]}" -gt 0 ]; then
    die "missing required command(s): ${missing[*]}"
  fi
}

need_var() {
  local missing=()
  for v in "$@"; do [ -n "${!v:-}" ] || missing+=("$v"); done
  if [ "${#missing[@]}" -gt 0 ]; then
    die "unset required variable(s): ${missing[*]}"
  fi
}

have_aws_creds() {
  [ -n "${AWS_PROFILE:-}" ] && return 0
  [ -n "${AWS_ACCESS_KEY_ID:-}" ] && [ -n "${AWS_SECRET_ACCESS_KEY:-}" ] && return 0
  [ -n "${AWS_WEB_IDENTITY_TOKEN_FILE:-}" ] && return 0
  [ -n "${AWS_CONTAINER_CREDENTIALS_RELATIVE_URI:-}" ] && return 0
  [ -f "${HOME}/.aws/credentials" ] && return 0
  return 1
}

# The CLI each platform's kubeconfig_cmd shells out to.
kubeconfig_tool() {
  case "$1" in
    eks) echo aws ;;      gke) echo gcloud ;;    aks) echo az ;;
    oke) echo oci ;;      doks) echo doctl ;;    civo) echo civo ;;
    lke) echo linode-cli ;; vke) echo vultr-cli ;;
    k3s|rke2) echo ssh ;; kind) echo kind ;;     k3d) echo k3d ;;
    *) echo "" ;;
  esac
}

# Local clusters run on Podman, not Docker. kind drives the runtime directly;
# k3d speaks the Docker API and so needs Podman's socket.
preflight_podman() {
  local platform="$1"

  need_cmd podman
  podman info >/dev/null 2>&1 \
    || die "podman is installed but not responding; 'podman info' must work"

  if [ "$(stat -fc %T /sys/fs/cgroup 2>/dev/null)" != "cgroup2fs" ]; then
    warn "cgroup v2 not detected; rootless kind and k3d both require it"
  fi

  case "$platform" in
    kind)
      # kind's own library probes docker, then nerdctl, then podman, and falls
      # back to docker. The CLI honours this variable, so be explicit.
      export KIND_EXPERIMENTAL_PROVIDER="podman"
      need_cmd kind
      ;;
    k3d)
      need_cmd k3d
      export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
      local sock="${XDG_RUNTIME_DIR}/podman/podman.sock"

      if [ -z "${DOCKER_HOST:-}" ]; then
        export DOCKER_HOST="unix://${sock}"
        export DOCKER_SOCK="$sock"
      fi

      # The socket FILE can linger after the unit stops, so test that it
      # actually answers rather than that it exists.
      if ! podman --remote --url "${DOCKER_HOST}" info >/dev/null 2>&1; then
        die "podman's API socket is not answering at ${DOCKER_HOST}, and k3d needs it.
      Start it with:  systemctl --user enable --now podman.socket
      Persist it across logouts with:  loginctl enable-linger \"$USER\""
      fi

      # Podman has no default "bridge" network, so k3d is pointed at "podman".
      podman network exists podman 2>/dev/null \
        || warn "no podman network named 'podman'; k3d may fail to attach the cluster"
      ;;
  esac
}

preflight() {
  local env="$1" platform="$2"
  local base; base="$(base_platform "$platform")"
  local cloud="${MODULE_OF[$base]%%/*}"

  need_cmd terragrunt
  [ "$ACTION" = "plan" ] || need_cmd kubectl

  # Only create and kubeconfig actually shell out to the cloud CLI.
  if is_apps_unit "$platform"; then
    # The apps unit fetches the kubeconfig itself via the cluster unit's
    # kubeconfig_cmd, so it still needs that cloud's CLI - but none of the
    # cloud's own credentials, because it only talks to the kubeconfig.
    local t; t="$(kubeconfig_tool "$base")"
    [ -z "$t" ] || have "$t" || warn "'$t' not found; fetching the kubeconfig for ../$base will fail"
  fi

  # A GKE kubeconfig authenticates through an exec plugin that is a SEPARATE
  # install from gcloud. Without it the kubeconfig writes fine and every
  # later kubectl call fails, which is hard to connect back to this step.
  if [ "$base" = "gke" ] && ! have gke-gcloud-auth-plugin; then
    warn "gke-gcloud-auth-plugin not found; the kubeconfig will be written but kubectl will fail against it.
      Install with: gcloud components install gke-gcloud-auth-plugin"
  fi

  case "$ACTION" in
    create|kubeconfig)
      local tool; tool="$(kubeconfig_tool "$base")"
      [ -z "$tool" ] || have "$tool" \
        || warn "'$tool' not found; the cluster will build but fetching its kubeconfig will fail"
      ;;
  esac

  # Cloud environments keep state in S3 by default, so AWS credentials are
  # needed even when provisioning GKE or Civo. E2E_STATE_BACKEND=local puts
  # state on disk instead, and then they are not.
  if [ "$env" != "local" ] && [ "${E2E_STATE_BACKEND:-s3}" != "local" ]; then
    have_aws_creds || die "no AWS credentials found, and dev/test/stage keep Terraform state in S3.
      Set AWS_PROFILE, or AWS_ACCESS_KEY_ID + AWS_SECRET_ACCESS_KEY, or configure ~/.aws/credentials.
      Or put state on disk instead with: export E2E_STATE_BACKEND=local"
    [ -n "${TF_STATE_BUCKET:-}" ] || warn "TF_STATE_BUCKET unset; falling back to the default in root.hcl"
  fi

  if [ "${E2E_STATE_BACKEND:-s3}" = "local" ] && [ "$env" != "local" ]; then
    warn "state for ${env}/${platform} is on disk, not S3. Lose it and nothing can destroy the cloud resources it tracks."
  fi

  # Local clusters need Podman whether we are building the cluster or only
  # installing onto it: an apps unit still shells out to kind/k3d to fetch the
  # kubeconfig, and k3d needs DOCKER_HOST exported to reach Podman at all.
  # This has to run before the apps-unit early return below.
  if [ "$env" = "local" ]; then
    preflight_podman "$base"
  fi

  # An apps unit authenticates with a kubeconfig, so the cloud's own
  # credentials are not needed - only the S3 backend's, checked above.
  if is_apps_unit "$platform"; then
    return 0
  fi

  case "$cloud" in
    aws)   have_aws_creds || die "aws credentials required for $platform" ;;
    gcp)   need_var GCP_PROJECT_ID
           [ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ] || [ -d "${HOME}/.config/gcloud" ] \
             || warn "no GOOGLE_APPLICATION_CREDENTIALS and no gcloud ADC; apply may fail" ;;
    azure) [ -n "${ARM_SUBSCRIPTION_ID:-}" ] || have az \
             || die "set ARM_SUBSCRIPTION_ID (and ARM_CLIENT_ID/SECRET/TENANT_ID) or log in with 'az login'" ;;
    oci)   need_var TF_VAR_compartment_ocid
           [ -f "${HOME}/.oci/config" ] || warn "no ~/.oci/config found" ;;
    digitalocean) need_var DIGITALOCEAN_TOKEN ;;
    civo)  need_var CIVO_TOKEN ;;
    linode) need_var LINODE_TOKEN ;;
    vultr) need_var VULTR_API_KEY ;;
    local) : ;; # handled above, before the apps-unit early return
  esac

  # Self-managed nodes are reached over SSH, so the keypair has to exist.
  case "$platform" in
    k3s|rke2)
      local pub="${E2E_SSH_PUBLIC_KEY:-$HOME/.ssh/id_rsa.pub}"
      local key="${E2E_SSH_PRIVATE_KEY:-$HOME/.ssh/id_rsa}"
      [ -f "$pub" ] || die "ssh public key not found: $pub
      Set E2E_SSH_PUBLIC_KEY, or generate one with: ssh-keygen -t ed25519 -f ~/.ssh/id_rsa"
      [ -f "$key" ] || die "ssh private key not found: $key (set E2E_SSH_PRIVATE_KEY)"
      ;;
  esac
}

# ----------------------------------------------------------------- actions ---

write_kubeconfig() {
  local unit_dir="$1"
  local cmd
  log "fetching kubeconfig -> $KUBECONFIG"
  if ! cmd="$(terragrunt --working-dir "$unit_dir" output -raw kubeconfig_cmd 2>/dev/null)"; then
    die "could not read the kubeconfig_cmd output; is the cluster created?"
  fi
  [ -n "$cmd" ] || die "kubeconfig_cmd output was empty"
  eval "$cmd"
  [ -s "$KUBECONFIG" ] || die "kubeconfig was not written to $KUBECONFIG"
  chmod 600 "$KUBECONFIG"
}

confirm() {
  [ "$ASSUME_YES" = "yes" ] && return 0
  local reply
  printf '%s [y/N] ' "$1" >&2
  read -r reply
  [[ "$reply" =~ ^[Yy]$ ]]
}

# -------------------------------------------------------------------- main ---

ASSUME_YES="no"
[ -n "${CI:-}" ] && ASSUME_YES="yes"

POSITIONAL=()
while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes)  ASSUME_YES="yes"; shift ;;
    -h|--help) usage; exit 0 ;;
    -*)        usage; die "unknown flag: $1" ;;
    *)         POSITIONAL+=("$1"); shift ;;
  esac
done
set -- ${POSITIONAL[@]+"${POSITIONAL[@]}"}

[ $# -ge 1 ] || { usage; exit 1; }
ACTION="$1"; shift

grep -qwF -- "$ACTION" <<<"$ACTIONS" || { usage; die "unknown action: $ACTION"; }

load_mapping

if [ "$ACTION" = "list" ]; then
  list_units
  exit 0
fi

[ $# -eq 2 ] || { usage; die "'$ACTION' needs exactly <env> and <provider>"; }
ENVIRONMENT="$1"
PROVIDER="$2"

[ -d "${LIVE_DIR}/${ENVIRONMENT}" ] || {
  hint "known environments: $(find "$LIVE_DIR" -mindepth 1 -maxdepth 1 -type d ! -name '_*' -printf '%f ' | sort)"
  die "no such environment: $ENVIRONMENT"
}

PLATFORM="$(resolve_platform "$PROVIDER")" || {
  hint "run '$(basename "$0") list' to see valid providers"
  die "unknown provider: $PROVIDER"
}

UNIT_DIR="${LIVE_DIR}/${ENVIRONMENT}/${PLATFORM}"
[ -f "${UNIT_DIR}/terragrunt.hcl" ] || {
  hint "run '$(basename "$0") list' to see valid combinations"
  die "$(module_of "$PLATFORM") is not available in '$ENVIRONMENT' (no ${UNIT_DIR#$REPO_ROOT/})"
}

export E2E_RUN_ID="${E2E_RUN_ID:-${USER:-local}}"
# An apps unit shares its cluster's kubeconfig, so strip the -apps suffix.
export KUBECONFIG="/tmp/kubeconfig-${E2E_RUN_ID}-${ENVIRONMENT}-$(base_platform "$PLATFORM")"

APPROVE=()
[ "$ASSUME_YES" = "yes" ] && APPROVE=(-auto-approve --non-interactive)

case "$ACTION" in
  plan)
    preflight "$ENVIRONMENT" "$PLATFORM"
    log "planning $(module_of "$PLATFORM") in ${ENVIRONMENT} (run ${E2E_RUN_ID})"
    terragrunt --working-dir "$UNIT_DIR" plan
    ;;

  create)
    preflight "$ENVIRONMENT" "$PLATFORM"
    log "creating $(module_of "$PLATFORM") in ${ENVIRONMENT} (run ${E2E_RUN_ID})"
    terragrunt --working-dir "$UNIT_DIR" apply ${APPROVE[@]+"${APPROVE[@]}"}

    if is_apps_unit "$PLATFORM"; then
      # An apps unit installs onto a cluster that already exists. It exposes no
      # kubeconfig_cmd - its own before_hook fetched the cluster's kubeconfig
      # before applying - so report the release instead of the cluster.
      # No "local" here: this is the main body, not a function, and bash
      # rejects it with "local: can only be used in a function".
      ns="$(terragrunt --working-dir "$UNIT_DIR" output -raw namespace 2>/dev/null || echo "")"
      log "release installed:"
      terragrunt --working-dir "$UNIT_DIR" output
      if [ -n "$ns" ] && [ -s "$KUBECONFIG" ]; then
        log "pods in ${ns}:"
        kubectl get pods -n "$ns" -o wide || true
      fi
      cat >&2 <<EOF

${C_GRN}Installed.${C_OFF} The chart is running on ${ENVIRONMENT}/$(base_platform "$PLATFORM"):

  export KUBECONFIG="${KUBECONFIG}"

To uninstall (same E2E_RUN_ID required):

  $(basename "$0") delete ${ENVIRONMENT} ${PROVIDER}
EOF
    else
      write_kubeconfig "$UNIT_DIR"
      log "cluster is up; nodes:"
      kubectl get nodes -o wide
      cat >&2 <<EOF

${C_GRN}Ready.${C_OFF} To use this cluster:

  export KUBECONFIG="${KUBECONFIG}"

To tear it down (same E2E_RUN_ID required):

  $(basename "$0") delete ${ENVIRONMENT} ${PROVIDER}
EOF
    fi
    ;;

  delete)
    preflight "$ENVIRONMENT" "$PLATFORM"
    if [ "$ASSUME_YES" != "yes" ]; then
      confirm "Destroy $(module_of "$PLATFORM") in ${ENVIRONMENT} (run ${E2E_RUN_ID})?" \
        || { log "aborted"; exit 0; }
    fi
    log "destroying $(module_of "$PLATFORM") in ${ENVIRONMENT} (run ${E2E_RUN_ID})"
    terragrunt --working-dir "$UNIT_DIR" destroy ${APPROVE[@]+"${APPROVE[@]}"}
    if is_apps_unit "$PLATFORM"; then
      # The kubeconfig belongs to the cluster, which is still running.
      log "release uninstalled; ${KUBECONFIG} left in place for $(base_platform "$PLATFORM")"
    else
      rm -f "$KUBECONFIG"
      log "destroyed, and removed ${KUBECONFIG}"
    fi
    ;;

  kubeconfig)
    # The kubeconfig belongs to the cluster, so an apps unit defers to its
    # sibling rather than looking for an output it does not have.
    if is_apps_unit "$PLATFORM"; then
      write_kubeconfig "${LIVE_DIR}/${ENVIRONMENT}/$(base_platform "$PLATFORM")"
    else
      write_kubeconfig "$UNIT_DIR"
    fi
    printf 'export KUBECONFIG=%q\n' "$KUBECONFIG"
    ;;
esac
