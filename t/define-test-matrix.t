use strict;
use warnings;

use File::Basename qw( dirname );
use File::Temp     qw( tempdir );
use IPC::Open3     qw( open3 );
use JSON::PP       qw( decode_json encode_json );
use Symbol         qw( gensym );
use Test::More;

# Relative to this file so that the test does not depend on the dir it is run from.
my $script = dirname(__FILE__)
    . '/../.github/actions/define-test-matrix/define-test-matrix.pl';
my $dir = tempdir( CLEANUP => 1 );
my $run = 0;

# Runs the script the way the action does and returns its exit status, what it wrote to stderr, and
# the list of jobs from the matrix that it wrote to $GITHUB_OUTPUT.
sub run_script {
    my @args = @_;

    my $output_file = "$dir/output-" . $run++;
    local $ENV{GITHUB_OUTPUT} = $output_file;

    my $pid
        = open3( my $in, my $out, my $err = gensym(), $^X, $script, @args );
    close $in;
    my $stderr = do { local $/; <$err> };
    waitpid $pid, 0;
    my $status = $? >> 8;

    my $jobs;
    if ( open my $fh, '<', $output_file ) {
        my $line = <$fh> // q{};
        close $fh;
        if ( $line =~ /\Amatrix=(.+)$/ ) {
            $jobs = decode_json($1)->{'os-and-perl'};
        }
    }

    return ( $status, $stderr, $jobs );
}

sub names {
    my $jobs = shift;
    return [ map { $_->{name} } @{$jobs} ];
}

subtest 'default matrix' => sub {
    my ( $status, $stderr, $jobs )
        = run_script( '5.24.4', 'false', 'true', q{} );
    is( $status, 0, 'exit status is 0' );
    is_deeply(
        names($jobs),
        [
            'Linux (Perl 5.24.4)',
            'Linux (Perl latest)',
            'macOS',
            'Windows',
        ],
        'got the expected jobs'
    );
    is( $jobs->[0]{'perl-version'}, '5.24.4',   'first job uses min-perl' );
    is( $jobs->[0]{'runs-on'}, 'ubuntu-latest', 'first job runs on Linux' );
};

subtest 'without Windows' => sub {
    my ( $status, $stderr, $jobs )
        = run_script( '5.24.4', 'false', 'false', q{} );
    is( $status, 0, 'exit status is 0' );
    is_deeply(
        names($jobs),
        [
            'Linux (Perl 5.24.4)',
            'Linux (Perl latest)',
            'macOS',
        ],
        'Windows is left out'
    );
};

subtest 'with threads' => sub {
    my ( $status, $stderr, $jobs )
        = run_script( '5.24.4', 'true', 'true', q{} );
    is( $status, 0, 'exit status is 0' );
    my ($threaded) = grep { $_->{name} eq 'Linux (threaded Perl)' } @{$jobs};
    ok( $threaded,                   'there is a threaded job' );
    ok( $threaded->{'multi-thread'}, 'it asks for a threaded perl' );
    is(
        scalar( grep { $_->{'multi-thread'} } @{$jobs} ), 1,
        'no other job asks for a threaded perl'
    );
};

