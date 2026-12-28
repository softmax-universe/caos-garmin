# sdks

What monkeyc needs, one directory per packed copy: the Connect IQ SDK for
Linux and every device's files. Each evaluates to a tree holding one entry,
`garmin-sdk.tar.xz`, which rules take as their `sdk` argument; `rules/app`
and `rules/store` bind one. Every build of a caos-garmin commit uses the
same SDK and the same device files, and no build signs in to Garmin.

Garmin serves device files only to a signed-in developer, and its license
does not allow redistributing the SDK, so neither is ever committed. An entry
holds only the tarball's caos hash, which resolves only on a caos server the
tarball was imported into. The tarball is packed deterministically (sorted,
no times or owners), so importing the same one into another server gives the
same hash.

| entry | SDK | devices |
|---|---|---|
| [`connectiq-9.3.1-2026-12-28`](connectiq-9.3.1-2026-12-28/.caos-expr) | 9.3.1 | all 181, as of 2026-12-28 (pinned by `rules/app` and `rules/store`) |
| [`test-fixtures`](test-fixtures/.caos-expr) | 9.3.1 | four, for testing the rules only |

## Packing and importing

1. On your own machine (Linux or macOS):

   ```bash
   nix run github:softmax-universe/caos-garmin#pack-sdk
   ```

   It asks you to accept Garmin's SDK agreement, signs in to Garmin in your
   browser (two-step sign-in works), downloads every device's files and the
   SDK for Linux, and writes `garmin-sdk-<version>-<date>.tar.xz`, with a
   `versions.txt` inside saying what went in. The devices' simulator images
   are left out (monkeyc does not read them; `--keep-images` keeps them).
   `--version` picks another SDK.

2. Send it:

   ```bash
   nix run github:NixOS/nixpkgs/dc5d91f840324650bac8c379428c7037a416959a#sendme -- send <the tarball>
   ```

3. In caos, run `caos-std/sendme-import` with the ticket (or give the ticket
   to the agent in your caos session). It returns the tarball's hash.
4. Make a directory here, `connectiq-<version>-<date>`, whose `.caos-expr`
   is `graft --garmin-sdk.tar.xz:hash=<that hash>`, point `rules/app/DEPS`
   and `rules/store/DEPS` at it, and add it to the table above.

A watch released after the packing date has no device files in it, and a
build for it fails saying so: pack and import again.
