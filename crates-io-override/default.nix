{ lib, pkgs }:
let
  inherit (lib) optionalAttrs;
in
with pkgs;
{
  libz-sys = { features, ... }: optionalAttrs (!(features ? static)) {
    nativeBuildInputs = [ pkg-config ];
    propagatedBuildInputs = [ zlib ];
  };

  openssl-sys = { features, ... }: optionalAttrs (!(features ? vendored)) {
    nativeBuildInputs = [ pkg-config ];
    propagatedBuildInputs = [ openssl ];
  };

  # It is just a OUT_DIR shared between crates, with its path baked... It should
  # be fixed by patching every crate that depends on this really, NIX_BUILD_TOP may
  # break with sandboxing, but I have no idea on how to better handle this.
  # At least it no longer points to the stale path and will work most of the time?..
  scratch = _: {
    postConfigure = ''
      export OUT_DIR="$NIX_BUILD_TOP/rust-scratch-out-dir"
      mkdir -p "$OUT_DIR"
    '';
  };

  # Otherwise cxx.h is dangling link to the builder temporary directory.
  cxx = _: {
    postInstall = ''
      if [[ -f "$out/rust-support/links-metadata" ]]; then
        mkdir -p "$out/rust-support/include"
        cp include/cxx.h "$out/rust-support/include/cxx.h"
        substituteInPlace "$out/rust-support/links-metadata" \
          --replace-fail "$PWD/include/cxx.h" "$out/rust-support/include/cxx.h"
      fi
    '';
  };
}
