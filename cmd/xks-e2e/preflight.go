package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

func have(cmd string) bool {
	_, err := exec.LookPath(cmd)
	return err == nil
}

func needCmd(cmds ...string) error {
	var missing []string
	for _, c := range cmds {
		if !have(c) {
			missing = append(missing, c)
		}
	}
	if len(missing) > 0 {
		return fmt.Errorf("missing required command(s): %s", strings.Join(missing, ", "))
	}
	return nil
}

func needVar(vars ...string) error {
	var missing []string
	for _, v := range vars {
		if os.Getenv(v) == "" {
			missing = append(missing, v)
		}
	}
	if len(missing) > 0 {
		return fmt.Errorf("unset required variable(s): %s", strings.Join(missing, ", "))
	}
	return nil
}

func haveAWSCreds() bool {
	if os.Getenv("AWS_PROFILE") != "" {
		return true
	}
	if os.Getenv("AWS_ACCESS_KEY_ID") != "" && os.Getenv("AWS_SECRET_ACCESS_KEY") != "" {
		return true
	}
	if os.Getenv("AWS_WEB_IDENTITY_TOKEN_FILE") != "" {
		return true
	}
	if os.Getenv("AWS_CONTAINER_CREDENTIALS_RELATIVE_URI") != "" {
		return true
	}
	if home, err := os.UserHomeDir(); err == nil {
		if _, err := os.Stat(filepath.Join(home, ".aws", "credentials")); err == nil {
			return true
		}
	}
	return false
}

func stateBackend() string {
	if b := os.Getenv("E2E_STATE_BACKEND"); b != "" {
		return b
	}
	return "s3"
}

// Preflight fails fast with a specific message rather than letting a missing
// token surface deep inside a provider. It also exports the environment the
// local runtimes need, so it has side effects by design.
func Preflight(u Unit, action string) error {
	if err := needCmd("terragrunt"); err != nil {
		return err
	}
	// destroy needs kubectl too: root.hcl's pre-destroy hook runs
	// `kubectl delete svc,pvc` to release cloud load balancers first.
	if action != "plan" {
		if err := needCmd("kubectl"); err != nil {
			return err
		}
	}

	// A GKE kubeconfig authenticates through an exec plugin that installs
	// separately from gcloud. Without it the kubeconfig writes fine and every
	// later kubectl call fails, which is hard to trace back here.
	if u.Base == "gke" && !have("gke-gcloud-auth-plugin") {
		warnf("gke-gcloud-auth-plugin not found; the kubeconfig will be written but kubectl will fail against it.\n" +
			"      Install with: gcloud components install gke-gcloud-auth-plugin")
	}

	if tool := KubeconfigTool(u.Base); tool != "" && !have(tool) {
		switch {
		case u.IsApps:
			warnf("%q not found; fetching the kubeconfig for ../%s will fail", tool, u.Base)
		case action == "create" || action == "kubeconfig":
			warnf("%q not found; the cluster will build but fetching its kubeconfig will fail", tool)
		}
	}

	// Cloud environments keep state in S3 by default, so AWS credentials are
	// needed even when provisioning GKE or Civo.
	if u.Env != "local" && stateBackend() != "local" {
		if !haveAWSCreds() {
			return fmt.Errorf("no AWS credentials found, and dev/test/stage keep Terraform state in S3.\n" +
				"      Set AWS_PROFILE, or AWS_ACCESS_KEY_ID + AWS_SECRET_ACCESS_KEY, or configure ~/.aws/credentials.\n" +
				"      Or put state on disk instead with: export E2E_STATE_BACKEND=local")
		}
		if os.Getenv("TF_STATE_BUCKET") == "" {
			warnf("TF_STATE_BUCKET unset; falling back to the default in root.hcl")
		}
	}
	if u.Env != "local" && stateBackend() == "local" {
		warnf("state for %s/%s is on disk, not S3. Lose it and nothing can destroy the cloud resources it tracks.", u.Env, u.Name)
	}

	// Local clusters need Podman whether we are building the cluster or only
	// installing onto it: an apps unit still shells out to kind/k3d for the
	// kubeconfig, and k3d cannot reach Podman without DOCKER_HOST.
	if u.Env == "local" {
		if err := preflightPodman(u.Base); err != nil {
			return err
		}
	}

	// An apps unit authenticates with a kubeconfig, so the cloud's own
	// credentials are not needed - only the backend's, checked above.
	if u.IsApps {
		return nil
	}

	switch u.Cloud() {
	case "aws":
		if !haveAWSCreds() {
			return fmt.Errorf("aws credentials required for %s", u.Name)
		}
	case "gcp":
		if err := needVar("GCP_PROJECT_ID"); err != nil {
			return err
		}
		home, _ := os.UserHomeDir()
		if os.Getenv("GOOGLE_APPLICATION_CREDENTIALS") == "" {
			if _, err := os.Stat(filepath.Join(home, ".config", "gcloud")); err != nil {
				warnf("no GOOGLE_APPLICATION_CREDENTIALS and no gcloud ADC; apply may fail")
			}
		}
	case "azure":
		if os.Getenv("ARM_SUBSCRIPTION_ID") == "" && !have("az") {
			return fmt.Errorf("set ARM_SUBSCRIPTION_ID (and ARM_CLIENT_ID/SECRET/TENANT_ID) or log in with 'az login'")
		}
	case "oci":
		if err := needVar("TF_VAR_compartment_ocid"); err != nil {
			return err
		}
		home, _ := os.UserHomeDir()
		if _, err := os.Stat(filepath.Join(home, ".oci", "config")); err != nil {
			warnf("no ~/.oci/config found")
		}
	case "digitalocean":
		if err := needVar("DIGITALOCEAN_TOKEN"); err != nil {
			return err
		}
	case "civo":
		if err := needVar("CIVO_TOKEN"); err != nil {
			return err
		}
	case "linode":
		if err := needVar("LINODE_TOKEN"); err != nil {
			return err
		}
	case "vultr":
		if err := needVar("VULTR_API_KEY"); err != nil {
			return err
		}
	}

	// Self-managed nodes are reached over SSH, so the keypair has to exist.
	if u.Base == "k3s" || u.Base == "rke2" {
		home, _ := os.UserHomeDir()
		pub := envOr("E2E_SSH_PUBLIC_KEY", filepath.Join(home, ".ssh", "id_rsa.pub"))
		key := envOr("E2E_SSH_PRIVATE_KEY", filepath.Join(home, ".ssh", "id_rsa"))
		if _, err := os.Stat(pub); err != nil {
			return fmt.Errorf("ssh public key not found: %s\n"+
				"      Set E2E_SSH_PUBLIC_KEY, or generate one with: ssh-keygen -t ed25519 -f ~/.ssh/id_rsa", pub)
		}
		if _, err := os.Stat(key); err != nil {
			return fmt.Errorf("ssh private key not found: %s (set E2E_SSH_PRIVATE_KEY)", key)
		}
	}
	return nil
}

