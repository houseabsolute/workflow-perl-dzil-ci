use strict;
use warnings;

use Config;
use File::Find qw( find );

# Usage: perl check-perl-variant.pl CONFIGURE_ARG...
#
# Checks the Perl that runs it. The arguments are the options that it should have been built with.

exit main(@ARGV);

sub main {
    my @args = @_;

    # Without this, a plain Perl would pass if the workflow forgot to say what to build.
    die "No options were given\n" if !@args;

    check_option($_) for @args;

    my @modules = compiled_modules();
    check_module($_) for @modules;

    print "Perl $^V with @args: loaded ", scalar @modules,
        " compiled modules\n";

    return 0;
}

# Configure can quietly ignore an option, so this looks at what the finished Perl says about itself.
sub check_option {
    my $arg = shift;

    # A misspelled name is not in %Config, and it must not look like an option that is off.
    my ( $flag, $name ) = $arg =~ /\A-([DU])(\w+)\z/;
    die "Do not know how to check $arg\n"
        if !defined $name
        || !( $name eq 'DEBUGGING' || exists $Config{$name} );

    die "$arg did not take effect\n" if is_on($name) xor $flag eq 'D';

    return;
}

sub is_on {
    my $name = shift;

    # This one only shows up as a flag for the compiler.
    return $Config{ccflags} =~ /(?:\A|\s)-DDEBUGGING(?:\s|\z)/
        if $name eq 'DEBUGGING';
    return ( $Config{$name} // q{} ) eq 'define';
}

# These are the modules that break if this Perl does not match the system it is running on.
sub compiled_modules {
    my $auto = "$Config{archlibexp}/auto";

    my @modules;
    find(
        {
            no_chdir => 1,
            wanted   => sub {
                return if !m{\A\Q$auto\E/(.+)/[^/]+\.\Q$Config{dlext}\E\z};
                push @modules, $1 =~ s{/}{::}gr;
            },
        },
        $auto
    );
    die "Found no compiled modules in $auto\n" if !@modules;

    # Every Perl has a threads.so, but the module refuses to load without thread support.
    @modules = grep { $_ ne 'threads' } @modules if !$Config{usethreads};

    return @modules;
}

sub check_module {
    my $module = shift;

    # threads::shared only loads its compiled part if threads was loaded first.
    my @threads = $Config{usethreads} ? '-Mthreads' : ();
    system( $^X, @threads, '-e', "require $module" ) == 0
        or die "Could not load $module\n";

    return;
}
