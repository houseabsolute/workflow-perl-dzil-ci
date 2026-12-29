# What Is This?

This is a reusable workflow for GitHub Actions. It is _not_ a GitHub Action. The difference is that
a reusable workflow, like this one, defines a set of jobs. An Action defines a set of steps.

## What Does It Do?

This workflow is designed to help me test my Perl projects, all of which use
[`Dist::Zilla`](https://dzil.org/). It does the following things:

- Builds a release tarball using `dzil`.
- Downloads that tarball and runs all of the tests including author, dev, etc.
- Downloads that tarball and runs the normal tests on a variety of platforms and Perls.

## Testing on More Platforms

The default test matrix covers Linux on x86-64, macOS on ARM64, and Windows on x86-64. The
`extra-platforms` input adds more. It takes a whitespace-separated list of these values:

| Value         | What it tests           | How it runs                                    |
| ------------- | ----------------------- | ---------------------------------------------- |
| `linux-arm64` | 64-bit ARM              | On a hosted ARM64 runner, with the latest Perl |
| `linux-i386`  | 32-bit x86              | In a Debian container on an x86-64 runner      |
| `linux-armv7` | 32-bit ARM              | In a Debian container on an ARM64 runner       |
| `linux-s390x` | A 64-bit big-endian CPU | In a Debian container under QEMU emulation     |

```yaml
jobs:
  ci:
    uses: houseabsolute/workflow-perl-dzil-ci/.github/workflows/ci.yml@v0
    with:
      dist: My-Dist
      extra-platforms: linux-arm64 linux-i386 linux-armv7 linux-s390x
```

Some things to know about the container platforms:

- They use the perl that Debian ships, so they ignore `min-perl`.
- Debian builds its 32-bit perls with 64-bit integers. These platforms will catch bugs with 32-bit
  pointers and `size_t`, but not bugs that need a perl with 32-bit integers.
- They install `apt-packages` inside the container.
- The tests run as root. Tests that expect a permission error need to skip themselves when run as
  root.
- Docker 29.4.2 has a bug that breaks all networking in 32-bit x86 containers. When the workflow
  sees this, it runs the `linux-i386` container with Docker's seccomp filter turned off and adds a
  warning to the run.
- `linux-s390x` is emulated, so it is much slower than the others. This matters most for dists with
  a lot of XS deps to compile.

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
