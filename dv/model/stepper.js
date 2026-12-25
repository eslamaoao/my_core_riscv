// -----------------------------------------------------------------------------
// File   : stepper.js
// Owner  : Eslam Ashraf
// Brief  : One clock cycle of the page's model, while UVM plays the world outside
// -----------------------------------------------------------------------------
// The page has fixed numbers for the bus, for example 2 waiting cycles for the SRAM. In the
// UVM environment every transfer can be different. This file puts the choice of UVM into the
// model, just before and after the cycle. The model of the core itself is not touched.
//
// Node.js uses it for the scoreboard, and the browser uses it for the live view. So both
// always show the same.
//
// What can happen in a cycle:
//
//   irq     list of interrupt lines that go up
//   waits   waiting cycles of the bus transfer that is accepted now, or -1
//   error   the bus answers this transfer with an error
//   flash   cycles until the next word of a line from the flash, or 0
//   flip    {address, bits}: 1 or 2 bits of a word in ITCM or DTCM turn around, or null
//   sw      new value of the switches, or null
// -----------------------------------------------------------------------------

(function (exports) {
  const ON_THE_BUS = ['SRAM', 'PERIPH', 'FLASH'];

  class Stepper {
    constructor(sim) {
      this.sim   = sim;
      this.waits = 0;                                               // of the last transfer
    }

    step({irq, waits, error, flash, flip, sw}) {
      const {sim} = this;
      const c     = sim.s.cycle;

      for (const id of irq) sim.events.push({t: 'irq', id, c});
      if (flip)        sim.events.push({t: 'ecc', a: flip.address, n: flip.bits, c});
      if (sw !== null) sim.events.push({t: 'sw', v: sw, c});
      if (waits >= 0)  sim.cfg.sramWait = sim.cfg.periphWait = sim.cfg.flashDataWait = waits;
      if (flash > 0)   sim.cfg.flashWord = flash;

      const now = sim.step();

      if (waits >= 0) {
        const access = sim.s.dp;
        if (now.data_gnt && ON_THE_BUS.includes(now.L.region)) {
          this.waits = waits;
          if (error) access.err = 1;
        } else if (access) {
          // Some stores need two transfers on the bus. The page counts them as one access, in
          // which both take the same time. This is the second one, and it takes its own time.
          access.left += waits - this.waits;
        }
      }
      return now;
    }
  }

  exports.Stepper = Stepper;
})(typeof module === 'undefined' ? (globalThis.stepper = {}) : module.exports);
