use strict;
use warnings;
use autodie;

use JSON::PP qw( encode_json );

my $min_perl     = shift;
my $with_threads = shift;
my $with_windows = shift;

# Whitespace-separated, like the other list inputs to this workflow.
my @extra_platforms = grep {length} split /\s+/, shift // q{};

my @jobs = (
    {
        name           => "Linux (Perl $min_perl)",
        'runs-on'      => 'ubuntu-latest',
        'perl-version' => $min_perl,
    },
    {
        name           => 'Linux (Perl latest)',
        'runs-on'      => 'ubuntu-latest',
        'perl-version' => 'latest',
    },
    {
        name           => 'macOS',
        'runs-on'      => 'macos-latest',
        'perl-version' => 'latest',
    },
);

if ( ( $with_windows // 'true' ) eq 'true' ) {
    push @jobs, {
        name           => 'Windows',
        'runs-on'      => 'windows-latest',
        'perl-version' => 'latest',
    };
}

if ( $with_threads eq 'true' ) {
    push @jobs, {
        name           => 'Linux (threaded Perl)',
        'runs-on'      => 'ubuntu-latest',
        'perl-version' => 'latest',
        'multi-thread' => $JSON::PP::true,
    };
}

# There are no hosted runners for most of these, so they run the tests in a Debian container
# instead. Debian is the one base image that covers every CPU type here, which the official perl
# image does not. The price is that we test with Debian's perl and not the latest one.
my $container_image = 'docker.io/library/debian:trixie';

# GitHub has no `ubuntu-latest-arm` label, so the ARM64 runners have to name an Ubuntu version. This
# should be the version that `ubuntu-latest` points to, and it needs a bump by hand when that moves.
my $arm64_runner = 'ubuntu-26.04-arm';

my %extra_platforms = (
    'linux-arm64' => {
        name           => 'Linux (ARM64)',
        'runs-on'      => $arm64_runner,
        'perl-version' => 'latest',
    },

    # The x86-64 runners can run 32-bit x86 code directly.
    'linux-i386' => {
        name                 => 'Linux (32-bit x86)',
        'runs-on'            => 'ubuntu-latest',
        'container-image'    => $container_image,
        'container-platform' => 'linux/386',
    },

    # The CPUs in the ARM64 runners can also run 32-bit ARM code, so this needs no emulation.
    'linux-armv7' => {
        name                 => 'Linux (32-bit ARM)',
        'runs-on'            => $arm64_runner,
        'container-image'    => $container_image,
        'container-platform' => 'linux/arm/v7',
    },

    # This is the only big-endian platform here. It is emulated with QEMU, so it is slow.
    'linux-s390x' => {
        name                 => 'Linux (s390x, big-endian)',
        'runs-on'            => 'ubuntu-latest',
        'container-image'    => $container_image,
        'container-platform' => 'linux/s390x',
        qemu                 => 's390x',
    },
);

my %seen;
for my $platform ( grep { !$seen{$_}++ } @extra_platforms ) {
    my $job = $extra_platforms{$platform}
        or die
        "Unknown platform in extra-platforms: $platform. Valid values are: "
        . join( q{, }, sort keys %extra_platforms ) . "\n";
    push @jobs, $job;
}

my %matrix = (
    'os-and-perl' => \@jobs,
);

open my $fh, '>>', $ENV{GITHUB_OUTPUT};
print {$fh} "matrix=" . encode_json( \%matrix ) . "\n"
    or die "Cannot write to $ENV{GITHUB_OUTPUT}: $!";
close $fh;
