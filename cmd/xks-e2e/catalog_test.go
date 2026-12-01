package main

import (
	"path/filepath"
	"strings"
	"testing"
)

func testCatalog(t *testing.T) *Catalog {
	t.Helper()
	c, err := LoadCatalog(filepath.Join("..", "..", "infra-live"))
	if err != nil {
		t.Fatalf("LoadCatalog: %v", err)
	}
	return c
}

func TestResolveAcceptsEverySpelling(t *testing.T) {
	c := testCatalog(t)

	cases := []struct {
		env, provider string
		wantName      string
		wantModule    string
		wantApps      bool
	}{
		{"dev", "aws/eks", "eks", "aws/eks", false},
		{"dev", "eks", "eks", "aws/eks", false},
		{"dev", "aws/eks-apps", "eks-apps", "aws/eks", true},
		{"dev", "eks-apps", "eks-apps", "aws/eks", true},
		{"dev", "digitalocean/doks", "doks", "digitalocean/doks", false},
		// civo is the one place the live directory and the module name differ
		{"dev", "civo/cks", "civo", "civo/cks", false},
		{"dev", "civo", "civo", "civo/cks", false},
		{"dev", "civo/cks-apps", "civo-apps", "civo/cks", true},
		{"local", "local/kind", "kind", "local/kind", false},
		{"local", "kind", "kind", "local/kind", false},
		{"local", "k3d-apps", "k3d-apps", "local/k3d", true},
		{"dev", "aws/rke2", "rke2", "aws/rke2", false},
		// trailing slash tolerated, as in the bash
		{"dev", "gcp/gke/", "gke", "gcp/gke", false},
	}

	for _, tc := range cases {
		t.Run(tc.env+"/"+tc.provider, func(t *testing.T) {
			u, err := c.Resolve(tc.env, tc.provider)
			if err != nil {
				t.Fatalf("Resolve(%q,%q): %v", tc.env, tc.provider, err)
			}
			if u.Name != tc.wantName {
				t.Errorf("Name = %q, want %q", u.Name, tc.wantName)
			}
			if u.Module != tc.wantModule {
				t.Errorf("Module = %q, want %q", u.Module, tc.wantModule)
			}
			if u.IsApps != tc.wantApps {
				t.Errorf("IsApps = %v, want %v", u.IsApps, tc.wantApps)
			}
			if u.Base != strings.TrimSuffix(tc.wantName, "-apps") {
				t.Errorf("Base = %q, want %q", u.Base, strings.TrimSuffix(tc.wantName, "-apps"))
			}
		})
	}
}

func TestResolveRejectsBadInput(t *testing.T) {
	c := testCatalog(t)
	cases := []struct{ env, provider, wantErrContains string }{
		{"dev", "aws/nope", "unknown provider"},
		{"dev", "nonsense", "unknown provider"},
		// valid provider, wrong environment
		{"dev", "local/kind", "not available"},
		{"local", "aws/eks", "not available"},
	}
	for _, tc := range cases {
		t.Run(tc.env+"/"+tc.provider, func(t *testing.T) {
			_, err := c.Resolve(tc.env, tc.provider)
			if err == nil {
				t.Fatalf("Resolve(%q,%q) succeeded, want error", tc.env, tc.provider)
			}
			if !strings.Contains(err.Error(), tc.wantErrContains) {
				t.Errorf("error = %q, want it to contain %q", err, tc.wantErrContains)
			}
		})
	}
}

// An apps unit must resolve to the SAME kubeconfig as its cluster, or helm
// authenticates against the wrong file. This is the bug that bit the bash.
func TestAppsUnitSharesItsClusterKubeconfig(t *testing.T) {
	c := testCatalog(t)
	for _, pair := range [][2]string{
		{"dev", "eks"}, {"local", "kind"}, {"local", "k3d"}, {"stage", "rke2"},
	} {
		env, base := pair[0], pair[1]
		cluster, err := c.Resolve(env, base)
		if err != nil {
			t.Fatalf("resolve %s/%s: %v", env, base, err)
		}
		apps, err := c.Resolve(env, base+"-apps")
		if err != nil {
			t.Fatalf("resolve %s/%s-apps: %v", env, base, err)
		}
		if got, want := apps.KubeconfigPath("pr-42"), cluster.KubeconfigPath("pr-42"); got != want {
			t.Errorf("%s/%s-apps kubeconfig = %q, want %q (same as its cluster)", env, base, got, want)
		}
	}
}

