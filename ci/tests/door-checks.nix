# THE DOOR CHECKS — every published door catches its own
# violations.
#
# A native closed formal (`{ condition, produce, ... }:`) aborts UNCATCHABLY on an unknown or a
# missing argument — not even `builtins.tryEval` sees it, which is ADR-0025 item 1's named defect.
# The doors below are built through gen-prelude's `door`, so the same violations are NAMED and
# CATCHABLE.
#
# ★ AFTER P2 THE FAMILY SPLITS THREE WAYS. The OPTIONS of `mkProduction` and `dispatch` are a closed set
# of their own, first in the call, so an unknown option is refused. `dispatch`'s six operands and
# `override`'s two rules are RECORD doors — required fields, R5's stated price that the record is
# OPEN, so an extra field is admitted, never refused. `mkProduction`'s `condition`/`produce` and `chain`'s
# `extract` are POSITIONAL: their arity is structural, and they carry no field check.
#
# ONE NAMED EXCEPTION to "an extra field is admitted, never
# refused": `dispatch`'s operand record is guarded against its own options step (`optionsStep`), so
# a field that collides with one of `exclusive`/`extract`/`combine` is refused by name rather than
# silently admitted and ignored (cells G10/G10-ctl below). Every other extra field keeps R5's width
# subtyping unchanged.
#
# WHICH refusal fired is a claim about the message and `tryEval` yields only `success`; the byte
# goldens naming each door (R6) live in `ci/tests-error.nix`'s `flake.testsError.door-checks`.
{ genDispatch, ... }:
let
  modes = import ./_modes.nix;
  inherit (genDispatch)
    mkProduction
    dispatch
    chain
    override
    ;

  # `success == false` pins catchability, not the message — the byte goldens are the message's own
  # test. Forced with `deepSeq null` so a lazily-returned attrset's unread check still runs.
  refusesCatchably = e: !(builtins.tryEval (builtins.deepSeq e null)).success;
  answers = e: (builtins.tryEval (builtins.deepSeq e null)).success;

  validRule = mkProduction { } { } (_id: _ctx: [ ]);
  operands = {
    rules = [ ];
    id = null;
    context = { };
    match =
      _cond: _id: _ctx:
      true;
    classify = _a: "g";
    groupOrder = [ "g" ];
  };
