# AnyKernel3 Ramdisk Mod Script
# osm0sis @ xda-developers
# Configured for Xiaomi Mi 12X (psyche) — FlymeAIOS 2 (HyperOS/MIUI Vendor Base)

## AnyKernel setup
# begin properties
properties() { '
kernel.string=FlymeAIOS2-psyche (SM8250 / Linux 4.19 + 5.10 BPF)
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=psyche
device.name2=psyche_global
device.name3=psyche_cn
supported.versions=
supported.patchlevels=
'; } # end properties

# shell variables
block=boot;
is_slot_device=auto;
ramdisk_compression=auto;
patch_vbmeta_flag=auto;
no_block_display=1;

# Toggle set by scripts/build.sh when --flash-dtb true is requested (default: 0 = preserve stock dtb)
FLASH_DTB=0;

## AnyKernel methods (DO NOT CHANGE)
# import patching functions/variables - see for reference
. tools/ak3-core.sh;

ui_print "-----------------------------------------------";
ui_print "  FlymeAIOS 2 Kernel for Xiaomi Mi 12X (psyche)";
ui_print "  Vendor Base: HyperOS / MIUI (Stock DTBO kept)";
ui_print "-----------------------------------------------";

mv "$home/kernels/Image" "$home/Image";

if [ "$FLASH_DTB" = "1" ] && [ -f "$home/kernels/dtb" ]; then
  ui_print "  -> Including compiled DTB in boot image";
  mv "$home/kernels/dtb" "$home/dtb";
else
  ui_print "  -> Preserving existing boot image DTB";
fi

## AnyKernel boot install
split_boot;

flash_boot;
## end boot install
# Never flash dtbo on Mi 12X (psyche) to avoid the SM8250 lockscreen max-brightness bug.
