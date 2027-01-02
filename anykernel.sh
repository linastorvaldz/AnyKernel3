### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## iambouttacum @ gacorprjkt

### AnyKernel setup
# global properties
properties() { '
kernel.string=LarpeziusKernel for Generic Devices
do.devicecheck=0
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=1
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties


### AnyKernel install

# boot shell variables
BLOCK=boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;
NO_BLOCK_DISPLAY=1;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# check if this device uses kernel 6.6
kver=$(cat /proc/version | awk -F '-' '{print $1}' | awk '{print $3}' | cut -f1-2 -d'.')
[ "$kver" == "6.6" ] || \
  abort "! Unsupported kernel version: $kernel_version, abort."

# functions from pzqqt
extract_erofs() {
	local img_file=$1
	local out_dir=$2

	${BIN}/extract.erofs -i "$img_file" -x -T8 -o "$out_dir" &> /dev/null
}

mkfs_erofs() {
	local work_dir=$1
	local out_file=$2
	local partition_name

	partition_name=$(basename "$work_dir")

	${BIN}/mkfs.erofs \
		--mount-point "/${partition_name}" \
		--fs-config-file "${work_dir}/../config/${partition_name}_fs_config" \
		--file-contexts  "${work_dir}/../config/${partition_name}_file_contexts" \
		-z lz4hc \
		"$out_file" "$work_dir"
}

get_size() {
	local _path=$1
	local _size

	if [ -d "$_path" ]; then
		du -bs $_path | awk '{print $1}'
		return
	fi
	if [ -b "$_path" ]; then
		_size=$(blockdev --getsize64 $_path) && {
			echo $_size
			return
		}
	fi
	wc -c < $_path
}

_do_devicecheck() {
  local device devicename match product testname vendordevice vendorproduct;
  device=$(getprop ro.product.device 2>/dev/null);
  product=$(getprop ro.build.product 2>/dev/null);
  vendordevice=$(getprop ro.product.vendor.device 2>/dev/null);
  vendorproduct=$(getprop ro.vendor.product.device 2>/dev/null);
  for testname in $1; do
    for devicename in $device $product $vendordevice $vendorproduct; do
      if [ "$devicename" == "$testname" ]; then
        match=1;
        break 2;
      fi;
    done;
  done;
  if [ "$match" ]; then
    return 0
  else
    return 1
  fi;
}

random_strings() {
	local len=$1

	cat /dev/urandom | tr -dc 'a-zA-Z' | head -c $len
}


# Check if /sdcard is writeable
testfile="/sdcard/$(random_strings 10)"
if touch $testfile 2>/dev/null; then
  rm -f $testfile
else
  ui_print "- /sdcard is not writeable, skipping backups and device-specific stuffs"
  sdcardnotwriteable=1
fi

# Extract current system_dlkm partition image
ui_print " " "- Extracting current system_dlkm partition image..."
dd if=/dev/block/mapper/system_dlkm${SLOT} of=${AKHOME}/system_dlkm.img
system_dlkm_block_size=$(get_size /dev/block/mapper/system_dlkm${SLOT})
extract_system_dlkm_dir=${AKHOME}/_extract_system_dlkm
extract_system_dlkm_modules_dir=${extract_system_dlkm_dir}/system_dlkm/lib/modules
mkdir -p $extract_system_dlkm_dir
extract_erofs ${AKHOME}/system_dlkm.img $extract_system_dlkm_dir && \
  ui_print "- Done" || abort "! Failed"
sync

# Backup system_dlkm partition image
if ! [ "$sdcardisnotwriteable" ]; then
  BACKUPDIR="/sdcard/larpezius-backup"
  ui_print "- Backuping system_dlkm partition image..."
  rm -rf $BACKUPDIR
  mkdir -p $BACKUPDIR
  cp $AKHOME/system_dlkm.img /sdcard/larpezius-backup || abort "! Failed to copy system_dlkm.img"
  ui_print "- File -> $BACKUPDIR/system_dlkm.img"
fi

# Update the modules
ui_print "- Updating system_dlkm modules..."
cp ${AKHOME}/_system_dlkm_modules/* ${extract_system_dlkm_modules_dir}/ && \
  ui_print "- Done" || abort "! Failed"

# Build the new image
ui_print "- Building new system_dlkm image..."
rm -f ${AKHOME}/system_dlkm.img
mkfs_erofs ${extract_system_dlkm_dir}/system_dlkm ${AKHOME}/system_dlkm.img && \
ui_print "- Done" || abort "! Failed"
rm -rf ${extract_system_dlkm_dir}

if [ "$(get_size ${AKHOME}/system_dlkm.img)" -lt "$system_dlkm_block_size" ]; then
  # Fill the erofs image file to the same size as the vendor_dlkm partition
  truncate -c -s $system_dlkm_block_size ${AKHOME}/system_dlkm.img
fi

# Flashing boot.img/kernel via kernel flasher application
# doesn't work in gold/iron
if $BOOTMODE; then
  _do_devicecheck "iron gold"
  [ $? = 0 ] && export DO_NOT_FLASH_BOOT=1
fi

# boot install
split_boot
if [ -f "split_img/ramdisk.cpio" ]; then
  unpack_ramdisk
  write_boot
else
  flash_boot
fi

# backup boot partition image
if ! [ "$sdcardisnotwriteable" ]; then
  ui_print " " "- Backuping boot partition image..."
  cp $BOOTIMG $BACKUPDIR || abort "! Failed"
  ui_print "- File -> $BACKUPDIR/boot.img"
fi

# request user to flash the boot image manually
# through bootloader/fastboot
if [ "$DO_NOT_FLASH_BOOT" ]; then
  if [ "$sdcardisnotwriteable" ]; then
    abort "! /sdcard is not writeable, unable to copy new boot.img"
  fi
  FN_BOOT="$(echo "$(basename "$ZIPFILE")" | sed 's/.zip//')-boot.img"
  if [ -f "$AKHOME/boot-new.img" ]; then
    cp "$AKHOME/boot-new.img" "/sdcard/$FN_BOOT" || abort "! Failed to copy boot-new.img"
  else
    abort "! file boot-new.img not found in $AKHOME (AKHOME)"
  fi
fi

if [ "$DO_NOT_FLASH_BOOT" ]; then
  ui_print " " "- Your device is detected as iron/gold."
  sleep 0.8
  ui_print "- Flashing boot.img/kernel does not work through kernel flasher application."
  sleep 0.8
  ui_print "- You have to manually flash the boot.img through fastboot/bootloader."
  sleep 0.8
  ui_print "- Boot image file: /sdcard/$FN_BOOT"
  sleep 0.8
fi

# flash the new system_dlkm image
flash_generic system_dlkm
