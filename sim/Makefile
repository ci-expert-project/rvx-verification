# ==============================================================================
# Makefile for Synopsys VCS Simulation
# ==============================================================================

VCS          = vcs
VCS_FLAGS    = -full64 -sverilog +v2k -kdb -timescale=1ns/1ps -notice -debug_access+all
RVX_VARIANT ?= original
ifeq ($(RVX_VARIANT),original)
DUT_DIR      = ../dut/rvx
FILELIST     = filelist.f
else ifeq ($(RVX_VARIANT),fork)
DUT_DIR      = ../dut/rvx-fork
FILELIST     = filelist_fork.f
else
$(error RVX_VARIANT must be 'original' or 'fork')
endif
SIMV         = simv_rvx

.PHONY: all prepare compile run clean

all: compile run

prepare:
	@echo "Linking test hex programs and reference signatures..."
	@ln -sf $(DUT_DIR)/hardware/tests/core/unit_tests/programs/*.hex .
	@ln -sf $(DUT_DIR)/hardware/tests/core/unit_tests/references/*.hex .

compile: prepare
	$(VCS) $(VCS_FLAGS) -f $(FILELIST) -o $(SIMV)

run: compile
	./$(SIMV)

clean:
	rm -rf simv* csrc *.daidir ucli.key *.vpd *.fsdb verdiLog novas.* *.hex *.log kdb.vc*
