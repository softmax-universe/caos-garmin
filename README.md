# caos-garmin

Build rules for Garmin Connect IQ watch apps in caos, and for uploading them
to the Connect IQ store. Any project that `monkeyc` builds (a directory
holding `manifest.xml` and a `.jungle` file) builds into a `.prg` to
sideload or an `.iq` store package. Uploading the `.iq` as a new version of
a store app, a beta for example, gets it onto the watch with no cable: the
Connect IQ phone app installs it, and later versions arrive when the watch
syncs.

The SDK download is one cached job, shared by every app. Building needs
three things that are yours, held as [caos secrets](#secrets): the developer
key every build is signed with, a Garmin account (Garmin serves device files
only to signed-in developers), and, to upload, a store session.

## Using the rules from another repository

Name a rule by locator, pinned to a commit of this repository, and curry it
with your project. For example, as the `.caos-expr` of a directory in your
repository, with your project mounted from `DEPS` as `garmin`:

```text
curry --base:@@=github:softmax-universe/caos-garmin?rev=<sha>&dir=rules/app --project:@=DEEP-DEPS/garmin --name=myapp
```

That directory is a TOOL: run it, with `device=fr965` for
`myapp.prg`, or with no arguments for the store package `myapp.iq`. It
returns the package, `build.log` and `timings.txt`. It is a tool rather than
a job because it holds your developer key, and a secret reaches only a tool
that you granted it to and that is run as one (see [Secrets](#secrets)).
The SDK comes with the caos-garmin commit you pin, so moving to a newer SDK
is moving that pin.

To update an app in the store, curry `rules/store` the same way, with the
app's store id bound:

```text
curry --base:@@=github:softmax-universe/caos-garmin?rev=<sha>&dir=rules/store --project:@=DEEP-DEPS/garmin --name=myapp --store-id=<store id>
```

Running it with no arguments builds `myapp.iq` and uploads it as the next
version (the store's latest with its last number plus one; `version=X.Y.Z`
to choose). The result has `upload.txt`, which says what was uploaded. caos
caches a run on its inputs, so running it again on the same source does not
upload again.

[`demos/hello-garmin`](demos/hello-garmin/.caos-expr) is `rules/app` with
`DEPS` in place of a locator and a throwaway developer key.

## The rules

| rule | kind | takes | returns |
|---|---|---|---|
| [`rules/sdk`](rules/sdk/sdk.sh) | job | `version` (default `9.3.1`), `manager-version` (default `0.8.4`) | `garmin-sdk.tar`: the Connect IQ SDK for Linux and [connect-iq-sdk-manager](https://github.com/lindell/connect-iq-sdk-manager-cli); `sdk.log` |
| [`rules/build`](rules/build/build.sh) | tool | `project`, `sdk`, and the options below | `<name>.prg` (with `device`) or `<name>.iq`, `build.log`, `timings.txt` |
| [`rules/publish`](rules/publish/publish.sh) | tool | what `rules/build` takes but `device`, plus `store-id`, `version` | `<name>.iq`, `build.log`, `timings.txt`, `upload.txt` |
| [`rules/app`](rules/app/.caos-expr) | tool | `rules/build` with `sdk` bound to the pinned SDK | as `rules/build` |
| [`rules/store`](rules/store/.caos-expr) | tool | `rules/publish` with `sdk` bound to the pinned SDK | as `rules/publish` |

The build options:

- `manifest` (default `manifest.xml`) and `jungle` (default
  `monkey.jungle`; several separated by `;`), relative to the project.
- `app-id`: build under this id instead of the manifest's. Garmin requires a
  store beta to have an id of its own, so a beta is the same project with
  `app-id` set.
- `name` (default `app`): the package's file name.
- `device`: build a `.prg` for this device. Without it, the build is the
  store package for every product in the manifest (`monkeyc -e -r`).
- `key` and `devices`: the developer key and the device files as ordinary
  arguments instead of secrets. Anyone who can read a request can read its
  arguments, so `key` is for test keys only. `devices` is a tree holding
  `Devices/<device>/`, as `~/.Garmin/ConnectIQ` does.

`rules/sdk` downloads the SDK anonymously from Garmin (its list is
`developer.garmin.com/downloads/connect-iq/sdks/sdks.json`) and
connect-iq-sdk-manager from its GitHub release, checked against the
release's `checksums.txt`. Pin both versions. Using the SDK means accepting
Garmin's [Connect IQ SDK license agreement](https://developer.garmin.com/downloads/connect-iq/sdks/agreement.html).

A warm build takes about 10 seconds: unpacking the SDK, fetching the device
files and about two seconds of `monkeyc`.

## Secrets

Everything that is yours is a field of a caos secret: a text file of
`key=value` lines, one value per line. The rules read every secret granted to
the tool that is running and take the first line of each field they need,
so the fields can live in one secret or several.

| field | used by | what |
|---|---|---|
| `developer-key-base64` | every build | your developer key, the RSA key in PKCS#8 DER that every version of an app must be signed with: `base64 -w0 ~/.Garmin/developer_key.der` |
| `garmin-username`, `garmin-password` | every build; uploads | your Garmin account, for downloading device files with connect-iq-sdk-manager, and for signing in to the store. Works only for an account without two-step sign-in |
| `sdk-manager-token-base64` | every build | instead of the account, for device files: connect-iq-sdk-manager's `token.json` after its browser sign-in (which handles two-step sign-in), `base64 -w0`; `login` (below) writes it. It holds a refresh token, which lapses eventually: run `login` again and push again |
| `store-curl-base64` | uploads | instead of the account, for the store: a request of the developer dashboard copied from your browser (Uploaded Apps page, developer tools, Network, the `.../developers/<id>/apps` request, Copy as cURL (bash)), `base64 -w0`. Its cookie and headers are replayed. The session lasts about two weeks |
| `store-cookie` | uploads | like `store-curl-base64`, but only the request's `Cookie` header |
| `store-developer-id` | uploads | optional: your developer id, if the store does not say who is signed in |

Before downloading device files the rules accept Garmin's current SDK
agreement for the account (connect-iq-sdk-manager's `agreement accept`),
as `connect-iq-sdk-manager` asks you to on your own computer.

**What you grant.** Not a rule here, but the one-line directory in your
app's repository that curries it with your project bound (above). Its
evaluated tree holds everything it mounts, down to your source, so a grant
approves exactly the versions of your app you name in the reader, and a
curried argument cannot be bound again, so no caller can point the granted
tool at another project. The rule that receives the secret runs `monkeyc`
and the uploader, nothing from your project: a project's files are only
compiled.

### Writing the secret: `login`

The root flake's `login` ([`login/`](login/login.sh)) writes it on your own
machine:

```bash
nix run github:softmax-universe/caos-garmin#login -- \
  --secrets-dir <your secrets directory> \
  --store-curl <a dashboard request saved with Copy as cURL (bash)>
```

It takes your developer key (`~/.Garmin/developer_key.der`, or
`--developer-key`), asks you to accept Garmin's SDK agreement, and runs
connect-iq-sdk-manager's browser sign-in (two-step sign-in works) against a
HOME of its own, so your own `~/.Garmin/ConnectIQ` is untouched. Then it
writes `data/<name>.txt` (default name `garmin`), the value, with
`developer-key-base64`, `sdk-manager-token-base64` and, with `--store-curl`,
`store-curl-base64`, and the spec `<name>`, if absent. It grants the secret
to the tools listed in `READERS` at the top of
[`login/login.sh`](login/login.sh), for now music-controller's
`caos/garmin-beta` and `caos/garmin-app` on master; `--reader LOCATOR`
(repeatable) grants others instead:

```text
name=garmin
value:@=data/garmin.txt
# The newest 20 commits of a branch (push again after it moves):
reader:@@=git+https://github.com/<you>/<app>?ref=refs/heads/main&dir=<curry directory>
# Or whatever is in one caos session, as an agent edits it (--session-reader ID PATH):
reader:@=<path to the curry directory in the session> session=<session id>
```

The value sits under `data/` because `secrets-push` reads every top-level
file as a spec. Running it again keeps the fields it did not gather and adds
new readers to the spec, so `--skip-device-login --store-curl FILE` renews
only the store session, and `--skip-device-login --session-reader ID PATH`
only grants another session. `--help` lists the options.

Push the directory with `caos-cli secrets-push --dir=<secrets-dir> --server=<server>`,
and again whenever the branch has moved and you want its new commits to
build. The sign-in's refresh token is good until the date `login` prints;
the rules refresh the short-lived access token from it on each run, but do
not write the refreshed token back, so if Garmin turns out to retire a
refresh token once it is used, device downloads stop after the first run:
then use `garmin-username` and `garmin-password` instead. A secret reaches only requests that present your SecretReaderKey,
that is, your own sessions. caos-android's README, "Signing", is the same
scheme for an Android signing key.

Without a grant that covers the version you run, a build fails with "no
developer key" or "no device files", and an upload with "no store sign-in".

## What the image holds

[`images/garmin`](images/garmin/flake.nix): JDK 17 (the full one: the
resource compiler rasterizes images with Java2D, which needs fontconfig and a
font, here DejaVu), Python for the store client, curl, unzip, and the `/lib64`
loader for the prebuilt binaries that come with the SDK. The rules point
Java's `user.home` at the job's `HOME`, where `monkeyc` looks for
`.Garmin/ConnectIQ/Devices`.

## The store client

Garmin has no upload API. [`rules/lib/ciq_store.py`](rules/lib/ciq_store.py)
makes the developer dashboard's own calls (validate the `.iq`, then add it as
a version of the app), ported from music-controller's `scripts/ciq-upload`,
whose approach is from Traceway's `connectiq_store.py` (MIT). They are
Garmin's internals and can change; every step checks the answer and stops
with a plain message.

## How the repository is put together

The root [`.caos-expr`](.caos-expr) works as caos-android's and
caos-pebble's do. It mounts caos' core at `caos-core/`, from a pinned caos
rev, and runs caos' `deep-deps` over the tree, so any directory can name
what it depends on in a `DEPS` file and find it at `DEEP-DEPS/<name>`.

The root [`flake.lock`](flake.lock) is the one nixpkgs pin for every image
here. Move it with `caos-std/flake-update` on this directory. The root
[`flake.nix`](flake.nix) also has the one package for your own machine,
`login` ([`login/`](login/login.sh)); the images read only the lock.

## Not yet

- The simulator, and screenshots: it is a GTK/WebKit program that needs a
  display.
- Fonts for the simulator (`connect-iq-sdk-manager device download
  --include-fonts`): `monkeyc` needs only each device's `compiler.json`.
- Barrels (Monkey C libraries) from outside the project.
- Uploading a new app: the first upload, which creates the app and its store
  id, is done on the developer dashboard by hand.
