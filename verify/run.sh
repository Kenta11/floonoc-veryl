#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
U=${UPSTREAM:?set UPSTREAM to the directory that holds the original repositories}
VERYL=${VERYL:-veryl}
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
TOP=${TOP:-axi_router}
CYCLES=100000
TEST=src/verify/test_floo_synth_$TOP.veryl
mkdir -p verify/vectors target/orig
cp "$TEST" target/orig/test.bak
trap 'cp target/orig/test.bak "$TEST"' EXIT
sed -i "s/const SEED: bit<32> = 32'd[0-9]*;/const SEED: bit<32> = 32'd$SEED;/" "$TEST"
"$VERYL" build > target/orig/veryl_build.log 2>&1 || true
mapfile -t ported < <(grep -E '/(cc_pkg|axi_pkg|floo_pkg|floo_alu|floo_synth_params_pkg|floo_link_src|floo_[a-z_]*_traffic)\.sv$' floonoc.f)
rm -rf target/orig/obj
"$VERILATOR" --binary -j 1 -Wno-fatal -Wno-PINNOTFOUND --no-assert --x-assign 0 --x-initial 0 +define+SEED="$SEED" --top-module tb_$TOP -Mdir target/orig/obj -o tb \
    +incdir+"$U/common_cells/include" +incdir+"$U/axi/include" +incdir+"$U/FlooNoC/hw/include" \
    -y "$U/FlooNoC/hw" -y "$U/FlooNoC/hw/synth" -y "$U/common_cells/src" -y "$U/axi/src" -y "$U/axi_riscv_atomics/src" -y "$U/tech_cells_generic/src/rtl" \
    "$U/common_cells/src/cc_pkg.sv" "$U/axi/src/axi_pkg.sv" "$U/FlooNoC/hw/floo_pkg.sv" "$U/FlooNoC/hw/synth/floo_synth_params_pkg.sv" \
    "${ported[@]}" verify/tb_$TOP.sv > target/orig/build.log 2>&1 || { grep -E "%Error" target/orig/build.log | head -20; exit 1; }
target/orig/obj/tb +cycles="$CYCLES" > target/orig/run.log
"$VERYL" test --no-capture --test test_floo_synth_$TOP ${VERYL_ARGS:-}
