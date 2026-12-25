# How a `dispatch` call that passes facts on says how a group runs. The option names are spelled here
# for every cell; `lib/core/dispatch.nix` spells them once for the library.
rec {
  names = {
    repeat = "iterate";
    once = "once";
  };
  once = {
    ${names.once} = true;
  };
  closing = iterator: { ${names.repeat} = iterator; };
}
