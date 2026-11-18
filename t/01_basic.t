use strict;
use warnings;
use utf8;
use Test::More;
use Pono;

my $app = Pono->new;

$app->get('/' => sub { $_[0]->text('Hello Pono!') });
$app->get('/hello/:name' => sub {
    my ($c) = @_;
    $c->json({ hello => $c->req->param('name'), q => $c->req->query('q') });
});
$app->post('/echo' => sub {
    my ($c) = @_;
    $c->json({ got => $c->req->json }, 201);
});
$app->post('/form' => sub {
    my ($c) = @_;
    $c->text('name=' . $c->req->parse_body->{name});
});
$app->get('/html' => sub { $_[0]->html('<h1>こんにちは</h1>') });
$app->get('/go' => sub { $_[0]->redirect('/') });
$app->get('/boom' => sub { die "oops\n" });
$app->all('/any' => sub { $_[0]->text($_[0]->req->method) });
$app->get('/files/*' => sub { $_[0]->text($_[0]->req->param('*')) });

subtest 'routing' => sub {
    my $res = $app->request('/');
    is $res->status, 200;
    is $res->text, 'Hello Pono!';
    like $res->header('Content-Type'), qr{^text/plain};

    $res = $app->request('/hello/yapc?q=tokyo');
    is_deeply $res->json, { hello => 'yapc', q => 'tokyo' };
    like $res->header('content-type'), qr{^application/json};

    is $app->request('/files/a/b.txt')->text, 'a/b.txt', 'wildcard';
    is $app->request('/any', method => 'DELETE')->text, 'DELETE', 'all()';
    is $app->request('/nope')->status, 404;
    is $app->request('/', method => 'POST')->status, 404, 'method mismatch';
};

subtest 'request body' => sub {
    my $res = $app->request('/echo', method => 'POST', body => '{"a":[1,2]}', headers => { 'Content-Type' => 'application/json' });
    is $res->status, 201;
    is_deeply $res->json, { got => { a => [1, 2] } };

    is $app->request('/form', method => 'POST', body => 'name=%E5%92%8C%E7%94%B0')->text, 'name=和田';
};

subtest 'responses' => sub {
    my $res = $app->request('/html');
    is $res->text, '<h1>こんにちは</h1>', 'utf-8 body';
    ok !utf8::is_utf8($res->body), 'body is bytes';

    $res = $app->request('/go');
    is $res->status, 302;
    is $res->header('Location'), '/';

    my $head = $app->request('/', method => 'HEAD');
    is $head->status, 200;
    is $head->body, '', 'HEAD has no body';
};

subtest 'errors' => sub {
    local $SIG{__WARN__} = sub { };
    is $app->request('/boom')->status, 500;

    my $custom = Pono->new;
    $custom->get('/boom' => sub { die "oops\n" });
    $custom->on_error(sub { my ($error, $c) = @_; $c->text("caught: $error", 500) });
    $custom->not_found(sub { $_[0]->text('nothing here', 404) });
    is $custom->request('/boom')->text, "caught: oops\n";
    is $custom->request('/x')->text, 'nothing here';
};

subtest 'middleware' => sub {
    my $mw = Pono->new;
    my @log;
    $mw->use(sub {
        my ($c, $next) = @_;
        push @log, 'before';
        $next->();
        push @log, 'after';
        push @{ $c->res->[1] }, 'X-Powered-By' => 'Pono';
        return;
    });
    $mw->use('/admin/*' => sub {
        my ($c, $next) = @_;
        return $c->text('forbidden', 403) unless ($c->req->header('Authorization') // '') eq 'secret';
        $c->set(user => 'yusukebe');
        $next->();
        return;
    });
    $mw->get('/' => sub { push @log, 'handler'; $_[0]->text('top') });
    $mw->get('/admin/me' => sub { $_[0]->text($_[0]->get('user')) });

    my $res = $mw->request('/');
    is $res->text, 'top';
    is $res->header('X-Powered-By'), 'Pono';
    is_deeply \@log, [qw(before handler after)], 'onion order';

    is $mw->request('/admin/me')->status, 403;
    is $mw->request('/admin/me', headers => { Authorization => 'secret' })->text, 'yusukebe';
    is $mw->request('/admin', headers => { Authorization => 'x' })->status, 403, '/admin/* covers /admin';
};

subtest 'route()' => sub {
    my $api = Pono->new;
    $api->get('/' => sub { $_[0]->text('api root') });
    $api->get('/users/:id' => sub { $_[0]->text('user ' . $_[0]->req->param('id')) });

    my $root = Pono->new;
    $root->route('/api', $api);
    is $root->request('/api')->text, 'api root';
    is $root->request('/api/users/42')->text, 'user 42';
};

subtest 'signatures' => sub {
    plan skip_all => 'signatures need perl 5.36' if $] < 5.036;
    my $sig = eval q{
        use v5.36;
        my $app = Pono->new;
        $app->use(sub ($c, $next) { $c->header('X-Mw' => 'yes'); $next->(); return });
        $app->get('/' => sub ($c) { $c->text('one argument') });
        $app->get('/two' => sub ($c, $next) { $c->set(via => 'first'); $next->(); return }, sub ($c) { $c->text($c->get('via')) });
        $app;
    } or die $@;
    my $res = $sig->request('/');
    is $res->text, 'one argument', 'sub ($c) works as the final handler';
    is $res->header('X-Mw'), 'yes';
    is $sig->request('/two')->text, 'first', 'route-level middleware gets ($c, $next)';
    is $sig->request('/nope')->status, 404;
};

subtest 'psgi' => sub {
    my $psgi = $app->fire;
    is ref $psgi, 'CODE';
    is ref $app->to_app, 'CODE', 'to_app is an alias of fire';
    my $res = $psgi->({ REQUEST_METHOD => 'GET', PATH_INFO => '/hello/psgi', QUERY_STRING => '' });
    is $res->[0], 200;
    like $res->[2][0], qr/"hello":"psgi"/;
};

done_testing;
