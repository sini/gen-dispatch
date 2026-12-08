# gen-dispatch is the relational dispatch STEP (guard->effect rules over ordered groups):
# mkProduction/dispatch/NACs/conflict-resolution/withCondition·override·chain/adapters.select, plus the
# declared-stratum vocabulary (groupOf/producesOf/deriveGroup) that lets a rule DECLARE its
# stratum as data instead of firing to observe it. It owns RULE EVALUATION ONLY. The convergence LOOP belongs to gen-resolve (gen-scope.circular's
# Kleene ascent) and group ORDERING to gen-graph (a topological sort of before/after
# constraints); a caller iterates dispatch by threading pure domain state through repeated
# one-shot dispatch. Depends only on gen-prelude (pure, nixpkgs-lib-free): builtins
# re-exports + the vendored imap0/unique.
{ prelude }:
let
  rule = import ./core/rule.nix { inherit prelude; };
  actions = import ./core/actions.nix { inherit prelude; };
  dispatch' = import ./core/dispatch.nix { inherit prelude; };
  compose = import ./core/compose.nix { inherit prelude; };
  declared = import ./core/declared.nix { inherit prelude; };
  selectAdapter = import ./adapters/select.nix { inherit prelude; };
in
{
  inherit (rule) mkProduction fromFunction fromFunctionMatch;
  inherit (actions) mkActions;
  inherit (dispatch') dispatch;
  inherit (compose) withCondition override chain;
  inherit (declared) groupOf producesOf deriveGroup;

  adapters = {
    select = selectAdapter;
  };
}
