# caos-garmin

Build rules for Garmin Connect IQ watch apps in caos, and for uploading them
to the Connect IQ store. Any project that `monkeyc` builds (a directory
holding `manifest.xml` and a `.jungle` file) builds into a `.prg` to
sideload or an `.iq` store package. Uploading the `.iq` as a new version of
a store app, a beta for example, gets it onto the watch with no cable: the
Connect IQ phone app installs it, and later versions arrive when the watch
syncs.

The Connect IQ SDK and every device's files are packed once, on your own
machine, into one tarball that caos holds by hash ([`sdks/`](sdks/README.md)),
as caos-apple holds an Apple SDK. Every build of a caos-garmin commit uses
the same SDK and device files, and no build signs in to Garmin. What builds
still need from you is held as [caos secrets](#secrets): the developer key
every build is signed with and, to upload, a store session.

## Using the rules from another repository

Name a rule by locator, pinned to a commit of this repository, and curry it
with your project. For example, as the `.caos-expr` of a directory in your
repository, with your project mounted from `DEPS` as `garmin`:

```text
curry --base:@@=github:softmax-universe/caos-garmin?rev=<sha>&dir=rules/app --project:@=DEEP-DEPS/garmin --name=myapp
```

That directory is a TOOL: run it, with `device=fr965` for
`myapp.prg`, or with no arguments for the store package `myapp.iq`. It
returns the package, `build.log`, `timings.txt` and `sdk-versions.txt`
(what the SDK tarball holds). It is a tool rather than a job because it
holds your developer key, and a secret reaches only a tool that you granted
it to and that is run as one (see [Secrets](#secrets)). The SDK comes with
the caos-garmin commit you pin, so moving to a newer SDK is moving that pin.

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
`DEPS` in place of a locator and a throwaway developer key; it needs no
secret.

## The rules

| rule | kind | takes | returns |
|---|---|---|---|
| [`rules/build`](rules/build/build.sh) | tool | `project`, `sdk` (an [`sdks/`](sdks/README.md) entry), and the options below | `<name>.prg` (with `device`) or `<name>.iq`, `build.log`, `timings.txt`, `sdk-versions.txt` |
| [`rules/publish`](rules/publish/publish.sh) | tool | what `rules/build` takes but `device`, plus `store-id`, `version` | `<name>.iq`, `build.log`, `timings.txt`, `sdk-versions.txt`, `upload.txt` |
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
- `name-suffix`: text appended to the app's name, the one the watch shows,
  in the build only.
- `version-in-name` (`rules/publish`, `rules/store`): `true` appends the
  version being uploaded to the app's name, so the watch says which version
  it runs. The version is asked of the store before the build.
- `key`: the developer key as an ordinary argument instead of a secret.
  Anyone who can read a request can read its arguments, so it is for test
  keys only.

A product or device the SDK tarball has no files for fails the build with
its name: a watch newer than the packing needs a new one
([`sdks/README.md`](sdks/README.md)). Using the SDK means accepting Garmin's
[Connect IQ SDK license agreement](https://developer.garmin.com/downloads/connect-iq/sdks/agreement.html),
which `pack-sdk` asks you to.

A warm build takes a few seconds: unpacking the SDK tarball and about two
seconds of `monkeyc`.

## Secrets

Everything that is yours is a field of a caos secret: a text file of
`key=value` lines, one value per line. The rules read every secret granted to
the tool that is running and take the first line of each field they need,
so the fields can live in one secret or several.

| field | used by | what |
|---|---|---|
| `developer-key-base64` | every build | your developer key, the RSA key in PKCS#8 DER that every version of an app must be signed with: `base64 -w0 ~/.Garmin/developer_key.der` |
| `store-curl-base64` | uploads | a request of the developer dashboard copied from your browser (Uploaded Apps page, developer tools, Network, the `.../developers/<id>/apps` request, Copy as cURL (bash)), `base64 -w0`. Its cookie and headers are replayed. The session lasts about two weeks |
| `store-cookie` | uploads | like `store-curl-base64`, but only the request's `Cookie` header |
| `garmin-username`, `garmin-password` | uploads | instead of a copied session: your Garmin account. Works only for an account without two-step sign-in |
| `store-developer-id` | uploads | optional: your developer id, if the store does not say who is signed in |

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
`--developer-key`) and, with `--store-curl`, the store session, and writes
`data/<name>.txt` (default name `garmin`), the value, and the spec `<name>`,
if absent. It grants the secret to the tools listed in `READERS` at the top
of [`login/login.sh`](login/login.sh), for now music-controller's
`caos/garmin-beta` and `caos/garmin-app` on master; `--reader LOCATOR`
(repeatable) grants others instead:

```text
name=garmin
value:@=data/garmin.txt
# The newest 20 commits of a branch (push again after it moves):
reader:@@=git+https://github.com/<you>/<app>?ref=refs/heads/main&dir=<curry directory>
# Or whatever is in one caos session, as an agent edits it (add by hand):
reader:@=<path to the curry directory in the session> session=<session id>
```

The value sits under `data/` because `secrets-push` reads every top-level
file as a spec. Running it again keeps the fields it did not gather and adds
missing readers to the spec, so `--store-curl FILE` alone renews the store
session, and lines you add to the spec by hand (session grants) stay.
`--help` lists the options.

Push the directory with `caos-cli secrets-push --dir=<secrets-dir> --server=<server>`,
and again whenever the branch has moved and you want its new commits to
build. A secret reaches only requests that present your SecretReaderKey,
that is, your own sessions. caos-android's README, "Signing", is the same
scheme for an Android signing key.

Without a grant that covers the version you run, a build fails with "no
developer key", and an upload with "no store sign-in".

## What the image holds

[`images/garmin`](images/garmin/flake.nix): JDK 17 (the full one: the
resource compiler rasterizes images with Java2D, which needs fontconfig and a
font, here DejaVu), Python for the store client, xz and tar for the SDK
tarball, and the `/lib64` loader for the prebuilt binaries that come with the
SDK. The rules point Java's `user.home` at the job's `HOME`, where `monkeyc`
looks for `.Garmin/ConnectIQ/Devices`, and link the tarball's `Devices/`
there.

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
[`flake.nix`](flake.nix) also has the two packages for your own machine,
`pack-sdk` ([`pack-sdk/`](pack-sdk/pack-sdk.sh)) and `login`
([`login/`](login/login.sh)); the images read only the lock.

## Not yet

- The simulator, and screenshots: it is a GTK/WebKit program that needs a
  display.
- Fonts for the simulator: `monkeyc` reads only each device's files.
- Barrels (Monkey C libraries) from outside the project.
- Uploading a new app: the first upload, which creates the app and its store
  id, is done on the developer dashboard by hand.
