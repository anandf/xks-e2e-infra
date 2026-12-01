# xks-e2e-infra

Repository containing automation scripts for bootstrapping multiple xKS clusters
to run e2e tests on.

Twelve Kubernetes flavours across four environments, wired up with Terragrunt so
that every cluster is short-lived, run-scoped and cheap.

- **Managed** — EKS, GKE, AKS, OKE, DOKS, Civo, Linode LKE, Vultr VKE
- **Self-managed** — k3s and RKE2 on EC2 (you own the control plane)
- **Local** — kind and k3d on **Podman**, no cloud account, no cost


## layout

```
infra-modules/            # pure Terraform, reusable, no Terragrunt
  aws/eks/                #   main.tf / variables.tf / outputs.tf
  aws/k3s/                #   self-managed k3s on EC2
  aws/rke2/               #   self-managed RKE2 (SUSE) on EC2
  gcp/gke/
  azure/aks/
  oci/oke/
  digitalocean/doks/
  civo/cks/
  linode/lke/
  vultr/vke/
  local/kind/             #   Podman only, tehcyx/kind provider
  local/k3d/              #   Podman only, moio/k3d provider
  helm/release/           #   an OCI Helm chart, installed onto any cluster

infra-live/               # all Terragrunt wiring
  root.hcl                #   S3 backend, provider generation, destroy hook
  _envcommon/             #   per-platform config shared across environments
    eks.hcl  gke.hcl  aks.hcl  oke.hcl  doks.hcl  civo.hcl
    lke.hcl  vke.hcl  k3s.hcl  rke2.hcl  kind.hcl  k3d.hcl
    helm.hcl              #   shared by every <platform>-apps unit
  dev/
    env.hcl               #   environment-wide knobs (spot, sizing, node count)
    eks/terragrunt.hcl    #   leaf unit: include root + envcommon
    gke/ aks/ oke/ doks/ civo/ lke/ vke/ k3s/ rke2/
    eks-apps/             #   Helm releases onto ../eks
    gke-apps/ aks-apps/ oke-apps/ doks-apps/ civo-apps/
    lke-apps/ vke-apps/ k3s-apps/ rke2-apps/
  test/                   #   same ten clusters + ten apps units
  stage/                  #   same ten clusters + ten apps units
  local/
    env.hcl               #   no region, no spot, no machine type
    kind/terragrunt.hcl   #   state on disk, not S3
    k3d/terragrunt.hcl    #   state on disk, not S3
    kind-apps/ k3d-apps/  #   also state on disk
```

A leaf unit is deliberately thin: it includes `root.hcl` and
`_envcommon/<platform>.hcl`, and exists as the place to hang
env-and-cloud-specific overrides.

### what differs per environment

Defined once in `infra-live/<env>/env.hcl`:

| | dev | test | stage |
|---|---|---|---|
| spot / preemptible | yes | yes | no |
| node size class | small | medium | large |
| node count | 1 | 2 | 3 |
| EKS min/max/desired | 1 / 2 / 1 | 1 / 3 / 2 | 2 / 4 / 3 |

`node_size_class` is a t-shirt size; each `_envcommon/<platform>.hcl` maps it to
a concrete machine type for its cloud. Regions are also pinned per environment
in `_envcommon/<platform>.hcl` so a regional outage or quota limit cannot take
out every environment at once.

### spot coverage

`use_spot` is `true` in dev and test, `false` in stage. What each platform
actually does with it:

| platform | spot in dev/test | notes |
|---|---|---|
| eks | yes | node group `capacity_type = SPOT`, no taint |
| gke | yes | `spot = true` on the pool; GKE does not taint manually created Standard pools |
| oke | yes | OCI preemptible, ~50% off, reclaimable |
| k3s | agents only | the server is always on-demand |
| aks | yes, with caveats | see below |
| rke2 | no | single node, and the control plane is on it |
| doks, civo, lke, vke | no | these clouds have no spot tier at all |

**k3s** runs agents on spot but never the server: a reclaimed control plane
destroys the cluster, where a reclaimed agent only loses a worker. That turns
a few cents of saving into a flaky suite.

**AKS is the awkward one.** Azure rejects a Spot *default* pool outright — the
default pool is the System pool and must be Regular. So spot on AKS means one
small Regular system node *plus* a Spot user pool, not the same nodes more
cheaply. Two things follow:

- It **adds** a node rather than replacing one. A 1-node dev cluster becomes 2
  and gets slightly *more* expensive; it only starts paying off at around two
  workers, so test and stage benefit but dev does not.
- AKS taints the Spot pool `kubernetes.azure.com/scalesetpriority=spot:NoSchedule`.
  Pods without a matching toleration stay on the system pool, so the spot
  capacity sits idle unless your e2e manifests tolerate it.

To opt out for one environment, set `spot_node_count = 0` in that env's leaf
unit, e.g. `infra-live/dev/aks/terragrunt.hcl`.

`local` is the exception to all of this. It has no region, no spot market and
no machine type, so its `env.hcl` defines only `environment` and `node_count`
— a knob that does not exist is better than one that silently does nothing.


## prerequisites

| tool | version | why |
|---|---|---|
| `terraform` or `tofu` | >= 1.10 | native S3 state locking (`use_lockfile`) |
| `terragrunt` | recent (uses `--working-dir`, `--non-interactive`) | everything below |
| `kubectl` | any | smoke-testing the cluster, and the pre-destroy cleanup hook |

Plus the CLI for whichever platform you are targeting, because `kubeconfig_cmd`
shells out to it:

| platform | needs |
|---|---|
| eks | `aws` |
| gke | `gcloud` |
| aks | `az` |
| oke | `oci` |
| doks | `doctl` |
| civo | `civo` |
| lke | `linode-cli` |
| vke | `vultr-cli` |
| k3s | `ssh` and a keypair |
| rke2 | `ssh` and a keypair |
| kind | `podman` (and `kind` for `kubeconfig_cmd`) |
| k3d | `podman` and its API socket (and `k3d` for `kubeconfig_cmd`) |


