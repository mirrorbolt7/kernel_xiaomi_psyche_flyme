import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


class TestFoundations(unittest.TestCase):
    def test_versions_env_pins_all_exact_shas(self):
        env_path = REPO / "versions.env"
        self.assertTrue(env_path.is_file())
        content = env_path.read_text(encoding="utf-8")
        expected = {
            "TARGET_DEVICE": "psyche",
            "KERNEL_REPO": "https://github.com/fuxue-linkong/kernel_xiaomi_sm8250_mod.git",
            "KERNEL_BRANCH": "backport-5.10-bpf",
            "KERNEL_COMMIT": "382bbe088339ec6923dd8c0ebfe09d18d7e68452",
            "ANYKERNEL_REPO": "https://github.com/liyafe1997/AnyKernel3.git",
            "ANYKERNEL_BRANCH": "kona",
            "ANYKERNEL_COMMIT": "1ae369a5004c1a577e9d1aa68f49d0c4f8627fc6",
            "BAKASU_COMMIT": "591cb52819a0c2fb5f4e3d1cf239eba5a201a842",
            "BAKASU_SETUP_URL": "https://raw.githubusercontent.com/Baka-SU/BakaSU/591cb52819a0c2fb5f4e3d1cf239eba5a201a842/kernel/setup.sh",
            "LOCALVERSION_BASE": "-FlymeAIOS2-psyche",
        }
        parsed = {}
        for line in content.splitlines():
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            k, v = line.split("=", 1)
            parsed[k] = v.strip('"')
        self.assertEqual(parsed, expected)

    def test_flyme_psyche_fragment_contains_required_flags(self):
        frag = (REPO / "configs/flyme_psyche.fragment").read_text(encoding="utf-8")
        required = [
            "CONFIG_XIAOMI_MIUI=y",
            "CONFIG_MIGT=y",
            "CONFIG_MIGT_ENERGY_MODEL=y",
            "CONFIG_MILLET=y",
            "CONFIG_BINDER_OPT=y",
            "CONFIG_SF_BINDER=y",
            "CONFIG_PERF_CRITICAL_RT_TASK=y",
            "CONFIG_PERF_HUMANTASK=y",
            "CONFIG_PACKAGE_RUNTIME_INFO=y",
            "CONFIG_TASK_DELAY_ACCT=y",
            "CONFIG_MIUI_ZRAM_MEMORY_TRACKING=y",
            "CONFIG_MI_FRAGMENTION=y",
            "CONFIG_PERF_HELPER=y",
            "CONFIG_BOOTUP_RECLAIM=y",
            "CONFIG_MI_RECLAIM=y",
            "CONFIG_RTMM=y",
            "# CONFIG_MI_MEMORY_SYSFS is not set",
            'CONFIG_STATIC_USERMODEHELPER_PATH=""',
            "CONFIG_EROFS_FS=y",
            "CONFIG_EROFS_FS_XATTR=y",
            "CONFIG_EROFS_FS_POSIX_ACL=y",
            "CONFIG_EROFS_FS_SECURITY=y",
            "CONFIG_EROFS_FS_ZIP=y",
            "CONFIG_EROFS_FS_PCPU_KTHREAD=y",
            "CONFIG_EROFS_FS_PCPU_KTHREAD_HIPRI=y",
            "CONFIG_OVERLAY_FS=y",
            "CONFIG_F2FS_FS=y",
            "CONFIG_F2FS_FS_COMPRESSION=y",
            "CONFIG_F2FS_FS_SECURITY=y",
            "CONFIG_BPF_SYSCALL=y",
            "CONFIG_CGROUP_BPF=y",
            "CONFIG_BPF_JIT=y",
            "CONFIG_BPF_JIT_ALWAYS_ON=y",
            "CONFIG_BPF_LSM=y",
            "CONFIG_BPF_PRELOAD=y",
            "CONFIG_LTO_CLANG=y",
            "CONFIG_THINLTO=y",
            "CONFIG_ZRAM=y",
            "CONFIG_ZRAM_WRITEBACK=y",
            "CONFIG_CRYPTO_ZSTD=y",
            "CONFIG_CRYPTO_LZ4=y",
            "CONFIG_CRYPTO_LZ4HC=y",
            "CONFIG_TCP_CONG_ADVANCED=y",
            "CONFIG_TCP_CONG_BBR=y",
            "CONFIG_NET_SCH_FQ=y",
            "CONFIG_PSTORE=y",
            "CONFIG_PSTORE_CONSOLE=y",
            "CONFIG_PSTORE_PMSG=y",
            "CONFIG_PSTORE_RAM=y",
            "CONFIG_MODULE_SIG_SHA512=y",
            "# CONFIG_DEBUG_INFO is not set",
            "# CONFIG_DEBUG_FS is not set",
            "# CONFIG_LOCALVERSION_AUTO is not set",
        ]
        lines = {l.strip() for l in frag.splitlines()}
        for item in required:
            self.assertIn(item, lines, f"Missing {item} in flyme_psyche.fragment")
        # Ensure undefined MIHW and SHA-1 downgrade flags are absent
        self.assertNotIn("CONFIG_MIHW=y", lines)
        self.assertNotIn("# CONFIG_MODULE_SIG_SHA512 is not set", lines)
        self.assertNotIn("# CONFIG_MODULE_SIG_HASH is not set", lines)
        self.assertNotIn("/system/bin/micd", frag)

    def test_optional_fragments_valid_and_scoped(self):
        sel = (REPO / "configs/selinux_permissive.fragment").read_text(encoding="utf-8")
        self.assertIn("CONFIG_SECURITY_SELINUX_DEVELOP=y", sel)
        ksu = (REPO / "configs/ksu_bakasu.fragment").read_text(encoding="utf-8")
        ksu_lines = {l.strip() for l in ksu.splitlines()}
        for flag in [
            "CONFIG_KSU=y",
            "CONFIG_KSU_SUSFS=y",
            "CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y",
            "# CONFIG_KSU_MANUAL_HOOK is not set",
        ]:
            self.assertIn(flag, ksu_lines, f"Missing {flag} in ksu_bakasu.fragment")
        # Mutually exclusive with CONFIG_KSU_SUSFS in BakaSU choice block
        self.assertNotIn("CONFIG_KSU_MANUAL_HOOK=y", ksu_lines)

    def test_gitattributes_enforces_lf_and_no_crlf_in_files(self):
        ga = (REPO / ".gitattributes").read_text(encoding="utf-8")
        for pat in [
            "*.sh text eol=lf",
            "*.patch text eol=lf",
            "*.fragment text eol=lf",
            "*.yml text eol=lf",
            "*.env text eol=lf",
        ]:
            self.assertIn(pat, ga)
        for p in [
            REPO / ".gitattributes",
            REPO / ".gitignore",
            REPO / "versions.env",
            REPO / "configs/flyme_psyche.fragment",
            REPO / "configs/selinux_permissive.fragment",
            REPO / "configs/ksu_bakasu.fragment",
        ]:
            self.assertNotIn(b"\r\n", p.read_bytes(), f"CRLF detected in {p}")


if __name__ == "__main__":
    unittest.main()
