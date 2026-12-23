# Veryl issues found while porting FlooNoC

Veryl version: `veryl 0.22.0-nightly (c8aa1f2 2026-10-27)`.

## 1. Member access on a value whose type is a type parameter is rejected

SystemVerilog modules in FlooNoC, common_cells and axi take struct types as `parameter type x_t = logic` and read members of values of that type (`data_i.hdr.last`, `slv_req_i.aw.id`). Veryl resolves members against the default type, so with the original default `logic` it reports `unknown_member`.

```veryl
module m #(
    param flit_t: type = logic,
) (
    d: input  flit_t,
    o: output logic ,
) {
    assign o = d.hdr.last; // error: "d" doesn't have member "hdr"
}
```

Workaround: the default of such a type parameter is changed from `logic` to a struct with the needed members, declared in a port-only package (`axi_default_pkg`, `cc_default_pkg`, `floo_default_router_pkg`, `floo_default_chimney_pkg`, `floo_default_ni_pkg`). Every instance in the port overrides these parameters, so the default is never used in elaboration, but the emitted SV has a different default than the original.

## 2. A generic struct in a package cannot be specialized with module-local types

```veryl
package p {
    struct aw_t::<addr_t: type> { addr: addr_t }
}
module m #( param AW: u32 = 32 ) {
    type addr_t = logic<AW>;
    type my_aw_t = p::aw_t::<addr_t>; // error: cyclic_type_dependency between "p" and "m"
}
```

This would have been the natural replacement for the `AXI_TYPEDEF_*` and `FLOO_TYPEDEF_*` macros. Workaround: the macros are expanded by hand into local `struct` declarations.

## 3. `veryl check` fails on warnings only

`veryl check` exits with status 1 and prints `veryl check failed` when there are only warnings. Some warnings cannot be avoided without changing the original types, e.g. `mixed_struct_union_member` on `floo_pkg::route_cfg_t` (an `int unsigned` member next to a `logic` enum member) and `axi_pkg::xbar_rule_64_t`.

The remaining warnings after the port are `mismatch_assignment` (119), `unassign_variable` (57), `mixed_struct_union_member` (21), `invalid_logical_operand` (7) and `unused_variable` (5). There are no errors. Several of the warning kinds are false positives, see 15 to 17.

## 4. `#[cond_type(...)]` changes behaviour

```veryl
always_comb {
    o = 0;
    #[cond_type(unique)]
    case s {
        0: {
            if a {
                o = 1;
            } else if b {
                o = 0;
            }
        }
        1: o = 1;
    }
}
```

With the default `emit_cond_type = false`, the last case item is emitted as `default:` and the attribute also reaches the nested `if`, so `else if (b)` is emitted as `else`. With `emit_cond_type = true`, the nested `if` is emitted as `unique if` without a final `else`. Workaround: no `#[cond_type]` anywhere. Every `unique case`, `unique casez` and `priority` of the original is emitted as a plain `case`.

## 5. Width and range checks run at default parameters and reject what SystemVerilog accepts

`zero_size`, `exceed_limit` and `invalid_select` are evaluated with the default parameters of every module and through every instance chain. `logic [W-1:0]` with `W = 0` is legal SystemVerilog (two bits), and PULP IPs use `0` and `'0` as placeholder defaults.

```veryl
module m #(
    param W: u32 = 0,
) {
    var x: logic<W>; // error: zero_size
}
```

Workarounds:
- Placeholder defaults of integer and `axi_cfg_t` parameters were changed to non-zero values. Every instance overrides them.
- Where a real configuration reaches width 0 (for example `NoRules = 0` in `cc_addr_decode` from `floo_synth_nw_chimney`, or `MaxAtomicTxns = 0` in the wide `floo_meta_buffer`), the width is written as `cc_pkg::iomsb(W) + 1`. This gives one element where SystemVerilog gives two, only in configurations where the vector is not read.

## 6. The combinational loop detector does not fold a constant parameter in `&`

```veryl
module child #(
    param FallThrough: bit = 1'b0,
) (
    push_i : input  logic,
    empty_o: output logic,
) {
    assign empty_o = ~(FallThrough & push_i);
}
module parent {
    var push : logic;
    var empty: logic;
    assign push = empty;
    inst u: child #(FallThrough: 1'b0) (push_i: push, empty_o: empty); // error: combinational_loop
}
```

Workaround in `cc_fifo`: `~(if FallThrough ? push_i : 1'b0)`.

## 7. Instance arrays are ascending

`inst u: m [N] (...)` is emitted as `m u [N] (...)`, i.e. `[0:N-1]`. Connected to a packed vector, element `u[0]` receives the MSB, while the SystemVerilog original `u [N-1:0]` gives `u[0]` the LSB. A descending instance array cannot be declared. Workaround: generate `for` loops, which changes the hierarchy from `u[i]` to `u[i].u`.

## 8. No ascending or offset packed ranges

Ranges such as `[AxiW:AxiAr]` (`[1:2]`) or `[WideB:NarrowB]` (`[6:4]`) cannot be declared. In the chimneys these arrays are re-indexed from 0. Unpacked arrays are always `[0:N-1]`, so `axi_id_serialize`'s `IdMap [iomsb(N):0][0:1]` became `[N][2]`; a positional literal passed to it would be reversed.

## 9. A struct constructor on a type parameter ignores the default type

```veryl
module m #(
    param meta_t: type = pkg::meta_t,
) (
    i: input  logic<4>,
    o: output meta_t  ,
) {
    assign o = meta_t'{id: i, last: 1'b0}; // error: "meta_t" doesn't have member "id"
}
```

