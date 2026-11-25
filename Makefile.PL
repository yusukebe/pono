use strict;
use warnings;
use ExtUtils::MakeMaker;

WriteMakefile(
    NAME             => 'Pono',
    VERSION_FROM     => 'lib/Pono.pm',
    ABSTRACT_FROM    => 'lib/Pono.pm',
    AUTHOR           => 'Yusuke Wada',
    LICENSE          => 'mit',
    MIN_PERL_VERSION => '5.036',
    PREREQ_PM        => {
        'Router::Boom' => 0,
        'JSON::PP'     => 0,
    },
    TEST_REQUIRES => {
        'Test::More' => '0.98',
    },
    META_MERGE => {
        'meta-spec' => { version => 2 },
        resources   => {
            repository => {
                type => 'git',
                url  => 'https://github.com/yusukebe/pono.git',
                web  => 'https://github.com/yusukebe/pono',
            },
            bugtracker => { web => 'https://github.com/yusukebe/pono/issues' },
        },
    },
    test => { TESTS => 't/*.t' },
);
