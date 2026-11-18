package Pono;
use strict;
use warnings;

our $VERSION = '0.01';

use Router::Boom;
use Pono::Context;
use Pono::Request;
use Pono::TestResponse;

my @METHODS = qw(GET POST PUT DELETE PATCH OPTIONS HEAD);

sub new {
    my ($class) = @_;
    return bless {
        routes     => [],       # { method, path, handlers }
        middleware => [],       # { path, handler }
        routers    => undef,    # メソッドごとの Router::Boom（ルートを足したら作り直す）
        not_found  => sub { $_[0]->text('404 Not Found', 404) },
        on_error   => sub {
            my ($error, $c) = @_;
            warn $error;
            $c->text('Internal Server Error', 500);
        },
    }, $class;
}

# $app->get('/path' => sub { my ($c) = @_; ... }) の形のメソッドを用意する
for my $method (@METHODS) {
    no strict 'refs';
    *{ lc $method } = sub {
        my ($self, $path, @handlers) = @_;
        return $self->on($method, $path, @handlers);
    };
}

sub all {
    my ($self, $path, @handlers) = @_;
    return $self->on('ALL', $path, @handlers);
}

sub on {
    my ($self, $method, $path, @handlers) = @_;
    push @{ $self->{routes} }, { method => uc $method, path => $path, handlers => \@handlers };
    $self->{routers} = undef;
    return $self;
}

# $app->use(sub { my ($c, $next) = @_; ... }) または $app->use('/api/*' => sub { ... })
sub use {
    my ($self, @args) = @_;
    my $path = ref $args[0] ? '*' : shift @args;
    push @{ $self->{middleware} }, map { { path => $path, handler => $_, matcher => _matcher($path) } } @args;
    return $self;
}

# 別のPonoアプリを、指定したパスの下にまとめて取り込む
sub route {
    my ($self, $prefix, $app) = @_;
    $prefix =~ s{/+\z}{};
    for my $route (@{ $app->{routes} }) {
        my $path = $route->{path} eq '/' ? ($prefix || '/') : $prefix . $route->{path};
        $self->on($route->{method}, $path, @{ $route->{handlers} });
    }
    for my $mw (@{ $app->{middleware} }) {
        my $path = $mw->{path} eq '*' ? "$prefix/*" : $prefix . $mw->{path};
        $self->use($path, $mw->{handler});
    }
    return $self;
}

sub not_found {
    my ($self, $handler) = @_;
    $self->{not_found} = $handler;
    return $self;
}

sub on_error {
    my ($self, $handler) = @_;
    $self->{on_error} = $handler;
    return $self;
}

# ミドルウェアのパス指定（'*' や '/api/*'）に当たるか調べる関数を作る。照合には Router::Boom を使う
sub _matcher {
    my ($path) = @_;
    return sub { 1 } if $path eq '*' || $path eq '/*';
    my $router = Router::Boom->new;
    $router->add($path, 1);
    # '/api/*' は '/api' 自身にも当たるようにする
    (my $bare = $path) =~ s{/\*\z}{};
    $router->add($bare, 1) if $bare ne $path && length $bare;
    return sub { ($router->match($_[0]))[0] ? 1 : 0 };
}

sub _router_for {
    my ($self, $method) = @_;
    $self->{routers} ||= {};
    return $self->{routers}{$method} ||= do {
        my $router = Router::Boom->new;
        for my $route (@{ $self->{routes} }) {
            next unless $route->{method} eq $method || $route->{method} eq 'ALL';
            $router->add($route->{path}, $route);
        }
        $router;
    };
}

# PSGIの $env を受け取り、PSGIのレスポンスを返す（Hono の app.fetch に当たる）
sub fetch {
    my ($self, $env) = @_;
    my $method = uc($env->{REQUEST_METHOD} || 'GET');
    my $path   = $env->{PATH_INFO};
    $path = '/' unless defined $path && length $path;

    my ($route, $params) = $self->_router_for($method)->match($path);
    # HEAD に専用のルートが無ければ GET のものを使う
    ($route, $params) = $self->_router_for('GET')->match($path) if !$route && $method eq 'HEAD';

    my $c = Pono::Context->new(
        env => $env,
        req => Pono::Request->new(env => $env, params => $params || {}),
    );

    # ミドルウェア → ルートのハンドラ の順に並べ、$next で次へ進む（玉ねぎ型）
    my @stack = map { $_->{handler} } grep { $_->{matcher}->($path) } @{ $self->{middleware} };
    push @stack, $route ? @{ $route->{handlers} } : $self->{not_found};

    my $index = 0;
    my $next;
    $next = sub {
        my $handler = $stack[ $index++ ] or return;
        # 最後のハンドラには $c だけを渡す。シグネチャは引数の数に厳密なので、
        # sub ($c) { ... } と書けるようにするため（途中のものは sub ($c, $next) { ... }）
        my $result = $index == @stack ? $handler->($c) : $handler->($c, $next);
        $c->res($result) if ref $result eq 'ARRAY';
        return;
    };

    my $ok = eval { $next->(); 1 };
    undef $next;
    unless ($ok) {
        my $error = $@;
        my $result = eval { $self->{on_error}->($error, $c) };
        $c->res(ref $result eq 'ARRAY' ? $result : [500, ['Content-Type' => 'text/plain'], ['Internal Server Error']]);
    }

    my $res = $c->res || $self->{not_found}->($c);
    $res = [$res->[0], $res->[1], []] if $method eq 'HEAD';
    return $res;
}

# PSGIアプリ（コードリファレンス）にする。app.psgi の最後にこれを置く。
# 名前は Hono の fire() から。PSGIの世界で一般的な to_app という名前でも呼べる
sub fire {
    my ($self) = @_;
    return sub { $self->fetch($_[0]) };
}
*to_app = \&fire;

# サーバーを立てずにリクエストを1つ送る（テスト用。Hono の app.request に当たる）
#   $app->request('/hello')
#   $app->request('/posts', method => 'POST', headers => { ... }, body => '...')
sub request {
    my ($self, $url, %opt) = @_;
    my ($path, $query) = split /\?/, $url, 2;
    my $body = defined $opt{body} ? $opt{body} : '';
    open my $input, '<', \$body or die $!;
    my %env = (
        REQUEST_METHOD    => uc($opt{method} || 'GET'),
        SCRIPT_NAME       => '',
        PATH_INFO         => $path,
        QUERY_STRING      => defined $query ? $query : '',
        SERVER_NAME       => 'localhost',
        SERVER_PORT       => 80,
        CONTENT_LENGTH    => length $body,
        'psgi.url_scheme' => 'http',
        'psgi.input'      => $input,
        'psgi.errors'     => \*STDERR,
    );
    my %headers = %{ $opt{headers} || {} };
    for my $name (keys %headers) {
        (my $key = uc $name) =~ tr/-/_/;
        $key = "HTTP_$key" unless $key eq 'CONTENT_TYPE' || $key eq 'CONTENT_LENGTH';
        $env{$key} = $headers{$name};
    }
    return Pono::TestResponse->new($self->fetch(\%env));
}

1;
__END__

=encoding utf-8

=head1 NAME

Pono - Hono-like web framework for Perl, built on PSGI and Router::Boom

=head1 SYNOPSIS

    use Pono;

    my $app = Pono->new;

    $app->get('/' => sub {
        my ($c) = @_;
        $c->text('Hello Pono!');
    });

    $app->get('/hello/:name' => sub {
        my ($c) = @_;
        $c->json({ hello => $c->req->param('name') });
    });

    $app->fire;

=head1 LICENSE

MIT

=cut
