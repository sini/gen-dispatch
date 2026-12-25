# THE SECOND TEST OUTPUT — cells whose subject is an ERROR.
#
# `gen-harness.lib.mkCi` builds `checks.default` from an asserter that forces every `t.expr` over
# `config.flake.tests` and nothing else, so a cell whose `expr` ABORTS crashes that gate rather than
# failing it. A cell asserting a refusal's TYPE and MESSAGE is exactly such a cell, so it lives on
# `flake.testsError`, entered through `extraModules` in `ci/flake.nix` (outside `testModules`), the
# same split gen-graph, gen-scope, gen-merge, gen-link, gen-resolve and gen-memo carry.
#
#   nix-unit --flake ./ci#tests        # the suite
#   nix-unit --flake ./ci#testsError   # these cells
#
# `msg` is a POSIX ERE, not a literal.
{
  genDispatch,
  genAlgebra,
  genScope,
  prelude,
  ...
}:
let
  # the programs and the plain iterator the `iterate` cells run (`ci/tests/_close-programs.nix`)
  close = import ./tests/_close-programs.nix { inherit genDispatch genScope; };
  closeRun =
    opts: order: rs:
    close.closedWith close.bare opts order (map close.mk rs) (close.start [ "a" ]);
  # the message's tail, shared by the four refusals raised while a group closes
  closing =
    rule: group: what:
    exactly "gen-dispatch: rule \"${rule}\" in group \"${group}\": ${what} while the group was closing, so the answer would depend on which rule fired first; put the rule in a later group, or solve the rules together with gen-program";
  inherit (genDispatch)
    mkProduction
    fromFunction
    fromFunctionMatch
    dispatch
    chain
    deriveGroup
    ;
  fx = genDispatch.mkActions {
    structural = [ "spawn" ];
    resolution = [
      "edge"
      "drop"
    ];
  };

  # The message, pinned to the byte, in gen-prelude's own goldens' style
  # (`gen-prelude/ci/tests/door.nix`): `escapeRegex` neutralises metacharacters so the pattern reads
  # as the text as written, anchored at both ends against `expectedError.msg`'s SEARCH semantics.
  exactly = msg: "^" + prelude.escapeRegex msg + "$";
  # gen-prelude's refusal text, composed with this library's own literal door, field and accepted
  # set: every assertion kept, none of gen-prelude's wording copied.
  inherit (prelude) refusals;

  # `produce : id -> ctx -> [ action ]`: a result that is not a list is refused by name where the
  # group's actions are read (the tail is the same at every site).
  notAList =
    who:
    exactly "gen-dispatch: rule ${who} produced a set, not a list of actions (produce : id -> ctx -> [ action ]; return one action as [ action ])";
  structural =
    rules:
    (dispatch { } {
      inherit rules;
      id = null;
      context = {
        host = 1;
      };
      match = fromFunctionMatch;
      inherit (fx) classify;
      groupOrder = [ "structural" ];
    }).actions.structural;
  oneAction = kind: fx.spawn { inherit kind; };
