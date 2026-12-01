locals {
  # Resolves to the unit directory name: eks, gke, aks, oke, doks, civo,
  # lke, vke, k3s, rke2, kind or k3d - or "<platform>-apps" for a unit that
  # installs Helm releases onto the cluster the matching platform unit built.
  platform = basename(get_terragrunt_dir())

  # An apps unit needs the helm provider rather than its cloud's provider: it
  # talks to a kubeconfig, not to a cloud API.
  target_platform = trimsuffix(local.platform, "-apps")
  is_apps         = local.target_platform != local.platform
  provider_key    = local.is_apps ? "helm" : local.platform

  # Environment-wide settings shared by every unit under infra-live/<env>/
  env_vars    = read_terragrunt_config(find_in_parent_folders("env.hcl"))
  environment = local.env_vars.locals.environment

  # Isolates state & resource names per PR/run in CI, or defaults to your local username manually
  run_scope = get_env("E2E_RUN_ID", get_env("USER", "local"))

  # Where Terraform state lives.
  #
  # The "local" environment is always on disk: its clusters are containers on
  # one machine, so machine-local state is the honest representation, and a
  # shared bucket would let two runs that happen to share an E2E_RUN_ID stomp
  # on state describing containers neither can see.
  #
  # Cloud environments default to S3 and can be forced onto disk with
  # E2E_STATE_BACKEND=local. That removes the AWS-credential requirement for
  # non-AWS clouds, but see the README: losing local state means orphaned
  # cloud resources nothing can destroy.
  state_backend = local.environment == "local" ? "local" : get_env("E2E_STATE_BACKEND", "s3")

  # Unique cluster name per environment + concurrent run (e.g. "e2e-dev-pr-42").
  # Capped at 20 chars so AKS DNS prefixes and OCI/AWS resource limits never fail,
  # then stripped of any trailing "-" the truncation may have left behind.
  raw_cluster_name = lower(replace("e2e-${local.environment}-${local.run_scope}", "/[^a-zA-Z0-9-]+/", "-"))
  cluster_name     = replace(substr(local.raw_cluster_name, 0, 20), "/-+$/", "")

  providers = {
    eks = {
      alias   = "aws"
      source  = "hashicorp/aws"
      version = "~> 6.13"
      config  = "region = var.region"
    }
    gke = {
      alias   = "google"
      source  = "hashicorp/google"
      version = "~> 6.15"
      config  = "project = var.project_id\n  region  = var.region"
    }
    aks = {
      alias   = "azurerm"
      source  = "hashicorp/azurerm"
      version = "~> 4.15"
      config  = "features {}"
    }
    oke = {
      alias   = "oci"
      source  = "oracle/oci"
      version = "~> 9.14"
      config  = "region = var.region"
    }
    doks = {
      alias   = "digitalocean"
      source  = "digitalocean/digitalocean"
      version = "~> 2.48"
      config  = ""
    }
    civo = {
      alias   = "civo"
      source  = "civo/civo"
      version = "~> 1.1"
      config  = "region = var.region"
    }
    lke = {
      alias   = "linode"
      source  = "linode/linode"
      version = "~> 2.30"
      config  = "" # reads LINODE_TOKEN from the environment
    }
    vke = {
      alias   = "vultr"
      source  = "vultr/vultr"
      version = "~> 2.23"
      config  = "" # reads VULTR_API_KEY from the environment
    }
    k3s = {
      alias   = "aws"
      source  = "hashicorp/aws"
      version = "~> 6.13"
      config  = "region = var.region"
    }
    kind = {
      alias   = "kind"
      source  = "tehcyx/kind"
      version = "~> 0.13.0"
      config  = ""
    }
    k3d = {
      alias   = "k3d"
      source  = "moio/k3d"
      version = "~> 0.0.12"
      config  = "" # no provider-level settings; reads DOCKER_HOST from the environment
    }
    rke2 = {
      alias   = "aws"
      source  = "hashicorp/aws"
      version = "~> 6.13"
      config  = "region = var.region"
    }
    # Used by every "<platform>-apps" unit. v3 of the provider takes
    # kubernetes as an attribute, not a block.
    helm = {
      alias   = "helm"
      source  = "hashicorp/helm"
      version = "~> 3.0"
      config  = "kubernetes = {\n    config_path = var.kubeconfig_path\n  }"
    }
  }

  # Providers a module needs on top of its cloud provider. Rendered into the
  # generated required_providers block; "" for every platform not listed.
  extra_required_providers = {
    k3s = <<-EOT
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    EOT
  }
  extra_required = lookup(local.extra_required_providers, local.platform, "")

  selected = local.providers[local.provider_key]
}

# 1. State backend. S3 with native S3 locking (Terraform >= 1.10, no DynamoDB
#    table needed), or on-disk when local.state_backend says so.
remote_state {
  backend = local.state_backend
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = local.state_backend == "local" ? {
    path = "${get_terragrunt_dir()}/terraform.tfstate"
    } : {
    bucket       = get_env("TF_STATE_BUCKET", "my-operator-e2e-tfstate")
    key          = "e2e/${local.environment}/${local.run_scope}/${local.platform}/terraform.tfstate"
    region       = get_env("TF_STATE_REGION", "ap-south-1")
    encrypt      = true
    use_lockfile = true # Creates a .tflock file directly in S3 during apply/destroy
  }
}

# 2. Generate exact required_providers + provider block for the active cloud.
#    Region and project come from Terraform variables so the values set in
#    _envcommon/<platform>.hcl are the single source of truth.
generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOT
terraform {
  required_version = ">= 1.10.0"
  required_providers {
    ${local.selected.alias} = {
      source  = "${local.selected.source}"
      version = "${local.selected.version}"
    }
${local.extra_required}
  }
}

provider "${local.selected.alias}" {
  ${local.selected.config}
}
EOT
}

# 3. Pass the unique, env- and PR-scoped cluster_name into every child module automatically
inputs = {
  cluster_name = local.cluster_name
}

# 4. Pre-destroy hook scoped to the exact env + run's kubeconfig
terraform {
  before_hook "cleanup_k8s_resources" {
    commands = ["destroy"]
    execute = [
      "bash", "-c",
      "export KUBECONFIG=/tmp/kubeconfig-${local.run_scope}-${local.environment}-${local.platform}; if [ -f \"$KUBECONFIG\" ]; then kubectl delete svc,pvc --all -A --ignore-not-found=true --timeout=60s || true; fi"
    ]
  }
}
