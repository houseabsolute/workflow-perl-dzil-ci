use strict;
use warnings;

use Config;
use File::Basename qw( dirname );
use IPC::Open3     qw( open3 );
use Symbol         qw( gensym );
use Test::More;

# Relative to this file so that the test does not depend on the dir it is run from.
my $script = dirname(__FILE__) . '/../.github/scripts/check-perl-variant.pl';

# This test can be run with any perl, so it has to look up which options that perl has.
my ( $threads, $no_threads )
    = $Config{usethreads}
    ? ( '-Dusethreads', '-Uusethreads' )
    : ( '-Uusethreads', '-Dusethreads' );
my ( $debugging, $no_debugging )
    = $Config{ccflags} =~ /-DDEBUGGING\b/
    ? ( '-DDEBUGGING', '-UDEBUGGING' )
    : ( '-UDEBUGGING', '-DDEBUGGING' );

subtest 'options that this perl was built with' => sub {
    my ( $status, $stdout, $stderr ) = run_script( $threads, $debugging );
    is( $status, 0,   'exit status is 0' );
    is( $stderr, q{}, 'nothing on stderr' );
    like(
        $stdout, qr/loaded [1-9][0-9]* compiled modules/,
        'it loaded some modules'
    );
};

for my $arg ( $no_threads, $no_debugging ) {
    subtest "an option that this perl was not built with: $arg" => sub {
        my ( $status, $stdout, $stderr ) = run_script($arg);
        isnt( $status, 0, 'exit status is not 0' );
        is(
            $stderr, "$arg did not take effect\n",
            'error names the option'
        );
    };
}

# The last two are misspelled.
for my $arg ( '-Dcc=clang', '-Dusethread', '-Uusethread' ) {
    subtest "an argument that the script cannot check: $arg" => sub {
        my ( $status, $stdout, $stderr ) = run_script($arg);
        isnt( $status, 0, 'exit status is not 0' );
        is(
            $stderr, "Do not know how to check $arg\n",
            'error names the argument'
        );
    };
}

subtest 'no options' => sub {
    my ( $status, $stdout, $stderr ) = run_script();
    isnt( $status, 0, 'exit status is not 0' );
    is( $stderr, "No options were given\n", 'error says what is missing' );
};

done_testing();

# Runs the script with the perl that runs this test, and returns its exit status and output.
sub run_script {
    my @args = @_;

    my $pid
        = open3( my $in, my $out, my $err = gensym(), $^X, $script, @args );
    close $in;
    my $stdout = do { local $/; <$out> };
    my $stderr = do { local $/; <$err> };
    waitpid $pid, 0;

    return ( $? >> 8, $stdout, $stderr );
}
