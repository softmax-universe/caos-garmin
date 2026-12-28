# The root flake's `login` package: caos-garmin-login (login.sh says what it
# does).
{ pkgs }:
pkgs.writeShellApplication {
  name = "caos-garmin-login";
  runtimeInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.gawk pkgs.openssl ];
  text = builtins.readFile ./login.sh;
}
