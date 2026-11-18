package Pono::TestResponse;
use strict;
use warnings;
use JSON::PP ();

# $app->request(...) の戻り値。PSGIのレスポンスを読みやすくするだけ
sub new {
    my ($class, $res) = @_;
    return bless { res => $res }, $class;
}

sub status { $_[0]{res}[0] }

sub header {
    my ($self, $name) = @_;
    my @headers = @{ $self->{res}[1] };
    while (my ($key, $value) = splice @headers, 0, 2) {
        return $value if lc $key eq lc $name;
    }
    return undef;
}

sub body { join '', @{ $_[0]{res}[2] } }

sub text {
    my ($self) = @_;
    my $text = $self->body;
    utf8::decode($text);
    return $text;
}

sub json { JSON::PP->new->utf8->decode($_[0]->body) }

1;