in
{
  flake.tests.door-checks = {
    # ★ LIVE CONTROL FOR THE WHOLE SUITE, first: `tryEval` catches an ORDINARY throw, and a
    # non-throwing value answers. Without this, every `refusesCatchably` cell below is equally
    # consistent with a broken helper that reads `false` no matter what it is handed.
    test-control-tryeval-catches-an-ordinary-throw = {
      expr = refusesCatchably (throw "control probe, not this suite's subject");
      expected = true;
    };
    test-control-tryeval-answers-a-non-throwing-value = {
      expr = answers 1;
      expected = true;
    };

    # mkProduction — options door, then positional `condition` and `produce`.
    test-mkproduction-unknown-option-refused-catchably = {
      expr = refusesCatchably (mkProduction {
        zzqran7f = 1;
      });
      expected = true;
    };
    # PARITY (gating): `dispatch` publishes its operand record AS DATA,
    # `__contract.next`, and the nest, read without application, equals the contract the applied
    # step answers with.
    test-dispatch-publishes-its-operand-step-as-next = {
      expr = (dispatch.__contract.next or null) == (dispatch { }).__contract;
      expected = true;
    };
    test-mkproduction-valid-call-is-unchanged = {
      expr = {
        inherit (validRule)
          condition
          priority
          overrides
          group
          produces
          ;
        hasProduce = builtins.isFunction validRule.produce;
      };
      expected = {
        condition = { };
        priority = 0;
        overrides = [ ];
        group = null;
        produces = null;
        hasProduce = true;
      };
    };
    # G3: a non-default option reaches the partially applied door, and it is the option's value, not
    # the default's.
    test-mkproduction-partial-application-carries-a-non-default-option = {
      expr =
        let
          f0 = mkProduction { };
          f1 = mkProduction { priority = 5; };
        in
        {
          agrees =
            (f1 { } (_id: _ctx: [ ])).priority == (mkProduction { priority = 5; } { } (_id: _ctx: [ ]))
            .priority;
          differs = (f1 { } (_id: _ctx: [ ])).priority != (f0 { } (_id: _ctx: [ ])).priority;
        };
      expected = {
        agrees = true;
        differs = true;
      };
    };
    # D3: the options are published as data, and the map is the native formals the door stands for.
    test-mkproduction-options-published-as-data = {
      expr =
        mkProduction.__functionArgs == builtins.functionArgs (
          {
            nac ? null,
            identity ? null,
            priority ? 0,
            overrides ? [ ],
            group ? null,
            produces ? null,
          }:
          null
        );
      expected = true;
    };

    # dispatch — options door, then one open record of operands (R7 (a)).
    test-dispatch-missing-operand-refused-catchably = {
      expr = refusesCatchably (dispatch { } (builtins.removeAttrs operands [ "groupOrder" ]));
      expected = true;
    };
    test-dispatch-unknown-option-refused-catchably = {
      expr = refusesCatchably (dispatch {
        zzqran7f = 1;
      });
      expected = true;
    };
    # R5's stated price: an extra field on a record door is ADMITTED, not refused.
    test-dispatch-extra-field-on-the-operand-record-is-admitted = {
      expr = answers (dispatch { } (operands // { zzqran7f = 1; }));
      expected = true;
    };
    # G10: an option of `dispatch`'s own OPTIONS step
    # (exclusive/extract/combine), given on the operand record instead, is refused by name rather
    # than silently admitted and ignored — the witness this landing closes.
    test-dispatch-misplaced-option-on-the-operand-record-refused-catchably = {
      expr = refusesCatchably (dispatch { } (operands // { exclusive = true; }));
      expected = true;
    };
    # G10-ctl: the SAME guarded door still admits a field that is neither required nor a sibling
    # option (the cell above, `zzqran7f`, doubles as this control).
    test-dispatch-valid-call-is-unchanged = {
      expr = dispatch { } operands;
      expected = {
        actions = { };
        orderedGroups = [ ];
        context = { };
      };
    };
    # G3: a non-default `combine` reaches the partially applied door.
    test-dispatch-partial-application-carries-a-non-default-option = {
      expr =
        let
          opts = {
            combine = ctx: _delta: ctx // { marked = true; };
          }
          // modes.once;
          f0 = dispatch { };
          f1 = dispatch opts;
        in
        {
          agrees = (f1 operands).context == (dispatch opts operands).context;
          differs = (f1 operands).context != (f0 operands).context;
        };
      expected = {
        agrees = true;
        differs = true;
      };
    };
    # A call that passes facts on (`combine`) says how a group runs, or `dispatch opts` refuses before it
    # is given a rule. Giving both modes is refused too. Without `combine` no fact passes, so no choice
    # is owed and a mode changes nothing. The messages are pinned in `ci/tests-error.nix`.
    test-dispatch-mode-is-owed-exactly-when-facts-pass-on =
      let
        combine = ctx: _delta: ctx;
        formed = opts: !(refusesCatchably (dispatch opts));
      in
      {
        expr = {
          neither = formed { inherit combine; };
          onceFalse = formed {
            inherit combine;
            ${modes.names.once} = false;
          };
          both = formed ({ inherit combine; } // modes.once // modes.closing (step: step));
          iterateTrue = formed ({ inherit combine; } // modes.closing true);
          onceText = formed {
            inherit combine;
            ${modes.names.once} = "yes";
          };
          onceNull = formed {
            inherit combine;
            ${modes.names.once} = null;
          };
          functor = formed ({ inherit combine; } // modes.closing { __functor = _: step: step; });
          once = formed ({ inherit combine; } // modes.once);
          repeated = formed ({ inherit combine; } // modes.closing (step: step));
          withoutCombine = map (mode: dispatch mode operands == dispatch { } operands) [
            modes.once
            (modes.closing (step: step))
          ];
        };
        expected = {
          neither = false;
          onceFalse = false;
          both = false;
          iterateTrue = false;
          onceText = false;
          onceNull = false;
          functor = true;
          once = true;
          repeated = true;
          withoutCombine = [
            true
            true
          ];
        };
      };
    test-dispatch-contracts-published-as-data = {
      expr = [
        (
          dispatch.__functionArgs == builtins.functionArgs (
            {
              exclusive ? false,
              unique ? false,
              extract ? null,
              combine ? null,
            }:
            null
          )
          // {
            ${modes.names.repeat} = true;
            ${modes.names.once} = true;
          }
        )
        dispatch.__contract.optional
        (
          (dispatch { }).__functionArgs == builtins.functionArgs (
            {
              rules,
              id,
              context,
              match,
              classify,
              groupOrder,
              ...
            }:
            null
          )
        )
      ];
      expected = [
        true
        [
          "exclusive"
          "unique"
          "extract"
          "combine"
          modes.names.repeat
          modes.names.once
        ]
        true
      ];
    };

    # override — one open record of two rules (R7 (b)).
    test-override-missing-rule-refused-catchably = {
      expr = refusesCatchably (override {
        original = validRule;
      });
      expected = true;
    };
    test-override-publishes-its-fields = {
      expr = override.__functionArgs == builtins.functionArgs ({ original, replacement, ... }: null);
      expected = true;
    };

    # chain — positional, `extract` first.
    test-chain-valid-call-is-unchanged = {
      expr = (chain (_actions: { }) validRule validRule).identity;
      expected = null;
    };
  };
}
