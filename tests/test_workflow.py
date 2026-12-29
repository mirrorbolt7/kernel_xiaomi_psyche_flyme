import unittest
from pathlib import Path
import yaml

REPO = Path(__file__).resolve().parent.parent


class TestWorkflowAndDocs(unittest.TestCase):
    def test_workflow_yaml_valid_and_has_required_jobs_and_inputs(self):
        wf_path = REPO / ".github/workflows/build-kernel.yml"
        raw = wf_path.read_bytes()
        self.assertNotIn(b"\r\n", raw)
        wf = yaml.safe_load(raw.decode("utf-8"))
        triggers = wf.get("on", wf.get(True))
        self.assertIsNotNone(triggers)
        self.assertIn("push", triggers)
        self.assertIn("workflow_dispatch", triggers)
        self.assertIn("main", triggers["push"]["branches"])
        self.assertIn("v*", triggers["push"]["tags"])

        inputs = triggers["workflow_dispatch"]["inputs"]
        self.assertEqual(
            set(inputs.keys()),
            {"ksu_mode", "selinux_mode", "flash_dtb", "enable_debugfs", "create_release"},
        )
        self.assertEqual(inputs["ksu_mode"]["default"], "both")
        self.assertEqual(inputs["ksu_mode"]["options"], ["both", "none", "bakasu"])
        self.assertEqual(inputs["selinux_mode"]["default"], "permissive")
        self.assertEqual(inputs["selinux_mode"]["options"], ["permissive", "enforcing"])
        self.assertEqual(inputs["flash_dtb"]["default"], False)
        self.assertEqual(inputs["enable_debugfs"]["default"], False)
        self.assertEqual(inputs["create_release"]["default"], False)

        jobs = wf["jobs"]
        self.assertIn("lint", jobs)
        self.assertIn("build", jobs)
        self.assertIn("release", jobs)
        self.assertEqual(jobs["build"]["runs-on"], "ubuntu-24.04")
        self.assertEqual(jobs["build"]["needs"], "lint")
        self.assertEqual(jobs["release"]["needs"], "build")

    def test_workflow_release_and_selinux_rules(self):
        text = (REPO / ".github/workflows/build-kernel.yml").read_text(encoding="utf-8")
        # Manual workflow_dispatch selinux_mode MUST take precedence over tag default
        expected_expr = "(github.event_name == 'workflow_dispatch' && inputs.selinux_mode) || (startsWith(github.ref, 'refs/tags/v') && 'enforcing') || 'permissive'"
        self.assertIn(expected_expr, text)
        self.assertIn("softprops/action-gh-release@v2", text)
        self.assertIn("actions/cache@v4", text)
        self.assertIn("actions/upload-artifact@v4", text)
        self.assertIn("actions/download-artifact@v4", text)
        self.assertIn("flyme-psyche-", text)
        self.assertIn("prerelease:", text)
        self.assertIn("SHA256SUMS.txt", text)
        self.assertIn("GITHUB_STEP_SUMMARY", text)
        self.assertIn("permissions:", text)
        self.assertIn("contents: write", text)

    def test_readme_covers_push_build_flash_repack_and_ramoops(self):
        rm_path = REPO / "README.md"
        raw = rm_path.read_bytes()
        self.assertNotIn(b"\r\n", raw)
        text = raw.decode("utf-8")
        for topic in [
            "Mi 12X",
            "psyche",
            "FlymeAIOS 2",
            "HyperOS",
            "dtbo",
            "permissive",
            "enforcing",
            "BakaSU",
            "boot.img",
            "console-ramoops-0",
        ]:
            self.assertIn(topic, text, f"README missing topic: {topic}")


if __name__ == "__main__":
    unittest.main()
