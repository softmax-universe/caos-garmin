{
  # The repository's ONE nixpkgs pin. Every image here (images/*) is a flake
  # that declares `inputs.nixpkgs`, and caos' flake-builder places this lock
  # beside it (`--lock:@=DEEP-DEPS/flake.lock`). Move the pin with caos'
  # flake-update tool on this directory, and every image follows. The images
  # read only the lock, so the outputs below re-key nothing.
  #
  # Its one output is for your own machine: `login` (login/), which gathers
  # your developer key, a Garmin sign-in and a store session into the caos
  # secret the rules read (README.md, "Secrets"):
  #   nix run github:softmax-universe/caos-garmin#login -- --secrets-dir DIR --reader LOCATOR
  description = "caos-garmin: the nixpkgs pin for every image here, and the login that writes the rules' secret";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll (pkgs: rec {
        login = import ./login { inherit pkgs; };
        default = login;
      });
    };
}