`o.id` works. Workaround: field-by-field assignment.

## 10. A parameter must have a default

SystemVerilog `parameter addr_rule_t [N-1:0] Sam` has none; Veryl reports `missing_default_argument`. `Sam` now defaults to `'0`.

## 11. `_` is rejected on an input port

`.port()` on an input is legal SystemVerilog, but `port: _` gives `anonymous_identifier_usage`. Workaround: leave the port out under `#[allow(missing_port)]`; the emitted SV leaves it unconnected as before.

## 12. `case` with package-constant items is emitted as `case (...) inside`

For example `case burst { axi_pkg::BURST_INCR: ... }`. This matches the same values as `case` unless the selector holds X or Z.

## 13. `assign` is emitted as `always_comb`

When one part of a packed array is driven by `assign` and another part by an instance output (for example `data[n][0]` and `data[n][c+1]` in `floo_cut`), the emitted SV drives one variable from an `always_comb` and from a port. IEEE 1800 forbids other drivers of an `always_comb` target; some tools warn or error.

## 14. Analysis stops at the first `undefined_identifier`

While any module is missing, the later passes (widths, members, warnings) do not run, so a partially ported project shows far fewer diagnostics than the finished one.

## 15. False `unassign_variable`

An output or variable whose members are driven only through instance output connections or member-wise assigns is reported as unassigned, e.g. `data_o: floo_req_o.req` plus `assign floo_req_o.ready = ...`. So are signals driven only in a generate branch not taken under the default parameters.

## 16. False `mismatch_assignment` between `logic` and `bit`

A comparison is typed `logic<1>`, so `return a == b;` in a function returning `bit` warns. Members of a struct-typed parameter read as `logic` (`ChimneyCfg.MaxTxnsPerId` as `logic<32>`), so passing them to a `u32` parameter warns.

## 17. False `uncovered_branch`

`route_output[East] = 1` in `floo_route_xymask` is reported as causing a latch, although the whole vector is assigned `'0` first.

## 18. Smaller items

- `for i: u32 in 0..N` is a syntax error in statements; only `for i in 0..N` parses, and the loop variable becomes `int`.
- Identifiers beginning with `__` are reserved. The unused `__axi_narrow_*` / `__axi_wide_*` types of `FLOO_TYPEDEF_NW_CHAN_ALL` are written as `r#__axi_...` in `floo_synth_params_pkg` and left out inside modules.
- An unlabeled `else` generate branch gets the label of its `if`, and labelling both branches `genblk2` is rejected as a duplicate.
- `veryl check <file>` and `veryl fmt <file>` fail with `InvalidSourceLocation` when the source directory is a symbolic link, because the path is canonicalized.

## Simulator: a width computed through a function with a `$error` arm is silently wrong

Found during the Verilator comparison. `get_axi_chan_width` and `get_nw_chan_width` end their `case` with `default: $error("Invalid AXI channel");`. The native simulator cannot evaluate such a call at elaboration, and through `get_max_axi_payload_bits` the failure turns into a wrong value with no diagnostic: `floo_req_payload_t` became 1 bit instead of 75, so `floo_req_generic_flit_t` was 20 bits instead of 94. Types that use the rsvd widths directly (`floo_axi_aw_flit_t`, `floo_req_t`) fail with `undetermined_width`. The emitted SV is correct (Verilator gives 96 bits for `floo_req_t`).

```veryl
package pkg {
    enum ch_e: logic<2> {
        A = 2'd0,
        B = 2'd1,
    }
    function width_err (ch: input ch_e) -> u32 {
        case ch {
            ch_e::A: return 10;
            ch_e::B: return 20;
            default: $error("bad");
        }
    }
    function max_err () -> u32 {
        var m: u32;
        m = 0;
        for i in 0..2 {
            if width_err(i as ch_e) >: m {
                m = width_err(i as ch_e);
            }
        }
        return m + 1;
    }
    type max_t = logic<max_err()>;
}
```

`$bits(pkg::max_t)` is 1 on the native simulator; it should be 21. Workaround in this port: both `default` arms are `return 0;`.

## Simulator: writes to and reads from a multi-dimensional packed array of structs are wrong

Found during the Verilator comparison of `floo_synth_axi_router`. The ported SV matches the original bit for bit on Verilator, but on the native simulator `floo_router`'s `masked_data` (`flit_t<NumOutput, NumVirtChannels, NumInput>`) stays almost all zero, so every forwarded flit loses its payload. All three backends (interpret, cranelift, cc) behave the same. A one-dimensional struct array and a multi-dimensional `logic` array are fine.

```veryl
package upkg {
    struct s_t {
        hdr : logic<8>,
        body: logic<8>,
    }
}

#[test(t_min)]
module t_min {
    var a: upkg::s_t<2, 3>;
    var b: logic<2, 3, 16>;
    initial {
        a       = '0;
        b       = '0;
        a[1][2] = 16'h1222;
        b[1][2] = 16'h1222;
        $display("struct a=%h a[1][2]=%h", a, a[1][2]);
        $display("logic  b=%h b[1][2]=%h", b, b[1][2]);
        $finish();
    }
}
```

The native simulator prints `struct a=000000000000000000000000 a[1][2]=000000000000`; `a` should be `122200000000000000000000` and `a[1][2]` should be `1222`, as Verilator prints for the emitted SV. `$bits(a[1][2])` is 16, but the element read shows 48 bits. No workaround in this port; the router cannot be verified on the native simulator until this is fixed.