## one-time setup

Create the S3 bucket that holds Terraform state for every environment and cloud:

```bash
aws s3api create-bucket \
  --bucket my-operator-e2e-tfstate \
  --region ap-south-1 \
  --create-bucket-configuration LocationConstraint=ap-south-1

aws s3api put-bucket-versioning \
  --bucket my-operator-e2e-tfstate \
  --versioning-configuration Status=Enabled
```

Then export the two variables `root.hcl` reads for the backend (both have
defaults, shown here):

```bash
export TF_STATE_BUCKET="my-operator-e2e-tfstate"   # default: my-operator-e2e-tfstate
export TF_STATE_REGION="ap-south-1"                # default: ap-south-1
```

The S3 backend is used for **every cloud**, so you need AWS credentials with
access to this bucket even when you are provisioning GKE or Civo — unless you
switch to local state, below.

### local state instead of S3

`root.hcl` picks the backend from one expression:

```hcl
state_backend = local.environment == "local" ? "local" : get_env("E2E_STATE_BACKEND", "s3")
```

So:

| | backend | where |
|---|---|---|
| `local` environment | always on disk | `infra-live/local/<unit>/terraform.tfstate` |
| `dev`/`test`/`stage`, default | S3 | `s3://$TF_STATE_BUCKET/e2e/<env>/<run-id>/<platform>/` |
| `dev`/`test`/`stage` with `E2E_STATE_BACKEND=local` | on disk | `infra-live/<env>/<unit>/terraform.tfstate` |

```bash
export E2E_STATE_BACKEND=local
./scripts/run-e2e.sh create dev digitalocean/doks   # no AWS credentials needed
```

That is the main reason to want it: with S3 state you need AWS credentials to
provision a DigitalOcean cluster, which is surprising. On disk you need only
`DIGITALOCEAN_TOKEN`.

**The trade-off is about orphaned resources, not convenience.** State is the
only record of what was created. Lose it and nothing can destroy those
clusters — they keep billing until someone finds them by hand. With S3 the
state outlives the machine; on disk it does not. Specifically:

- **In CI, do not use it.** A recycled runner takes the state with it, and the
  cluster it created survives.
- **No cross-machine locking.** S3 state uses native lockfiles
  (`use_lockfile`); on disk there is only a file lock on one machine, so two
  machines running the same unit will corrupt it.
- **`delete` must run on the same machine as `create`**, from the same
  checkout, with the same `E2E_RUN_ID`.

`scripts/run-e2e.sh` warns on every cloud invocation when the switch is on,
and state files are gitignored (`*.tfstate`) so they will not be committed.

For the `local` environment none of this applies: those clusters are
containers on one machine, so machine-local state is the honest
representation, and a shared bucket would let two runs sharing an
`E2E_RUN_ID` stomp on state describing containers neither can see.


## podman setup (local environment only)

The `local` environment runs on Podman, not Docker. kind drives the container
runtime directly; k3d speaks the Docker API and so needs Podman's compatibility
socket.

```bash
# k3d only: expose Podman's Docker-compatible API
systemctl --user enable --now podman.socket
loginctl enable-linger "$USER"          # survive logout
```

Rootless Podman also needs cgroup v2 with the cpu/cpuset/io controllers
delegated, which is not the default:

```bash
sudo mkdir -p /etc/systemd/system/user@.service.d
sudo tee /etc/systemd/system/user@.service.d/delegate.conf >/dev/null <<'EOF'
[Service]
Delegate=cpu cpuset io memory pids
EOF
sudo systemctl daemon-reload
```

`scripts/run-e2e.sh` checks all of this before running Terragrunt. For k3d it
tests that the socket *answers*, not merely that the file exists — a stale
socket file outlives the unit, and `systemctl --user is-active podman.socket`
reports `inactive` even when socket activation is working.

Running Terragrunt directly instead of through the script means exporting the
same variables yourself:

```bash
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"        # k3d
export DOCKER_HOST="unix://$XDG_RUNTIME_DIR/podman/podman.sock"        # k3d
export DOCKER_SOCK="$XDG_RUNTIME_DIR/podman/podman.sock"               # k3d
```

## run scoping

```bash
export E2E_RUN_ID="pr-42"    # defaults to $USER, then "local"
```

`E2E_RUN_ID` is what keeps concurrent runs from colliding. It feeds:

- the state key — `s3://$TF_STATE_BUCKET/e2e/<env>/<run-id>/<platform>/terraform.tfstate`
- the cluster name — `e2e-<env>-<run-id>`, lowercased, non-alphanumerics
  collapsed to `-`, truncated to 20 chars so AKS DNS prefixes and OCI/AWS
  limits never fail
- the kubeconfig path used by the pre-destroy hook —
  `/tmp/kubeconfig-<run-id>-<env>-<platform>`

Two people running `dev/eks` at the same time with different `E2E_RUN_ID`s get
two independent clusters and two independent state files.


## running — the quick way

```bash
./scripts/run-e2e.sh <action> <env> <provider> [flags]
```

| action | does |
|---|---|
| `create` | provision the cluster, write a kubeconfig, show the nodes |
| `delete` | destroy the cluster and remove its kubeconfig |
| `plan` | show what `create` would change, without applying |
| `kubeconfig` | re-fetch the kubeconfig for a cluster that already exists |
| `list` | print every valid env/provider combination |

The provider is a **module path** — `aws/eks`, `digitalocean/doks`,
`local/kind` — or the bare platform name, `eks`, `doks`, `kind`. Both resolve
to the same unit. The mapping is read from `infra-live/_envcommon/*.hcl` at
runtime, so adding a platform needs no change to the script.

```bash
./scripts/run-e2e.sh create dev aws/eks
./scripts/run-e2e.sh create local local/kind
./scripts/run-e2e.sh delete stage digitalocean/doks

./scripts/run-e2e.sh list                # what can I run?
./scripts/run-e2e.sh create dev eks -y   # skip the approval prompt
```

