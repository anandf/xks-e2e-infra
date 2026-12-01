// Command xks-e2e creates and deletes ephemeral Kubernetes clusters for e2e
// tests by driving Terragrunt.
//
// It is a peer of scripts/run-e2e.sh, not a replacement: same actions, same
// provider spellings, same kubeconfig paths and the same E2E_* environment, so
// the two can be used interchangeably against the same state.
package main

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

var actions = []string{"create", "delete", "plan", "kubeconfig", "list"}

var (
	cRed, cYel, cGrn, cDim, cOff string
)

func init() {
	if os.Getenv("NO_COLOR") == "" {
		if fi, err := os.Stderr.Stat(); err == nil && fi.Mode()&os.ModeCharDevice != 0 {
			cRed, cYel, cGrn, cDim, cOff = "\033[31m", "\033[33m", "\033[32m", "\033[2m", "\033[0m"
		}
	}
}

func logf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, "%s>>>%s %s\n", cGrn, cOff, fmt.Sprintf(format, a...))
}
func warnf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, "%swarn:%s %s\n", cYel, cOff, fmt.Sprintf(format, a...))
}
func hintf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, "%s      %s%s\n", cDim, fmt.Sprintf(format, a...), cOff)
}
func fatalf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, "%serror:%s %s\n", cRed, cOff, fmt.Sprintf(format, a...))
	os.Exit(1)
}

func usage() {
	fmt.Fprintf(os.Stderr, `Usage: xks-e2e <action> <env> <provider> [flags]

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
  platform name (eks, doks, kind). Append -apps for the Helm unit that
  installs onto that cluster, e.g. aws/eks-apps.

Flags
  -y, --yes    do not prompt for approval (implied when CI is set)
  -h, --help   this message

Environment
  E2E_RUN_ID        isolates concurrent runs; defaults to $USER, then "local"
  TF_STATE_BUCKET   S3 bucket for state; required for dev/test/stage
  TF_STATE_REGION   region of that bucket
  E2E_STATE_BACKEND "local" puts dev/test/stage state on disk too, which
                    drops the AWS-credential requirement. Risky in CI: lose
                    the state and nothing can destroy the cloud resources.
  XKS_REPO_ROOT     path to this repository. Only needed when the binary
                    lives outside the tree, e.g. after "go install".

Examples
  xks-e2e create dev aws/eks
  xks-e2e create dev aws/eks-apps
  xks-e2e create local local/kind
  xks-e2e list
`)
}

