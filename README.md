# Mi 12X (`psyche`) Kernel for FlymeAIOS 2 (Flyme 12.6)

Automated GitHub Actions kernel builder for porting **FlymeAIOS 2 (Flyme 12.6 / Android 15+)** onto the **Xiaomi Mi 12X (`psyche`, SM8250 / Snapdragon 870)** using the **stock HyperOS / MIUI vendor base**.

## Why This Kernel Fits FlymeAIOS 2 on Mi 12X

Running an Android 15+ OEM ROM like FlymeAIOS 2 on a Linux 4.19 SM8250 device requires three layers working together without breaking each other:

1. **Android 15+ Linux 5.10 eBPF & selective `uname` spoofing:** Pinned to [`fuxue-linkong/kernel_xiaomi_sm8250_mod`](https://github.com/fuxue-linkong/kernel_xiaomi_sm8250_mod) (`backport-5.10-bpf`), which backports Linux 5.10 eBPF (`BPF_RINGBUF`, direct map value access, `PTR_TO_SOCK_COMMON`, `BPF_LSM`, `BPF_PRELOAD`) and selectively reports `5.10.248` to `bpfloader`, `netbpfload`, `netd`, and `uprobestats` while keeping `4.19.325` for Xiaomi vendor blobs.
2. **Stock HyperOS / MIUI hardware & display stack:** Keeps Xiaomi's `psyche` (`l3a`) 60/90/120Hz OLED panel, brightness, UDFPS/FOD, touch (`TOUCHSCREEN_XIAOMI_TOUCHFEATURE`), camera (`TECHPACK_CAMERA_XIAOMI_PSYCHE`), and MIUI subsystems (`XIAOMI_MIUI`, `MIGT`, `MILLET`, `BINDER_OPT`, `SF_BINDER`, `RTMM`). Sets `CONFIG_STATIC_USERMODEHELPER_PATH=""` so the kernel never spams missing `/system/bin/micd` calls under Flyme `/system`.
3. **Flyme partition, memory, and bringup support:** Enables full **EROFS** (`EROFS_FS_ZIP`, `EROFS_FS_XATTR`, `EROFS_FS_POSIX_ACL`, `EROFS_FS_SECURITY`, high-priority per-CPU decompression kthreads), **F2FS compression**, **OverlayFS**, **ZRAM** (`ZSTD` / `LZ4`), **TCP BBR**, **ThinLTO**, and **PSTORE / RAMOOPS** (`4M`) for crash log capture.

## Repository Layout

```text
.
├── .github/workflows/build-kernel.yml       # Lint -> Matrix Build -> Optional Release CI
├── versions.env                             # Pinned upstream kernel, AnyKernel3 & BakaSU SHAs
├── configs/
│   ├── flyme_psyche.fragment                # Core FlymeAIOS 2 + HyperOS vendor + EROFS + BPF config
│   ├── selinux_permissive.fragment          # Applied only in bringup (permissive) builds
│   └── ksu_bakasu.fragment                  # Applied only in BakaSU + SUSFS builds
├── patches/
│   ├── always/                              # Drop custom .patch files here for every build
│   └── optional/
│       └── selinux-force-permissive.patch   # Bringup-only SELinux permissive patch
├── anykernel/
│   └── anykernel.sh                         # psyche-locked AnyKernel3 script (never touches dtbo)
├── scripts/
│   ├── build.sh                             # End-to-end Linux kernel builder
│   ├── verify-config.sh                     # Post-olddefconfig assertion gate
│   └── check-repo.sh                        # Static lint + Python unittest gate
└── tests/                                   # Cross-platform verification tests
```

## Quick Start: Push to GitHub & Compile on Runner

1. Create a new repository on GitHub (e.g., `kernel_xiaomi_psyche_flyme`).
2. Push or upload the contents of this folder to the `main` branch:
   - **Via Git (PowerShell / Git Bash):**
     ```bash
     git init -b main
     git add .
     git commit -m "feat: initial Mi 12X FlymeAIOS 2 kernel builder"
     git remote add origin https://github.com/<your-user>/kernel_xiaomi_psyche_flyme.git
     git push -u origin main
     ```
   - **Via GitHub Desktop:** *File -> Add local repository*, select this folder, commit to `main`, and click *Publish repository*.
3. Open the **Actions** tab in your GitHub repository.
   - Pushing to `main` automatically compiles both **`NoKSU`** and **`BakaSU` (+ SUSFS v2.4.0)** in **`permissive`** SELinux mode for initial Flyme 12.6 bringup.
   - Click **Run workflow** (`workflow_dispatch`) to customize:
     - `ksu_mode`: `both` | `none` | `bakasu`
     - `selinux_mode`: `permissive` (bringup) | `enforcing` (daily driver)
     - `flash_dtb`: `false` (default, keeps stock `dtb`) | `true`
     - `enable_debugfs`: `false` (default) | `true`
     - `create_release`: `true` to publish a GitHub Release (`permissive` builds are automatically marked as prereleases)
   - Pushing a version tag (`git tag v1.0.0 && git push origin v1.0.0`) automatically builds both **`NoKSU`** and **`BakaSU`** in **`enforcing`** mode and publishes a GitHub Release.

## Build Outputs

Every build produces two ready-to-use packages per variant plus `SHA256SUMS`:

- **Flashable AnyKernel3 ZIP** (`FlymeAIOS2-psyche-<NoKSU|BakaSU>-<Permissive|Enforcing>-<date>-<sha>.zip`)
  - Device-checked to `psyche` / `psyche_global` / `psyche_cn`.
  - **Preserves your stock HyperOS/MIUI `dtbo` partition** (never overwrites `dtbo`, avoiding the known SM8250 lockscreen max-brightness bug).
  - Preserves existing `dtb` unless `flash_dtb=true` was explicitly enabled.
- **Raw Repack Bundle** (`raw-FlymeAIOS2-psyche-...tar.gz`)
  - Contains `Image`, `dtb`, and the exact compiled `defconfig` so you can repack `boot.img` directly into your FlymeAIOS 2 port ROM zip (for example with `magiskboot unpack boot.img`, replace `kernel` with `Image`, and `magiskboot repack boot.img`).

## Flashing & Port Bringup Workflow

### 1. Initial Bringup (SELinux Permissive)
1. Flash a **Permissive** build (`NoKSU` first for a clean baseline, or `BakaSU` if you want root access immediately for log collection) in TWRP/OrangeFox, or repack its `Image` into your port's `boot.img`.
2. Keep your **stock HyperOS/MIUI `dtbo.img`**.
3. If the phone panics or reboots to recovery/fastboot before `adbd` starts, boot into TWRP/OrangeFox and pull the persistent kernel log from `pstore`:
   ```bash
   adb pull /sys/fs/pstore/console-ramoops-0
   adb pull /sys/fs/pstore/pmsg-ramoops-0
   ```
4. Once FlymeAIOS 2 boots to desktop, collect SELinux denials for building your port's `sepolicy`:
   ```bash
   adb shell su -c "dmesg | grep 'avc: denied'" > avc_denials.txt
   ```

### 2. Daily Driver Release (SELinux Enforcing)
Once your Flyme port boots cleanly with no blocking `avc: denied` errors, run the workflow with **`selinux_mode: enforcing`** (or push a `v*` tag). Enforcing builds never apply `selinux-force-permissive.patch`.

## Updating Upstream Pins

All external repositories and commits are pinned in `versions.env`. After updating any SHA, run `bash scripts/check-repo.sh` (or push a commit to trigger the `lint` job) to verify patch applicability, script syntax, and Kconfig invariants.

## Credits

- [`fuxue-linkong/kernel_xiaomi_sm8250_mod`](https://github.com/fuxue-linkong/kernel_xiaomi_sm8250_mod) (`backport-5.10-bpf` — Linux 5.10 eBPF backport & SUSFS v2.4.0)
- [`liyafe1997/kernel_xiaomi_sm8250_mod`](https://github.com/liyafe1997/kernel_xiaomi_sm8250_mod) & [`liyafe1997/AnyKernel3`](https://github.com/liyafe1997/AnyKernel3)
- [`LineageOS/android_kernel_xiaomi_sm8250`](https://github.com/LineageOS/android_kernel_xiaomi_sm8250) & [`UtsavBalar1231/kernel_xiaomi_sm8250`](https://github.com/UtsavBalar1231/kernel_xiaomi_sm8250)
- [`Baka-SU/BakaSU`](https://github.com/Baka-SU/BakaSU) & [`osm0sis/AnyKernel3`](https://github.com/osm0sis/AnyKernel3)