`create` and `delete` prompt before touching anything. `-y`/`--yes` skips the
prompt, and it is implied when `CI` is set.

**Create and delete are separate — nothing is torn down automatically.** The
cluster survives until you delete it, so you can iterate against it. Delete
has to resolve the same state create wrote, which means the **same
`E2E_RUN_ID`**:

```bash
export E2E_RUN_ID=pr-42
./scripts/run-e2e.sh create dev aws/eks
# ... run tests ...
./scripts/run-e2e.sh delete dev aws/eks
```

In CI, wrap that in a trap so a failed test run still cleans up:

```bash
export E2E_RUN_ID="pr-${PR_NUMBER}"
trap './scripts/run-e2e.sh delete dev aws/eks -y' EXIT
./scripts/run-e2e.sh create dev aws/eks -y
make test-e2e
```

### preflight

`create`, `delete` and `plan` check the environment before invoking Terragrunt,
so a missing token fails in a second with a clear message rather than deep
inside a provider:

- `terragrunt`, plus `kubectl` for everything except `plan`
- **AWS credentials for every cloud environment**, not just the AWS ones —
  `dev`, `test` and `stage` all keep state in S3
- that cloud's own credential (`GCP_PROJECT_ID`, `DIGITALOCEAN_TOKEN`,
  `CIVO_TOKEN`, `LINODE_TOKEN`, `VULTR_API_KEY`, `TF_VAR_compartment_ocid`, …)
- for `k3s` and `rke2`, that the SSH keypair actually exists
- for `local`, that `podman info` works, cgroup v2 is present, and — for
  k3d — that Podman's API socket actually answers

A missing cloud CLI is a warning, not an error — the cluster still builds, and
only the kubeconfig step needs it.


## running — the Go CLI

`scripts/run-e2e.sh` has a peer in `cmd/xks-e2e`, with the same actions,
provider spellings, kubeconfig paths and `E2E_*` environment. The two drive
the same state and can be used interchangeably.

```bash
make build                      # -> bin/xks-e2e   (no dependencies, stdlib only)
./bin/xks-e2e create dev aws/eks
./bin/xks-e2e create dev aws/eks-apps
./bin/xks-e2e list
make test                       # unit tests for unit resolution
```

It resolves the repository by walking up from the executable and then the
working directory, so it runs from anywhere in the tree. Installed outside
the tree (`make install`), point it at the repo:

```bash
export XKS_REPO_ROOT=/path/to/xks-e2e-infra
```

**Why have both.** The bash script is the zero-build option — clone and run.
The Go version is testable, which matters because the unit-resolution logic
is where the bash bugs kept hiding: `-apps` suffix handling, the `civo`/`cks`
directory-vs-module mismatch, and apps units needing to share their cluster's
kubeconfig path. `make test` asserts all of that directly, including that
every `<platform>-apps` unit resolves to the same kubeconfig as its cluster.

Parity is verified rather than assumed: `list` output is byte-identical
between the two, and the exit codes and preflight messages match across every
error path and cloud.

## running — terragrunt directly

Use this when you want the cluster to stick around, or you are debugging the
Terraform itself. Every command runs from inside a leaf unit directory:

```bash
cd infra-live/<env>/<platform>
```

Terragrunt resolves `env.hcl` by walking up from the working directory, so you
must either `cd` into the unit or pass `--working-dir`. Running from the repo
root without one of those will fail.

```bash
cd infra-live/dev/eks

terragrunt init                  # one-time per unit; downloads providers + modules
terragrunt plan                  # see what would change
terragrunt apply                 # create the cluster
terragrunt output                # list all outputs
terragrunt output -raw kubeconfig_cmd
terragrunt destroy               # tear it down
```

Equivalently, without changing directory:

```bash
terragrunt --working-dir infra-live/dev/eks plan
```

### getting a kubeconfig

Every module exposes a `kubeconfig_cmd` output: a ready-to-run shell command
that writes credentials to whatever `$KUBECONFIG` points at. Set `$KUBECONFIG`
first so you do not clobber your real one:

```bash
export KUBECONFIG="/tmp/kubeconfig-${E2E_RUN_ID:-$USER}-dev-eks"
eval "$(terragrunt --working-dir infra-live/dev/eks output -raw kubeconfig_cmd)"
kubectl get nodes -o wide
```

### other useful outputs

Beyond `kubeconfig_cmd`, each module exports `cluster_name`, `region`, and a
cloud-appropriate id/endpoint (`cluster_id`, `cluster_endpoint`, `vpc_id`,
`resource_group_name`, `network_id`, `project_id`). Inspect with:

```bash
terragrunt --working-dir infra-live/dev/eks output
```

### all six clouds in one environment

```bash
# newer Terragrunt
terragrunt run --all apply   --working-dir infra-live/dev
terragrunt run --all destroy --working-dir infra-live/dev

# older Terragrunt uses the hyphenated form
terragrunt run-all apply --working-dir infra-live/dev
```

This needs credentials for **every** cloud to be present, so in practice it is
only useful in CI. Prefer targeting one unit at a time locally.

### non-interactive / CI

```bash
terragrunt --working-dir infra-live/dev/eks apply   -auto-approve --non-interactive
terragrunt --working-dir infra-live/dev/eks destroy -auto-approve --non-interactive
```


## per-cloud runbook

Each section lists the credentials that cloud needs, how to authenticate, and
the exact unit path. `<env>` is one of `dev`, `test`, `stage` throughout.

Common to all six: `TF_STATE_BUCKET` / `TF_STATE_REGION` (S3 backend) and AWS
credentials for that bucket.

---

### AWS — EKS

Unit: `infra-live/<env>/eks` → module `infra-modules/aws/eks`

```bash
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."
# or just use a configured profile:
export AWS_PROFILE="my-profile"
```

Region comes from `_envcommon/eks.hcl`, **not** from `AWS_DEFAULT_REGION` — the
generated provider block is `region = var.region`.

