use strict;
use warnings;
use JSON::PP ();
use Config ();

sub fail { die "$_[0]\n" }
sub id {
    defined($_[0]) && !ref($_[0]) && $_[0] =~ /\A[a-zA-Z0-9_-]{1,40}\z/
        or fail('invalid identifier');
    return "$_[0]";
}
sub integer {
    defined($_[0]) && !ref($_[0]) && $_[0] =~ /\A[1-9][0-9]{0,7}\z/
        or fail("invalid positive integer for $_[1]");
    return 0+$_[0];
}
sub run {
    $Config::Config{ivsize} >= 8 or fail("64-bit Perl required");
    @ARGV == 1 or fail('usage: perl split-ledger.pl ledger.json');
    open my $fh, '<:raw', $ARGV[0] or fail("cannot open ledger: $!");
    my $raw; read($fh, $raw, 2_000_001) or fail('empty or unreadable ledger');
    length($raw)<=2_000_000 or fail('ledger exceeds 2 MB');
    my $json = JSON::PP->new->utf8->canonical->pretty;
    my $doc = $json->decode($raw);
    ref($doc) eq 'HASH' && ref($doc->{participants}) eq 'ARRAY' && ref($doc->{expenses}) eq 'ARRAY'
        or fail('expected participants and expenses arrays');
    @{$doc->{participants}} && @{$doc->{participants}}<=100 && @{$doc->{expenses}}<=10000
        or fail('expected 1–100 participants and at most 10,000 expenses');
    my (%balance,%seen);
    for my $entry (@{$doc->{participants}}) {
        my $n=id($entry);
        !exists $balance{$n} or fail("duplicate participant: $n");
        $balance{$n}=0;
    }
    my @allocations;
    for my $e (@{$doc->{expenses}}) {
        ref($e) eq 'HASH' && ref($e->{weights}) eq 'HASH' && keys %{$e->{weights}}
            or fail('expense requires a nonempty weights object');
        my ($tag,$payer,$amount)=(id($e->{id}),id($e->{payer}),integer($e->{cents},'cents'));
        !$seen{$tag}++ or fail("duplicate expense: $tag");
        exists $balance{$payer} or fail("unknown payer: $payer");
        my (%w,%share,%rem,$total);
        $total=0;
        for my $n (keys %{$e->{weights}}) {
            exists $balance{$n} or fail("unknown participant: $n");
            $total+=($w{$n}=integer($e->{weights}{$n},'weight'));
        }
        my $left=$amount;
        for my $n (keys %w) {
            my $q=$amount*$w{$n};
            { use integer; $share{$n}=$q/$total; $rem{$n}=$q%$total; }
            $left-=$share{$n};
        }
        my @priority=sort { $rem{$b}<=>$rem{$a} || $a cmp $b } keys %w;
        for my $i (0..$left-1) { $share{$priority[$i]}++; }
        $balance{$payer}+=$amount;
        $balance{$_}-=$share{$_} for keys %share;
        push @allocations,{id=>$tag,payer=>$payer,cents=>$amount,shares=>\%share};
    }
    my (%open,@payments);
    %open=%balance;
    my @debt=sort grep { $open{$_}<0 } keys %open;
    my @credit=sort grep { $open{$_}>0 } keys %open;
    while (@debt && @credit) {
        my ($from,$to)=($debt[0],$credit[0]);
        my $c=-$open{$from}<$open{$to} ? -$open{$from} : $open{$to};
        push @payments,{from=>$from,to=>$to,cents=>$c};
        $open{$from}+=$c;
        $open{$to}-=$c;
        shift @debt if !$open{$from};
        shift @credit if !$open{$to};
    }
    print $json->encode({balances=>\%balance,allocations=>[sort {$a->{id} cmp $b->{id}} @allocations],suggested_payments=>\@payments});
}
eval { run(); 1 } or do { my $err=$@; $err =~ s/\s+\z//; print STDERR "split-ledger: $err\n"; exit 2 };
