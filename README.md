# gen-dispatch — relational rule dispatch over ordered groups

[![CI](https://github.com/sini/gen-dispatch/actions/workflows/ci.yml/badge.svg)](https://github.com/sini/gen-dispatch/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT) [![Sponsor](https://img.shields.io/badge/Sponsor-%E2%9D%A4-pink?logo=github)](https://github.com/sponsors/sini)

Relational rule dispatch — the guard→effect **dispatch step**, implemented as a pure Nix library.

gen-dispatch is a **production rule system** (Forgy, 1982) with **stratified groups** (Arntzenius & Krishnaswami, 2016) and **algebraic graph rewriting** vocabulary (Ehrig et al., 2006). Given rules (condition + action producer), a position, and a context, gen-dispatch answers: "which rules fire here, and what actions do they produce?" It owns rule evaluation and conflict resolution over a caller-supplied group order — group N has run before group N+1 begins, with context threaded between groups. Actions are opaque — the vocabulary belongs to the consumer.

gen-dispatch is one dispatch **step** — a pure function of `(rules, context)`. Two neighbouring concerns are deliberately *not* here: the convergence **loop** that iterates dispatch to a fixpoint (a circular attribute's Kleene ascent) belongs to [gen-scope](https://github.com/sini/gen-scope) as `gen-scope.circular`, and group **ordering** (turning `before`/`after` constraints into a linear order) belongs to [gen-graph](https://github.com/sini/gen-graph). `dispatch` takes the loop as its `iterate` option and applies it to one group at a time.

**Dependency class.** gen-dispatch is nixpkgs-lib-free **Class B**: its only dependency is [gen-prelude](https://github.com/sini/gen-prelude) (pure, zero-input) — builtins re-exports plus the vendored `imap0`/`unique`. The former `nixpkgs.lib` and gen-algebra dependencies are gone. The library (`lib/`) is `nixpkgs.lib`-free, enforced by `ci/tests/purity.nix`; nixpkgs is pulled only into `ci/` for the test harness. gen-dispatch is generic — it has no knowledge of NixOS, aspects, policies, or system configuration. It provides dispatch machinery; consumers define what to compute.

## Table of Contents

- [Terminology](#terminology)
- [Overview](#overview)
- [Gen Ecosystem](#gen-ecosystem)
- [Usage](#usage)
- [Two-Tier Architecture](#two-tier-architecture)
- [API Reference](#api-reference)
- [Usage Example](#usage-example)
- [Testing](#testing)
- [Theoretical Foundations](#theoretical-foundations)

## Terminology

| Term          | Definition                                                                                     | Source                           |
| ------------- | ---------------------------------------------------------------------------------------------- | -------------------------------- |
| Rule          | Guarded transformation unit: condition + action producer + identity                            | Ehrig 2006; Forgy 1982           |
| Condition     | Predicate determining when a rule fires                                                        | Forgy 1982 (RETE LHS)            |
| Action        | Opaque tagged value produced when a rule fires                                                 | Forgy 1982 (RETE RHS)            |
| Group         | Named dispatch stratum with DAG ordering                                                       | Arntzenius 2016 (stratification) |
| Match         | Testing a condition against a position                                                         | Ehrig 2006 (match morphism)      |
| Dispatch step | One guard→effect pass over ordered groups; with `iterate`, each group repeated to its fixpoint | Forgy 1982; Arntzenius 2016      |
| NAC           | Negative application condition — pattern that must NOT match                                   | Ehrig 2006                       |

## Overview

The hard part of rule dispatch is the generic guard→effect protocol: rules declare *what* they need, and the engine handles *when* and *how* they fire (match, NAC, priority, override, phase threading). Hand-rolling this caused a class of context-threading regressions in den (PRs 408-437). gen-dispatch extracts the protocol as one dispatch **step**.

A **rule** is a guarded action producer (`mkProduction` / `fromFunction`). A **dispatch step** (`dispatch`) walks a caller-supplied group order, and for each group: matches conditions against the threaded context, applies conflict resolution (override → priority → exclusive → unique), fires the survivors, classifies their actions into groups, then threads the resulting context forward into the next group. The result is `{ actions; orderedGroups; context; }`.

Three concerns meet at a dispatch step, and gen-dispatch owns exactly one of them:

| Concern                                                               | Owner                       | Entry point                        |
| --------------------------------------------------------------------- | --------------------------- | ---------------------------------- |
| One guard→effect pass over an ordered group list                      | **gen-dispatch** (this lib) | `dispatch`                         |
| Iterating a step to a fixpoint (a circular attribute's Kleene ascent) | `gen-scope.circular`        | hand it to `dispatch` as `iterate` |
| Turning `before`/`after` constraints into a linear group order        | gen-graph                   | a topological sort                 |

The loop itself is a *separable* concern owned by `gen-scope.circular`. gen-dispatch decides what is repeated, one group at a time, and stays a pure function of `(rules, context)`. See [Facts passed on](#facts-passed-on-iterate-or-once) below.

## Gen Ecosystem

| Library                                            | Role                                                                                                                   |
| -------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| [gen-prelude](https://github.com/sini/gen-prelude) | Pure nixpkgs-lib-free utility base (builtins re-exports + vendored lib utils)                                          |
| [gen-algebra](https://github.com/sini/gen-algebra) | Pure primitives (record, either, intensional identity)                                                                 |
| [gen-types](https://github.com/sini/gen-types)     | Clean-room MIT structural type checker (leaf/poly checkers; `verify: v → null\|err`)                                   |
| [gen-merge](https://github.com/sini/gen-merge)     | Byte-mode module merge engine (`evalModuleTree`, byte-identical to nixpkgs `lib.evalModules` over the priority subset) |
| [gen-schema](https://github.com/sini/gen-schema)   | Typed registries (kinds, instances, collections, refs); re-hosted on gen-merge                                         |
| [gen-aspects](https://github.com/sini/gen-aspects) | Aspect type system (traits, classification, dispatch); re-hosted on gen-merge                                          |
| [gen-scope](https://github.com/sini/gen-scope)     | HOAG scope-graph evaluator (demand-driven, \_eval memoization, circular attributes)                                    |
| [gen-graph](https://github.com/sini/gen-graph)     | Accessor-based graph query combinators (traversal, condensation, phaseOrder)                                           |
| [gen-select](https://github.com/sini/gen-select)   | Selector algebra (pattern matching over graph positions)                                                               |
| [gen-bind](https://github.com/sini/gen-bind)       | Module binding (inject external args into NixOS modules)                                                               |
| **gen-dispatch**                                   | **This lib** — Relational rule dispatch STEP (stratified groups, conflict resolution)                                  |
| [gen-memo](https://github.com/sini/gen-memo)       | The incremental plane — decides reuse, never evaluates (change propagation, AFFECTED set)                              |

## Usage

As a flake input — `gen-dispatch.lib` is the value output (no functor call). Class B, so nothing but gen-prelude is pulled transitively; no nixpkgs input is needed:

```nix
# flake.nix
{
  inputs.gen-dispatch.url = "github:sini/gen-dispatch";
  outputs = { gen-dispatch, ... }:
    let dispatch = gen-dispatch.lib;   # takes only gen-prelude, transitively
    in { /* ... */ };
}
```

Without flakes — the standalone shim (`default.nix`) derives gen-prelude from the pinned `flake.lock` (content-addressed, so it stays pure) and needs no `<nixpkgs>`:

```nix
let dispatch = import ./gen-dispatch;                       # prelude auto-derived from the lock
in { /* ... */ }

# or pass an explicit prelude / import the lib directly:
let dispatch = import ./gen-dispatch/lib { prelude = myPrelude; };
in { /* ... */ }
```

## Two-Tier Architecture

gen-dispatch splits into two tiers:

- **Core tier** — depends on gen-prelude only. Conditions are opaque; the caller provides `match : condition -> id -> ctx -> bool`.
- **Adapter tier** — imports gen-select. Bridges gen-select selectors into gen-dispatch conditions with `mkMatch` and CSS-like `selectorSpecificity`.

Consumers without gen-select can use gen-dispatch with custom match functions. Consumers with gen-select get selector pattern matching and CSS-like specificity, a count a caller may supply as a rule's `priority`. The adapter lives under `lib.adapters.select`; gen-select is a CI-only input (it is not a runtime dependency of the core surface).

## API Reference

The full exported surface is `{ dispatch, mkProduction, fromFunction, fromFunctionMatch, mkActions, withCondition, override, chain, groupOf, producesOf, deriveGroup, adapters }`, where `adapters = { select = { mkMatch, selectorSpecificity }; }`.

### `dispatch`

```nix
dispatch {
  exclusive ? false;  # only each group's highest-priority rules fire
  unique ? false;     # more than one rule surviving the exclusive filter is refused by name
  extract ? (_: {});       # { group = [action]; } -> ctx delta (per-group threading; default no-op)
  combine ? (ctx: _: ctx); # ctx -> delta -> ctx (default identity = no threading)
  # with `combine`, exactly one of these two is required:
  iterate = toFixpoint;    # (ctx -> ctx) -> ctx -> ctx: repeat each group until nothing new appears
  once = true;             # fire each group once
} {
  rules;              # [ rule ]
  id;                 # current position
  context;            # caller-defined context
  match;              # condition -> id -> ctx -> bool
  classify;           # action -> group name
  groupOrder;         # [ groupName ] — pre-ordered (e.g. a gen-graph topo sort); dispatch does NOT sort
}
-> { actions; orderedGroups; context; }
```

The options come first, in one closed set: an unknown option is refused by name when `dispatch opts`
is formed. The six operands stay one record, open as a record operand is, because they come in three
pairs (the interpreters `match`/`classify`, the program `rules`/`groupOrder`, the subject
`id`/`context`) with no order inside a pair; a missing operand is refused by name when the record is
applied.

```nix
```

A pure function of `(rules, context)`. Fires all matching rules in the supplied `groupOrder` — lower groups run before higher groups begin, with context threaded between groups. Ordering is the caller's concern (`gen-graph` builds it from `before`/`after` constraints); dispatch just walks the list. `orderedGroups` in the result is the present-only subsequence of `groupOrder`. Validates the single-group-per-rule constraint.

**Dispatch sequence:** walk `groupOrder`; per group — select this group's rules (an ungrouped rule under multi-group dispatch throws) → NAC + condition match against the threaded context → forward-accumulating override suppression (carries to later groups) → priority sort → exclusive filter → unique check → fire → classify-validate (single-group-per-rule + declared-group consistency) → group → thread context (`combine`/`extract`) into the next group. With `iterate`, a group repeats the part from the match to the threading until its context stops changing.

### Facts passed on: `iterate` or `once`

With `combine`, what one group writes reaches the groups after it. A rule can also need a fact that its **own** group writes:

```
one group, starting from a:   b if a      c if b
  once      a b               c is missed, and nothing is said
  iterate   a b c
```

The rules do not say which one is wanted. "`c` if `a` and not `b`" can mean that `b` was missing *at that moment*, or that `b` is never there. So a call that passes `combine` says which it wants. `dispatch opts` refuses a call that gives neither, and one that gives both, before it reads a rule. Without `combine` no fact is passed on, the two give the same answer, and no choice is owed.

- **`once = true`** fires each group once. It is right when no rule reads a fact that its own group or a later one writes. gen-dispatch does not check that: a fact that comes too late is missed silently, in a plain chain as much as in a cycle.
- **`iterate = toFixpoint`** takes each group to its fixpoint before the next one opens. `toFixpoint step from` applies `step` until the context stops changing. gen-dispatch owns no loop, so the caller supplies it, usually from `gen-scope.circular` (see [the example](#usage-example)).

**What `iterate` guarantees.** A served answer does not depend on the order in which the rules fire. Where it would, the call is refused by name: a `nac` that changes its answer while its group closes, a condition that stops holding, an override or a higher priority that arrives late, or a later group that writes what a closed group tested. Three things are outside that check, because it compares only the answers of conditions and `nac`:

- An absence tested inside a **condition**, `c: !(c ? b)`. Write it in `nac`.
- An absence read in a rule's **body**, `if ctx ? b then [ ] else [ x ]`, beside a rule that writes `b`: the answer has no `x`, though firing this rule first would add it. Write it in `nac` too.
- What a **later group** does to a fact that an earlier group's body reads: a fact it adds or a value it changes goes unnoticed.

Of two rules in one group that write one key, the later one in the rule list wins, as with `once`.

**Repeating a whole dispatch is not the same.** It opens finished groups again, and its context can keep a fact that no rule firing at the end supports. Reading the actions off the final context means that no action is emitted twice. It does not make the result independent of the path.

### `mkProduction`

```nix
mkProduction {
  nac ? null;           # negative application condition
  identity ? null;      # string for dedup, or null (anonymous)
  priority ? 0;         # higher fires first
  overrides ? [];       # identities of rules this one replaces
  group ? null;         # group name (stratum) for stratified dispatch, or null (single-group)
  produces ? null;      # declared produced-kind family [ tag ], or null (undeclared) -- see Declared Stratum
}
condition               # opaque -- interpreted by match function
produce                 # id -> ctx -> [ action ]
-> rule
```

`produce` returns a list of actions; actions are opaque tagged attrsets, and dispatch reads them only through `classify`. A result that is not a list is refused by name when its group's actions are read: write a single action as `[ action ]`. Dispatch reports no per-rule provenance: a group's actions are the concatenation of its surviving rules' lists.

### `fromFunction`

```nix
fromFunction : fn -> rule
```

Converts a Nix function into a rule using `builtins.functionArgs` as the condition. Detects `mkIntensional`-wrapped functions (Palmer 2024) via a four-predicate check (`isAttrs` + `name`/`__functor`/`closure`) and derives identity automatically.

`identity` is the **override handle** — `dispatch` reads it as `acc.overridden ? ${r.identity}` — so it mints, and it is derived by dispatching on the wrapped value's identity regime rather than by reading its name:

Each surviving arm carries a one-character **regime tag** before its payload, so the two never occupy one space:

| regime     | the value carries     | `identity`                                           |
| ---------- | --------------------- | ---------------------------------------------------- |
| minted     | `__mint.minted`       | `m:` + the minted identity — measured `"m:its:aaaa"` |
| unmintable | `__mint`, no `minted` | **`null` — the refusal**                             |
| unmigrated | no `__mint`           | **`null` — the refusal**                             |

**A rule built from gen-algebra's encoder (`mkIntensional`) takes the unmintable arm.** A registered
construction is compared by its declared subject and never minted, because its registry coordinate
discharges only on a declared `revision`; a digest over it would be a decision predicate, never a key.
So such a rule has no override handle, and `override` refuses it by name.

A handle must be exact. A program point is constant across a constructor's instances, so handing it out as a handle gives every value of one constructor **one** handle, and overriding any of them silently replaces the wrong rule. Where no identity can be minted the rule gets none, and `override` then throws `cannot override anonymous rule` by name — a named refusal in place of a silent wrong-rule override.

The tag is what keeps the two surviving arms disjoint. Untagged, a value merely *named* string-equal to another's minted digest yields that digest's handle, and `override` would then retarget the wrong rule while looking entirely well-formed; tagging before the payload makes that forgery inexpressible rather than unlikely.

It bounds what the substrate **derives**, not the whole namespace: an `identity` passed explicitly to `mkProduction` is a caller-supplied string in the same space and is never tagged, and `chain` renders `"chain:${a}:${b}"` by concatenation.

```nix
# { host, ... } is the condition -- required arg "host" must be in context
dispatch.fromFunction ({ host, ... }: [ (fx.spawn { kind = "user"; }) ])

# An intensional value: gen-algebra's constructor is an ENCODER --
# mkIntensional : hashIdentity -> registry -> ctor -> args -- so the program point is the
# constructor name and the registry's builder supplies the function. It is compared, never
# minted, so the rule's `identity` is null and it cannot be overridden.
dispatch.fromFunction (algebra.mkIntensional hashIdentity ruleRegistry "host-init" { })
```

### `fromFunctionMatch`

```nix
fromFunctionMatch : condition -> id -> ctx -> bool
```

Default `match` implementation for `fromFunction` rules. Checks that all required args (non-optional in `functionArgs`) are present in context. Handles `__restricted` conditions from `withCondition` by recursively matching both the original and extra conditions.

**Limitation: `id` is a bound parameter this matcher never reads.** Every branch above decides purely from `condition` and `ctx`, so two candidates with the same context match identically regardless of which `id` is being tested — `fromFunctionMatch` cannot express id-conditional dispatch; under it, an id-conditional rule silently matches every id. Reach for `adapters.select.mkMatch` when matching needs to see the id, but it is not a drop-in swap: it forwards its `ctx` argument straight to `genSelect.matches`, which expects gen-select's five-field accessor record, not this library's flat dispatch context — build the accessor context the bridge expects (see "Adapter: gen-select bridge" below) rather than handing it a `fromFunction` rule's plain context.

### `mkActions`

```nix
mkActions { groupName = [ "tag" ... ]; ... }
-> { tag = args: { __action = "tag"; } // args; ...; classify = action -> groupName; groupOfKind = tag -> groupName; }
```

Generates tagged action constructors and a `classify` function from a group declaration. Optional — complex consumers write their own constructors. `classify` maps a fired **action** (`{ __action = tag; }`) to its group; `groupOfKind` maps a bare **kind tag** to its group (the static counterpart used to discharge a rule's declared `produces` — see [Declared Stratum](#declared-stratum)). Both throw on an unknown tag.

### Declared Stratum

A rule's dispatch group (stratum) is normally learned by *firing* it: run `produce`, `classify` the actions, read off the group. That fire-and-observe **probe** is a hazard for a value-conditional rule — you must run its body against a synthetic context and swallow throws just to discover where its output belongs. The declared-stratum vocabulary lets a rule carry its stratum **as data** instead: the rule names its stratum up front, and reading it executes nothing.

A rule DECLARES its produced-kind family via `mkProduction`'s `produces` field (a list of action tags). `deriveGroup` then discharges the group by **classifying the declared kinds** — no `produce` call:

```nix
groupOf     : rule -> group | null   # read the declared stratum WITHOUT firing (null = undeclared)
producesOf  : rule -> [ tag ] | null  # read the declared produced-kind family WITHOUT firing
deriveGroup : (tag -> group) -> rule -> rule  # classify `produces`, stamp `group`; validate at definition time
```

`deriveGroup classifyKind rule` (pass `fx.groupOfKind` as `classifyKind`) stamps the rule's `group` from its declared kinds and enforces the single-group-per-rule law at **definition time**:

- declared kinds spanning more than one group abort NAMED (a rule cannot occupy two strata);
- an explicit `group` that disagrees with the classified stratum aborts NAMED — the declared-stratum / produced-kind **conflict** (the static analog of dispatch's runtime "declared group X but produced Y" throw, caught before any body runs);
- a rule without `produces` is returned unchanged (undeclared = infer as before), so the vocabulary is fully additive.

`dispatch` **honors** the declaration: a rule whose `produces` is set skips the fire-and-classify validation (its stratum is the declaration, and the declaration is trusted). Undeclared rules keep the classify-validation exactly as before — behavior is byte-identical when nothing declares.

```nix
fx   = dispatch.mkActions { structural = [ "spawn" ]; resolution = [ "edge" ]; };
rule = dispatch.deriveGroup fx.groupOfKind (dispatch.mkProduction {
  produces  = [ "edge" ];          # declared family
  identity  = "nixos-edges";
} { host = false; } (_id: _ctx: [ (fx.edge { }) ]));
dispatch.groupOf rule               # => "resolution"  (derived, never fired)
```

### Conflict Resolution

Three strategies, applied in order:

| Strategy | Tier | Mechanism                                                                      |
| -------- | ---- | ------------------------------------------------------------------------------ |
| Override | Core | Rule names identities it replaces via the `overrides` field                    |
| Priority | Core | Numeric `priority` (higher first), `exclusive` mode                            |
| Unique   | Core | `unique` mode: more than one surviving rule is refused, naming group and rules |

Dispatch reads no specificity of its own: the adapter's `selectorSpecificity` (a selector's constraint term count) is a value a caller may supply as a rule's `priority`.

**Resolution order:** override suppression → priority sort → exclusive filter → unique check → ties fire additively. Equal-priority ties are ordered deterministically by declaration order (a total-order sort, independent of `builtins.sort` stability or rule-list enumeration order).

### Rule Composition

```nix
# Narrow a rule's condition (produces a __restricted condition)
dispatch.withCondition extraCondition rule

# One rule replaces another (sugar over the overrides field)
dispatch.override { original; replacement; }

# Sequential: A's actions feed as context to B
dispatch.chain extract ruleA ruleB
```

`override`'s replacement needs an identity of its own, or none; one that keeps the original's is refused by name, at the call, since both rules would then be suppressed. Write `original // { identity = "r2"; produce = …; }` instead or, to keep the name, put the new rule in the list in place of the old one and do not call `override`. The second form matters when another rule already has `overrides = [ "r" ]`: that rule will not suppress `r2`.

`chain`'s composite identity is **null when either arm is null**. A composite is anonymous the moment any of its arms is, because the arm with no identity is the one whose distinct rules the handle can no longer tell apart. The retired `"anon"` default gave two behaviourally distinct composites one handle, which `override` then accepted precisely because it was non-null. The **mixed** pair is what forces that scope rather than the anonymous one: a rule propagating null only when *both* arms are anonymous still collides `chain(identified X, anonymous A)` with `chain(identified X, anonymous B)`.

`withCondition` already maps null to null and its `restricted:` prefix is injective on non-null identities, so of the three composite paths only `chain` defaulted.

### Group ordering (delegated to gen-graph)

Group ordering is no longer gen-dispatch's concern. Build the `groupOrder` list with [gen-graph](https://github.com/sini/gen-graph)'s topological sort (`phaseOrder`) over `before`/`after` entries and pass it to `dispatch`:

```nix
graph.phaseOrder {
  structural = graph.entryAnywhere;                 # no ordering constraints
  resolution = graph.entryAfter  [ "structural" ];  # after named groups
  collection = graph.entryBefore [ "teardown" ];    # before named groups
}                                                   # -> a valid producers-first topo order
```

### Adapter: gen-select bridge (`adapters.select`)

```nix
# Bridge gen-select selectors as gen-dispatch conditions
match = dispatch.adapters.select.mkMatch genSelect;

# CSS-like specificity counting for conflict resolution
dispatch.adapters.select.selectorSpecificity selector  # -> int
```

## Usage Example

Policy-like rules that enrich context and produce typed actions across stratified groups. Ordering comes from `gen-graph`; a single `dispatch` threads context between groups in that order:

```nix
let
  dispatch = gen-dispatch.lib;
  graph    = gen-graph.lib;

  # Define action vocabulary -- gen-dispatch classifies but doesn't interpret
  fx = dispatch.mkActions {
    structural = [ "spawn" "enrich" ];
    resolution = [ "edge" ];
  };

  rules = [
    # Function signature IS the condition (canTake pattern); a stratified dispatch needs each rule's group
    (dispatch.fromFunction ({ host, ... }: [
      (fx.enrich { key = "isNixos"; value = true; })
      (fx.spawn { kind = "user"; })
    ]) // { group = "structural"; })

    # This rule fires only after enrichment adds "isNixos" to context
    (dispatch.mkProduction { identity = "nixos-edges"; group = "resolution"; }
      { host = false; isNixos = false; }
      (_id: _ctx: [ (fx.edge { target = "logging"; }) ]))
  ];

  # The options, first: how one group's actions become context for the next.
  opts = {
    extract = actions:
      builtins.foldl' (acc: a:
        if a.__action == "enrich" then acc // { ${a.key} = a.value; } else acc
      ) {} (actions.structural or []);
    combine = ctx: ext: ctx // ext;
    # No rule below reads a fact that its own group or a later one writes, so one pass is enough.
    once = true;
  };

  # The operands, second.
  cfg = {
    inherit rules;
    id = null;
    match = dispatch.fromFunctionMatch;
    classify = fx.classify;
    # group ORDERING is gen-graph's job
    groupOrder = graph.phaseOrder {
      structural = graph.entryAnywhere;
      resolution = graph.entryAfter [ "structural" ];
    };
  };

  # One pass: the enrich→resolution cascade completes because context threads forward.
  result = dispatch.dispatch opts (cfg // { context = { host = { name = "igloo"; }; }; });
in
  result.actions   # { structural = [ enrich, spawn ]; resolution = [ edge ]; }
```

**When a rule reads a fact that its own group writes**, close the groups instead. The loop is gen-scope's `circular`, handed to `dispatch` as `iterate`:

```nix
let
  scope = gen-scope.lib;

  # `toFixpoint step from`: a circular attribute on one node. Its carrier's order is "every key kept",
  # and its height the number of keys the rules can write.
  toFixpoint = step: from:
    (scope.eval { } {
      children = _self: _id: { };
      imports = _self: _id: [ ];
      settled = scope.circular {
        carrier = {
          bottom = from;
          leq = a: b: builtins.all (k: b ? ${k} && b.${k} == a.${k}) (builtins.attrNames a);
          height = 1;
          quotient = false;
        };
      } (_self: _id: step);
    } (scope.mkRoots { parentGraph = scope.graph.node "igloo"; decls.igloo = { }; })).get "igloo" "settled";

  iterated = builtins.removeAttrs opts [ "once" ] // { iterate = toFixpoint; };
in
  (dispatch.dispatch iterated (cfg // { context = { host = { name = "igloo"; }; }; })).actions
```

One call does it all: there is no dispatch to repeat and no second one to read the actions from. This carrier refuses a step that changes the value of a key already there.

## Testing

Tests use [nix-unit](https://github.com/nix-community/nix-unit); the CI flake (`ci/`) pins nixpkgs for the harness while the library (`../lib`) takes only gen-prelude. The library is `nixpkgs.lib`-free, enforced by the `purity` suite (`ci/tests/purity.nix`).

```bash
nix develop ./ci --command ci              # all suites + the purity check, guarded
nix flake check ./ci                       # the same, plus the gates; unguarded
nix build ./ci#formatter.x86_64-linux      # then run ./result/bin/* . to format
nix repl --impure --file ci/repl.nix       # all exports in scope for interactive use
```

`ci` refuses when anything under a declared read root is unknown to git — any extension or name,
`_`-prefixed included — and the remedy is `git add` or a move. The bare `nix-unit --flake ./ci#tests`
and `nix flake check ./ci` are unguarded: they read a git-filtered copy of the tree, so an untracked
cell is silently absent and the run stays green.

There are **158 tests across 15 suites** (`nix-unit --flake ./ci#tests` ⇒ `158/158 successful`) (`rule`, `actions`, `dispatch-basic`, `dispatch-groups`, `dispatch-close`, `dispatch-nac`, `conflict`, `compose`, `declared`, `entry`, `integration`, `purity`, `door-checks`, `door-application-strictness`, `dispatch-select-adapter`). The gen-select adapter's cross-lib coverage (`dispatch-select-adapter`) lives here, against the gen-select pin `integration` already uses: this ci is the one node reaching both subjects, and hosting it in gen-harness's ci closed a revision cycle through every member's harness pin. The `dispatch-close` suite runs `iterate` through `gen-scope.circular`, a CI-only input here; the Kleene ascent itself is tested in gen-scope, and a consumer's use of the two together is in the [gen-aspects demo](https://github.com/sini/gen-aspects/tree/main/examples/demo).

## Theoretical Foundations

| Paper                                                                | Relationship                                                  | Used for                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| -------------------------------------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Forgy (1982) "RETE"                                                  | **Informed by** — vocabulary only, and the hedge is the point | Rule = condition (LHS) + action production (RHS), which is `mkProduction`'s `condition`/`produce` pair. That vocabulary is genuinely his (*LHS* 21, *RHS* 4, *production* 59, *working memory* 43; "Perform the actions in the RHS of the selected production"). ★ **What gen-dispatch declines is the paper's actual result.** RETE *is* the match algorithm — a discrimination network compiled from the patterns, through which tokens flow, and whose whole point is that match state SURVIVES BETWEEN CYCLES so a cycle costs only the change (*network* 38, *token* 64). gen-dispatch builds no network and keeps no state across calls: it is a pure function of `(rules, context)` that evaluates every rule's condition on every dispatch. So the row previously read *Implements*, and could not be defended — the borrowing is the naming of the two halves of a rule, and nothing else. Rewriting dispatch to be incremental would be a design change, not a citation change, and this row does not presuppose one |
| Ehrig et al. (2006) "Fundamentals of Algebraic Graph Transformation" | Implements                                                    | Graph rewriting rules, negative application conditions as a first-class `nac` field                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| Arntzenius & Krishnaswami (2016) "Datafun"                           | **Implements**                                                | Stratified groups: rules dispatched in a caller-supplied stratum order — group N has run before group N+1 begins, with context threaded between groups. A rule's stratum is a *static* property (discharged by classifying its declared produced kinds, `deriveGroup`), not a runtime probe. (The monotone *fixpoint* reading — iterating dispatch to convergence — belongs with the loop, in `gen-scope.circular`.)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| Palmer et al. (2024) "Intensional Functions"                         | **Informed by**                                               | Rule identity via `mkIntensional` detection (four-predicate check: `isAttrs` + `name`/`__functor`/`closure`), dispatched on the wrapped value's identity regime. **Not "Implements", and the hedge is the point:** Palmer's Fig. 5 is a conjunction over identity AND closure, and gen-dispatch neither constructs intensional functions nor sees a closure — it consumes whatever identity a producer has stamped, and on the unmigrated regime that is still a program-point name. Theorem 1 is a preservation theorem about 𝜆ITS reduction and its soundness does not transfer. What gen-dispatch owns is the **refusal**: where no identity can be minted the rule gets none, rather than a name standing in for one                                                                                                                                                                                                                                                                                                       |
| Hedin & Magnusson (2003) "JastAdd"                                   | Informed by                                                   | Open action types with framework-owned dispatch; aspect-oriented modular attribution                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| Batory (2005) "AHEAD"                                                | Informed by                                                   | Feature composition model inspires the `withCondition`/`override`/`chain` rule combinators                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| Berry & Boudol (1990) "Chemical Abstract Machine"                    | Informed by                                                   | Rules as reactions producing transformations; multiset rewriting as a dispatch metaphor                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |

## License

MIT — see `LICENSE`.