// preflightPodman mirrors the bash: kind drives the runtime directly, k3d
// speaks the Docker API and so needs Podman's compatibility socket.
func preflightPodman(base string) error {
	if err := needCmd("podman"); err != nil {
		return err
	}
	if err := exec.Command("podman", "info").Run(); err != nil {
		return fmt.Errorf("podman is installed but not responding; 'podman info' must work")
	}
	if out, err := exec.Command("stat", "-fc", "%T", "/sys/fs/cgroup").Output(); err == nil {
		if strings.TrimSpace(string(out)) != "cgroup2fs" {
			warnf("cgroup v2 not detected; rootless kind and k3d both require it")
		}
	}

	switch base {
	case "kind":
		// kind's library probes docker, then nerdctl, then podman, and falls
		// back to docker. Its CLI honours this variable, so be explicit.
		os.Setenv("KIND_EXPERIMENTAL_PROVIDER", "podman")
		return needCmd("kind")
	case "k3d":
		if err := needCmd("k3d"); err != nil {
			return err
		}
		xdg := envOr("XDG_RUNTIME_DIR", fmt.Sprintf("/run/user/%d", os.Getuid()))
		os.Setenv("XDG_RUNTIME_DIR", xdg)
		sock := filepath.Join(xdg, "podman", "podman.sock")
		if os.Getenv("DOCKER_HOST") == "" {
			os.Setenv("DOCKER_HOST", "unix://"+sock)
			os.Setenv("DOCKER_SOCK", sock)
		}
		// The socket FILE lingers after the unit stops, so test that it
		// answers rather than that it exists.
		if err := exec.Command("podman", "--remote", "--url", os.Getenv("DOCKER_HOST"), "info").Run(); err != nil {
			return fmt.Errorf("podman's API socket is not answering at %s, and k3d needs it.\n"+
				"      Start it with:  systemctl --user enable --now podman.socket\n"+
				"      Persist it with: loginctl enable-linger %q",
				os.Getenv("DOCKER_HOST"), os.Getenv("USER"))
		}
		if err := exec.Command("podman", "network", "exists", "podman").Run(); err != nil {
			warnf("no podman network named 'podman'; k3d may fail to attach the cluster")
		}
	}
	return nil
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
