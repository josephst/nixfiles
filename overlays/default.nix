{ inputs, ... }:
let
  channels = final: _prev: {
    # Keep a stable package set available for regressions in unstable.
    stable = import inputs.nixpkgs-stable {
      inherit (final.stdenv.hostPlatform) system;
      config.allowUnfree = true;
    };
  };

  # Add repository-local packages to the main package namespace.
  additions = import ./additions.nix;

  # TODO: Remove this override once the upstream LLVM 23 fix for nixd reaches our unstable pin.
  stableNixd = final: _prev: {
    nixd = final.stable.nixd;
  };
in
{
  inherit stableNixd;

  default =
    final: prev:
    (additions final prev)
    // (channels final prev)
    // prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin (
      (stableNixd final prev)
      // {
        # TODO: Remove once unstable builds Zig 0.16 on Darwin again (needed by herdr).
        zig_0_16 = final.stable.zig_0_16;
      }
    );
}
