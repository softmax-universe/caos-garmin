# The root flake's `pack-sdk` package: caos-garmin-pack-sdk (pack-sdk.sh says
# what it does). connect-iq-sdk-manager is not in nixpkgs, so this takes its
# release binary (static Go), checked against the digests its release
# publishes.
{ pkgs }:
let
  version = "0.8.4";
  assets = {
    x86_64-linux = { os = "Linux_x86_64"; sha256 = "5d57b8f9cfcd02d3b3f48e19d6daca0480e4c6f627926f15d8617ef8a6f57e0b"; };
    aarch64-linux = { os = "Linux_ARM64"; sha256 = "51f57489f0bfb549809631881bbaf04b79c3bd856180ca58e26cb1ac4a8e2f0e"; };
    x86_64-darwin = { os = "Darwin_x86_64"; sha256 = "d355fb6f4b448a2e4b551864d8e900caf6d1f57d9116a72c2d7347b7fd315749"; };
    aarch64-darwin = { os = "Darwin_ARM64"; sha256 = "afc3903034ec081942f3480ec140859d0bb73158c1a6badd64b57f88f6bf936b"; };
  };
  asset = assets.${pkgs.stdenv.hostPlatform.system};
  manager = pkgs.stdenvNoCC.mkDerivation {
    pname = "connect-iq-sdk-manager";
    inherit version;
    src = pkgs.fetchurl {
      url = "https://github.com/lindell/connect-iq-sdk-manager-cli/releases/download/v${version}/connect-iq-sdk-manager-cli_${version}_${asset.os}.tar.gz";
      inherit (asset) sha256;
    };
    sourceRoot = ".";
    dontBuild = true;
    installPhase = ''
      install -Dm755 connect-iq-sdk-manager $out/bin/connect-iq-sdk-manager
    '';
  };
in
pkgs.writeShellApplication {
  name = "caos-garmin-pack-sdk";
  # GNU tar on every system, for --sort and --mtime: the same inputs pack
  # to the same bytes, and so to the same caos hash.
  runtimeInputs = [ manager pkgs.coreutils pkgs.findutils pkgs.gnugrep pkgs.gnutar pkgs.xz pkgs.unzip pkgs.curl pkgs.jq ];
  text = builtins.readFile ./pack-sdk.sh;
}
