package main

import (
	"bufio"
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"strings"
)

// terragrunt runs a terragrunt command against a unit, streaming output.
func terragrunt(dir string, args ...string) error {
	full := append([]string{"--working-dir", dir}, args...)
	cmd := exec.Command("terragrunt", full...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	cmd.Stdin = os.Stdin
	return cmd.Run()
}

// terragruntOutput captures a single raw output value.
func terragruntOutput(dir, name string) (string, error) {
	cmd := exec.Command("terragrunt", "--working-dir", dir, "output", "-raw", name)
	var out, errb bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &errb
	if err := cmd.Run(); err != nil {
		return "", fmt.Errorf("reading output %q: %w", name, err)
	}
	return strings.TrimSpace(out.String()), nil
}

// writeKubeconfig runs the cluster module's kubeconfig_cmd, which is a shell
// snippet that redirects into $KUBECONFIG.
//
// It writes to a temp path and moves it into place. kubeconfig_cmd ends in
// "> $KUBECONFIG", which truncates the target before the fetch even runs, so
// a fetch that then fails would otherwise destroy a working kubeconfig.
func writeKubeconfig(unitDir, kubeconfig string) error {
	logf("fetching kubeconfig -> %s", kubeconfig)
	cmdStr, err := terragruntOutput(unitDir, "kubeconfig_cmd")
	if err != nil {
		return fmt.Errorf("could not read the kubeconfig_cmd output; is the cluster created? (%w)", err)
	}
	if cmdStr == "" {
		return fmt.Errorf("kubeconfig_cmd output was empty")
	}

	tmp := kubeconfig + ".tmp"
	defer os.Remove(tmp)

	sh := exec.Command("bash", "-c", cmdStr)
	sh.Env = append(os.Environ(), "KUBECONFIG="+tmp)
	sh.Stdout = os.Stderr // the snippet's chatter is not our stdout
	sh.Stderr = os.Stderr
	if err := sh.Run(); err != nil {
		return fmt.Errorf("kubeconfig_cmd failed: %w", err)
	}

	info, err := os.Stat(tmp)
	if err != nil || info.Size() == 0 {
		return fmt.Errorf("kubeconfig_cmd produced nothing at %s", kubeconfig)
	}
	if err := os.Rename(tmp, kubeconfig); err != nil {
		return err
	}
	return os.Chmod(kubeconfig, 0o600)
}

func kubectl(kubeconfig string, args ...string) error {
	cmd := exec.Command("kubectl", args...)
	cmd.Env = append(os.Environ(), "KUBECONFIG="+kubeconfig)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}

func confirm(prompt string, assumeYes bool) bool {
	if assumeYes {
		return true
	}
	fmt.Fprintf(os.Stderr, "%s [y/N] ", prompt)
	r := bufio.NewReader(os.Stdin)
	line, err := r.ReadString('\n')
	if err != nil {
		return false
	}
	line = strings.ToLower(strings.TrimSpace(line))
	return line == "y" || line == "yes"
}
