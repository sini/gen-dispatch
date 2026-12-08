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
