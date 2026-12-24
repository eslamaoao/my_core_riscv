// All design files, in compile order.
// Paths start at the top folder of the repository, so run the tool from there.

rtl/common/core_pkg.sv
rtl/common/memory_map_pkg.sv
rtl/common/ecc_pkg.sv
rtl/id/id_pkg.sv
rtl/if/if_pkg.sv
rtl/ex/fpu/fpu_pkg.sv
rtl/wb/wb_pkg.sv

rtl/common/pmp_checker.sv
rtl/common/ram_1rw.sv

rtl/if/if_next_addr.sv
rtl/if/if_addr_decoder.sv
rtl/if/if_request_ctrl.sv
rtl/if/if_icache.sv
rtl/if/if_prefetch_fifo.sv
rtl/if/if_aligner.sv
rtl/if/if_rvc_expander.sv
rtl/if/if_stage.sv

rtl/id/id_fp_decoder.sv
rtl/id/id_decoder.sv
rtl/id/id_exception.sv
rtl/id/id_imm_gen.sv
rtl/id/id_regfile.sv
rtl/id/id_fwd_mux.sv
rtl/id/id_hazard_unit.sv
rtl/id/id_stage.sv

rtl/ex/fpu/fpu_normalizer.sv
rtl/ex/fpu/fpu_unpack.sv
rtl/ex/fpu/fpu_round.sv
rtl/ex/fpu/fpu_pipe.sv
rtl/ex/fpu/fpu_mul_add.sv
rtl/ex/fpu/fpu_div_sqrt.sv
rtl/ex/fpu/fpu_simple.sv
rtl/ex/fpu/fpu_to_int.sv
rtl/ex/fpu/fpu_from_int.sv
rtl/ex/fpu/ex_fpu.sv
rtl/ex/ex_alu.sv
rtl/ex/ex_branch_unit.sv
rtl/ex/ex_multiplier.sv
rtl/ex/ex_divider.sv
rtl/ex/ex_stage.sv

rtl/mem/lsu_split.sv
rtl/mem/lsu_request_fsm.sv
rtl/mem/lsu_amo_alu.sv
rtl/mem/lsu_load_align.sv
rtl/mem/lsu.sv
rtl/mem/mem_stage.sv

rtl/wb/csr_file.sv
rtl/wb/trap_unit.sv
rtl/wb/wb_stage.sv

rtl/ctrl/pipeline_ctrl.sv
rtl/irq/clic.sv
rtl/irq/mtimer.sv

rtl/memories/tcm_ram.sv
rtl/memories/boot_rom.sv
rtl/memories/itcm.sv
rtl/memories/dtcm.sv
rtl/bus/data_demux.sv
rtl/bus/obi_to_ahb.sv

rtl/top/rv_rt_core.sv
rtl/top/rv_rt_top.sv
