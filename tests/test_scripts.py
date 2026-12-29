import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


class TestScripts(unittest.TestCase):
    def test_scripts_exist_with_lf_and_strict_mode(self):
        for rel in [
            "scripts/verify-config.sh",
            "scripts/build.sh",
            "scripts/check-repo.sh",
        ]:
            p = REPO / rel
            raw = p.read_bytes()
            self.assertNotIn(b"\r\n", raw, f"CRLF in {rel}")
            text = raw.decode("utf-8")
            self.assertTrue(
                text.startswith("#!/usr/bin/env bash\n"), f"Bad shebang in {rel}"
            )
            self.assertIn("set -euo pipefail", text, f"Missing strict mode in {rel}")

    def test_verify_config_checks_all_critical_symbols(self):
        text = (REPO / "scripts/verify-config.sh").read_text(encoding="utf-8")
        for sym in [
            "CONFIG_MACH_XIAOMI_PSYCHE=y",
            "CONFIG_XIAOMI_MIUI=y",
            'CONFIG_STATIC_USERMODEHELPER_PATH=""',
            "CONFIG_EROFS_FS=y",
            "CONFIG_EROFS_FS_ZIP=y",
            "CONFIG_EROFS_FS_SECURITY=y",
            "CONFIG_EROFS_FS_PCPU_KTHREAD=y",
            "CONFIG_EROFS_FS_PCPU_KTHREAD_HIPRI=y",
            "CONFIG_OVERLAY_FS=y",
            "CONFIG_F2FS_FS=y",
            "CONFIG_BPF_SYSCALL=y",
            "CONFIG_CGROUP_BPF=y",
            "CONFIG_PSTORE_RAM=y",
            "CONFIG_ZRAM=y",
            "CONFIG_LTO_CLANG=y",
            "CONFIG_THINLTO=y",
            "CONFIG_TCP_CONG_ADVANCED=y",
            "CONFIG_TCP_CONG_BBR=y",
            "CONFIG_MODULE_SIG_SHA512=y",
            "CONFIG_KSU=y",
            "CONFIG_KSU_SUSFS=y",
            "CONFIG_SECURITY_SELINUX_DEVELOP=y",
        ]:
            self.assertIn(sym, text, f"verify-config.sh does not check {sym}")
        # Undefined MIHW and mutually exclusive KSU_MANUAL_HOOK=y must NOT be asserted
        self.assertNotIn("CONFIG_MIHW=y", text)
        self.assertNotIn("CONFIG_KSU_MANUAL_HOOK=y", text)
        self.assertIn('assert_absent_or_unset "CONFIG_KSU_MANUAL_HOOK"', text)

    def test_verify_config_assertions_consistent_with_fragments(self):
        verify_text = (REPO / "scripts/verify-config.sh").read_text(encoding="utf-8")
        frag_lines = set()
        for frag in [
            "configs/flyme_psyche.fragment",
            "configs/ksu_bakasu.fragment",
            "configs/selinux_permissive.fragment",
        ]:
            for line in (REPO / frag).read_text(encoding="utf-8").splitlines():
                s = line.strip()
                if s:
                    frag_lines.add(s)
        # Simulate resolved psyche_defconfig + all fragments (bakasu + permissive)
        base_defconfig_symbols = {
            "CONFIG_MACH_XIAOMI_PSYCHE=y",
            "CONFIG_BOARD_XIAOMI=y",
            "CONFIG_TOUCHSCREEN_XIAOMI_TOUCHFEATURE=y",
            "CONFIG_TECHPACK_CAMERA_XIAOMI_PSYCHE=y",
            "CONFIG_SECURITY_SELINUX=y",
        }
        resolved = frag_lines | base_defconfig_symbols

        # Every assert_exact in verify-config.sh (excluding DEBUG_FS=y when debugfs=false) must exist in resolved
        for m in re.finditer(r"""assert_exact\s+(?:'([^']+)'|"([^"]+)")""", verify_text):
            expected_line = m.group(1) or m.group(2)
            if expected_line == "CONFIG_DEBUG_FS=y":
                continue
            self.assertIn(
                expected_line,
                resolved,
                f"verify-config.sh asserts {expected_line}, which is neither in base psyche_defconfig nor fragments",
            )

        # Every assert_absent_or_unset in verify-config.sh (excluding KSU for none-mode) must NOT be =y in resolved
        for m in re.finditer(r"""assert_absent_or_unset\s+(?:'([^']+)'|"([^"]+)")""", verify_text):
            sym = m.group(1) or m.group(2)
            if sym == "CONFIG_KSU":
                continue
            self.assertNotIn(
                f"{sym}=y",
                resolved,
                f"verify-config.sh forbids {sym}=y, but fragments enable it",
            )

    def test_build_sh_contract_and_guards(self):
        text = (REPO / "scripts/build.sh").read_text(encoding="utf-8")
        for expected in [
            "versions.env",
            "--ksu",
            "--selinux",
            "--flash-dtb",
            "--debugfs",
            "--out-dir",
            "--work-dir",
            "git fetch --depth 1 origin",
            "git apply --check",
            "selinux-force-permissive.patch",
            "curl -fsSL",
            "rev-parse HEAD",
            "patch_sucompat.py",
            "LD=ld.lld",
            "llvm-ar",
            "llvm-nm",
            "verify-config.sh",
            "olddefconfig",
            "FlymeAIOS2-${TARGET_DEVICE}-",
            "raw-${ARTIFACT_BASE}.tar.gz",
            "zip -r0",
            "build-metadata.env",
        ]:
            self.assertIn(expected, text, f"build.sh missing {expected}")
        self.assertRegex(
            text,
            r'if \[ "\$SELINUX_MODE" = "permissive" \]; then[\s\S]{0,600}selinux-force-permissive\.patch',
        )
        self.assertNotIn("/system/bin/micd", text)

    def test_check_repo_sh_runs_lint_fixtures_and_unittest(self):
        text = (REPO / "scripts/check-repo.sh").read_text(encoding="utf-8")
        self.assertIn("bash -n", text)
        self.assertIn("python3 -B -m unittest", text)
        self.assertIn("CRLF", text)
        self.assertIn("verify-config.sh", text)


if __name__ == "__main__":
    unittest.main()
