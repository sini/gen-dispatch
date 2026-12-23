{
  lib,
  genDispatch,
  ...
}:
let
  inherit (genDispatch)
    withCondition
    override
    chain
    mkProduction
    ;
  # One rule per side, and the sides that fire when the rules are dispatched in one group.
  sided = side: _id: _ctx: [
    {
      __action = "a";
      inherit side;
    }
  ];
  fire1 =
    rules:
    map (a: a.side)
      (genDispatch.dispatch { } {
        inherit rules;
        id = null;
        context = { };
        match = genDispatch.fromFunctionMatch;
        classify = _: "g";
        groupOrder = [ "g" ];
      }).actions.g or [ ];
in
{
  flake.tests.compose = {
    test-withCondition-shape = {
      expr =
        let
          base =
            mkProduction
              {
                identity = "base";
                nac = "original-nac";
              }
              {
                host = false;
              }
              (_id: _ctx: [ ]);
          restricted = withCondition { env = false; } base;
        in
        {
          isRestricted = restricted.condition.__restricted or false;
          original = restricted.condition.original;
          extra = restricted.condition.extra;
          nac = restricted.nac;
          identity = restricted.identity;
        };
      expected = {
        isRestricted = true;
        original = {
          host = false;
        };
        extra = {
          env = false;
        };
        nac = "original-nac";
        identity = "restricted:base";
      };
    };

    test-withCondition-anonymous = {
      expr =
        let
          base = mkProduction { } {
            host = false;
          } (_id: _ctx: [ ]);
          restricted = withCondition { env = false; } base;
        in
        restricted.identity;
      expected = null;
    };

    test-override-appends = {
      expr =
        let
          original = mkProduction {
            identity = "original";
          } { } (_id: _ctx: [ ]);
          replacement = mkProduction {
            identity = "replacement";
          } { } (_id: _ctx: [ ]);
          result = override { inherit original replacement; };
        in
        result.overrides;
      expected = [ "original" ];
    };

    test-override-anonymous-throws = {
      expr = builtins.tryEval (override {
        original = mkProduction { } { } (_id: _ctx: [ ]);
        replacement = mkProduction { identity = "rep"; } { } (_id: _ctx: [ ]);
      });
      expected = {
        success = false;
        value = false;
      };
    };

    # A replacement under the original's identity is refused AT THE `override` CALL: no dispatch and
    # no field read, so a refusal hidden inside `overrides` (forced only where `dispatch` reads it,
    # on rules that match) does not pass. Shipped, the pair dispatched fired nothing in either order.
    test-override-same-identity-refused-at-the-call = {
      expr =
        (builtins.tryEval (override {
          original = mkProduction { identity = "r"; } { } (sided "left");
          replacement = mkProduction { identity = "r"; } { } (sided "right");
        })).success;
      expected = false;
    };

    # The same through a record update of the original, the easy way to keep the identity by
    # accident: the check reads the identity, not how the rule was built.
    test-override-same-identity-by-record-update-refused-at-the-call = {
      expr =
        let
          original = mkProduction { identity = "r"; } { } (sided "left");
        in
        (builtins.tryEval (override {
          inherit original;
          replacement = original // {
            produce = sided "right";
          };
        })).success;
      expected = false;
    };

    # Control: a replacement with its own identity fires alone, in both rule orders.
    test-override-own-identity-fires-alone-both-orders = {
      expr =
        let
          original = mkProduction { identity = "r"; } { } (sided "left");
          replaced = override {
            inherit original;
            replacement = mkProduction { identity = "r2"; } { } (sided "right");
          };
        in
        {
          forward = fire1 [
            original
            replaced
          ];
          reversed = fire1 [
            replaced
            original
          ];
        };
      expected = {
        forward = [ "right" ];
        reversed = [ "right" ];
      };
    };

    # Control: a replacement with no identity is legal (nothing can suppress it) and fires alone.
    test-override-anonymous-replacement-fires-alone = {
      expr =
        let
          original = mkProduction { identity = "r"; } { } (sided "left");
        in
        fire1 [
          original
          (override {
            inherit original;
            replacement = mkProduction { } { } (sided "right");
          })
        ];
      expected = [ "right" ];
    };

    # Control: `withCondition` on the original prefixes the identity (`restricted:r`), so it is not
    # a clash, and the restricted replacement fires alone.
    test-override-withCondition-replacement-fires-alone = {
      expr =
        let
          original = mkProduction { identity = "r"; } { } (sided "left");
          restricted = withCondition { } (original // { produce = sided "right"; });
        in
        fire1 [
          original
          (override {
            inherit original;
            replacement = restricted;
          })
        ];
      expected = [ "right" ];
    };

    # Order of the two checks: original AND replacement anonymous (`null == null`) is still the
    # anonymous-original refusal. Its message is pinned by the error cell
    # `test-override-of-a-registered-rule-is-refused-by-name`; here, that it refuses at the call.
    test-override-both-anonymous-refused-at-the-call = {
      expr =
        (builtins.tryEval (override {
          original = mkProduction { } { } (sided "left");
          replacement = mkProduction { } { } (sided "right");
        })).success;
      expected = false;
    };

    test-chain-identity = {
      expr =
        let
          a = mkProduction {
            identity = "a";
          } { } (_id: _ctx: [ ]);
          b = mkProduction {
            identity = "b";
          } { } (_id: _ctx: [ ]);
          chained = chain (_: { }) a b;
        in
        chained.identity;
      expected = "chain:a:b";
    };

    # A composite is anonymous the moment ANY of its arms is: the arm with no identity
    # is the one whose distinct rules the handle can no longer tell apart. The retired
    # "anon" default gave two behaviourally distinct composites ONE handle, which
    # `override` then accepted precisely because it was non-null.
    test-chain-anonymous = {
      expr =
        let
          a = mkProduction { } { } (_id: _ctx: [ ]);
          b = mkProduction { } { } (_id: _ctx: [ ]);
          chained = chain (_: { }) a b;
        in
        chained.identity;
      expected = null;
    };

    # The MIXED pair is what forces the either-arm scope rather than the anonymous one:
    # a rule propagating null only when BOTH arms are anonymous still collides these two.
    test-chain-mixed-identified-and-anonymous = {
      expr =
        let
          identified = mkProduction {
            identity = "a";
          } { } (_id: _ctx: [ ]);
          anonymous = mkProduction { } { } (_id: _ctx: [ ]);
        in
        (chain (_: { }) identified anonymous).identity;
      expected = null;
    };

    # The two exports carry their ruled names and the old ones are gone, not aliased: gen-scope
    # keeps `mkRule` and gen-product keeps `restrict`, so an alias here would put one name on two
    # concepts across the roster.
    test-ruled-names-replace-the-old = {
      expr = {
        mkProduction = genDispatch ? mkProduction;
        withCondition = genDispatch ? withCondition;
        mkRule = genDispatch ? mkRule;
        restrict = genDispatch ? restrict;
      };
      expected = {
        mkProduction = true;
        withCondition = true;
        mkRule = false;
        restrict = false;
      };
    };
  };
}
