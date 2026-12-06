use strict;
use warnings;
use Test::More;
use File::Temp qw(tempfile);
use IPC::Open3;
use Symbol qw(gensym);
use JSON::PP qw(decode_json encode_json);

sub cli {
    my ($doc)=@_;
    my ($fh,$p)=tempfile(UNLINK=>1);
    print {$fh} ref($doc) ? encode_json($doc) : $doc;
    close $fh;
    my ($output,$error);
    my $err=gensym;
    my $pid=open3(undef,my $out,$err,$^X,'split-ledger.pl',$p);
    { local $/; $output=<$out> // ''; $error=<$err> // ''; }
    waitpid($pid,0);
    return ($?>>8,$output,$error);
}
my $doc={participants=>[qw(c b a)],expenses=>[
    {id=>'first',payer=>'a',cents=>2,weights=>{a=>1,b=>1,c=>1}},
    {id=>'second',payer=>'c',cents=>7,weights=>{a=>1,b=>2}},
]};
my ($rc,$text,$error)=cli($doc);
is($rc,0,'valid input exits zero');
is($error,'','no diagnostic');
my $r=decode_json($text);
is_deeply($r->{allocations}[0]{shares},{a=>1,b=>1,c=>0},'ties resolve by ID and no lost cents');
is_deeply($r->{allocations}[1]{shares},{a=>2,b=>5},'weighted largest remainder');
is_deeply($r->{balances},{a=>-1,b=>-6,c=>7},'balances reflect every expense');
is_deeply($r->{suggested_payments},[{from=>'a',to=>'c',cents=>1},{from=>'b',to=>'c',cents=>6}],'deterministic zero-sum payments');
$doc->{participants}=[reverse @{$doc->{participants}}]; $doc->{expenses}=[reverse @{$doc->{expenses}}];
my @rev=cli($doc); is($rev[1],$text,'report identical with reordered inputs');
my ($large,$large_out)=cli({participants=>[qw(a b)],expenses=>[{id=>'large',payer=>'a',cents=>99999999,weights=>{a=>99999998,b=>99999999}}]});
is($large,0,'large exact integer product');
is_deeply(decode_json($large_out)->{allocations}[0]{shares},{a=>49999999,b=>50000000},'large cents stay exact');
for my $case (
    ['unknown payer',{%$doc,expenses=>[{id=>'a',payer=>'z',cents=>1,weights=>{a=>1}}]}],
    ['unknown participant',{%$doc,expenses=>[{id=>'a',payer=>'a',cents=>1,weights=>{z=>1}}]}],
    ['zero weight',{%$doc,expenses=>[{id=>'a',payer=>'a',cents=>1,weights=>{a=>0}}]}],
    ['fractional amount',{%$doc,expenses=>[{id=>'a',payer=>'a',cents=>1.25,weights=>{a=>1}}]}],
    ['duplicate expense',{%$doc,expenses=>[$doc->{expenses}[0],$doc->{expenses}[0]]}],
    ['malformed JSON','{broken'],
) {
    my ($code,$stdout,$stderr)=cli($case->[1]);
    is($code,2,"$case->[0]: input error");
    is($stdout,'',"$case->[0]: no partial report");
    like($stderr,qr/^split-ledger:/,"$case->[0]: actionable error");
}
done_testing();
