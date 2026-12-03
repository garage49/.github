# garage49 build and release rules

One set of rules for every repository built on the garage49 build farm (Owner, 2026-10-07).
The shared workflows in this repository (`garage49/.github`) implement them; a repository does not
re-implement them.

## Where a repository lives

A repository belongs in the **garage49** organization when it needs builds on the build farm or is
public. A private repository that needs neither stays under `dirty49374`.

## Packages and images

- **npm scope `@garage49` for everything** (Owner, 2026-10-07: existing `@agent-workshop/*` packages
  move to `@garage49/*` at their next release, and the old names are deprecated on npmjs pointing
  at the new ones). A private package is published only to the internal
  registry (verdaccio), a public package to npmjs. Verdaccio proxies
  `@garage49` to npmjs, so the internal registry serves both. Only garage49 npm org members can
  publish into the scope on npmjs, so outsiders cannot plant a same-named package. A private and a
  public package must never share a name.
- **Docker images** go to the internal registry. For a
  public repository it is decided per repository: the internal registry (built on the farm for
  `main` and tags only) or GHCR.
- **An image is never compiled in Docker** (Owner, 2026-10-08). The Dockerfile only assembles a
  runtime from the exact artifacts the run already built, so a release asset and the image carry
  the same bytes and nothing is built twice: npm tarballs in `<context>/npm/`, Rust release binaries
  (built in `rust:1-bookworm`, so the runtime base is Debian bookworm or newer) in
  `<path>/docker-bin/`, each named after its binary, Go static binaries in `<context>/docker-bin/`, a Rust workflow's `prebuild` output (e.g. a
  web bundle) at its `prebuild-path`, Python wheels in `<context>/wheels/`, and a static web app's
  bundle in `<context>/web/`. A Dockerfile has no build stage; a `.dockerignore` allow-list
  must admit those directories.

## Making a repository public

- A repository goes public as a **new repository** with fresh history, not by flipping the
  visibility of the private one. Nothing from the private history becomes public.
  The private repository stays as it is (it is not deleted); the public one starts from a single
  initial commit of the content chosen for publication.
- Before the first public push, its content is scanned for secrets (gitleaks) and for internal
  hostnames and addresses; internal operating notes stay out of it.
- Pull-request builds of a public repository run on GitHub-hosted runners (free and unmetered for
  public repositories); only `main` and tag builds may use the build farm.
  Two settings back this up: the farm's runner group admits public repositories (for `main` and
  tag builds), and the organization requires approval before any outside contributor's pull
  request runs a workflow at all — a fork can edit the workflow file itself, so routing alone is
  not enough.

## Triggers

| Event | Does | Publishes |
|---|---|---|
| push to `main` | test + build every target | the run's files handed between its jobs (see "Artifacts"), snapshot docker image if the repo has one |
| pull request | test + build | nothing |
| tag `vX.Y.Z` | test + build | GitHub Release assets, release docker image, package (npm …) |

- **Only a tag releases.** No branch push or merge ever publishes a release.
- **A release tag must be on `main`.** The workflow checks that the tagged commit is an ancestor of
  `main` and fails otherwise (GitHub Free does not enforce branch protection on private repos).
- Public repositories never run pull-request builds on the self-hosted runners (a fork's pull
  request could run code on them); they use GitHub-hosted runners.
- A repository whose build covers only part of it may limit `push` and `pull_request` to those
  paths plus its own `build.yml`. Tag pushes are never path-filtered, so a release always builds.

## Versions

- **Release version**: SemVer `X.Y.Z`, from the tag `vX.Y.Z`. The project's version file
  (`Cargo.toml`, `package.json`, and any further version file the repository names) must say the
  same; every build fails if they disagree. Bump the file
  in a commit on `main`, then tag that commit. Before 1.0, a breaking change bumps MINOR.
- **Snapshot version** (every non-tag build): `<next>-dev.N+g<sha>`, where `vX.Y.Z` is the last
  release tag, `<next>` is the version file's version when it is already above `X.Y.Z` (the coming
  release is declared) and `X.Y.(Z+1)` otherwise, `N` the commits since the tag and `<sha>` the
  7-character commit. It sorts after the last
  release and before the next one (the Go pseudo-version idea). Before any release:
  `<declared>-dev.N+g<sha>` with `N` = all commits. CI run numbers are not used: they are per
  workflow and cannot be recomputed from git.
- **Docker tags** cannot contain `+`: a snapshot image is `X.Y.(Z+1)-dev.N-g<sha>`, a release image
  `X.Y.Z`. `latest` is pushed only by a release, and only for services Keel deploys from `latest`.
  Deployments that are not Keel-managed pin a digest.

