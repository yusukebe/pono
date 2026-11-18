package Pono::Context;
use strict;
use warnings;
use JSON::PP ();

my $JSON = JSON::PP->new->canonical;

sub new {
    my ($class, %args) = @_;
    return bless { env => $args{env}, req => $args{req}, status => 200, headers => [], vars => {} }, $class;
}

sub req { $_[0]{req} }
sub env { $_[0]{env} }

# これまでに決まったレスポンス（PSGIの配列）。ミドルウェアが $next->() の後で読み書きできる
sub res {
    my ($self, $res) = @_;
    $self->{res} = $res if @_ > 1;
    return $self->{res};
}

# レスポンスに付けるヘッダと、既定のステータスを先に決めておく
sub header {
    my ($self, $name, $value) = @_;
    push @{ $self->{headers} }, $name, $value;
    return $self;
}

sub status {
    my ($self, $status) = @_;
    $self->{status} = $status;
    return $self;
}

# リクエストの間だけ持ち回る値
sub set { $_[0]{vars}{ $_[1] } = $_[2]; $_[0] }
sub get { $_[0]{vars}{ $_[1] } }

# 本文はバイト列で返す決まりなので、文字列（use utf8 した日本語など）はUTF-8にする
sub _bytes {
    my ($body) = @_;
    $body = '' unless defined $body;
    utf8::encode($body) if utf8::is_utf8($body);
    return $body;
}

sub body {
    my ($self, $body, $status, $headers) = @_;
    my @headers = (@{ $self->{headers} }, ref $headers eq 'HASH' ? %$headers : @{ $headers || [] });
    return $self->res([$status || $self->{status}, \@headers, [_bytes($body)]]);
}

sub text {
    my ($self, $text, $status, $headers) = @_;
    return $self->body($text, $status, ['Content-Type' => 'text/plain; charset=UTF-8', _list($headers)]);
}

sub html {
    my ($self, $html, $status, $headers) = @_;
    return $self->body($html, $status, ['Content-Type' => 'text/html; charset=UTF-8', _list($headers)]);
}

sub json {
    my ($self, $data, $status, $headers) = @_;
    return $self->body($JSON->encode($data), $status, ['Content-Type' => 'application/json; charset=UTF-8', _list($headers)]);
}

sub redirect {
    my ($self, $location, $status) = @_;
    return $self->body('', $status || 302, ['Location' => $location]);
}

sub not_found {
    my ($self) = @_;
    return $self->text('404 Not Found', 404);
}

sub _list { ref $_[0] eq 'HASH' ? %{ $_[0] } : @{ $_[0] || [] } }

1;
