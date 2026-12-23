# FlooNoC in Veryl

- [pulp-platform/FlooNoC@c48b6456079b634ccce94231f619bf5990d18331](https://github.com/pulp-platform/FlooNoC/tree/c48b6456079b634ccce94231f619bf5990d18331)

The modules from common_cells, axi, axi_riscv_atomics and tech_cells_generic are submodules in `deps`. Clone with `git clone --recursive`.

## Verification

`floo_synth_axi_router` matches the original for 100,000 cycles of random traffic. The other modules are only checked to compile.

`verify/run.sh` runs the original on Verilator to record a trace, then runs `veryl test` against it. Set `UPSTREAM` to a directory that holds the original FlooNoC, common_cells, axi, axi_riscv_atomics and tech_cells_generic. `veryl test` alone fails until the trace is recorded.

## License

Solderpad Hardware License 0.51, the same as the original hardware sources. See [LICENSE-SHL](LICENSE-SHL).
