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

# boot install
split_boot
if [ -f "split_img/ramdisk.cpio" ]; then
  unpack_ramdisk
  write_boot
else
  flash_boot
fi

# flash the new system_dlkm image
flash_generic system_dlkm
