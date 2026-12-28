{
  # The repository's ONE nixpkgs pin. Every image here (images/*) is a flake
  # that declares `inputs.nixpkgs`, and caos' flake-builder places this lock
  # beside it (`--lock:@=DEEP-DEPS/flake.lock`). Move the pin with caos'
  # flake-update tool on this directory, and every image follows. The images
  # read only the lock, so the outputs below re-key nothing.
  #
  # Its outputs are for your own machine:
  #   pack-sdk (pack-sdk/): packs the Connect IQ SDK and every device's files
  #     into one tarball for caos, once per SDK (sdks/README.md);
  #   login (login/): writes the caos secret the rules read, your developer
  #     key and a store session (README.md, "Secrets").
  #   nix run github:softmax-universe/caos-garmin#pack-sdk
  #   nix run github:softmax-universe/caos-garmin#login -- --secrets-dir DIR
  description = "caos-garmin: the nixpkgs pin for every image here, and the commands that pack the SDK and write the rules' secret";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll (pkgs: rec {
        login = import ./login { inherit pkgs; };
        pack-sdk = import ./pack-sdk { inherit pkgs; };
        default = login;
      });
    };
}