```bash
cd infra-live/dev/eks
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # aws eks update-kubeconfig ...
```

| env | region | AZs | instance types | desired nodes |
|---|---|---|---|---|
| dev | ap-south-1 | 1a, 1b | t3.medium, t3a.medium (SPOT) | 1 |
| test | ap-southeast-1 | 1a, 1b | t3.large, t3a.large (SPOT) | 2 |
| stage | ap-northeast-1 | 1a, 1c | m5.large, m5a.large, m6i.large (ON_DEMAND) | 3 |

Creates a throwaway VPC per run with public subnets and **no NAT gateway**
(NAT is billed hourly and e2e clusters do not need it). Kubernetes 1.32.

---

### GCP — GKE

Unit: `infra-live/<env>/gke` → module `infra-modules/gcp/gke`

```bash
export GCP_PROJECT_ID="your-gcp-project-id"
export GOOGLE_APPLICATION_CREDENTIALS="$HOME/.config/gcloud/e2e-sa-key.json"
# or: gcloud auth application-default login
```

`GCP_PROJECT_ID` is read in `_envcommon/gke.hcl` and passed through as
`var.project_id`; the generated provider uses it directly. If it is unset the
provider gets an empty project and `apply` fails.

```bash
cd infra-live/dev/gke
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # gcloud container clusters get-credentials ...
```

| env | region | zone | machine type | nodes |
|---|---|---|---|---|
| dev | asia-south1 | asia-south1-a | e2-medium (spot) | 1 |
| test | asia-southeast1 | asia-southeast1-a | e2-standard-2 (spot) | 2 |
| stage | asia-northeast1 | asia-northeast1-a | e2-standard-4 (on-demand) | 3 |

**Two GKE-specific gotchas, both already handled in the module.**

*`gcloud` ignores `GOOGLE_APPLICATION_CREDENTIALS`.* That variable is read by
client libraries, so Terraform authenticates with your service-account key
while `gcloud` does not, and `kubeconfig_cmd` fails with:

```
ERROR: (gcloud.container.clusters.get-credentials) You do not currently have
an active account selected.
```

`kubeconfig_cmd` therefore runs `gcloud auth activate-service-account` with
the same key first, inside an isolated `CLOUDSDK_CONFIG` so it never changes
your own `gcloud auth login` or active account. With
`GOOGLE_APPLICATION_CREDENTIALS` unset it skips that and uses whatever
account you already have. (`CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE` looks like
it would do the same job but does not register an account.)

Keep `GOOGLE_APPLICATION_CREDENTIALS` exported when *using* the kubeconfig too,
not only when fetching it: kubectl authenticates through
`gke-gcloud-auth-plugin`, which reads Application Default Credentials. That
plugin is a separate install (`gcloud components install
gke-gcloud-auth-plugin`); `run-e2e.sh` warns when it is missing.

*Cluster creation needs `iam.serviceAccountUser` on the default compute SA.*
GKE creates a throwaway default node pool and deletes it in the same apply,
and that pool always runs as
`PROJECT_NUMBER-compute@developer.gserviceaccount.com` — so the identity
running Terraform must be allowed to act as it, even though the pool lives
seconds:

```bash
gcloud iam service-accounts add-iam-policy-binding \
  PROJECT_NUMBER-compute@developer.gserviceaccount.com \
  --member="serviceAccount:gke-admin@${GCP_PROJECT_ID}.iam.gserviceaccount.com" \
  --role="roles/iam.serviceAccountUser" --project="${GCP_PROJECT_ID}"
```

Two environment variables avoid or narrow this:

| variable | effect |
|---|---|
| `GKE_NODE_SERVICE_ACCOUNT` | run nodes as your own SA instead of the default compute SA, which usually carries project Editor |
| `GKE_SKIP_DEFAULT_POOL=1` | skip the throwaway pool entirely, removing the grant requirement — needs GKE 1.36.4-gke.1469000+ |

`GKE_NODE_SERVICE_ACCOUNT` alone does **not** fix the error: the transient
default pool still uses the default SA. Only skipping the pool, or granting
the role, does.

Single-zone on purpose — a zonal control plane stays on the free tier. The
default node pool is removed and replaced with a managed one.

---

### Azure — AKS

Unit: `infra-live/<env>/aks` → module `infra-modules/azure/aks`

```bash
export ARM_CLIENT_ID="..."
export ARM_CLIENT_SECRET="..."
export ARM_SUBSCRIPTION_ID="..."
export ARM_TENANT_ID="..."
# or: az login
```

```bash
cd infra-live/dev/aks
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # az aks get-credentials ...
```

| env | location | VM size | nodes |
|---|---|---|---|
| dev | centralindia | Standard_B2s (Spot) | 1 |
| test | southeastasia | Standard_D2s_v5 (Spot) | 2 |
| stage | japaneast | Standard_D4s_v5 (Regular) | 3 |

The azurerm provider takes no region, so AKS uses `var.location` on the
resources instead of `var.region`. A resource group `rg-<cluster_name>` is
created and destroyed alongside the cluster. Control plane SKU is `Free`.

---

### Oracle — OKE

Unit: `infra-live/<env>/oke` → module `infra-modules/oci/oke`

```bash
# credentials are read from ~/.oci/config automatically
export TF_VAR_compartment_ocid="ocid1.compartment.oc1..xxxx"
```

`compartment_ocid` is deliberately **not** set in `_envcommon/oke.hcl` — it is
passed via `TF_VAR_compartment_ocid` so the OCID stays out of version control.
`apply` will prompt for it if unset.

```bash
cd infra-live/dev/oke
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # oci ce cluster create-kubeconfig ...
```

| env | region | shape | OCPUs / memory | nodes |
|---|---|---|---|---|
| dev | ap-hyderabad-1 | VM.Standard.A1.Flex | 2 / 8 GB | 1 |
| test | ap-singapore-1 | VM.Standard.A1.Flex | 4 / 16 GB | 2 |
| stage | ap-tokyo-1 | VM.Standard.A1.Flex | 8 / 32 GB | 3 |