func main() {
	assumeYes := os.Getenv("CI") != ""
	var positional []string

	for _, arg := range os.Args[1:] {
		switch arg {
		case "-y", "--yes":
			assumeYes = true
		case "-h", "--help":
			usage()
			return
		default:
			if strings.HasPrefix(arg, "-") {
				usage()
				fatalf("unknown flag: %s", arg)
			}
			positional = append(positional, arg)
		}
	}

	if len(positional) == 0 {
		usage()
		os.Exit(1)
	}
	action := positional[0]
	if !contains(actions, action) {
		usage()
		fatalf("unknown action: %s", action)
	}

	repoRoot, err := findRepoRoot()
	if err != nil {
		fatalf("%v", err)
	}
	liveDir := filepath.Join(repoRoot, "infra-live")

	catalog, err := LoadCatalog(liveDir)
	if err != nil {
		fatalf("%v", err)
	}

	if action == "list" {
		listUnits(catalog)
		return
	}

	if len(positional) != 3 {
		usage()
		fatalf("%q needs exactly <env> and <provider>", action)
	}
	env, provider := positional[1], positional[2]

	if fi, err := os.Stat(filepath.Join(liveDir, env)); err != nil || !fi.IsDir() {
		if envs, e := catalog.Environments(); e == nil {
			hintf("known environments: %s", strings.Join(envs, " "))
		}
		fatalf("no such environment: %s", env)
	}

	unit, err := catalog.Resolve(env, provider)
	if err != nil {
		hintf("run 'xks-e2e list' to see valid combinations")
		fatalf("%v", err)
	}

	runID := envOr("E2E_RUN_ID", envOr("USER", "local"))
	os.Setenv("E2E_RUN_ID", runID)
	kubeconfig := unit.KubeconfigPath(runID)

	if err := Preflight(unit, action); err != nil {
		fatalf("%v", err)
	}

	approve := []string{}
	if assumeYes {
		approve = []string{"-auto-approve", "--non-interactive"}
	}

	switch action {
	case "plan":
		logf("planning %s in %s (run %s)", unit.Display(), env, runID)
		if err := terragrunt(unit.Dir, "plan"); err != nil {
			fatalf("%v", err)
		}

	case "create":
		logf("creating %s in %s (run %s)", unit.Display(), env, runID)
		if err := terragrunt(unit.Dir, append([]string{"apply"}, approve...)...); err != nil {
			fatalf("%v", err)
		}
		if unit.IsApps {
			// An apps unit installs onto a cluster that already exists and
			// exposes no kubeconfig_cmd: its own before_hook fetched the
			// cluster's kubeconfig before applying.
			logf("release installed:")
			_ = terragrunt(unit.Dir, "output")
			if ns, err := terragruntOutput(unit.Dir, "namespace"); err == nil && ns != "" {
				if fi, err := os.Stat(kubeconfig); err == nil && fi.Size() > 0 {
					logf("pods in %s:", ns)
					_ = kubectl(kubeconfig, "get", "pods", "-n", ns, "-o", "wide")
				}
			}
			fmt.Fprintf(os.Stderr, "\n%sInstalled.%s The chart is running on %s/%s:\n\n"+
				"  export KUBECONFIG=%q\n\nTo uninstall (same E2E_RUN_ID required):\n\n"+
				"  xks-e2e delete %s %s\n", cGrn, cOff, env, unit.Base, kubeconfig, env, provider)
			return
		}
		if err := writeKubeconfig(unit.Dir, kubeconfig); err != nil {
			fatalf("%v", err)
		}
		logf("cluster is up; nodes:")
		_ = kubectl(kubeconfig, "get", "nodes", "-o", "wide")
		fmt.Fprintf(os.Stderr, "\n%sReady.%s To use this cluster:\n\n"+
			"  export KUBECONFIG=%q\n\nTo tear it down (same E2E_RUN_ID required):\n\n"+
			"  xks-e2e delete %s %s\n", cGrn, cOff, kubeconfig, env, provider)

	case "delete":
		if !confirm(fmt.Sprintf("Destroy %s in %s (run %s)?", unit.Display(), env, runID), assumeYes) {
			logf("aborted")
			return
		}
		logf("destroying %s in %s (run %s)", unit.Display(), env, runID)
		if err := terragrunt(unit.Dir, append([]string{"destroy"}, approve...)...); err != nil {
			fatalf("%v", err)
		}
		if unit.IsApps {
			// The kubeconfig belongs to the cluster, which is still running.
			logf("release uninstalled; %s left in place for %s", kubeconfig, unit.Base)
		} else {
			os.Remove(kubeconfig)
			logf("destroyed, and removed %s", kubeconfig)
		}

	case "kubeconfig":
		// The kubeconfig belongs to the cluster, so an apps unit defers to its
		// sibling rather than looking for an output it does not have.
		dir := unit.Dir
		if unit.IsApps {
			dir = unit.ClusterDir(liveDir)
		}
		if err := writeKubeconfig(dir, kubeconfig); err != nil {
			fatalf("%v", err)
		}
		fmt.Printf("export KUBECONFIG=%q\n", kubeconfig)
	}
}

func listUnits(c *Catalog) {
	units, err := c.Units()
	if err != nil {
		fatalf("%v", err)
	}
	sort.Slice(units, func(i, j int) bool {
		if units[i].Env != units[j].Env {
			return units[i].Env < units[j].Env
		}
		return units[i].Name < units[j].Name
	})
	fmt.Fprintf(os.Stderr, "%-8s %-22s %s\n", "ENV", "PROVIDER", "UNIT")
	for _, u := range units {
		rel := filepath.Join("infra-live", u.Env, u.Name)
		fmt.Fprintf(os.Stderr, "%-8s %-22s %s\n", u.Env, u.Display(), rel)
	}
}

// findRepoRoot locates the repository.
//
// XKS_REPO_ROOT wins, which is what makes `go install`ing the binary to
// ~/go/bin usable - otherwise neither the executable's directory nor the
// working directory is anywhere near infra-live. Failing that it walks up
// from the executable and then the working directory, so running from
// anywhere inside the tree works with no configuration.
func findRepoRoot() (string, error) {
	if root := os.Getenv("XKS_REPO_ROOT"); root != "" {
		if fi, err := os.Stat(filepath.Join(root, "infra-live")); err == nil && fi.IsDir() {
			return root, nil
		}
		return "", fmt.Errorf("XKS_REPO_ROOT=%q has no infra-live/ directory", root)
	}

	var starts []string
	if exe, err := os.Executable(); err == nil {
		starts = append(starts, filepath.Dir(exe))
	}
	if wd, err := os.Getwd(); err == nil {
		starts = append(starts, wd)
	}
	for _, start := range starts {
		dir := start
		for {
			if fi, err := os.Stat(filepath.Join(dir, "infra-live")); err == nil && fi.IsDir() {
				return dir, nil
			}
			parent := filepath.Dir(dir)
			if parent == dir {
				break
			}
			dir = parent
		}
	}
	return "", fmt.Errorf("could not find the repository root: no infra-live/ directory above the executable or the working directory.\n" +
		"      Run from inside the repo, or set XKS_REPO_ROOT=/path/to/xks-e2e-infra")
}

func contains(xs []string, s string) bool {
	for _, x := range xs {
		if x == s {
			return true
		}
	}
	return false
}