in
{
  flake.testsError.declared = {
    # `deriveGroup` is the DEFINITION-TIME stratum authority, so a typo in a ONE-kind `produces`
    # refuses when the derived rule is forced to WHNF — `seq`, never `deepSeq` and never a read of
    # `.group`. With one kind, `unique` never compares its element, so the classification is only
    # forced if `deriveGroup` forces it; the refusal is `classifyKind`'s own named throw.
    test-deriveGroup-single-unknown-kind-refuses-at-definition = {
      expr = builtins.seq (deriveGroup fx.groupOfKind (
        mkProduction {
          produces = [ "bogus" ];
          identity = "typo";
        } { } (_: _: [ ])
      )) true;
      expectedError = {
        type = "ThrownError";
        msg = "gen-dispatch: unknown action tag 'bogus'";
      };
    };
  };

  # `unique`: two rules surviving the exclusive filter refuse by NAME — the group and
  # both identities — when the group's actions are read.
  flake.testsError.conflict = {
    test-unique-two-survivors-refused-by-name = {
      expr =
        (dispatch
          {
            exclusive = true;
            unique = true;
          }
          {
            rules = map (v: mkProduction { identity = v; } { } (_id: _ctx: [ (fx.spawn { inherit v; }) ])) [
              "hem-a"
              "hem-b"
            ];
            id = null;
            context = { };
            match =
              _cond: _id: _ctx:
              true;
            inherit (fx) classify;
            groupOrder = [ "structural" ];
          }
        ).actions.structural;
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch: unique dispatch of group \"structural\" has 2 surviving rules: hem-a, hem-b";
      };
    };
  };

  flake.testsError.single-effect = {
    # undeclared path: `classify` would have read the result, and aborted uncatchably
    test-fromFunction-single-action-refused-by-name = {
      expr = structural [ (fromFunction ({ host, ... }: oneAction "a")) ];
      expectedError = {
        type = "ThrownError";
        msg = notAList "\"anonymous\" in group \"structural\"";
      };
    };

    # declared path: `classify` never runs, so this refusal is the only one
    test-declared-single-action-refused-by-name = {
      expr = structural [
        (mkProduction {
          identity = "decl";
          produces = [ "spawn" ];
        } { host = false; } (_: _: oneAction "d"))
      ];
      expectedError = {
        type = "ThrownError";
        msg = notAList "\"decl\" in group \"structural\"";
      };
    };

    # `chain` concatenates its arms inside its own `produce`, before dispatch sees a result
    test-chain-arm-single-action-refused-by-name = {
      expr = structural [
        (chain (_: { }) (mkProduction { identity = "ca"; } { host = false; } (_: _: oneAction "ca")) (
          mkProduction { identity = "cb"; } { host = false; } (_: _: [ (oneAction "cb") ])
        ))
      ];
      expectedError = {
        type = "ThrownError";
        msg = notAList "\"ca\" (chain arm A)";
      };
    };
  };

  # ── THE DOOR BYTES — R6's naming, pinned per door.
  # `ci/tests/door-checks.nix` pins that each door's violations are CATCHABLE; a boolean cannot see
  # WHICH refusal fired, so WHICH is pinned here. After P2 the options are a closed set of their own,
  # first (`mkProduction`, `dispatch`); `dispatch`'s operands and `override`'s two rules are open record
  # doors, so each carries a missing-field golden and no unknown-field one (R5's admitted case).
  # `mkProduction`'s `condition`/`produce` and `chain`'s `extract` are positional: their arity is
  # structural, so they have no field to be missing.
  flake.testsError.door-checks = {
    test-mkproduction-unknown-option-message = {
      expr = mkProduction { zzqran7f = 1; };
      expectedError = {
        type = "ThrownError";
        msg = exactly (
          refusals.unknownOption "gen-dispatch.mkProduction" [
            "nac"
            "identity"
            "priority"
            "overrides"
            "group"
            "produces"
          ] "zzqran7f"
        );
      };
    };

    test-dispatch-missing-operand-message = {
      expr = dispatch { } {
        rules = [ ];
        id = null;
        context = { };
        match =
          _cond: _id: _ctx:
          true;
        classify = _a: "g";
      };
      expectedError = {
        type = "ThrownError";
        msg = exactly (
          refusals.missingField "gen-dispatch.dispatch" [
            "rules"
            "id"
            "context"
            "match"
            "classify"
            "groupOrder"
          ] "groupOrder"
        );
      };
    };
    test-dispatch-unknown-option-message = {
      expr = dispatch { zzqran7f = 1; };
      expectedError = {
        type = "ThrownError";
        msg = exactly (
          refusals.unknownOption "gen-dispatch.dispatch" [
            "exclusive"
            "unique"
            "extract"
            "combine"
            close.names.repeat
            close.names.once
          ] "zzqran7f"
        );
      };
    };
    # An operand placed in the options position, the old one-record call shape, is refused by name
    # at the options application.
    test-dispatch-old-one-record-shape-message = {
      expr = dispatch {
        rules = [ ];
        exclusive = true;
      };
      expectedError = {
        type = "ThrownError";
        msg = exactly (
          refusals.unknownOption "gen-dispatch.dispatch" [
            "exclusive"
            "unique"
            "extract"
            "combine"
            close.names.repeat
            close.names.once
          ] "rules"
        );
      };
    };

    # A call that passes facts on says how a group runs. Refused at the options, both ways round.
    test-dispatch-combine-without-a-mode-message = {
      expr = dispatch close.threaded;
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch.dispatch: `combine` passes facts on, so the call must say how a group runs: `${close.names.repeat} = <iterator>` repeats each group until nothing new appears, `${close.names.once} = true` fires each group once and misses a fact that its own group or a later one writes";
      };
    };
    test-dispatch-both-modes-message = {
      expr = dispatch (close.threaded // close.once // close.closing close.bare);
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch.dispatch: `${close.names.repeat}` and `${close.names.once}` are the two answers to one question, how a group runs; give one";
      };
    };

    # `iterate = true` is the slip beside `once = true`; it stopped the evaluation uncatchably.
    test-dispatch-iterate-that-is-no-function-message = {
      expr = dispatch (close.threaded // close.closing true);
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch.dispatch: `${close.names.repeat}` is a bool, not an iterator (step: from: <context>); to fire each group once, say `${close.names.once} = true`";
      };
    };
    test-dispatch-once-that-is-no-boolean-message = {
      expr = dispatch (close.threaded // { ${close.names.once} = "yes"; });
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch.dispatch: `${close.names.once}` is a string, not a boolean";
      };
    };

    # `iterate`: each refusal names the rule, its group, what changed, and the remedy.
    test-close-message-a-nac-its-own-group-answers = {
      expr =
        closeRun { }
          [ "g" ]
          [
            {
              h = "b";
              p = [ "a" ];
              id = "write-b";
            }
            {
              h = "c";
              p = [ "a" ];
              n = "b";
              id = "c-unless-b";
            }
          ];
      expectedError = {
        type = "ThrownError";
        msg = closing "c-unless-b" "g" "its negative condition changed its answer";
      };
    };
    # a condition that tests for an absence, with a match that reads it as a predicate, stops holding
    test-close-message-a-condition-stopped-holding = {
      expr =
        (genDispatch.dispatch (close.threaded // close.closing close.bare) {
          rules = [
            (mkProduction { identity = "write-b"; } (c: c ? a) (_: _: [ (close.write "g" "b") ]))
            (mkProduction { identity = "x-while-no-b"; } (c: !(c ? b)) (_: _: [ (close.write "g" "x") ]))
          ];
          id = null;
          match =
            cond: _id: ctx:
            cond ctx;
          classify = a: a.__action;
          groupOrder = [ "g" ];
          context = close.start [ "a" ];
        }).context;
      expectedError = {
        type = "ThrownError";
        msg = closing "x-while-no-b" "g" "its condition held and stopped holding";
      };
    };
    test-close-message-a-late-override = {
      expr = closeRun { } [ "g" ] close.one.override;
      expectedError = {
        type = "ThrownError";
        msg = closing "rc" "g" "a rule that overrides it began to match";
      };
    };
    test-close-message-a-late-priority = {
      expr =
        closeRun { exclusive = true; }
          [ "g" ]
          [
            {
              h = "b";
              p = [ "a" ];
            }
            {
              h = "c";
              p = [ "a" ];
            }
            {
              h = "d";
              p = [ "b" ];
              pri = 5;
              id = "d-high";
            }
          ];
      expectedError = {
        type = "ThrownError";
        msg = closing "d-high" "g" "it raised the group's highest priority";
      };
    };
    test-close-message-a-later-group-changes-a-closed-rule = {
      expr = closeRun { } close.order2 [
        {
          h = "c";
          p = [ "d" ];
          g = "g1";
          id = "c-needs-d";
        }
        {
          h = "d";
          p = [ "a" ];
          g = "g2";
        }
      ];
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch: rule \"c-needs-d\" in group \"g1\": a later group wrote what it tests, after its own group had closed; put the two rules in one group, or this rule in the later group, or solve the rules together with gen-program";
      };
    };

    # G10: an option of `dispatch`'s own options step, given on the
    # operand record instead, is refused by name — `checkGuarded`'s own message, not `checkOptions`'s.
    test-dispatch-misplaced-option-message = {
      expr = dispatch { } {
        rules = [ ];
        id = null;
        context = { };
        match =
          _cond: _id: _ctx:
          true;
        classify = _a: "g";
        groupOrder = [ "g" ];
        exclusive = true;
      };
      expectedError = {
        type = "ThrownError";
        msg = exactly (refusals.guardedField "gen-dispatch.dispatch" "gen-dispatch.dispatch" "exclusive");
      };
    };

    # a rule built from a registered construction has no override handle, and `override` names that
    test-override-of-a-registered-rule-is-refused-by-name = {
      expr = genDispatch.override {
        original = genDispatch.fromFunction (
          genAlgebra.mkIntensional
            (
              _: _: _:
              throw "no digest"
            )
            {
              revision = "r1";
              members.r = _a: { host, ... }: [ ];
            }
            "r"
            { }
        );
        replacement = mkProduction { } { } (_id: _ctx: [ ]);
      };
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch: cannot override anonymous rule";
      };
    };

    # a replacement that keeps the original's identity would suppress both rules, so `override`
    # refuses it by name: the message names the shared identity and the remedy
    test-override-same-identity-message-names-the-identity-and-the-remedy = {
      expr = genDispatch.override {
        original = mkProduction { identity = "r"; } { } (_id: _ctx: [ ]);
        replacement = mkProduction { identity = "r"; } { } (_id: _ctx: [ ]);
      };
      expectedError = {
        type = "ThrownError";
        msg = exactly "gen-dispatch: the replacement keeps the identity \"r\" of the rule it overrides, so both would be suppressed; give the replacement its own identity";
      };
    };

    test-override-missing-rule-message = {
      expr = genDispatch.override { original = mkProduction { } { } (_id: _ctx: [ ]); };
      expectedError = {
        type = "ThrownError";
        msg = exactly (
          refusals.missingField "gen-dispatch.override" [ "original" "replacement" ] "replacement"
        );
      };
    };

    # LIVE CONTROL, same run, same output: a well-formed call on each door answers rather than
    # throwing — the vacuity every cell above asserting a refusal invites, discharged here.
    test-control-mkproduction-well-formed-call-answers = {
      expr = (mkProduction { } { } (_id: _ctx: [ ])).priority;
      expected = 0;
    };
    test-control-chain-well-formed-call-answers = {
      expr =
        let
          r = mkProduction { } { } (_id: _ctx: [ ]);
        in
        (chain (_actions: { }) r r).identity;
      expected = null;
    };
  };
}
