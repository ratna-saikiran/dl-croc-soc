// Copyright 2024 ETH Zurich and University of Bologna.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
//
// Authors:
// - Philippe Sauter <phsauter@iis.ee.ethz.ch>

`include "obi/typedef.svh"

package user_pkg;

  //////////////////
  // User Manager //
  //////////////////

  // None


  ///////////////////////
  // User Subordinates //
  ///////////////////////

  // The base address of the user domain can be retrived from `croc_pkg::UserBaseAddr`
  // Recommended: place subordinates at 4KB boundaries (32'hXXXX_X000)

  /// Enum with user domain demultiplexer subordinate idxs
  typedef enum bit [4:0]  {
    UserError  = 0,
    UserDesign = 1,
    UserCoral  = 2
  } user_demux_outputs_e;

  // Coral NPU local window ("highmem" map: ITCM 0x0, DTCM 0x10_0000, CSR 0x20_0000)
  localparam bit [31:0] CoralNpuBaseAddr = croc_pkg::UserBaseAddr + 32'h0100_0000;
  localparam bit [31:0] CoralNpuSize     = 32'h0040_0000;

  /// Address rules given to user domain demultiplexer (see croc_pkg.sv for examples)
  localparam croc_pkg::addr_map_rule_t [1:0] UserAddrMap = '{
    '{
      idx:        UserCoral,
      start_addr: CoralNpuBaseAddr,
      end_addr:   CoralNpuBaseAddr + CoralNpuSize
    },
    '{
      idx:        UserDesign,
      start_addr: croc_pkg::UserBaseAddr,
      end_addr:   croc_pkg::UserBaseAddr + 32'h0100_0000
    }
  };
  // All addresses outside the defined address rules go to the error subordinate

  // +1 for additional OBI error
  localparam int unsigned NumDemuxSbr = $size(UserAddrMap) + 1;

endpackage
