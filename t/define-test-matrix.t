use strict;
use warnings;

use File::Basename qw( dirname );
use File::Temp     qw( tempdir );
use IPC::Open3     qw( open3 );
use JSON::PP       qw( decode_json );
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

done_testing();
