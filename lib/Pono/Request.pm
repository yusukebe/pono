package Pono::Request;
use strict;
use warnings;
use JSON::PP ();

sub new {
    my ($class, %args) = @_;
    return bless { env => $args{env}, params => $args{params} }, $class;
}

sub env    { $_[0]{env} }
sub method { $_[0]{env}{REQUEST_METHOD} }
sub path   { $_[0]{env}{PATH_INFO} }

sub url {
    my ($self) = @_;
    my $env = $self->{env};
    my $host = $env->{HTTP_HOST} || $env->{SERVER_NAME} || 'localhost';
    my $query = defined $env->{QUERY_STRING} && length $env->{QUERY_STRING} ? "?$env->{QUERY_STRING}" : '';
    return ($env->{'psgi.url_scheme'} || 'http') . "://$host" . ($env->{SCRIPT_NAME} || '') . ($env->{PATH_INFO} || '/') . $query;
}

# パスの :name の部分。引数なしなら全部をハッシュリファレンスで返す
sub param {
    my ($self, $name) = @_;
    return defined $name ? $self->{params}{$name} : { %{ $self->{params} } };
}

# ?key=value の部分。引数なしなら全部をハッシュリファレンスで返す
sub query {
    my ($self, $name) = @_;
    $self->{query} ||= _parse_urlencoded($self->{env}{QUERY_STRING});
    return defined $name ? $self->{query}{$name} : { %{ $self->{query} } };
}

sub header {
    my ($self, $name) = @_;
    (my $key = uc $name) =~ tr/-/_/;
    return $self->{env}{$key} if $key eq 'CONTENT_TYPE' || $key eq 'CONTENT_LENGTH';
    return $self->{env}{"HTTP_$key"};
}

# 本文をそのまま（バイト列）
sub body {
    my ($self) = @_;
    return $self->{body} if defined $self->{body};
    my $input = $self->{env}{'psgi.input'};
    my $body = '';
    if ($input) {
        local $/;
        my $read = <$input>;
        $body = $read if defined $read;
    }
    return $self->{body} = $body;
}

sub text {
    my ($self) = @_;
    my $text = $self->body;
    utf8::decode($text);
    return $text;
}

sub json {
    my ($self) = @_;
    return JSON::PP->new->utf8->decode($self->body);
}

# フォーム（application/x-www-form-urlencoded）の中身
sub parse_body {
    my ($self) = @_;
    return _parse_urlencoded($self->body);
}

sub _parse_urlencoded {
    my ($string) = @_;
    my %values;
    for my $pair (split /[&;]/, defined $string ? $string : '') {
        my ($key, $value) = map { _unescape($_) } split /=/, $pair, 2;
        next unless defined $key && length $key;
        $values{$key} = defined $value ? $value : '';
    }
    return \%values;
}

sub _unescape {
    my ($value) = @_;
    return undef unless defined $value;
    $value =~ tr/+/ /;
    $value =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/ge;
    utf8::decode($value);
    return $value;
}

1;
