# What Is This?

This is a reusable workflow for GitHub Actions. It is _not_ a GitHub Action. The difference is that
a reusable workflow, like this one, defines a set of jobs. An Action defines a set of steps.

## What Does It Do?

This workflow is designed to help me test my Perl projects, all of which use
[`Dist::Zilla`](https://dzil.org/). It does the following things:

- Builds a release tarball using `dzil`.
- Downloads that tarball and runs all of the tests including author, dev, etc.
- Downloads that tarball and runs the normal tests on a variety of platforms and Perls.

## How Do I Use It?

Put this in `.github/workflows/ci.yml` in your dist's repo:

```yaml
name: Run tests

on:
  - pull_request
  - push

permissions:
  contents: read

jobs:
  ci:
    uses: houseabsolute/workflow-perl-dzil-ci/.github/workflows/ci.yml@v0
    with:
      dist: My-Dist
```

The tarball that `dzil` builds needs to have a `cpanfile`, a `Makefile.PL`, and tests in both `t/`
and `xt/`.

`v0` is a branch, so you get changes as soon as I merge them. If you don't want that, use a commit
SHA instead.

The last job is named `CI Passed`, and it only succeeds if every other job did. If you want a
ruleset to require passing tests, you can require just that one check. With the example above, its
full name is `ci / CI Passed`.

### Inputs

Only `dist` is required. Inputs that take a list want a string with whitespace between the values.

| Input                           | Default  | What it does                                                                                                 |
| ------------------------------- | -------- | ------------------------------------------------------------------------------------------------------------ |
| `dist`                          |          | The name of the dist, like `My-Dist`. This must match the start of the release tarball's file name.          |
| `min-perl`                      | `5.24.4` | The oldest Perl to test with on Linux, with all three parts of the version. The latest is always tested too. |
| `with-threads`                  | `false`  | Also test on Linux with the latest Perl built with threads.                                                  |
| `with-windows`                  | `true`   | Test on Windows. Turn this off if the dist needs a system library that is hard to get there.                 |
| `extra-platforms`               |          | A list of more platforms to test on. See [below](#testing-on-more-platforms).                                |
| `perl-variants`                 |          | A list of Perls with unusual build options to test with. See [below](#testing-with-unusual-perls).           |
| `additional-modules`            |          | A list of extra modules to install before running the tests.                                                 |
| `apt-packages`                  |          | A list of apt packages to install for the author tests and for every Linux test job.                         |
| `apt-packages-for-author-tests` |          | A list of apt packages to install for just the author tests.                                                 |
| `brew-packages`                 |          | A list of Homebrew packages to install for the macOS tests.                                                  |
| `parallel-tests`                | `true`   | Run test files in parallel. Turn this off if the tests get in each other's way.                              |
| `test-timeout-minutes`          | `60`     | How long each job in the test matrix can run before it is cancelled.                                         |

There are also `repository` and `repository-ref` inputs, which are there so this repo can test
itself against real dists.

## Testing on More Platforms

The default test matrix covers Linux on x86-64, macOS on ARM64, and Windows on x86-64. The
`extra-platforms` input adds more. It takes a whitespace-separated list of these values:

| Value         | What it tests           | How it runs                                    |
| ------------- | ----------------------- | ---------------------------------------------- |
| `linux-arm64` | 64-bit ARM              | On a hosted ARM64 runner, with the latest Perl |
| `linux-i386`  | 32-bit x86              | In a Debian container on an x86-64 runner      |
| `linux-s390x` | A 64-bit big-endian CPU | In a Debian container under QEMU emulation     |

```yaml
jobs:
  ci:
    uses: houseabsolute/workflow-perl-dzil-ci/.github/workflows/ci.yml@v0
    with:
      dist: My-Dist
      extra-platforms: linux-arm64 linux-i386 linux-s390x
```

Some things to know about the container platforms:

- They use the perl that Debian ships, so they ignore `min-perl`.
- Debian builds its 32-bit perls with 64-bit integers. So `linux-i386` will catch bugs with 32-bit
  pointers and `size_t`, but not bugs that need a perl with 32-bit integers. The `int32` Perl
  [below](#testing-with-unusual-perls) is for those.
- They install `apt-packages` inside the container.
- The tests run as root. Tests that expect a permission error need to skip themselves when run as
  root.
- Docker 29.4.2 has a bug that breaks all networking in 32-bit x86 containers. When the workflow
  sees this, it runs the `linux-i386` container with Docker's seccomp filter turned off and adds a
  warning to the run.
- `linux-s390x` is emulated, so it is much slower than the others. This matters most for dists with
  a lot of XS deps to compile.

## Testing with Unusual Perls

Some bugs only show up with a Perl that was built with different options. The `perl-variants` input
adds test jobs for such Perls. It takes a whitespace-separated list of these values:

| Value               | Build options                 | What it can find                                                                   |
| ------------------- | ----------------------------- | ---------------------------------------------------------------------------------- |
| `debugging`         | `-DDEBUGGING`                 | XS code that uses Perl's C API in the wrong way, since Perl then checks a lot more |
| `int32`             | `-Uuse64bitint` on 32-bit x86 | Code that needs 64-bit integers                                                    |
| `longdouble`        | `-Duselongdouble`             | Code that expects floating point numbers to be 64-bit doubles                      |
| `quadmath`          | `-Dusequadmath`               | The same, but with 128-bit numbers                                                 |
| `threads-debugging` | `-Dusethreads -DDEBUGGING`    | The same as `debugging`, plus XS code that does not work with threads              |

```yaml
jobs:
  ci:
    uses: houseabsolute/workflow-perl-dzil-ci/.github/workflows/ci.yml@v0
    with:
      dist: My-Dist
      perl-variants: debugging int32 longdouble quadmath threads-debugging
```

Some things to know about these Perls:

- They are always the latest stable Perl, so they ignore `min-perl`.
- [Another workflow](.github/workflows/build-perl-variants.yml) in this repo builds them ahead of
  time, so a test job only has to download one. It looks for a new release of Perl once a day.
- The only things from CPAN in them are `cpanm`, `cpm`, and what `cpm` needs. The Perls in most of
  the other jobs also come with some popular modules, like `JSON` and `IO::Socket::SSL`. So if a
  test only fails with these Perls, first check that your dist declares all of its deps.
- `int32` runs in a Debian container like `linux-i386` does. So the notes
  [above](#testing-on-more-platforms) about `apt-packages`, root, and Docker 29.4.2 are true for it
  too.

## Linting

There is a second workflow that runs `precious lint --all` on your repo, using
[`precious`](https://github.com/houseabsolute/precious). Put this in `.github/workflows/lint.yml`:

```yaml
name: Lint

on:
  - pull_request
  - push

permissions:
  contents: read

jobs:
  lint:
    uses: houseabsolute/workflow-perl-dzil-ci/.github/workflows/lint.yml@v0
```

Your repo needs to have these files checked in:

- A `precious.toml` that says what to run.
- A `mise.toml` that installs `precious` and any other tools it runs that don't come from CPAN.
- A `cpanfile`. The workflow installs everything in it, including develop deps, so that is where
  tools like `perltidy` and `perlcritic` should come from.

If installing those deps needs any apt packages, list them in the `apt-packages` input.

## Can I Use This Too?

Yes? It's not really designed to be super flexible and reusable, but maybe it will work for your
needs.

Before you report any issues, here are some things I _don't_ want to do with this workflow:

- Support Perl distros that don't use `dzil`.
- Support Perl versions that aren't provided by
  [`shogo82148/actions-setup-perl`](https://github.com/shogo82148/actions-setup-perl).
- Do a lot of work on this to support a bizarre use case, where I get to decide what qualifies as
  "bizarre".

With that said, do feel free to report issues. If it's not something I want to support, that's ok. I
will politely close the issue.
