{
  # images/garmin: the image every rule here runs on. JDK 17 for the Connect
  # IQ compiler (monkeyc is a shell script around a jar; the full JDK, since its
  # resource compiler uses Java2D), Python for the store
  # upload, and the shell tools the rule scripts use. A script worker: /worker
  # runs the `worker1` script a rule curries on.
  #
  # The SDK itself, and connect-iq-sdk-manager (which fetches device files),
  # are downloaded by rules/sdk, not built into the image. Both ship prebuilt
  # generic-Linux binaries, so the image provides the usual /lib64 loader, as
  # nix-ld would on NixOS.
  #
  # Built against the repository's root flake.lock, bound by .caos-expr.
  description = "caos-garmin: the Connect IQ compiler's runtime, for building Garmin watch apps";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };

      # What the SDK's and the SDK manager's prebuilt binaries may link.
      libs = pkgs.lib.makeLibraryPath (with pkgs; [ stdenv.cc.cc.lib zlib ]);

      # monkeyc rasterizes resources (SVG, text) with Java2D, which needs
      # fontconfig and at least one font, even headless.
      fonts = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };

      # /lib64/ld-linux-x86-64.so.2, for binaries built for a generic Linux.
      loader = pkgs.runCommand "caos-garmin-loader" { } ''
        mkdir -p $out/lib64
        ln -s ${pkgs.glibc}/lib/ld-linux-x86-64.so.2 $out/lib64/ld-linux-x86-64.so.2
      '';

      workerRoot = pkgs.runCommand "caos-garmin-worker" { } ''
        mkdir -p $out
        install -m 755 ${./worker} $out/worker
      '';
    in
    {
      packages.${system}.caosImage = pkgs.dockerTools.buildLayeredImage {
        name = "caos-garmin";
        tag = "latest";
        contents = [
          workerRoot
          loader
          pkgs.bashInteractive
          pkgs.coreutils
          pkgs.findutils
          pkgs.gnugrep
          pkgs.gnused
          pkgs.gawk
          pkgs.gnutar
          pkgs.gzip
          pkgs.unzip
          pkgs.which
          pkgs.file
          pkgs.curl
          pkgs.cacert
          pkgs.openssl
          pkgs.python3
          pkgs.jdk17
          pkgs.fontconfig
          pkgs.dejavu_fonts
        ];
        # The worker runs as an unprivileged user with HOME under /tmp.
        extraCommands = ''
          mkdir -p var/tmp
          chmod 1777 var/tmp
        '';
        config.Env = [
          "PATH=/bin"
          "JAVA_HOME=${pkgs.jdk17.home}"
          "LD_LIBRARY_PATH=${libs}"
          "FONTCONFIG_FILE=${fonts}"
          "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
          "NIX_SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        ];
      };
    };
}
