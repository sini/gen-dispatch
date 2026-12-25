# One-shot stratified dispatch: walk groups in the caller-supplied `groupOrder`,
# threading the context group->group via extract/combine. Within each group: match,
# resolve overrides (accumulated FORWARD across groups) + priority/exclusive/unique, fire,
# classify-validate, group. Single/degenerate group + identity extract/combine
# reproduces the prior single-pass behavior exactly. Group ORDERING is not gen-dispatch's
# concern — the caller pre-orders (e.g. gen-graph's topological sort over an entry* DAG).
#
# `dispatch` is a pure function of (rules, context): a given context always yields the same
# actions. A rule can need a fact that its own group writes. Firing each group once misses it, and
# repeating the group finds it; `c if a and not b` can mean either "b was missing at that moment" or
# "b is never there", so the rules do not say which the author wants. A call that passes facts on
# (`combine`) must therefore say it (`mode`). The iterator is the caller's: `iterate` (gen-scope.circular) takes ONE group's step to its
# fixpoint before the next group opens, which is the stratified iteration of Apt, Blair & Walker 1988
# (p. 108). Iterating a whole dispatch instead re-opens settled groups, and its context can keep a
# fact that no rule firing at the end supports.
{ prelude }:
let
  inherit (import ./rule.nix { inherit prelude; }) fire;
  inherit (prelude)
    filter
    foldl'
    imap0
    sort
    unique
    ;

  # How a group runs when facts are passed on: the two option names, spelled here only. `repeat` takes
  # an iterator, `once` takes `true`.
  mode = {
    repeat = "iterate";
    once = "once";
  };

  # `dispatch { exclusive ?; unique ?; extract ?; combine ?; <mode> ?; } { rules; id; context; match; classify; groupOrder; }`
  # (P2, R7). The options are one closed set, first, checked when `dispatch opts` is formed. The six
  # operands stay ONE required-argument record (R7 (a)): they are three pairs of one role each — the
  # interpreters `match`/`classify` (both functions), the program `rules`/`groupOrder` (both lists) and
  # the subject `id`/`context` — and nothing orders the two members of a pair, so a positional order
  # would be an arbitrary one to remember. The record is a door too (open, as a record operand is), so
  # a missing operand is refused catchably, by name, when the record is applied. Both specs are bound
  # once, here; a call supplies only the bodies.
  dispatchOptions = prelude.door {
    name = "gen-dispatch.dispatch";
    next = dispatchOperandsSpec;
    optional = [
      "exclusive"
      "unique"
      "extract"
      "combine"
      mode.repeat
      mode.once
    ];
  };
  dispatchOperandsSpec = {
    name = "gen-dispatch.dispatch";
    required = [
      "rules"
      "id"
      "context"
      "match"
      "classify"
      "groupOrder"
    ];
    open = true;
    # An option of dispatchOptions given here instead — e.g.
    # `dispatch { } (cfg // { exclusive = true; })` — is refused by name rather than silently
    # admitted and ignored: `exclusive`/`unique`/`extract`/`combine` and the mode belong on the OPTIONS step, one
    # position earlier. Names the OUTER, already-built door (`dispatch`, not the unapplied
    # `dispatchOptions` constructor): `dispatch.__contract` is `dispatchOptions`'s own contract,
    # independent of `dispatch`'s body, so this is safe even though `dispatch`'s own definition
    # calls back into `dispatchOperands` (spec p2.3.2 v1.2).
    optionsStep = dispatch;
  };
  dispatchOperands = prelude.door dispatchOperandsSpec;
  dispatch = dispatchOptions (o: withMode o (dispatchOperands (dispatchCore o)));

  # Refused when the options are given, before any rule is read.
  withMode =
    o: next:
    let
      iterator = o.${mode.repeat} or null;
      repeats = iterator != null;
      once = o.${mode.once} or false;
    in
    if repeats && !(prelude.isApplicable iterator) then
      throw "gen-dispatch.dispatch: `${mode.repeat}` is ${prelude.applicableKindOf iterator}, not an iterator (step: from: <context>); to fire each group once, say `${mode.once} = true`"
    else if !(builtins.isBool once) then
      throw "gen-dispatch.dispatch: `${mode.once}` is a ${builtins.typeOf once}, not a boolean"
    else if repeats && once then
      throw "gen-dispatch.dispatch: `${mode.repeat}` and `${mode.once}` are the two answers to one question, how a group runs; give one"
    else if o ? combine && !repeats && !once then
      throw "gen-dispatch.dispatch: `combine` passes facts on, so the call must say how a group runs: `${mode.repeat} = <iterator>` repeats each group until nothing new appears, `${mode.once} = true` fires each group once and misses a fact that its own group or a later one writes"
    else
      next;

  dispatchCore =
    o: args:
    let
      inherit (args)
        rules
        id
        context
        match
        classify
        groupOrder
        ;
      exclusive = o.exclusive or false;
      # `unique` would shadow prelude's `unique`, used by the classify-validation below.
      requireUnique = o.unique or false;
      extract = o.extract or (_actions: { });
      combine = o.combine or (ctx: _delta: ctx);
      # `iterate : (ctx -> ctx) -> ctx -> ctx` iterates a group's step from the context the group opens
      # at to a fixpoint (gen-scope.circular). `null` fires each group once.
      close = o.${mode.repeat} or null;

      multiGroup = builtins.length groupOrder > 1;
      ruleName = r: if r.identity != null then r.identity else "anonymous";

      stepGroup =
        acc: groupName:
        let
          cand = filter (
            r:
            (
              if multiGroup then
                (
                  if r.group == null then
                    throw "gen-dispatch: rule \"${ruleName r}\" has no group but dispatch is stratified over [${builtins.concatStringsSep ", " groupOrder}]"
                  else
                    r.group == groupName
                )
              else
                true
            )
            && (r.identity == null || !(acc.overridden ? ${r.identity}))
          ) rules;

          matched0 = filter (
            r:
            let
              nacPasses = r.nac == null || !(match r.nac id acc.ctx);
              condPasses = match r.condition id acc.ctx;
            in
            nacPasses && condPasses
          ) cand;

          once = resolve matched0;
          onceActions = fireAt acc.ctx once.filtered;

          # ── CLOSING A GROUP ──
          # Every question whose answer a growing context could withdraw is answered at the context the
          # group OPENS at: each rule's `nac`, which rules are overridden, and under `exclusive` the
          # highest priority. With those fixed the step only grows, so its least fixpoint above the
          # opening context is one context, whatever order the rules fire in. An answer that would
          # differ at the context reached is refused by name: serving it would let the schedule choose.
          # The step combines onto the OPENING context, so nothing stays that no firing rule writes.
          opening = map (r: {
            inherit r;
            held = match r.condition id acc.ctx;
            blocked = r.nac != null && match r.nac id acc.ctx;
          }) cand;
          opened = resolve (map (x: x.r) (filter (x: !x.blocked && x.held) opening));
          unsettled =
            r: what:
            throw "gen-dispatch: rule \"${ruleName r}\" in group \"${groupName}\": ${what} while the group was closing, so the answer would depend on which rule fired first; put the rule in a later group, or solve the rules together with gen-program";
          topOf = d: if d.sorted == [ ] then null else (builtins.head d.sorted).priority;
          decideAt =
            ctx:
            let
              now = map (x: x.r) (
                filter (
                  x:
                  if !(match x.r.condition id ctx) then
                    if x.held then unsettled x.r "its condition held and stopped holding" else false
                  else if (x.r.nac != null && match x.r.nac id ctx) != x.blocked then
                    unsettled x.r "its negative condition changed its answer"
                  else
                    !x.blocked
                ) opening
              );
              d = resolve now;
              late = filter (
                r: r.identity != null && d.overridden ? ${r.identity} && !(opened.overridden ? ${r.identity})
              ) now;
            in
            if late != [ ] then
              unsettled (builtins.head late) "a rule that overrides it began to match"
            else if exclusive && topOf d != topOf opened then
              unsettled (builtins.head d.sorted) "it raised the group's highest priority"
            else
              d;
          actionsAt = ctx: fireAt ctx (decideAt ctx).filtered;
          closed = close (
            ctx:
            combine acc.ctx (extract {
              ${groupName} = actionsAt ctx;
            })
          ) acc.ctx;

          last = decideAt closed;
          groupActions = if close == null then onceActions else fireAt closed last.filtered;

          # Conflict resolution over the rules that match: override, then priority, then exclusive.
          resolve =
            matched0:
            let
              overridden = foldl' (
                o: r: foldl' (o': oid: o' // { ${oid} = true; }) o r.overrides
              ) acc.overridden (filter (r: r.overrides != [ ]) matched0);

              matched = filter (r: r.identity == null || !(overridden ? ${r.identity})) matched0;

              # Total-order sort: priority descending, ties broken deterministically
              # by declaration order, so the surviving set never depends on builtins.sort
              # stability or rule-list enumeration order. Surfaced by the ∆-Nets
              # analysis (equal-priority + `exclusive` ties were order-sensitive).
              sorted = map (x: x.r) (
                sort (a: b: if a.r.priority != b.r.priority then a.r.priority > b.r.priority else a.i < b.i) (
                  imap0 (i: r: { inherit i r; }) matched
                )
              );

              filtered =
                if !exclusive || sorted == [ ] then
                  sorted
                else
                  let
                    topPriority = (builtins.head sorted).priority;
                  in
                  filter (r: r.priority == topPriority) sorted;
            in
            {
              inherit overridden sorted filtered;
            };

          fireAt =
            ctx: filtered:
            let
              # `unique`: at most one rule may survive the exclusive filter; a tie is refused by name rather
              # than fired additively.
              survivors =
                if requireUnique && builtins.length filtered > 1 then
                  throw "gen-dispatch: unique dispatch of group \"${groupName}\" has ${toString (builtins.length filtered)} surviving rules: ${builtins.concatStringsSep ", " (map ruleName filtered)}"
                else
                  filtered;

              results = map (r: {
                inherit (r) identity;
                actions = fire " in group \"${groupName}\"" r id ctx;
                # A rule that DECLARES its produced-kind family (`produces`) had its stratum discharged
                # at DEFINITION time (`deriveGroup` classified the declared kinds); dispatch HONORS that
                # declaration and skips the fire-and-classify inference below. `or null` keeps rules that
                # predate the field (e.g. `chain` results) on the classify path — byte-identical.
                declared = (r.produces or null) != null;
              }) survivors;

              validated = map (
                res:
                # Declared rules are trusted: their stratum is the declaration, not the classify of the
                # fired actions (mirrors gen-resolve trusting an equation's `stratum`). Undeclared rules
                # keep the classify-validation exactly as before — byte-identical when nothing declares.
                if res.declared then
                  res
                else
                  let
                    actionGroups = unique (map classify res.actions);
                  in
                  if builtins.length actionGroups > 1 then
                    throw "gen-dispatch: rule \"${ruleName res}\" produced actions in multiple groups: ${builtins.concatStringsSep ", " actionGroups}"
                  else if multiGroup && res.actions != [ ] && builtins.head actionGroups != groupName then
                    throw "gen-dispatch: rule \"${ruleName res}\" declared group \"${groupName}\" but produced \"${builtins.head actionGroups}\" actions"
                  else
                    res
              ) results;

            in
            builtins.concatLists (map (r: r.actions) validated);
        in
        {
          ctx =
            if close == null then
              combine acc.ctx (extract {
                ${groupName} = groupActions;
              })
            else
              closed;
          grouped = acc.grouped // (if groupActions != [ ] then { ${groupName} = groupActions; } else { });
          present = acc.present ++ (if groupActions != [ ] then [ groupName ] else [ ]);
          overridden = (if close == null then once else last).overridden;
          settled = {
            prev = acc.settled;
            here = map (r: {
              inherit r groupName;
              held = match r.condition id closed;
              blocked = r.nac != null && match r.nac id closed;
            }) cand;
          };
        };

      final = foldl' stepGroup {
        ctx = context;
        overridden = { };
        grouped = { };
        present = [ ];
        settled = null;
      } groupOrder;
      # One list per group, linked as the groups close and joined once here, in group order, so the cost
      # is linear in the number of groups; extending one list per group would copy it at every group.
      settledAll =
        let
          # the newest group first, as the links run
          byGroup = builtins.genericClosure {
            startSet =
              if final.settled == null then
                [ ]
              else
                [
                  {
                    key = 0;
                    node = final.settled;
                  }
                ];
            operator =
              x:
              if x.node.prev == null then
                [ ]
              else
                [
                  {
                    key = x.key + 1;
                    node = x.node.prev;
                  }
                ];
          };
          n = builtins.length byGroup;
        in
        builtins.concatLists (builtins.genList (i: (builtins.elemAt byGroup (n - 1 - i)).node.here) n);
      # A closed group never runs again. If a later group's facts would change what one of its rules
      # does, the answer would lack that rule's facts, or keep one it should not: refused by name.
      reopened = filter (
        x:
        (match x.r.condition id final.ctx && !(x.r.nac != null && match x.r.nac id final.ctx))
        != (x.held && !x.blocked)
      ) settledAll;
      checked =
        if close == null || reopened == [ ] then
          final
        else
          let
            x = builtins.head reopened;
          in
          throw "gen-dispatch: rule \"${ruleName x.r}\" in group \"${x.groupName}\": a later group wrote what it tests, after its own group had closed; put the two rules in one group, or this rule in the later group, or solve the rules together with gen-program";
    in
    {
      actions = checked.grouped;
      orderedGroups = checked.present;
      context = checked.ctx;
    };
in
{
  inherit dispatch;
}
