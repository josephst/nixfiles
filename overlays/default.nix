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
in
{
  default =
    final: prev:
    (additions final prev)
    // (channels final prev)
    // prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
      # TODO: Remove this override once the upstream LLVM 23 fix for nixd reaches our unstable pin.
      nixd = final.stable.nixd;

      # TODO: Remove once unstable builds Zig 0.16 on Darwin again (needed by herdr).
      zig_0_16 = final.stable.zig_0_16;
    };
}
