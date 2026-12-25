# The programs, iterators and readers the `iterate` cells run, shared with the probes that measure them
# beside the suite. A `_` file: the test tree's importer skips it.
{ genDispatch, genScope }:
let
  b = builtins;
  D = genDispatch;
  scope = genScope;
  inherit (import ./_modes.nix) names once closing;

  # ── small rule programs over context keys ──
  # a rule: { h; p ? [ ]; n ? null; id ? null; o ? [ ]; pri ? 0; g ? null; }
  keySet =
    ks:
    b.listToAttrs (
      map (name: {
        inherit name;
        value = false;
      }) ks
    );
  mk =
    r:
    D.mkProduction {
      identity = r.id or null;
      overrides = r.o or [ ];
      priority = r.pri or 0;
      group = r.g or null;
      nac = if (r.n or null) == null then null else keySet [ r.n ];
    } (keySet (r.p or [ ])) (_: _: [ (write (r.g or "g") r.h) ]);
  write = g: h: {
    __action = g;
    key = h;
  };
  # an action may carry a value; one with none writes `true`
  extract =
    acts:
    b.listToAttrs (
      map (a: {
        name = a.key;
        value = a.value or true;
      }) (b.concatLists (b.attrValues acts))
    );
  threaded = {
    inherit extract;
    combine = c: d: c // d;
  };
  cfgOf = order: rules: {
    inherit rules;
    id = null;
    match = D.fromFunctionMatch;
    classify = a: a.__action;
    groupOrder = order;
  };
  start =
    ks:
    b.listToAttrs (
      map (name: {
        inherit name;
        value = true;
      }) ks
    );

  # the plain iterator: stops when a step changes nothing
  bare =
    step: from:
    let
      go =
        n: x:
        let
          y = step x;
        in
        if y == x then
          x
        else if n == 0 then
          throw "dispatch-close: did not settle"
        else
          go (n - 1) y;
    in
    go 2000 from;
  # the documented iterator: gen-scope's circular attribute, order "every key kept"
  viaCircular =
    step: from:
    (scope.eval { }
      {
        children = _: _: { };
        imports = _: _: [ ];
        cc = scope.circular {
          carrier = {
            bottom = from;
            leq = x: y: b.all (k: y ? ${k} && y.${k} == x.${k}) (b.attrNames x);
            height = 8;
            quotient = false;
          };
        } (_: _: step);
      }
      (
        scope.mkRoots {
          parentGraph = scope.graph.node "n";
          decls.n = { };
        }
      )
    ).get
      "n"
      "cc";

  ctxOf = r: b.attrNames r.context;
  # the documented loop: the WHOLE dispatch iterated, then one dispatch to read the context
  wholeLoop =
    order: rules: from:
    let
      c = cfgOf order rules;
      end = bare (ctx: (D.dispatch (threaded // once) (c // { context = ctx; })).context) from;
    in
    (D.dispatch (threaded // once) (c // { context = end; })).context;
  closedWith =
    close: opts: order: rules: from:
    (D.dispatch (threaded // closing close // opts) (cfgOf order rules // { context = from; })).context;
  plain =
    order: rules: from:
    (D.dispatch (threaded // once) (cfgOf order rules // { context = from; })).context;

  # every order of a list
  perms =
    l:
    if l == [ ] then
      [ [ ] ]
    else
      b.concatLists (
        b.genList (
          i:
          let
            x = b.elemAt l i;
            rest = b.genList (j: b.elemAt l (if j < i then j else j + 1)) (b.length l - 1);
          in
          map (p: [ x ] ++ p) (perms rest)
        ) (b.length l)
      );
  # one outcome per order: the sorted keys served, or "refused"
  outcome =
    f:
    let
      t = b.tryEval (b.deepSeq (f null) (f null));
    in
    if t.success then b.attrNames t.value else "refused";
  outs =
    run: rules:
    b.foldl' (acc: o: acc // { ${b.toJSON o} = null; }) { } (map (o: outcome (_: run o)) (perms rules));
  # the outcomes over every order, deduplicated: one entry means every order agreed
  every = run: rules: map b.fromJSON (b.attrNames (outs run rules));
  closedAll =
    opts: order: rs: from:
    every (rules: closedWith bare opts order rules (start from)) (map mk rs);

  # ── programs (appendix B of the spec) ──
  one = {
    positive = [
      {
        h = "b";
        p = [ "a" ];
      }
      {
        h = "c";
        p = [ "b" ];
      }
      {
        h = "d";
        p = [ "c" ];
      }
    ];
    nac = [
      {
        h = "b";
        p = [ "a" ];
      }
      {
        h = "c";
        p = [ "a" ];
        n = "b";
      }
    ];
    # an ascent check alone serves this one: `u` wins only because `v` had one step further to go
    race = [
      {
        h = "b";
        p = [ "a" ];
      }
      {
        h = "u";
        p = [ "a" ];
        n = "v";
      }
      {
        h = "v";
        p = [ "b" ];
        n = "u";
      }
    ];
    override = [
      {
        h = "b";
        p = [ "a" ];
      }
      {
        h = "c";
        p = [ "a" ];
        id = "rc";
      }
      {
        h = "d";
        p = [ "b" ];
        id = "rd";
        o = [ "rc" ];
      }
    ];
    exclusive = [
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
      }
    ];
    nacSettled = [
      {
        h = "b";
        p = [ "a" ];
      }
      {
        h = "c";
        p = [ "a" ];
        n = "z";
      }
      {
        h = "d";
        p = [ "b" ];
        n = "a";
      }
    ];
    overrideSettled = [
      {
        h = "b";
        p = [ "a" ];
      }
      {
        h = "c";
        p = [ "a" ];
        id = "rc";
      }
      {
        h = "d";
        p = [ "a" ];
        id = "rd";
        o = [ "rc" ];
      }
    ];
    exclusiveSettled = [
      {
        h = "b";
        p = [ "a" ];
        pri = 5;
      }
      {
        h = "c";
        p = [ "a" ];
      }
      {
        h = "d";
        p = [ "b" ];
        pri = 5;
      }
    ];
  };
  two = [
    {
      h = "b";
      p = [ "a" ];
      g = "g1";
    }
    {
      h = "d";
      p = [ "b" ];
      g = "g1";
    }
    {
      h = "c";
      p = [ "a" ];
      n = "d";
      g = "g2";
    }
  ];
  order2 = [
    "g1"
    "g2"
  ];
  forward = [
    {
      h = "b";
      p = [ "a" ];
      g = "g1";
    }
    {
      h = "d";
      p = [ "b" ];
      id = "rd";
      o = [ "rc" ];
      g = "g1";
    }
    {
      h = "c";
      p = [ "a" ];
      id = "rc";
      g = "g2";
    }
  ];
  later = rec {
    neededLater = [
      {
        h = "c";
        p = [ "d" ];
        g = "g1";
      }
      {
        h = "d";
        p = [ "a" ];
        g = "g2";
      }
    ];
    forbiddenLater = [
      {
        h = "c";
        p = [ "a" ];
        n = "d";
        g = "g1";
      }
      {
        h = "d";
        p = [ "a" ];
        g = "g2";
      }
    ];
    mutual = [
      {
        h = "c";
        p = [ "a" ];
        g = "g1";
      }
      {
        h = "d";
        p = [ "c" ];
        g = "g2";
      }
      {
        h = "e";
        p = [ "d" ];
        g = "g1";
      }
    ];
    rightOrder = [
      {
        h = "d";
        p = [ "a" ];
        g = "g1";
      }
      {
        h = "c";
        p = [ "a" ];
        n = "d";
        g = "g2";
      }
    ];
    oneGroup = map (x: x // { g = "g1"; }) mutual;
  };

  # ── random programs: four rules over five facts, from sha256 digits of a numbered seed ──
  facts = [
    "a"
    "b"
    "c"
    "d"
    "e"
  ];
  hexVal =
    c:
    (b.listToAttrs (
      b.genList (k: {
        name = b.substring k 1 "0123456789abcdef";
        value = k;
      }) 16
    )).${c};
  digitsOf = seed: map hexVal (b.genList (k: b.substring k 1 (b.hashString "sha256" seed)) 64);
  pick = l: d: b.elemAt l (d - (b.length l) * (d / (b.length l)));
  randomProgram =
    {
      seed,
      withNac,
      groups,
    }:
    let
      ds = digitsOf seed;
      at = k: b.elemAt ds k;
    in
    b.genList (
      i:
      let
        o = 4 * i;
      in
      {
        h = pick facts (at o);
        p = [ (pick facts (at (o + 1))) ];
      }
      // (if withNac && (at (o + 2)) >= 8 then { n = pick facts (at (o + 3)); } else { })
      // (
        if groups then { g = if (at (o + 2)) - 2 * ((at (o + 2)) / 2) == 0 then "g1" else "g2"; } else { }
      )
    ) 4;
  # the reference: the well-founded model of the same rules, read as a logic program
  wfModel =
    rs:
    scope.wellFoundedModel [ ] (
      scope.mkProgram (
        [ { head = "a"; } ]
        ++ map (
          r:
          {
            head = r.h;
            pos = r.p;
          }
          // (if (r.n or null) == null then { } else { neg = [ r.n ]; })
        ) rs
      )
    );
  sweep =
    {
      tag,
      withNac,
      groups,
      order,
      closeArm,
    }:
    b.genList (
      i:
      let
        rs = randomProgram {
          seed = "${tag}-${toString i}";
          inherit withNac groups;
        };
        m = wfModel rs;
        orders = every (rules: closeArm order rules (start [ "a" ])) (map mk rs);
        served = orders != [ "refused" ] && b.length orders == 1;
        hasNac = b.any (r: (r.n or null) != null) rs;
        total = m.undefinedAtoms == [ ];
        truth = b.sort b.lessThan m.trueAtoms;
        shipped = b.attrNames (wholeLoop order (map mk rs) (start [ "a" ]));
      in
      {
        agree = b.length orders == 1;
        inherit served hasNac total;
        refused = orders == [ "refused" ];
        servedRight = !served || (total && b.head orders == truth);
        shippedWrong = total && shipped != truth;
      }
    ) 150;
  count = f: xs: b.length (b.filter f xs);
  sweepOne = sweep {
    tag = "one";
    withNac = true;
    groups = false;
    order = [ "g" ];
    closeArm =
      order: rules: from:
      closedWith bare { } order rules from;
  };
  sweepTwo = sweep {
    tag = "two";
    withNac = false;
    groups = true;
    order = order2;
    closeArm =
      order: rules: from:
      closedWith bare { } order rules from;
  };

  # the select-style match for the absence-in-condition limit: a condition is a predicate on the context
  predMatch =
    cond: _id: ctx:
    cond ctx;
in
{
  inherit
    b
    D
    scope
    keySet
    mk
    write
    extract
    names
    once
    closing
    threaded
    cfgOf
    start
    bare
    viaCircular
    ctxOf
    wholeLoop
    closedWith
    plain
    perms
    outcome
    outs
    every
    closedAll
    one
    two
    order2
    forward
    later
    facts
    hexVal
    digitsOf
    pick
    randomProgram
    wfModel
    sweep
    count
    sweepOne
    sweepTwo
    predMatch
    ;
}
