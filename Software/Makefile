# Software images for riscv_soc. Outputs go to ThirdParty/out/ (git-ignored).
REPO  := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
XLEN  ?= 32
ifeq ($(XLEN),64)
OUT   ?= $(REPO)/ThirdParty/out/rv64
SUFFIX := 64
else ifeq ($(XLEN),32)
OUT   ?= $(REPO)/ThirdParty/out
SUFFIX :=
else
$(error XLEN must be 32 or 64)
endif
BROUT ?= $(OUT)/br$(XLEN)
OSBI_SRC ?= $(REPO)/ThirdParty/opensbi
SPIKE ?= $(HOME)/tools/spike/bin/spike
SPIKE_ISA := rv$(XLEN)ima_zicsr_zifencei_zicntr_sstc
SPIKE_RUN := $(SPIKE) --isa=$(SPIKE_ISA) -m0x80000000:0x4000000 --dtb=$(OUT)/dtb/riscv_soc.dtb
BR_SRC ?= $(REPO)/ThirdParty/buildroot
BR    := $(MAKE) -C $(BR_SRC) O=$(BROUT)
JOBS  ?= 12

.PHONY: dtb opensbi-test opensbi-linux br$(XLEN) spike-sbi spike-linux check-isa
OSBI  := PLATFORM=generic PLATFORM_RISCV_XLEN=$(XLEN) PLATFORM_RISCV_ISA=rv$(XLEN)ima_zicsr_zifencei \
         FW_TEXT_START=0x80000000 FW_FDT_PATH=$(OUT)/dtb/riscv_soc.dtb

dtb:
	mkdir -p $(OUT)/dtb $(OUT)/runs
	dtc -I dts -O dtb -o $(OUT)/dtb/riscv_soc.dtb $(REPO)/Software/dts/riscv_soc$(SUFFIX).dts

# Stage A: OpenSBI + its test payload. OpenSBI links as PIE; the apt riscv64-unknown-elf ld has no -pie,
# so stage A uses the Buildroot toolchain (built by the first part of the image build).
XCC   := $(BROUT)/host/bin/riscv$(XLEN)-buildroot-linux-musl-
opensbi-test: dtb
	$(MAKE) -C $(OSBI_SRC) O=$(OUT)/opensbi-test CROSS_COMPILE=$(XCC) $(OSBI) FW_PAYLOAD=y

# OpenSBI with the Buildroot kernel as payload and this tree's DTB (Buildroot's own copy embeds the DTB of its build).
opensbi-linux: dtb
	$(MAKE) -C $(OSBI_SRC) O=$(OUT)/opensbi-linux CROSS_COMPILE=$(XCC) $(OSBI) \
	    FW_PAYLOAD=y FW_PAYLOAD_PATH=$(BROUT)/images/Image

# Stage B: Buildroot builds toolchain, BusyBox, kernel (initramfs inside) and OpenSBI with the kernel as payload.
# make XLEN=64 br64 builds a separate kernel, then opensbi-linux embeds it.
br$(XLEN): dtb
	$(BR) BR2_DEFCONFIG=$(REPO)/Software/buildroot/riscv_soc_rv$(XLEN)_defconfig defconfig
	$(BR) BR2_JLEVEL=$(JOBS) BR2_LINUX_KERNEL_CUSTOM_CONFIG_FILE=$(REPO)/Software/linux/riscv_soc_rv$(XLEN).config \
	    BR2_ROOTFS_OVERLAY=$(REPO)/Software/buildroot/overlay BR2_PACKAGE_OVERRIDE_FILE=$(REPO)/Software/buildroot/local.mk

spike-sbi: dtb
	timeout 120 $(SPIKE_RUN) $(OUT)/opensbi-test/platform/generic/firmware/fw_payload.elf \
	    > $(OUT)/runs/spike_sbi.log || true
	printf 'Test payload running\n' > $(OUT)/runs/stage_a.re
	python3 $(REPO)/Program/check_expect.py $(OUT)/runs/spike_sbi.log \
	    $(REPO)/Software/expect/opensbi$(SUFFIX).re $(OUT)/runs/stage_a.re

# Spike has no sifive,test0: the run is stopped once the shell prompt is printed (kernel milestones only).
spike-linux: opensbi-linux
	$(SPIKE_RUN) $(OUT)/opensbi-linux/platform/generic/firmware/fw_payload.elf \
	    < /dev/null > $(OUT)/runs/spike_linux.log 2>&1 & pid=$$!; t=0; \
	    until grep -q '^# ' $(OUT)/runs/spike_linux.log || ! kill -0 $$pid 2>/dev/null || [ $$t -ge 1800 ]; \
	    do sleep 1; t=$$((t+1)); done; kill $$pid 2>/dev/null; echo "spike-linux: $$t s"
	grep -v -e '^\^isa' -e '^\^mmu' $(REPO)/Software/expect/linux$(SUFFIX).re > $(OUT)/runs/linux_spike.re
	python3 $(REPO)/Program/check_expect.py $(OUT)/runs/spike_linux.log \
	    $(REPO)/Software/expect/opensbi$(SUFFIX).re $(OUT)/runs/linux_spike.re

# The merged RISC-V arch attribute names no C, F, D or Zc* extension, and the code holds 0 F/D mnemonics.
# (Raw 16-bit counts are not used: data in code sections disassembles as ".insn 2".)
check-isa:
	@test -f $(ELF)
	@a=$$(riscv64-unknown-elf-readelf -A $(ELF) | sed -n 's/.*Tag_RISCV_arch: "\(.*\)"/\1/p'); \
	    test "$${a%%i*}" = "rv$(XLEN)" || { echo "check-isa: missing or mismatched Tag_RISCV_arch in $(ELF)"; exit 1; }; \
	    x=$$(echo "$$a" | sed 's/^rv[0-9]*//' | tr '_' '\n' | grep -E '^(c|f|d|q|zc)[0-9a-z]*' | tr '\n' ' '); \
	    f=$$(riscv64-unknown-elf-objdump -d $(ELF) | awk -F'\t' 'NF >= 3 && $$3 ~ /^f/ && $$3 !~ /^fence/' | wc -l); \
	    echo "check-isa: arch $$a; C/F/D extensions: [$$x]; F/D mnemonics: $$f"; \
	    test -z "$$x" && test $$f -eq 0
