package azure

import (
	"encoding/json"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"text/template"
)

func render(t *testing.T, source, left, right string, values map[string]any) string {
	t.Helper()
	tpl, err := template.New("fixture").Option("missingkey=error").Delims(left, right).Parse(source)
	if err != nil {
		t.Fatal(err)
	}
	var result strings.Builder
	if err := tpl.Execute(&result, values); err != nil {
		t.Fatal(err)
	}
	return result.String()
}

func TestManagementStack(t *testing.T) {
	bootstrap := os.DirFS("../..")
	read := func(path string) []byte {
		t.Helper()
		data, err := fs.ReadFile(bootstrap, path)
		if err != nil {
			t.Fatal(err)
		}
		return data
	}
	const cloudCluster = "test-cloud-cluster"
	values := map[string]any{
		"Provider": "azure", "Project": "test", "Cluster": "mgmt", "Region": "eastus",
		"Cloud": true, "CloudCluster": cloudCluster,
		"Bucket": "state", "RequireDB": false, "StacksIdentity": "test-identity",
		"Context": map[string]string{
			"StorageAccount": "teststorage",
			"SubscriptionId": "00000000-0000-0000-0000-000000000000",
			"TenantId":       "00000000-0000-0000-0000-000000000001",
		},
	}
	// plural up renders setup files with [[ ]] first, then fills in the stack identity.
	layout := func(provider string) (string, string) {
		t.Helper()
		stack := render(t, string(read("setup/stacks/mgmt.yaml")), "[[", "]]", map[string]any{
			"Provider": provider, "Context": values["Context"],
		})
		stack = render(t, stack, "{{", "}}", values)
		cmd := exec.Command("yq", "-o=json", ".spec")
		cmd.Stdin = strings.NewReader(stack)
		out, err := cmd.CombinedOutput()
		if err != nil {
			t.Fatalf("reading %s stack: %v\n%s", provider, err, out)
		}
		var spec struct {
			Type          string
			ManageState   *bool
			Git           struct{ Folder string }
			Workdir       string
			Configuration *struct {
				Version   string
				Terraform struct{ Tofu bool }
			}
		}
		if err := json.Unmarshal(out, &spec); err != nil {
			t.Fatalf("decoding %s stack: %v", provider, err)
		}
		if spec.Type != "TERRAFORM" {
			t.Fatalf("%s stack type = %q, want TERRAFORM", provider, spec.Type)
		}
		if cfg := spec.Configuration; provider == "azure" {
			if spec.ManageState == nil || *spec.ManageState {
				t.Fatal("Azure management must use the CLI backend")
			}
			if cfg == nil || cfg.Terraform.Tofu || cfg.Version != "1.14" {
				t.Fatalf("Azure runner = %+v, want Terraform 1.14", cfg)
			}
		} else if cfg != nil {
			t.Fatalf("%s must use the default runner, got %+v", provider, cfg)
		}
		if spec.Workdir == "" {
			spec.Workdir = "."
		}
		if !filepath.IsLocal(spec.Git.Folder) || !filepath.IsLocal(spec.Workdir) {
			t.Fatalf("invalid %s stack layout: %q, %q", provider, spec.Git.Folder, spec.Workdir)
		}
		return spec.Git.Folder, spec.Workdir
	}
	for _, provider := range []string{"aws", "gcp"} {
		if folder, workdir := layout(provider); folder != "terraform/mgmt" || workdir != "." {
			t.Errorf("%s stack changed to folder %q, workdir %q", provider, folder, workdir)
		}
	}
	folder, workdir := layout("azure")

	// Copy source files only, so a local .terraform cache or state cannot leak into the fixture.
	repo := t.TempDir()
	write := func(path string, data []byte) {
		t.Helper()
		dest := filepath.Join(repo, path)
		if err := os.MkdirAll(filepath.Dir(dest), 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(dest, data, 0600); err != nil {
			t.Fatal(err)
		}
	}
	for src, dst := range map[string]string{
		"terraform/clouds/azure":               "terraform/mgmt/cluster",
		"terraform/modules/clusters/azure/aks": "terraform/modules/clusters/azure/aks",
	} {
		files, err := fs.Glob(bootstrap, src+"/*.tf")
		if err != nil {
			t.Fatal(err)
		}
		for _, file := range files {
			write(filepath.Join(dst, filepath.Base(file)), read(file))
		}
	}
	for src, dst := range map[string]string{
		"templates/setup/providers/azure.tf":     "mgmt.tf",
		"templates/providers/bootstrap/azure.tf": "provider.tf",
	} {
		rendered := render(t, string(read(src)), "{{", "}}", values)
		write(filepath.Join("terraform/mgmt", dst), []byte(rendered))
	}
	// The CLI imports the cloud cluster before switching back to {{ }} for the stack identity.
	plural := render(t, string(read("templates/setup/mgmt/azure.tf")), "[[", "]]", values)
	if !strings.Contains(plural, `"`+cloudCluster+`"`) {
		t.Fatal("plural.tf must register the cloud cluster by name")
	}
	write("terraform/mgmt/plural.tf", []byte(plural))

	// Console sends only the contents of git.folder. The runner resolves workdir
	// inside that archive and cannot see the rest of the generated repository.
	archive := t.TempDir()
	if err := os.CopyFS(archive, os.DirFS(filepath.Join(repo, folder))); err != nil {
		t.Fatal(err)
	}
	root := filepath.Join(archive, workdir)
	if _, err := os.Stat(filepath.Join(root, "mgmt.tf")); err != nil {
		t.Fatalf("management root missing from %s/%s: %v", folder, workdir, err)
	}
	// plural up uses local Terraform. The stack starts with a fresh archive,
	// without the CLI's dependency lock file or provider cache.
	validateRoot(t, filepath.Join(repo, "terraform/mgmt"))
	validateRoot(t, root)
}

func validateRoot(t *testing.T, root string) {
	t.Helper()
	t.Setenv("TF_DATA_DIR", filepath.Join(root, ".terraform"))
	for _, args := range [][]string{
		{"init", "-backend=false", "-input=false", "-upgrade", "-no-color"},
		{"validate", "-no-color"},
	} {
		cmd := exec.Command("terraform", args...)
		cmd.Dir = root
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("terraform %s in %s: %v\n%s", args[0], root, err, out)
		}
	}
}
