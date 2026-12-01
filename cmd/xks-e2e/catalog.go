package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// appsSuffix marks a unit that installs Helm releases onto the cluster its
// sibling unit built: "eks" builds the cluster, "eks-apps" installs onto it.
const appsSuffix = "-apps"

// moduleSourceRE pulls the module path out of an _envcommon file, e.g.
//
//	source = "${get_repo_root()}/infra-modules/aws/eks"
//
// Reading it at runtime rather than hardcoding a table means a new platform
// needs no change here - same contract as scripts/run-e2e.sh.
var moduleSourceRE = regexp.MustCompile(`get_repo_root\(\)\}/infra-modules/([^"]+)"`)

// Unit is one Terragrunt leaf directory.
type Unit struct {
	Env    string // "dev"
	Name   string // leaf directory name, e.g. "eks-apps"
	Base   string // "eks" - the cluster unit, which an apps unit shares a kubeconfig with
	Module string // "aws/eks"
	IsApps bool
	Dir    string // absolute path to the leaf directory
}

// Cloud is the first segment of the module path: aws, gcp, local, ...
func (u Unit) Cloud() string {
	if i := strings.IndexByte(u.Module, '/'); i >= 0 {
		return u.Module[:i]
	}
	return u.Module
}

// Display is what the user typed or would type, e.g. "aws/eks-apps".
func (u Unit) Display() string {
	if u.IsApps {
		return u.Module + appsSuffix
	}
	return u.Module
}

// KubeconfigPath is where this unit's cluster credentials live. An apps unit
// deliberately shares its cluster's path - root.hcl's pre-destroy hook and
// _envcommon/helm.hcl derive the same string, and all three must agree.
func (u Unit) KubeconfigPath(runID string) string {
	return filepath.Join("/tmp", fmt.Sprintf("kubeconfig-%s-%s-%s", runID, u.Env, u.Base))
}

// ClusterDir is the sibling cluster unit for an apps unit, or itself.
func (u Unit) ClusterDir(liveDir string) string {
	return filepath.Join(liveDir, u.Env, u.Base)
}

// Catalog maps between platform names and module paths.
type Catalog struct {
	liveDir    string
	moduleOf   map[string]string // platform      -> cloud/service
	platformOf map[string]string // cloud/service -> platform
}

func LoadCatalog(liveDir string) (*Catalog, error) {
	envcommon := filepath.Join(liveDir, "_envcommon")
	entries, err := os.ReadDir(envcommon)
	if err != nil {
		return nil, fmt.Errorf("reading %s: %w", envcommon, err)
	}

	c := &Catalog{
		liveDir:    liveDir,
		moduleOf:   map[string]string{},
		platformOf: map[string]string{},
	}
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".hcl") {
			continue
		}
		platform := strings.TrimSuffix(e.Name(), ".hcl")
		body, err := os.ReadFile(filepath.Join(envcommon, e.Name()))
		if err != nil {
			return nil, fmt.Errorf("reading %s: %w", e.Name(), err)
		}
		m := moduleSourceRE.FindSubmatch(body)
		if m == nil {
			warnf("no module source in _envcommon/%s; skipping", e.Name())
			continue
		}
		module := string(m[1])
		c.moduleOf[platform] = module
		c.platformOf[module] = platform
	}
	if len(c.moduleOf) == 0 {
		return nil, fmt.Errorf("no platforms found in %s", envcommon)
	}
	return c, nil
}

// Resolve accepts a module path ("aws/eks"), a bare platform ("eks"), or
// either with the "-apps" suffix, and returns the matching leaf unit.
func (c *Catalog) Resolve(env, provider string) (Unit, error) {
	want := strings.TrimSuffix(provider, "/")
	isApps := strings.HasSuffix(want, appsSuffix)
	want = strings.TrimSuffix(want, appsSuffix)

	base, ok := c.platformOf[want]
	if !ok {
		if _, isPlatform := c.moduleOf[want]; !isPlatform {
			return Unit{}, fmt.Errorf("unknown provider: %s", provider)
		}
		base = want
	}

	name := base
	if isApps {
		name += appsSuffix
	}
	u := Unit{
		Env:    env,
		Name:   name,
		Base:   base,
		Module: c.moduleOf[base],
		IsApps: isApps,
		Dir:    filepath.Join(c.liveDir, env, name),
	}
	if _, err := os.Stat(filepath.Join(u.Dir, "terragrunt.hcl")); err != nil {
		return Unit{}, fmt.Errorf("%s is not available in %q (no %s)", u.Display(), env, u.Dir)
	}
	return u, nil
}

// Environments lists the environment directories under infra-live.
func (c *Catalog) Environments() ([]string, error) {
	entries, err := os.ReadDir(c.liveDir)
	if err != nil {
		return nil, err
	}
	var envs []string
	for _, e := range entries {
		if e.IsDir() && !strings.HasPrefix(e.Name(), "_") && !strings.HasPrefix(e.Name(), ".") {
			envs = append(envs, e.Name())
		}
	}
	sort.Strings(envs)
	return envs, nil
}

// Units lists every leaf unit across every environment.
func (c *Catalog) Units() ([]Unit, error) {
	envs, err := c.Environments()
	if err != nil {
		return nil, err
	}
	var out []Unit
	for _, env := range envs {
		entries, err := os.ReadDir(filepath.Join(c.liveDir, env))
		if err != nil {
			continue
		}
		for _, e := range entries {
			if !e.IsDir() || strings.HasPrefix(e.Name(), ".") {
				continue
			}
			dir := filepath.Join(c.liveDir, env, e.Name())
			if _, err := os.Stat(filepath.Join(dir, "terragrunt.hcl")); err != nil {
				continue
			}
			base := strings.TrimSuffix(e.Name(), appsSuffix)
			module, ok := c.moduleOf[base]
			if !ok {
				module = base
			}
			out = append(out, Unit{
				Env:    env,
				Name:   e.Name(),
				Base:   base,
				Module: module,
				IsApps: e.Name() != base,
				Dir:    dir,
			})
		}
	}
	return out, nil
}

// KubeconfigTool is the CLI a platform's kubeconfig_cmd shells out to.
func KubeconfigTool(base string) string {
	switch base {
	case "eks":
		return "aws"
	case "gke":
		return "gcloud"
	case "aks":
		return "az"
	case "oke":
		return "oci"
	case "doks":
		return "doctl"
	case "civo":
		return "civo"
	case "lke":
		return "linode-cli"
	case "vke":
		return "vultr-cli"
	case "k3s", "rke2":
		return "ssh"
	case "kind":
		return "kind"
	case "k3d":
		return "k3d"
	}
	return ""
}
