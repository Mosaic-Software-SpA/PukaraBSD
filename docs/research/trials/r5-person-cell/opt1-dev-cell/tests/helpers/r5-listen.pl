# r5-listen.pl ADDR PORT TEXT: answer each TCP connection with "TEXT from=PEER".
use strict;
use warnings;
use IO::Socket::INET;
my ($addr, $port, $text) = @ARGV;
my $s = IO::Socket::INET->new(LocalAddr => $addr, LocalPort => $port,
    Listen => 16, ReuseAddr => 1) or die "listen $addr:$port: $!\n";
$| = 1;
print "listening $addr:$port\n";
while (my $c = $s->accept) {
	printf $c "%s from=%s\n", $text, $c->peerhost;
	close $c;
}
