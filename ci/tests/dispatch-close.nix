# `dispatch { iterate; }`: each group is taken to its fixpoint before the next group opens. Every
# program below runs in EVERY order of its rule list; a served answer must be the same in all of them,
# and a refusal must happen in all of them.
{ genDispatch, genScope, ... }:
let
  L = import ./_close-programs.nix { inherit genDispatch genScope; };
  inherit (L)
    b
    D
    scope
    keySet
    mk
    write
    extract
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
in
{
  flake.tests.dispatch-close = {
    # 1. `c` if `a` and not `b`, beside `b` if `a`: the group's own write changes the `nac`'s answer.
    # Refused in every order; the documented loop serves `a b c`, though at the end only `b` fires.
    test-close-refuses-a-nac-its-own-group-answers = {
      expr = {
        close = closedAll { } [ "g" ] one.nac [ "a" ];
        loop = b.attrNames (wholeLoop [ "g" ] (map mk one.nac) (start [ "a" ]));
      };
      expected = {
        close = [ "refused" ];
        loop = [
          "a"
          "b"
          "c"
        ];
      };
    };

    # 2. The race: every step grows, so an ascent check alone serves `a b u`; firing `b` then `v`
    # gives `a b v`. Refused.
    test-close-refuses-the-race-an-ascent-check-serves = {
      expr = closedAll { } [ "g" ] one.race [ "a" ];
      expected = [ "refused" ];
    };

    # 3. A late override, and a late higher priority under `exclusive`: refused.
    test-close-refuses-a-late-override-and-a-late-priority = {
      expr = {
        override = closedAll { } [ "g" ] one.override [ "a" ];
        exclusive = closedAll { exclusive = true; } [ "g" ] one.exclusive [ "a" ];
      };
      expected = {
        override = [ "refused" ];
        exclusive = [ "refused" ];
      };
    };

    # 4. Controls: the same three features answered at the opening, and a positive program, are served,
    # with one answer in every order.
    test-close-serves-answers-settled-at-the-opening = {
      expr = {
        positive = closedAll { } [ "g" ] one.positive [ "a" ];
        nac = closedAll { } [ "g" ] one.nacSettled [ "a" ];
        override = closedAll { } [ "g" ] one.overrideSettled [ "a" ];
        exclusive = closedAll { exclusive = true; } [ "g" ] one.exclusiveSettled [ "a" ];
      };
      expected = {
        positive = [
          [
            "a"
            "b"
            "c"
            "d"
          ]
        ];
        nac = [
          [
            "a"
            "b"
            "c"
          ]
        ];
        override = [
          [
            "a"
            "b"
            "d"
          ]
        ];
        exclusive = [
          [
            "a"
            "b"
            "d"
          ]
        ];
      };
    };

    # 5. Two groups: group 1 closes (`b`, then `d`) before group 2 asks for the absence of `d`.
    # `a b d` in every order; the documented loop gives `a b c d`.
    test-close-two-groups-close-in-order = {
      expr = {
        close = closedAll { } order2 two [ "a" ];
        loop = b.attrNames (wholeLoop order2 (map mk two) (start [ "a" ]));
      };
      expected = {
        close = [
          [
            "a"
            "b"
            "d"
          ]
        ];
        loop = [
          "a"
          "b"
          "c"
          "d"
        ];
      };
    };

    # 6. An override found while group 1 closes (`rd` matches only after `b`) suppresses `rc` in group 2.
    test-close-carries-an-override-found-while-closing = {
      expr = closedAll { } order2 forward [ "a" ];
      expected = [
        [
          "a"
          "b"
          "d"
        ]
      ];
    };

    # 7. A body that reads an absent key: `x` is written while `b` is absent and not once `b` is there.
    # Each step combines onto the OPENING context, so `x` is dropped, and `circular`'s "every key kept"
    # order refuses the step; combining onto the running context would keep a stale `x`.
    test-close-refuses-a-body-reading-an-absent-key-through-circular = {
      expr =
        let
          rules = [
            (mk {
              h = "b";
              p = [ "a" ];
            })
            (D.mkProduction { } (keySet [ "a" ]) (_: ctx: if ctx ? b then [ ] else [ (write "g" "x") ]))
          ];
        in
        every (rs: closedWith viaCircular { } [ "g" ] rs (start [ "a" ])) rules;
      expected = [ "refused" ];
    };

    # 8. 150 random one-group programs with `nac` (about half the rules), every order (24): all orders
    # agree, and every served answer is the well-founded model's, which is total. Controls, so the sweep
    # is not vacuous: some served programs carry a `nac`, some are refused, and the documented loop is
    # wrong on some.
    test-close-random-one-group-programs-agree-with-the-well-founded-model = {
      expr = {
        allAgree = b.all (x: x.agree) sweepOne;
        servedRight = b.all (x: x.servedRight) sweepOne;
        someServedWithNac = count (x: x.served && x.hasNac) sweepOne > 0;
        someRefused = count (x: x.refused) sweepOne > 0;
        loopWrongSomewhere = count (x: x.shippedWrong) sweepOne > 0;
      };
      expected = {
        allAgree = true;
        servedRight = true;
        someServedWithNac = true;
        someRefused = true;
        loopWrongSomewhere = true;
      };
    };

    # 9. A group 1 rule that needs, or forbids, a fact only group 2 writes is refused, and so are mutual
    # rules split across the groups; the right order, and the mutual rules in one group, are served.
    test-close-refuses-a-closed-rule-a-later-group-changes = {
      expr = {
        neededLater = closedAll { } order2 later.neededLater [ "a" ];
        forbiddenLater = closedAll { } order2 later.forbiddenLater [ "a" ];
        mutual = closedAll { } order2 later.mutual [ "a" ];
        rightOrder = closedAll { } order2 later.rightOrder [ "a" ];
        oneGroup = closedAll { } order2 later.oneGroup [ "a" ];
      };
      expected = {
        neededLater = [ "refused" ];
        forbiddenLater = [ "refused" ];
        mutual = [ "refused" ];
        rightOrder = [
          [
            "a"
            "d"
          ]
        ];
        oneGroup = [
          [
            "a"
            "c"
            "d"
            "e"
          ]
        ];
      };
    };

    # 9, sweep. 150 random two-group programs without absence tests, every order: all orders agree and
    # no served answer is wrong (the least model, here the well-founded one).
    test-close-random-two-group-programs-serve-no-wrong-answer = {
      expr = {
        allAgree = b.all (x: x.agree) sweepTwo;
        servedRight = b.all (x: x.servedRight) sweepTwo;
        someServed = count (x: x.served) sweepTwo > 0;
        someRefused = count (x: x.refused) sweepTwo > 0;
      };
      expected = {
        allAgree = true;
        servedRight = true;
        someServed = true;
        someRefused = true;
      };
    };

    # 10. Without `iterate`, a group fires once, as before: the first example's one pass.
    test-iterate-absent-fires-each-group-once = {
      expr = every (rs: plain [ "g" ] rs (start [ "a" ])) [
        (mk {
          h = "b";
          p = [ "a" ];
        })
        (mk {
          h = "c";
          p = [ "b" ];
        })
      ];
      expected = [
        [
          "a"
          "b"
        ]
      ];
    };

    # 12. Three groups: `c` if `d` (group 1), an unrelated rule (group 2), `d` if `a` (group 3). Refused:
    # the final check asks every closed rule, not only the next group's.
    test-close-refuses-across-three-groups = {
      expr =
        closedAll { } [ "g1" "g2" "g3" ]
          [
            {
              h = "c";
              p = [ "d" ];
              g = "g1";
            }
            {
              h = "e";
              p = [ "a" ];
              g = "g2";
            }
            {
              h = "d";
              p = [ "a" ];
              g = "g3";
            }
          ]
          [ "a" ];
      expected = [ "refused" ];
    };

    # 13. LIMIT, pinned: a BODY that reads a later group's fact is not seen. Group 1's body writes `c`
    # only when `d` is present; group 2 writes `d`. Served `a d` in every order; `c` is lost in silence.
    test-close-limit-a-body-reading-a-later-group-is-not-seen = {
      expr = every (rs: closedWith bare { } order2 rs (start [ "a" ])) [
        (
          D.fromFunction (
            {
              a,
              d ? null,
              ...
            }:
            if d == null then [ ] else [ (write "g1" "c") ]
          )
          // {
            group = "g1";
          }
        )
        (D.mkProduction { group = "g2"; } (keySet [ "a" ]) (_: _: [ (write "g2" "d") ]))
      ];
      expected = [
        [
          "a"
          "d"
        ]
      ];
    };

    # A rule its `nac` blocks from the start to the end never fires, so a later group that makes its
    # condition true changes nothing.
    test-close-a-rule-blocked-throughout-does-not-refuse = {
      expr =
        closedAll { } order2
          [
            {
              h = "c";
              p = [ "d" ];
              n = "a";
              g = "g1";
            }
            {
              h = "d";
              p = [ "a" ];
              g = "g2";
            }
          ]
          [ "a" ];
      expected = [
        [
          "a"
          "d"
        ]
      ];
    };

    # 14. LIMIT, pinned: an absence written inside a CONDITION is not seen. `d` if `b` and not `c`, as a
    # predicate: served `a b c`, though firing `b`, `d`, `c` one at a time gives `a b c d`. The same rule
    # with the absence in `nac` is refused.
    test-close-limit-an-absence-in-a-condition-is-not-seen = {
      expr =
        let
          r = h: when: D.mkProduction { } when (_: _: [ (write "g" h) ]);
          run =
            rs:
            (D.dispatch (threaded // closing bare) {
              rules = rs;
              id = null;
              match = predMatch;
              classify = a: a.__action;
              groupOrder = [ "g" ];
              context = start [ "a" ];
            }).context;
        in
        {
          inCondition = every run [
            (r "b" (c: c ? a))
            (r "c" (c: c ? a))
            (r "d" (c: c ? b && !(c ? c)))
          ];
          inNac =
            closedAll { } [ "g" ]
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
                  n = "c";
                }
              ]
              [ "a" ];
        };
      expected = {
        inCondition = [
          [
            "a"
            "b"
            "c"
          ]
        ];
        inNac = [ "refused" ];
      };
    };

    # MEASURED, pinned as found: a CHANGED VALUE is not seen by the refusal check, which asks only
    # whether facts are present. `b = 1` at the start; `b := 5` if `a`; `c := b * 2` if `b`. One pass
    # serves the stale `c = 2`. Under `iterate`, the plain iterator (stops when nothing changes) reaches
    # `c = 10`, and `circular` with the "every key kept" order refuses the step, since `b` changed.
    test-close-measured-a-changed-value = {
      expr =
        let
          valued = k: v: {
            __action = "g";
            key = k;
            value = v;
          };
          rules = [
            (D.mkProduction { identity = "set-b"; } (keySet [ "a" ]) (_: _: [ (valued "b" 5) ]))
            (D.mkProduction { identity = "double-b"; } (keySet [ "b" ]) (_: ctx: [ (valued "c" (ctx.b * 2)) ]))
          ];
          from = {
            a = true;
            b = 1;
          };
          read =
            f: rs:
            let
              t = b.tryEval (b.deepSeq (f rs) (f rs));
            in
            if t.success then
              {
                inherit (t.value) b;
                c = t.value.c or null;
              }
            else
              "refused";
          everyOrder =
            f:
            map b.fromJSON (
              b.attrNames (
                b.listToAttrs (
                  map (o: {
                    name = b.toJSON (read f o);
                    value = null;
                  }) (perms rules)
                )
              )
            );
        in
        {
          plain = everyOrder (rs: plain [ "g" ] rs from);
          closeBare = everyOrder (rs: closedWith bare { } [ "g" ] rs from);
          closeCircular = everyOrder (rs: closedWith viaCircular { } [ "g" ] rs from);
        };
      expected = {
        plain = [
          {
            b = 5;
            c = 2;
          }
        ];
        closeBare = [
          {
            b = 5;
            c = 10;
          }
        ];
        closeCircular = [ "refused" ];
      };
    };

    # MEASURED, pinned as found: a BODY that reads a fact its own group writes. `b` if `a`; beside it a
    # body reading `b ? null` that writes `c` once `b` is there. One pass gives `a b`; `iterate` gives
    # `a b c`, through either iterator.
    test-close-measured-a-body-reading-its-own-group = {
      expr =
        let
          rules = [
            (mk {
              h = "b";
              p = [ "a" ];
            })
            (D.fromFunction (
              {
                a,
                b ? null,
                ...
              }:
              if b == null then [ ] else [ (write "g" "c") ]
            ))
          ];
        in
        {
          plain = every (rs: plain [ "g" ] rs (start [ "a" ])) rules;
          closeBare = every (rs: closedWith bare { } [ "g" ] rs (start [ "a" ])) rules;
          closeCircular = every (rs: closedWith viaCircular { } [ "g" ] rs (start [ "a" ])) rules;
        };
      expected = {
        plain = [
          [
            "a"
            "b"
          ]
        ];
        closeBare = [
          [
            "a"
            "b"
            "c"
          ]
        ];
        closeCircular = [
          [
            "a"
            "b"
            "c"
          ]
        ];
      };
    };
  };
}
