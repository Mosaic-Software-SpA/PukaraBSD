# r5-udp.pl ADDR PORT: print each UDP datagram received, with its sender.
use strict;
use warnings;
use IO::Socket::INET;
my ($addr, $port) = @ARGV;
my $s = IO::Socket::INET->new(LocalAddr => $addr, LocalPort => $port,
    Proto => "udp") or die "udp $addr:$port: $!\n";
$| = 1;
print "listening udp $addr:$port\n";
while (defined $s->recv(my $m, 512)) {
	print "udp got [$m] from ", $s->peerhost, "\n";
}
