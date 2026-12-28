{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      workerRoot = pkgs.runCommand "w" { } ''
        mkdir -p $out
        install -m 755 ${./worker} $out/worker
      '';
    in {
      packages.${system}.caosImage = pkgs.dockerTools.buildLayeredImage {
        name = "login-test";
        tag = "latest";
        contents = [ workerRoot pkgs.bashInteractive pkgs.coreutils pkgs.openssl pkgs.cacert (import ./login { inherit pkgs; }) (import ./pack-sdk { inherit pkgs; }) ];
        config.Env = [ "PATH=/bin" "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt" ];
      };
    };
}