`basic` cluster type with `flannel` CNI, public control plane, no bastion, no
operator host, no NAT gateway. **OCI preemptible instances are not wired up**,
so `use_spot` is ignored here and every pool runs on-demand.

---

### DigitalOcean — DOKS

Unit: `infra-live/<env>/doks` → module `infra-modules/digitalocean/doks`

```bash
export DIGITALOCEAN_TOKEN="dop_v1_..."
```

```bash
cd infra-live/dev/doks
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # doctl kubernetes cluster kubeconfig show ...
```

| env | region | node size | nodes |
|---|---|---|---|
| dev | blr1 | s-2vcpu-4gb | 1 |
| test | sgp1 | s-4vcpu-8gb | 2 |
| stage | fra1 | s-8vcpu-16gb | 3 |

Kubernetes version tracks whatever DOKS reports as latest. DigitalOcean has no
spot tier, so `use_spot` is ignored. `destroy_all_associated_resources = true`
means load balancers and volumes the tests created are deleted on `destroy`,
not orphaned.

---

### Civo — CKS

Unit: `infra-live/<env>/civo` → module `infra-modules/civo/cks`

```bash
export CIVO_TOKEN="..."
```

```bash
cd infra-live/dev/civo
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # civo kubernetes config ...
```

| env | region | node size | nodes |
|---|---|---|---|
| dev | BOM1 | g4s.kube.medium | 1 |
| test | LON1 | g4s.kube.large | 2 |
| stage | FRA1 | g4s.kube.xlarge | 3 |

`applications = "-Traefik"` keeps the cluster bare; drop the `-` prefix in
`_envcommon/civo.hcl` if you want Traefik pre-installed. A dedicated network and
firewall are created per run. Civo has no spot tier, so `use_spot` is ignored.

The live directory is `civo` (it keys the provider lookup in `root.hcl`) while
the module lives at `infra-modules/civo/cks`.

---

### Linode — LKE

Unit: `infra-live/<env>/lke` → module `infra-modules/linode/lke`

```bash
export LINODE_TOKEN="..."
```

```bash
cd infra-live/dev/lke
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # linode-cli lke kubeconfig-view ... | base64 -d
```

| env | region | node type | nodes |
|---|---|---|---|
| dev | ap-west (Mumbai) | g6-standard-2 | 1 |
| test | ap-south (Singapore) | g6-standard-4 | 2 |
| stage | ap-northeast (Tokyo) | g6-standard-6 | 3 |

LKE has no `latest` sentinel — `k8s_version` is required by the API, so it is
pinned to `1.32` in `_envcommon/lke.hcl` and must be bumped deliberately. The
cluster also exports a `kubeconfig` output (base64, marked sensitive); it grants
cluster-admin, so prefer `kubeconfig_cmd`.

---

### Vultr — VKE

Unit: `infra-live/<env>/vke` → module `infra-modules/vultr/vke`

```bash
export VULTR_API_KEY="..."
```

```bash
cd infra-live/dev/vke
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # vultr-cli kubernetes config ... | base64 -d
```

| env | region | plan | nodes |
|---|---|---|---|
| dev | blr (Bangalore) | vc2-2c-4gb | 1 |
| test | sgp (Singapore) | vc2-4c-8gb | 2 |
| stage | nrt (Tokyo) | vc2-6c-16gb | 3 |

Two constraints worth knowing. Vultr rejects partial version strings, so
`kubernetes_version` must be exact (`v1.32.1+1`) — list valid values with
`vultr-cli kubernetes versions`, and expect to bump it as Vultr retires
patches. And `vultr_kubernetes` supports exactly one node pool; more would need
separate `vultr_kubernetes_node_pools` resources.

---

### AWS — k3s (self-managed)

Unit: `infra-live/<env>/k3s` → module `infra-modules/aws/k3s`

Same cloud as EKS, opposite end of the spectrum: you own the control plane.
It exists to catch assumptions that only hold on a managed distribution — k3s
ships Traefik and ServiceLB by default and uses sqlite rather than etcd, and
`_envcommon/k3s.hcl` deliberately leaves those defaults alone.

```bash
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."

# defaults to ~/.ssh/id_rsa{,.pub}
export E2E_SSH_PUBLIC_KEY="$HOME/.ssh/id_rsa.pub"
export E2E_SSH_PRIVATE_KEY="$HOME/.ssh/id_rsa"
```

```bash
cd infra-live/dev/k3s
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # ssh + fetch /etc/rancher/k3s/k3s.yaml
```

| env | region | server (on-demand) | agents | agent count |
|---|---|---|---|---|
| dev | ap-south-1 | t3.small | t3.medium (SPOT) | 1 |
| test | ap-southeast-1 | t3.medium | t3.large (SPOT) | 2 |
| stage | ap-northeast-1 | t3.large | m5.large (on-demand) | 3 |

How it differs from the managed modules:

- **The server is never on Spot.** Agents follow `use_spot`, but a reclaimed
  control plane takes the whole cluster with it, which turns a cost saving into
  a flaky suite.
- **`kubeconfig_cmd` goes over SSH**, not a cloud API — it fetches
  `/etc/rancher/k3s/k3s.yaml` and rewrites `127.0.0.1` to the node's public IP.
  It polls for up to 5 minutes, because `apply` returns when the instance is
  *running* and k3s is still installing at that point.
- **The API is open to `0.0.0.0/0` by default** so CI runners can reach it.
  Narrow `api_allowed_cidrs` and `ssh_allowed_cidrs` in `_envcommon/k3s.hcl` if
  your runners have a stable egress range.
- **VPC CIDR is `10.1.0.0/16`**, not EKS's `10.0.0.0/16`, so both can run in
  the same account and region.
- It needs the `random` provider on top of `aws`, which `root.hcl` injects via
  its `extra_required_providers` map.

---

### AWS — RKE2 (SUSE, self-managed)

Unit: `infra-live/<env>/rke2` → module `infra-modules/aws/rke2`

