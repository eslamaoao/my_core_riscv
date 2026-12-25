// -----------------------------------------------------------------------------
// File   : rv_rt_env_cfg.svh
// Owner  : Eslam Ashraf
// Brief  : Everything that the components of the environment share
// -----------------------------------------------------------------------------

class rv_rt_env_cfg extends uvm_object;
  `uvm_object_utils(rv_rt_env_cfg)

  // The way to the design. The testbench top sets these.
  virtual clk_rst_if clk_rst;
  virtual apb_if     apb;
  dut_access         dut;

  // The world outside the core
  rv_rt_chip         chip;

  // Settings of the core that the page must know, for example "mulLat=2"
  string             model_options = "";

  // Somebody watches in the browser (dv/live)
  bit                live = 0;

  // 0 = do not compare with the page. For tests that do something the page can not follow.
  bit                compare = 1;

  function new(string name = "rv_rt_env_cfg");
    super.new(name);
    chip = rv_rt_chip::type_id::create("chip");
  endfunction
endclass
