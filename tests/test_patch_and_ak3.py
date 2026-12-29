import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


class TestPatchAndAnyKernel(unittest.TestCase):
    def test_selinux_patch_format_and_exact_changes(self):
        patch_path = REPO / "patches/optional/selinux-force-permissive.patch"
        raw = patch_path.read_bytes()
        self.assertNotIn(b"\r\n", raw)
        text = raw.decode("utf-8")
        self.assertIn("--- a/security/selinux/hooks.c", text)
        self.assertIn("+++ b/security/selinux/hooks.c", text)
        self.assertIn("-\t\tselinux_enforcing_boot = enforcing ? 1 : 0;", text)
        self.assertIn("+\t\tselinux_enforcing_boot = 0;", text)
        self.assertIn("--- a/security/selinux/selinuxfs.c", text)
        self.assertIn("+++ b/security/selinux/selinuxfs.c", text)
        self.assertIn("-\tnew_value = !!new_value;", text)
        self.assertIn("+\tnew_value = 0;", text)
        hunks = re.split(r"(?=^@@ )", text, flags=re.M)[1:]
        self.assertEqual(len(hunks), 2)
        for hunk in hunks:
            header, *body_lines = hunk.splitlines()
            m = re.match(r"^@@ -(\d+),(\d+) \+(\d+),(\d+) @@", header)
            self.assertIsNotNone(m, f"Bad hunk header: {header}")
            old_n, new_n = int(m.group(2)), int(m.group(4))
            actual_old = 0
            actual_new = 0
            for bl in body_lines:
                if (
                    bl.startswith("diff ")
                    or bl.startswith("--- ")
                    or bl.startswith("+++ ")
                    or bl.startswith("index ")
                ):
                    break
                if bl.startswith("-"):
                    actual_old += 1
                elif bl.startswith("+"):
                    actual_new += 1
                else:
                    actual_old += 1
                    actual_new += 1
            self.assertEqual(actual_old, old_n, f"Old hunk line count mismatch in {header}")
            self.assertEqual(actual_new, new_n, f"New hunk line count mismatch in {header}")

    def test_anykernel_sh_locked_to_psyche_and_protects_dtbo(self):
        ak_path = REPO / "anykernel/anykernel.sh"
        raw = ak_path.read_bytes()
        self.assertNotIn(b"\r\n", raw)
        text = raw.decode("utf-8")
        self.assertIn("do.devicecheck=1", text)
        self.assertIn("device.name1=psyche", text)
        self.assertIn("device.name2=psyche_global", text)
        self.assertIn("device.name3=psyche_cn", text)
        self.assertIn("block=boot;", text)
        self.assertIn("is_slot_device=auto;", text)
        self.assertIn("FLASH_DTB=0;", text)
        self.assertIn("split_boot;", text)
        self.assertIn("flash_boot;", text)
        active_lines = [
            l.strip()
            for l in text.splitlines()
            if l.strip() and not l.strip().startswith("#")
        ]
        self.assertFalse(
            any("flash_dtbo" in l for l in active_lines),
            "flash_dtbo must never be active",
        )


if __name__ == "__main__":
    unittest.main()