RKE2 is SUSE's supported Kubernetes distribution. **There is no managed RKE2
service** — from SUSE or any hyperscaler. Rancher Prime is self-hosted, and
"SUSE Rancher for AWS" is a marketplace listing of software you run yourself,
not a service you consume. So unlike eks/gke/aks there is no API to call: this
builds the node from scratch, via Rancher's own
[`rancher/rke2/aws`](https://registry.terraform.io/modules/rancher/rke2/aws/latest)
module.

```bash
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."
export E2E_SSH_PUBLIC_KEY="$HOME/.ssh/id_rsa.pub"
export E2E_SSH_PRIVATE_KEY="$HOME/.ssh/id_rsa"
```

```bash
cd infra-live/dev/rke2
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # ssh + fetch /etc/rancher/rke2/rke2.yaml
```

| env | region | server size | host OS |
|---|---|---|---|
| dev | ap-south-1 | small | sle-micro-61 |
| test | ap-southeast-1 | medium | sle-micro-61 |
| stage | ap-northeast-1 | large | sle-micro-61 |

**This is a single-node cluster.** The upstream module manages one *node*, not
a cluster, and an RKE2 server schedules workloads by default — so one node is
a usable cluster and the cheapest shape for e2e. `node_count` and `use_spot`
from `env.hcl` are both ignored here. Adding agents means instantiating the
upstream module again with `config_join_strategy = "join"`, using the
`join_url` and `join_token` outputs this module already exposes.

Other things worth knowing:

- **Host OS is SLE Micro**, SUSE's immutable host, which is what RKE2 is built
  around. `server_image_type` can select SLES, RHEL, Rocky or Ubuntu instead.
- **Registration is on port 9345**, not 6443 as with k3s. Both are opened, so
  an agent can join later without a security group change.
- **Install is via RPM** from SUSE repos on the node, so nothing is downloaded
  to the Terraform runner. The air-gapped `tar` path needs
  `local_file_strategy = "download"` and ~2 GB free in `local_file_path`.
- **`rke2_version` is empty by default**, tracking the stable RPM channel. Pin
  it for reproducible runs — ingress-nginx went EOL in March 2026 and RKE2
  v1.36+ ships Traefik as the default ingress, so bundled components move
  between releases.

Against the other two AWS units: `eks` is a managed control plane with the AWS
VPC CNI; `k3s` is self-managed with flannel, Traefik, ServiceLB and sqlite;
`rke2` is self-managed with Canal, etcd and CIS-hardened defaults.

---

### Local — kind

Unit: `infra-live/local/kind` → module `infra-modules/local/kind`

No cloud account, no credentials, no cost. Needs Podman and the `kind` CLI.

```bash
cd infra-live/local/kind
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # kind get kubeconfig --name ...
```

| | value |
|---|---|
| node image | `kindest/node:v1.32.0` |
| runtime | Podman, by kind's auto-detection (see caveat below) |
| provider | `tehcyx/kind ~> 0.13.0` |
| workers | 1 (plus the control plane) |
| state | `infra-live/local/kind/terraform.tfstate`, on disk |

**This unit overrides the S3 backend.** A kind cluster is containers on
one machine, so its state is machine-local; putting it in the shared bucket
would let two runs that happen to share an `E2E_RUN_ID` stomp on state
describing containers neither can see. The override lives in
`_envcommon/kind.hcl`, not `root.hcl`.

`node_image` pins the Kubernetes version and must be bumped deliberately — kind
images are tied to a kind release, so an arbitrary tag may not exist.

This module uses the **`tehcyx/kind` provider** (`~> 0.13.0`), so the cluster
is real Terraform state with drift detection — `kind_cluster` with a nested
`kind_config` block, rather than shell.

**One caveat worth understanding.** The provider cannot be told which container
runtime to use. It calls kind's library entry point `cluster.NewProvider()`
with no runtime option — still true in v0.13.0 — and kind's
`DetectNodeProvider()` probes docker, then nerdctl, then podman, falling back
to docker. `KIND_EXPERIMENTAL_PROVIDER` is read by the kind *CLI*, not the
library. So this lands on Podman because Docker is not installed, not because
anything asked for it. The `container_runtime` input affects only the
`kubeconfig_cmd` output, which does shell out to the CLI.

If you install Docker alongside Podman, kind will silently start building
clusters on Docker. `scripts/run-e2e.sh` verifies Podman is working, but it
cannot force the provider's hand.

`kubeconfig_path` is set explicitly: left unset, the provider merges into
`~/.kube/config` and clobbers your real cluster context.

---

### Local — k3d

Unit: `infra-live/local/k3d` → module `infra-modules/local/k3d`

No cloud account, no credentials, no cost. Needs Podman with its API socket
enabled, and the `k3d` CLI.

```bash
cd infra-live/local/k3d
terragrunt apply
eval "$(terragrunt output -raw kubeconfig_cmd)"   # k3d kubeconfig get ...
```

| | value |
|---|---|
| image | `rancher/k3s:v1.32.1-k3s1` |
| runtime | Podman, via `DOCKER_HOST` |
| network | `podman` |
| provider | `moio/k3d ~> 0.0.12` |
| servers / agents | 1 / 1 |
| API on host | `127.0.0.1:6550` |
| state | `infra-live/local/k3d/terraform.tfstate`, on disk |

**kind and k3d are not redundant.** kind runs vanilla upstream Kubernetes via
kubeadm; k3d runs k3s, which ships Traefik and ServiceLB enabled and uses
sqlite rather than etcd. k3d is therefore the fast local preview of what
`infra-live/<env>/k3s` builds on EC2 — same distribution, different substrate.
`k3d_args` is left empty for exactly that reason.

This module uses the **`moio/k3d` provider**, so the cluster is real Terraform
state with drift detection — `k3d_cluster` with nested `kube_api`, `port` and
`k3s` blocks, rather than shell.

**On the provider choice.** There is no official k3d provider; several
community ones exist and `moio/k3d` is simply the most recently published
(v0.0.12, Feb 2025). It is a single-maintainer dependency, which is the
trade-off for readable HCL over a wall of inline shell.

**Reaching Podman.** The provider embeds k3d as a library and talks to the
container runtime through the standard Docker API client, which reads
`DOCKER_HOST` from its environment. The provider exposes no setting for this,
so `_envcommon/k3d.hcl` injects it into the Terraform process with a Terragrunt
`extra_arguments` block rather than depending on whichever shell invoked
Terragrunt. `scripts/run-e2e.sh` exports the same values.

Two consequences of Podman specifically:

- **`network = "podman"`.** Podman has no default `bridge` network, so the
  cluster is attached to the one named `podman`.
- **The socket has to be answering**, not merely present — see
  [podman setup](#podman-setup-local-environment-only).

`~/.kube/config` is never touched: the `kubeconfig` block sets both
`update_default_kubeconfig` and `switch_current_context` to false, and the
run-scoped kubeconfig comes from the `kubeconfig_cmd` output instead. A
sensitive `kubeconfig` output also exposes the raw credentials.

The API is published on a fixed host port (6550), unlike kind, which picks a
random one — so the two can run side by side, but two k3d clusters at once
need different `api_port` values.


## installing charts — the `-apps` units

Every cluster unit has a sibling `<platform>-apps` unit that installs an OCI
Helm chart onto it. `infra-live/dev/eks-apps` targets `infra-live/dev/eks`,
and so on for all 32 clusters.

```bash
./scripts/run-e2e.sh create dev aws/eks        # cluster
./scripts/run-e2e.sh create dev aws/eks-apps   # chart onto it
./scripts/run-e2e.sh delete dev aws/eks-apps   # uninstall
```

Both `aws/eks-apps` and the bare `eks-apps` resolve, same as the cluster units.

### why it is a separate unit

The helm provider needs a kubeconfig *at configuration time*. Configuring a
provider from another resource's attributes inside a single apply is
unreliable — Terraform cannot know the value during plan. Terragrunt resolves
a `dependency` block's outputs *before* Terraform starts, so by the time the
apps unit runs, the cluster name and kubeconfig path are plain strings.

That dependency is also what orders `terragrunt run --all apply`: cluster
first, chart second.

### how the kubeconfig gets there

`terragrunt apply` on a cluster unit does not write a kubeconfig — the module
only reports the command that would, as `kubeconfig_cmd`. So the apps unit
runs it itself, in a `before_hook` on plan/apply/destroy:

```
/tmp/kubeconfig-$E2E_RUN_ID-<env>-<platform>
```

That is the same path `root.hcl`'s pre-destroy hook and `scripts/run-e2e.sh`
use, so all three agree. The upshot is an apps unit works standalone and under
`run --all`, without anyone having had to fetch credentials first.

Two further details:

- **The cluster's own pre-destroy hook is neutralised here.** `root.hcl` deletes
  every Service and PVC on destroy, to release cloud load balancers before the
  cluster goes. An apps unit destroy must not do that — the cluster stays up,
  and it would rip out workloads the unit never owned. `_envcommon/helm.hcl`
  overrides that hook by name with a no-op.
- **`local/kind-apps` and `local/k3d-apps` keep state on disk.** The shared
  `_envcommon/helm.hcl` inherits root's S3 backend, so those two leaf units
  override it, exactly as their cluster units do.

### the chart

Defaults to a public chart so the unit applies out of the box:

| input | default |
|---|---|
| `chart_repository` | `oci://ghcr.io/nginxinc/charts` |
| `chart_name` | `nginx-ingress` |
| `chart_version` | `2.0.0` |
| `namespace` | `e2e` (created if absent) |
| `release_name` | `e2e-nginx-ingress` |

For an OCI chart, `chart_repository` is the registry path **without** the chart
name — helm joins the two. Swap all three for your operator's chart in
`_envcommon/helm.hcl`, or per environment in the leaf unit:

```hcl
# infra-live/dev/eks-apps/terragrunt.hcl
inputs = {
  chart_repository = "oci://ghcr.io/your-org/charts"
  chart_name       = "your-operator"
  chart_version    = "0.1.0"
}
```

`chart_version` is pinned rather than floating, so a rerun installs the same
thing. `atomic = true` rolls a failed install back instead of leaving half of
one behind.

**One residue to know about:** `create_namespace = true` creates the namespace
but Helm never deletes it on uninstall, so `terragrunt destroy` on an apps unit
leaves an empty `e2e` namespace behind. Harmless for a throwaway cluster that
is about to be destroyed anyway; `kubectl delete ns e2e` if you are reusing a
long-lived one.

For a private registry, set `registry_username` and `registry_password` (the
latter is marked sensitive); leave both empty for anonymous pulls.

### setting chart values

Four inputs, matching the Helm CLI:

| input | Helm equivalent | shape |
|---|---|---|
| `set_values` | `--set name=value` | `[{ name, value, type }]` |
| `values` | `-f -` | list of raw YAML strings |
| `values_files` | `-f file.yaml` | list of paths, read with `file()` |
| `set_file_values` | `--set-file name=path` | `[{ name, path }]` |

They apply in that document order — `values`, then `values_files`, then
`set_file_values` — with `set_values` on top, matching Helm's own precedence.

```hcl
inputs = {
  set_values = [
    { name = "replicaCount", value = "1" },
    { name = "image.pullPolicy", value = "IfNotPresent" },
  ]
  values_files    = ["~/my-overrides.yaml"]
  set_file_values = [
    { name = "pullSecret.dockerConfigJson", path = "~/pull-secret.json" },
  ]
}
```

**Use `set_file_values`, not `set_values`, for anything containing `,`, `.`
or braces.** The provider feeds `set` entries to Helm's `strvals` parser,
which splits on those characters — a dockerconfigjson fails outright:

```
Error: failed parsing --set data: key "}}" has no value
```

The provider has **no `set_file` attribute** (only `set`, `set_list`,
`set_sensitive`, `set_wo`), so `set_file_values` is emulated: each entry
becomes a values document built with `yamlencode`, which escapes the content
correctly. Dotted names nest up to 5 levels. The content is wrapped in
`sensitive()`, so `values` renders as `(sensitive value)` in plans. Verified
byte-for-byte against `helm --set-file` on the real chart.

### the pull secret

`PULL_SECRET_FILE` points at a registry pull secret JSON — the same file you
would hand to `helm --set-file`:

```bash
export PULL_SECRET_FILE=~/.docker/redhat-pull-secret.json
./scripts/run-e2e.sh create dev aks-apps
```

`_envcommon/helm.hcl` turns it into
`set_file_values = [{ name = "pullSecret.dockerConfigJson", path = ... }]`.
Unset, no secret is injected and a chart that needs one will fail on an empty
`.dockerconfigjson`.

Written against **helm provider v3**, where `kubernetes` is an attribute rather
than a block and `set` is a list of objects rather than repeated blocks. v2
syntax will not work.

## env variables, all together

```bash
# State backend — needed for every cloud
export TF_STATE_BUCKET="my-operator-e2e-tfstate"
export TF_STATE_REGION="ap-south-1"

# Run scoping
export E2E_RUN_ID="pr-42"

# AWS EKS + the S3 backend (or use ~/.aws/credentials)
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."

# GCP GKE
export GCP_PROJECT_ID="your-gcp-project-id"
export GOOGLE_APPLICATION_CREDENTIALS="$HOME/.config/gcloud/e2e-sa-key.json"

# Azure AKS
export ARM_CLIENT_ID="..."
export ARM_CLIENT_SECRET="..."
export ARM_SUBSCRIPTION_ID="..."
export ARM_TENANT_ID="..."

# Oracle OKE (reads ~/.oci/config automatically)
export TF_VAR_compartment_ocid="ocid1.compartment.oc1..xxxx"

# DigitalOcean & Civo
export DIGITALOCEAN_TOKEN="dop_v1_..."
export CIVO_TOKEN="..."

# Linode LKE
export LINODE_TOKEN="..."

# Vultr VKE
export VULTR_API_KEY="..."

# k3s and RKE2 on EC2 (AWS credentials above, plus a keypair)
export E2E_SSH_PUBLIC_KEY="$HOME/.ssh/id_rsa.pub"
export E2E_SSH_PRIVATE_KEY="$HOME/.ssh/id_rsa"

# kind and k3d (Podman; the script sets these for you)
# kind's provider auto-detects the runtime; this only affects the kind CLI,
# which kubeconfig_cmd shells out to.
export KIND_EXPERIMENTAL_PROVIDER="podman"
export DOCKER_HOST="unix:///run/user/$(id -u)/podman/podman.sock"
```

Note `AWS_DEFAULT_REGION` is **not** in this list: regions are pinned per
environment in `_envcommon/<platform>.hcl` and flow into the provider as
`var.region`.


## changing the configuration

| you want to change | edit |
|---|---|
| node count / size / spot policy for a whole environment | `infra-live/<env>/env.hcl` |
| region, machine-type mapping, k8s version for one cloud | `infra-live/_envcommon/<platform>.hcl` |
| one cloud in one environment only | `infra-live/<env>/<platform>/terragrunt.hcl` (add an `inputs` block) |
| the actual resources | `infra-modules/<cloud>/<service>/` |

Leaf units ship with a commented-out `inputs` block showing where overrides go.


## troubleshooting

**`env.hcl not found`** — you are running terragrunt from the repo root or from
`infra-live/`. `cd` into a leaf unit, or pass `--working-dir`.

**Provider block has `var.region` undefined** — `root.hcl` generates
`provider.tf` referencing `var.region` (and `var.project_id` for GKE). Those are
declared in each module's `variables.tf` and supplied by `_envcommon`. If you
point a unit at a module that does not declare them, `init` fails.

**State lock stuck after a killed run** — native S3 locking leaves a `.tflock`
object next to the state file:

```bash
aws s3 rm "s3://${TF_STATE_BUCKET}/e2e/<env>/${E2E_RUN_ID}/<platform>/terraform.tfstate.tflock"
```

**Cluster name collision** — two runs shared an `E2E_RUN_ID`. Names truncate to
20 chars, so long run ids can converge; keep them short.

**Formatting** — `terragrunt hcl format` (older: `terragrunt hclfmt`) for
`.hcl`, `terraform fmt -recursive infra-modules/` for `.tf`.

**k3s `kubeconfig_cmd` times out** — it polls for 5 minutes. If it gives up,
SSH in and check `journalctl -u k3s`; the usual causes are an unreachable
`get.k3s.io` or an `INSTALL_K3S_VERSION` that does not exist.

**kind apply fails with a runtime error** — `podman info` has to work for your
user first. If kind silently used Docker, that is the provider's auto-detection
preferring it; uninstall Docker or stop its daemon. `container_runtime` cannot
override this.

**k3d cannot reach the Docker API** — Podman's socket is not answering. Run
`systemctl --user enable --now podman.socket`, and note that `is-active` can
report `inactive` while socket activation still works, so test with
`podman --remote --url "$DOCKER_HOST" info`.

**k3d fails to attach the cluster to a network** — Podman has no default
`bridge` network, so the module sets `network = "podman"`. Check
`podman network ls` lists one named `podman`.

**Rootless cgroup errors** (missing `cpuset` controller) — delegation is not
set up; see [podman setup](#podman-setup-local-environment-only). A reported
workaround is `systemctl --user stop xdg-document-portal.service`.

**k3d port conflict** — another local cluster holds `api_port` (6550);
override it in `infra-live/local/k3d/terragrunt.hcl`.

**Leftover clusters** — `scripts/run-e2e.sh` always destroys on exit, but a
hard kill can skip the trap. Tear down by hand with
`terragrunt --working-dir infra-live/<env>/<platform> destroy` using the same
`E2E_RUN_ID`, since that is what resolves the state key.
