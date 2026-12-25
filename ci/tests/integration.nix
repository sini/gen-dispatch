{
  lib,
  genDispatch,
  genSelect,
  ...
}:
let
  modes = import ./_modes.nix;
  inherit (genDispatch)
    fromFunctionMatch
    mkProduction
    mkActions
    override
    ;
  sel = genSelect;
  adapter = genDispatch.adapters.select;
in
{
  flake.tests.integration = {
    # Den-like scenario: 3 stratified groups, enrich->resolution cascade threaded
    # group->group WITHIN one dispatch pass (via extract/combine). One pass is enough here because
    # no rule reads a fact that its own group or a later one writes.
    test-den-like-scenario = {
      expr =
        let
          fx = mkActions {
            structural = [
              "spawn"
              "enrich"
            ];
            resolution = [ "edge" ];
            collection = [ "gather" ];
          };

          rules = [
            # Structural: enriches context with isNixos
            (mkProduction
              {
                identity = "host-init";
                group = "structural";
              }
              {
                host = false;
              }
              (
                _id: ctx: [
                  (fx.enrich {
                    key = "isNixos";
                    value = true;
                  })
                  (fx.spawn { kind = "user"; })
                ]
              )
            )
            # Resolution: fires after enrichment adds isNixos
            (mkProduction
              {
                identity = "nixos-edges";
                group = "resolution";
              }
              {
                host = false;
                isNixos = false;
              }
              (_id: _ctx: [ (fx.edge { target = "logging"; }) ])
            )
            # Collection: fires when host is present
            (mkProduction
              {
                identity = "collect-all";
                group = "collection";
              }
              {
                host = false;
              }
              (_id: _ctx: [ (fx.gather { scope = "all"; }) ])
            )
          ];

          r =
            genDispatch.dispatch
              (
                {
                  extract =
                    actions:
                    lib.foldl' (acc: a: if a.__action == "enrich" then acc // { ${a.key} = a.value; } else acc) { } (
                      actions.structural or [ ]
                    );
                  combine = ctx: ext: ctx // ext;
                }
                // modes.once
              )
              {
                inherit rules;
                id = null;
                context = {
                  host = {
                    name = "igloo";
                  };
                };
                match = fromFunctionMatch;
                classify = fx.classify;
                groupOrder = [
                  "structural"
                  "resolution"
                  "collection"
                ];
              };
        in
        {
          groups = builtins.sort builtins.lessThan (builtins.attrNames r.actions);
          structuralCount = builtins.length (r.actions.structural or [ ]);
          resolutionCount = builtins.length (r.actions.resolution or [ ]);
          collectionCount = builtins.length (r.actions.collection or [ ]);
        };
      expected = {
        groups = [
          "collection"
          "resolution"
          "structural"
        ];
        structuralCount = 2;
        resolutionCount = 1;
        collectionCount = 1;
      };
    };

    # gen-select adapter scenario
    test-selector-conditions = {
      expr =
        let
          fx = mkActions { default = [ "act" ]; };
          match = adapter.mkMatch genSelect;
          mockCtx = {
            data =
              id:
              {
                "host:web" = {
                  type = "host";
                  env = "prod";
                };
                "host:db" = {
                  type = "host";
                  env = "staging";
                };
              }
              .${id};
            parent = _: null;
            children = _: [ ];
            ancestors = _: [ ];
            siblings = _: [ ];
          };
          r = genDispatch.dispatch { } {
            rules = [
              (mkProduction
                {
                  identity = "prod-rule";
                }
                (sel.attrs {
                  type = "host";
                  env = "prod";
                })
                (_id: _ctx: [ (fx.act { v = "prod-only"; }) ])
              )
            ];
            id = "host:web";
            context = mockCtx;
            inherit match;
            classify = fx.classify;
            groupOrder = [ "default" ];
          };
        in
        r.actions.default;
      expected = [
        {
          __action = "act";
          v = "prod-only";
        }
      ];
    };

    # Override integration (single dispatch — the override suppresses the base rule)
    test-override-in-dispatch = {
      expr =
        let
          fx = mkActions { default = [ "act" ]; };

          baseRule =
            mkProduction
              {
                identity = "base";
              }
              {
                host = false;
              }
              (_id: _ctx: [ (fx.act { v = "base"; }) ]);
          customRule = override {
            original = baseRule;
            replacement = (
              mkProduction
                {
                  identity = "custom";
                }
                {
                  host = false;
                }
                (_id: _ctx: [ (fx.act { v = "custom"; }) ])
            );
          };

          r = genDispatch.dispatch { } {
            rules = [
              baseRule
              customRule
            ];
            id = null;
            context = {
              host = { };
            };
            match = fromFunctionMatch;
            classify = fx.classify;
            groupOrder = [ "default" ];
          };
        in
        map (a: a.v) (r.actions.default or [ ]);
      expected = [ "custom" ];
    };
  };
}