## Assets

`<name>-<os>-<arch>[.exe]` with `os` in `linux | macos | windows` (never `darwin`; it matches Rust's
`std::env::consts::OS`) and `arch` in `x86_64 | aarch64`. Every release carries `<asset>.sha256` beside each asset (what an
installer fetching one asset verifies) and one `SHA256SUMS` listing them all.

## Artifacts

- Files go from one job of a run to a later job of the same run only through `actions/stash-put` and
  `actions/stash-get` of this repository, never `actions/upload-artifact` or `download-artifact` directly.
- On a farm runner they go to the farm's internal object store (S3 API), named by the runner's environment
  (`INTERNAL_STASH_URL`, `INTERNAL_STASH_BUCKET`, `INTERNAL_STASH_KEY_ID`, `INTERNAL_STASH_SECRET`; a container job reads the
  same from `$RUNNER_TEMP/.stash.env`, which the runner's job-started hook writes). Every object expires after one day.
  Nothing internal is written here.
- On a GitHub-hosted runner, or when a stash is not in the internal store, the actions use GitHub's artifact storage
  instead (kept one day). `also-github: true` stores in both, for a later job on a GitHub-hosted runner (npmjs publishing
  of a public repository). GitHub's artifact storage of the free organization is 500 MB in all, which is why the farm does
  not use it.
- A run's Artifacts list on GitHub therefore stays empty; released files are GitHub Release assets, images are in the
  internal registry.

## npm packages

- The workspace root (root `package.json` with the version, `pnpm-lock.yaml`) is the repository root or
  the directory given as `path`, as for Rust and Go.
- Built **once** per run: install (`pnpm install --frozen-lockfile`), the repository's checks, then
  the build's version is stamped into every workspace package and the published packages are packed.
  Those exact tarballs are the workflow artifact, what the container installs (copied into
  `<context>/npm/`, never rebuilt from source inside Docker) and what a release publishes.
- npm tarballs are platform-independent, so they carry npm's own file name (`<scope>-<name>-<version>.tgz`),
  not `<os>-<arch>`; the release lists them in `SHA256SUMS` with a `.sha256` each.
- A release publishes the packages in the order the repository lists them (dependencies first) and
  waits until the registry serves each before the next (asked directly, past npm's cache and the
  CDN). A package the registry accepted but does not serve after 20 minutes is a warning, not a
  failed release.
- Public packages go to npmjs from a GitHub-hosted runner with npm trusted publishing: no npm
  token exists anywhere. npm can attach a trusted publisher only to an existing package, so a new
  package is first reserved by the Owner with a one-time placeholder `0.0.0` publish (2FA) and its
  trusted publisher (`<repo>`, workflow `build.yml`) is registered; the build farm owner keeps the
  script for it. Private packages go to the internal registry from the farm.
- The old `@agent-workshop/*` names are deprecated on npmjs only after the `@garage49/*` release is
  live and smoke-tested.
- Building and pushing an image is not a deployment: production upgrades of stateful services keep
  their own backup, candidate and digest-pin procedure.

## Python packages

- The version file is the project's `pyproject.toml` (`[project] version`).
- Built **once** per run, in `python:<minor>-bookworm`:
  - install the project with its test extra and run the repository's checks;
  - stamp the build's version into `pyproject.toml`, so a check comparing the version file with
    another file sees the declared version;
  - build the project's wheel;
  - download its dependencies as binary wheels for the same interpreter and platform. Nothing is
    compiled.
- Those exact wheels are the workflow artifact and what the container installs: copied into
  `<context>/wheels/`, installed with `pip install --no-index`. The runtime base is
  `python:<minor>-*-bookworm`.
- Wheels carry their own file names, not `<os>-<arch>`. A release attaches the project's wheel with
  its `.sha256`.
- There is no private Python package index; one is added when a project needs it.

## Go programs

- A Go program builds with `go-build.yml`. Go has no version file of its own, so the repository names
  one (`version-file`, a top-level `version` in a `.yaml`, `.toml` or `.json` file).
- The toolchain is the one `go.mod` asks for: the build container is `golang:<version>-bookworm`, where
  `<version>` is the `toolchain` directive, else the `go` directive, and nothing else is downloaded
  (`GOTOOLCHAIN=local`).
- Built **once** per run: the repository's checks (default `go vet ./...` and `go test -race ./...`),
  then each target cross-compiled from Linux as a static binary (`CGO_ENABLED=0`, `-trimpath`,
  `-ldflags "-s -w"`, plus `-X <version-var>=<version>` when the repository names a version
  variable). Those exact binaries are the workflow artifact, what the image copies (the
  linux-x86_64 binary in `<context>/docker-bin/`, named after the binary) and what a release
  attaches as `<name>-<os>-<arch>[.exe]`.
- The runtime base is static: a distroless `static` or `scratch` image, or any other base, since
  the binary needs no libc.

## Static web apps

- A static web app (a bundle served as files, not an npm package) builds with `web-build.yml`. The
  version file is the root `package.json` (`version`); the package manager is pnpm
  (`pnpm install --frozen-lockfile`), as for npm packages.
- Built **once** per run: install, the repository's checks, then the build's version is stamped into
  `package.json` and the bundle is built. That exact bundle is the workflow artifact, what the
  container serves (unpacked into `<context>/web/`) and what a release attaches.
- A release attaches the bundle as one tarball, `<repo>-web-<version>.tar.gz`, with its `.sha256`.
- The Dockerfile only assembles the server around it (for example `FROM nginx:alpine`, its config,
  `COPY web/ …`); runtime configuration is mounted by the deployment, never baked into the bundle.

## Rust crates

- A public crate goes to crates.io on a release tag only, from a GitHub-hosted runner with crates.io
  trusted publishing (OIDC): no crates.io token exists anywhere (Owner, 2026-10-07). The repository
  lists its crates in publish order (`crates:` of `rust-build.yml`).
- crates.io can attach a trusted publisher only to an existing crate, so a new crate is first
  reserved by the Owner: a one-time placeholder `0.0.0` publish, yanked at once, and the trusted
  publisher (`<repo>`, workflow `build.yml`) registered; the build farm owner keeps the script for it.
- A private crate goes to the internal Cargo registry on a release tag only, published by the farm
  (the same `crates:` list; the shared workflow chooses the registry by the repository's visibility).
  The registry is named `garage49`: a repository that publishes to it or depends on it declares it in
  `.cargo/config.toml` at the repository root (`[registries.garage49] index = "sparse+<internal URL>/api/v1/crates/"`;
  the shared workflow runs cargo from the root too, and cargo reads its configuration upwards from where it runs;
  the build farm owner gives the URL), and every crate of it there names it: `publish = ["garage49"]`
  on the published crate, `registry = "garage49"` on each dependency, including a workspace path
  dependency that is published too (with its `version`). Reading needs no credential; only the farm
  can publish.
- A published crate must build from its own directory: `cargo publish` packages only the crate's
  directory, so nothing it compiles (`include_str!`, `include_bytes!`, `build.rs` inputs) may point
  outside it.
- A program never fetches another private repository's source during its build (no `git = ` dependency
  on a private repository): every job's GitHub token reads only its own repository. It depends on the
  published crate instead.

## Using it

Each repository has one workflow, `.github/workflows/build.yml`, that calls the shared ones it needs
(`rust-build.yml`, `node-build.yml`, `python-build.yml`, `go-build.yml`, `web-build.yml`, or several — they fill one GitHub Release per tag). A Rust example:

```yaml
name: build
on:
  push: { branches: [main], tags: ['v*'] }
  pull_request: {}
  workflow_dispatch: {}
permissions: { contents: write, id-token: write }   # every caller grants both: shared jobs publish through OIDC
jobs:
  build:
    uses: garage49/.github/.github/workflows/rust-build.yml@main
    with:
      name: <asset base name>
      package: <cargo package>
      targets: '["linux-x86_64","macos-aarch64","macos-x86_64"]'
```

Tools the tests run (not build dependencies) come from Debian packages named in `test-packages`
(for example `poppler-utils`): they are apt-installed into the test container only, never into the build or
the image. An image that needs the same tools at run time installs them in its own Dockerfile.

A Rust **library** passes `targets: '[]'`: the version check and tests run (plus `clippy: true` for a
clippy gate), and no binaries or release assets are built.

Versions are computed in one place, `actions/version`; GitHub Releases are written in one place,
`actions/release` (`uses: garage49/.github/actions/version@main`).
This repository is public on purpose (a public repository can only call public reusable workflows),
so nothing internal — hostnames, addresses, credentials — is written here. Internal endpoints and
publish credentials live on the build farm machines (runner environment `INTERNAL_DOCKER_REGISTRY`,
`INTERNAL_NPM_REGISTRY`); GitHub Free does not give private repositories organization variables or
secrets, and the jobs that publish internally run only on the farm anyway.