func TestKubeconfigPathFormat(t *testing.T) {
	c := testCatalog(t)
	u, err := c.Resolve("dev", "aws/eks-apps")
	if err != nil {
		t.Fatal(err)
	}
	// Must match root.hcl's pre-destroy hook and _envcommon/helm.hcl exactly.
	if got, want := u.KubeconfigPath("pr-42"), "/tmp/kubeconfig-pr-42-dev-eks"; got != want {
		t.Errorf("KubeconfigPath = %q, want %q", got, want)
	}
}

func TestCloudAndDisplay(t *testing.T) {
	c := testCatalog(t)
	for _, tc := range []struct{ provider, cloud, display string }{
		{"aws/eks", "aws", "aws/eks"},
		{"eks-apps", "aws", "aws/eks-apps"},
		{"civo", "civo", "civo/cks"},
		{"local/kind", "local", "local/kind"},
	} {
		env := "dev"
		if strings.HasPrefix(tc.cloud, "local") {
			env = "local"
		}
		u, err := c.Resolve(env, tc.provider)
		if err != nil {
			t.Fatalf("%s: %v", tc.provider, err)
		}
		if u.Cloud() != tc.cloud {
			t.Errorf("%s Cloud() = %q, want %q", tc.provider, u.Cloud(), tc.cloud)
		}
		if u.Display() != tc.display {
			t.Errorf("%s Display() = %q, want %q", tc.provider, u.Display(), tc.display)
		}
	}
}

// Every cluster unit should have an apps sibling and vice versa.
func TestUnitsArePaired(t *testing.T) {
	c := testCatalog(t)
	units, err := c.Units()
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]bool{}
	for _, u := range units {
		seen[u.Env+"/"+u.Name] = true
	}
	for _, u := range units {
		if u.IsApps {
			if !seen[u.Env+"/"+u.Base] {
				t.Errorf("%s/%s has no sibling cluster unit %s", u.Env, u.Name, u.Base)
			}
			continue
		}
		if !seen[u.Env+"/"+u.Name+"-apps"] {
			t.Errorf("%s/%s has no apps unit", u.Env, u.Name)
		}
	}
	if len(units) == 0 {
		t.Fatal("no units discovered")
	}
	t.Logf("%d units discovered", len(units))
}

// Every platform that actually backs a leaf unit needs a kubeconfig tool.
//
// Note _envcommon/helm.hcl registers a "helm" platform that is deliberately
// not a unit of its own - it is the shared config every <platform>-apps unit
// includes - so it is excluded by construction here rather than special-cased.
func TestKubeconfigToolCoversEveryPlatformWithUnits(t *testing.T) {
	c := testCatalog(t)
	units, err := c.Units()
	if err != nil {
		t.Fatal(err)
	}
	checked := map[string]bool{}
	for _, u := range units {
		if checked[u.Base] {
			continue
		}
		checked[u.Base] = true
		if KubeconfigTool(u.Base) == "" {
			t.Errorf("platform %q backs units but has no kubeconfig tool mapping", u.Base)
		}
	}
	t.Logf("%d distinct platforms checked", len(checked))
}

// "helm" is config, not a platform you can deploy. Resolving it should fail
// rather than silently pointing at a directory that does not exist.
func TestHelmIsNotADeployableUnit(t *testing.T) {
	c := testCatalog(t)
	for _, p := range []string{"helm", "helm/release"} {
		if _, err := c.Resolve("dev", p); err == nil {
			t.Errorf("Resolve(dev, %q) succeeded; it is shared config, not a unit", p)
		}
	}
}
