variable "kubeconfig_path" {
  description = "Kubeconfig file the helm provider authenticates with. Also consumed by the provider block generated from root.hcl. The file must exist before plan - _envcommon/helm.hcl fetches it from the cluster unit first."
  type        = string
}

variable "cluster_name" {
  description = "Name of the cluster this release targets. Supplied from the cluster unit's output, which is what orders cluster before apps."
  type        = string
}

variable "release_name" {
  description = "Helm release name."
  type        = string
  default     = "e2e-app"
}

variable "namespace" {
  description = "Namespace to install into."
  type        = string
  default     = "e2e"
}

variable "create_namespace" {
  description = "Create the namespace if it does not exist."
  type        = bool
  default     = true
}

variable "chart_repository" {
  description = "OCI registry holding the chart, e.g. oci://ghcr.io/nginxinc/charts. For OCI this is the registry path WITHOUT the chart name."
  type        = string
  default     = "oci://ghcr.io/nginxinc/charts"

  validation {
    condition     = can(regex("^oci://", var.chart_repository)) || can(regex("^https?://", var.chart_repository))
    error_message = "chart_repository must start with oci:// or http(s)://."
  }
}

variable "chart_name" {
  description = "Chart name within the repository."
  type        = string
  default     = "nginx-ingress"
}

variable "chart_version" {
  description = "Exact chart version. Pinned rather than floating so an e2e run is reproducible."
  type        = string
  default     = "2.0.0"
}

variable "values" {
  description = "Raw YAML value documents, applied in order like `helm -f`."
  type        = list(string)
  default     = []
}

variable "values_files" {
  description = <<-DESC
    Paths to YAML files applied like `helm -f`, after var.values.

    This is also the stand-in for `helm --set-file`, which the Terraform
    provider has no equivalent of: put the file's content into a values file
    and pass it here.
  DESC
  type        = list(string)
  default     = []
}

variable "set_file_values" {
  description = <<-DESC
    The `helm --set-file` equivalent: set a chart value to the CONTENTS of a
    file. `name` is a dotted chart path, `path` is a local file.

    Use this, not set_values, for anything containing commas, dots or braces -
    a dockerconfigjson pull secret, a PEM cert, a config blob. set_values goes
    through Helm's strvals parser, which splits on "," and "." and rejects
    JSON outright with: key "}}" has no value.

    Dotted names nest up to 5 levels. File content is marked sensitive, so
    `values` renders as "(sensitive value)" in plan output.
  DESC
  type = list(object({
    name = string
    path = string
  }))
  default = []

  validation {
    condition     = alltrue([for sf in var.set_file_values : length(split(".", sf.name)) <= 5])
    error_message = "set_file_values names nest at most 5 levels deep."
  }
}

variable "set_values" {
  description = "Individual chart values, equivalent to `helm --set name=value`. Goes through Helm's strvals parser, so values containing \",\" or \".\" need set_file_values instead."
  type = list(object({
    name  = string
    value = string
    type  = optional(string)
  }))
  default = []
}

variable "wait" {
  description = "Block until all resources are in a ready state before marking the release successful."
  type        = bool
  default     = true
}

variable "atomic" {
  description = "Roll the release back if it fails. Keeps a failed e2e run from leaving half an install behind."
  type        = bool
  default     = true
}

variable "timeout" {
  description = "Seconds to wait for the release to settle."
  type        = number
  default     = 300
}

variable "registry_username" {
  description = "Username for a private OCI registry. Leave empty for anonymous pulls."
  type        = string
  default     = ""
}

variable "registry_password" {
  description = "Password or token for a private OCI registry."
  type        = string
  default     = ""
  sensitive   = true
}