subtest 'extra platforms' => sub {
    my ( $status, $stderr, $jobs ) = run_script(
        '5.24.4', 'false', 'true',
        "linux-i386 linux-arm64\n  linux-s390x linux-i386"
    );
    is( $status, 0, 'exit status is 0' );
    is_deeply(
        [ @{ names($jobs) }[ 4 .. $#{$jobs} ] ],
        [
            'Linux (32-bit x86)',
            'Linux (ARM64)',
            'Linux (s390x, big-endian)',
        ],
        'extra jobs come after the default ones, in the order given, without duplicates'
    );

    my %by_name = map { $_->{name} => $_ } @{$jobs};

    my $arm64 = $by_name{'Linux (ARM64)'};
    like(
        $arm64->{'runs-on'}, qr/\Aubuntu-.+-arm\z/,
        'ARM64 uses a hosted ARM runner'
    );
    ok( !$arm64->{'container-image'}, 'ARM64 does not use a container' );

    my $i386 = $by_name{'Linux (32-bit x86)'};
    ok( $i386->{'container-image'}, '32-bit x86 uses a container' );
    is(
        $i386->{'container-platform'}, 'linux/386',
        '32-bit x86 has the right platform'
    );
    ok( !$i386->{qemu}, '32-bit x86 is not emulated' );

    my $s390x = $by_name{'Linux (s390x, big-endian)'};
    is(
        $s390x->{'container-platform'}, 'linux/s390x',
        's390x has the right platform'
    );
    is( $s390x->{qemu}, 's390x', 's390x is emulated' );
};

subtest 'unknown platform' => sub {
    my ( $status, $stderr, $jobs )
        = run_script( '5.24.4', 'false', 'true', 'linux-vax' );
    isnt( $status, 0, 'exit status is not 0' );
    like(
        $stderr,
        qr/Unknown platform in extra-platforms: linux-vax/,
        'error names the bad platform'
    );
    like(
        $stderr, qr/linux-arm64, linux-i386, linux-s390x/,
        'error lists the valid platforms'
    );
    ok( !$jobs, 'no matrix is written' );
};

# This has the same fields as the file that the build-perl-variants workflow publishes.
my $perl_variants_file = "$dir/perl-variants.json";
open my $perl_variants_fh, '>', $perl_variants_file
    or die "Cannot open $perl_variants_file: $!";
print {$perl_variants_fh} encode_json(
    {
        int32 => {
            'configure-args'     => '-Uuse64bitint',
            'container-image'    => 'docker.io/library/debian:trixie',
            'container-platform' => 'linux/386',
            'perl-version'       => '5.44.0',
            prefix               => '/usr/local',
            sha256               => '1' x 64,
            url                  => 'https://example.com/int32.tar.zst',
        },
        quadmath => {
            'configure-args' => '-Dusequadmath',
            'perl-version'   => '5.44.0',
            prefix           => '/opt/quadmath',
            sha256           => '2' x 64,
            url              => 'https://example.com/quadmath.tar.zst',
        },
    }
) or die "Cannot write to $perl_variants_file: $!";
close $perl_variants_fh or die "Cannot close $perl_variants_file: $!";

subtest 'Perl variants' => sub {
    my ( $status, $stderr, $jobs ) = run_script(
        '5.24.4', 'false', 'true', 'linux-arm64',
        "quadmath\n  int32 quadmath", $perl_variants_file
    );
    is( $status, 0, 'exit status is 0' );
    is_deeply(
        [ @{ names($jobs) }[ 4 .. $#{$jobs} ] ],
        [
            'Linux (ARM64)',
            'Linux (quadmath Perl)',
            'Linux (int32 Perl)',
        ],
        'variants come after the extra platforms, in the order given, without duplicates'
    );

    my %by_name = map { $_->{name} => $_ } @{$jobs};
    is_deeply(
        $by_name{'Linux (quadmath Perl)'},
        {
            name          => 'Linux (quadmath Perl)',
            'runs-on'     => 'ubuntu-latest',
            'perl-prefix' => '/opt/quadmath',
            'perl-sha256' => '2' x 64,
            'perl-url'    => 'https://example.com/quadmath.tar.zst',
        },
        'quadmath runs right on the runner'
    );
    is_deeply(
        $by_name{'Linux (int32 Perl)'},
        {
            name                 => 'Linux (int32 Perl)',
            'runs-on'            => 'ubuntu-latest',
            'container-image'    => 'docker.io/library/debian:trixie',
            'container-platform' => 'linux/386',
            'perl-prefix'        => '/usr/local',
            'perl-sha256'        => '1' x 64,
            'perl-url'           => 'https://example.com/int32.tar.zst',
        },
        'int32 runs in the container that it was built in'
    );
};

subtest 'no Perl variants' => sub {

    # The action always passes the file's name, but it only downloads the file if it is needed.
    my ( $status, $stderr, $jobs )
        = run_script( '5.24.4', 'false', 'true', q{}, " \n", "$dir/nope" );
    is( $status,         0, 'exit status is 0' );
    is( scalar @{$jobs}, 4, 'only the default jobs are in the matrix' );
};

subtest 'unknown Perl variant' => sub {
    my ( $status, $stderr, $jobs ) = run_script(
        '5.24.4',      'false', 'true', q{},
        'int32 int16', $perl_variants_file
    );
    isnt( $status, 0, 'exit status is not 0' );
    is(
        $stderr,
        "Unknown Perl in perl-variants: int16. Valid values are: int32, quadmath\n",
        'error names the bad value and the valid ones'
    );
    ok( !$jobs, 'no matrix is written' );
};

done_testing();
