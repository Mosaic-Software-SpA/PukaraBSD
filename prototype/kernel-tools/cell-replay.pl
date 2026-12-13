#!/usr/bin/perl
# cell-replay.pl AGENT RUNS.jsonl
#
# Plays runs of the cell model against the kernel it runs on, and says where
# the two differ (docs/specs/cell-model/replay/README.md).
#
# RUNS.jsonl comes from the model checker (replay/mkruns.py): runs of the
# model, each a list of steps, and beside each state the answers the model's
# own definitions give there. For each step this makes the system call the
# step stands for, through one cell-replay-agent per process of the model;
# after each step it asks the kernel everything the model answered, and
# compares. A run ends at its first difference.
#
# Run it as root, outside every cell, on a system that does nothing else
# (single-user mode): it lowers kern.pukara.cellmaxproc to the model's cap,
# which stays until the next boot.
#
# A test tool: it is not part of the release.

use strict;
use warnings;
use Socket;
use IO::Select;
use JSON::PP;
use POSIX ();
use Time::HiRes qw(time);

my ($agent, $runs) = @ARGV;
die "usage: cell-replay.pl AGENT RUNS.jsonl\n" unless defined $runs && -x $agent;
$SIG{PIPE} = 'IGNORE';
$| = 1;

my $dir = "/tmp/cell-replay.$$";
mkdir $dir, 0755 or die "$dir: $!\n";
my $sock = "$dir/ctl";
my $ktfile = "$dir/kt";
socket(my $L, PF_UNIX, SOCK_STREAM, 0) or die "socket: $!\n";
bind($L, pack_sockaddr_un($sock)) or die "bind: $!\n";
chmod 0777, $sock;
listen($L, 32) or die "listen: $!\n";
{ open(my $k, '>', $ktfile) or die "$ktfile: $!\n"; close $k; chmod 0666, $ktfile; }

# One run's state: the model's process slots by name.
my (%pid, %fh, %buf, %alive, %tracer, %fdpos, %slot, %died, @cellmap, @everpid, @hist);
# The socket a process holds, and how many processes have held it: a fork
# shares it, which the model does not follow (it gives each its own).
my (%file, %holders);
my $nfile = 0;
my $maxcell = 0;
my $hostsid;
my $capset = 0;
my ($nruns, $okruns, $nsteps, $nchecks) = (0, 0, 0, 0);
my (%count, %first, %allowed);

sub differ { die [@_] }

# Every wait here has a limit, so two minutes with nothing done is a fault
# of this test or of the kernel: say what was being done, show every
# process and what it sleeps on, and end.
my $doing = 'starting';
my $nowrun = '';
sub doing {
	$doing = $_[0];
	alarm(120);
}
$SIG{ALRM} = sub {
	print "STALL: nothing for 120 s in $nowrun while: $doing\n";
	print "STALL: the run so far: @{[ join('; ', @hist) ]}\n";
	print "STALL: processes: " . join(' ', map { "$_=$pid{$_}" . ($alive{$_} ? '' : '(ended)') } sort keys %pid) . "\n";
	system('ps -axlww 2>&1');
	kill 'KILL', @everpid if @everpid;
	POSIX::_exit(3);
};

sub getline {
	my ($n, $timeout) = @_;
	my $end = time + $timeout;
	for (;;) {
		return ('line', $1) if $buf{$n} =~ s/^([^\n]*)\n//;
		my $left = $end - time;
		return ('timeout') if $left <= 0;
		my @r = IO::Select->new($fh{$n})->can_read($left);
		next unless @r;
		my $got = sysread($fh{$n}, my $chunk, 4096);
		if (!defined $got) {
			next if $!{EINTR};
			return ('eof');
		}
		return ('eof') if $got == 0;
		$buf{$n} .= $chunk;
	}
}

# A traced process stops whenever a signal comes for it: at its exec, and
# when a child of its own stops or ends. Its tracer must let it go on, and
# the tracer may itself be traced and stopped. So while this test waits for
# one process, every process that traces another is asked to reap (the
# agent's reap lets stopped ones go on), those nearest the top of a chain
# first. The answer to such a request can come late: %pending counts them,
# and they are taken off before the next answer of that process is read.
my (%pending, %stopped);

sub note_reap {
	my ($line) = @_;
	$stopped{$1}++ while $line =~ / (\d+):stopped:/g;
}

sub nudge {
	my ($busy) = @_;
	my %is = map { $_ => 1 } grep { defined $_ && $alive{$_} && $_ ne $busy } values %tracer;
	my $depth = sub {
		my ($n, $d) = ($_[0], 0);
		$n = $tracer{$n}, $d++ while defined $tracer{$n} && $d < 16;
		$d;
	};
	for my $t (sort { $depth->($a) <=> $depth->($b) || $a cmp $b } keys %is) {
		next unless $fh{$t};
		if (!$pending{$t}) {
			next unless defined syswrite($fh{$t}, "reap\n");
			$pending{$t} = 1;
		}
		my ($st, $line) = getline($t, 0.05);
		next unless $st eq 'line';
		$pending{$t}--;
		note_reap($line);
	}
}

# The next line of $n that answers a request of its own: the line, 'eof'
# or 'timeout' (a quarter of a second per slice).
sub await {
	my ($n, $slices) = @_;
	for (1 .. $slices) {
		my ($st, $line) = getline($n, 0.25);
		if ($st eq 'line') {
			return $line unless $pending{$n};
			$pending{$n}--;
			note_reap($line);
			redo;
		}
		return 'eof' if $st eq 'eof';
		nudge($n);
	}
	return 'timeout';
}

# One request to one agent, and its answer: the line, 'eof' or 'timeout'.
sub cmd {
	my ($n, $text) = @_;
	return 'gone' unless $fh{$n};
	doing("asking $n: $text");
	return 'eof' unless defined syswrite($fh{$n}, "$text\n");
	my $r = await($n, 80);
	note_reap($r) if $text eq 'reap';
	return $r;
}

sub accept_hello {
	my ($want) = @_;
	doing("waiting for the new process $want to connect");
	my @r = IO::Select->new($L)->can_read(15);
	differ("a new process ($want)", 'it starts', 'none came in 15 s') unless @r;
	accept(my $c, $L) or die "accept: $!\n";
	my $tmp = "?";
	$fh{$tmp} = $c;
	$buf{$tmp} = '';
	my ($st, $line) = getline($tmp, 15);
	delete $fh{$tmp};
	my $rest = delete $buf{$tmp};
	differ("a new process ($want)", 'it starts', "no word from it ($st)")
	    unless $st eq 'line' && $line =~ /^hello (\S+) (\d+)$/;
	my ($n, $p) = ($1, $2);
	$fh{$n} = $c;
	$buf{$n} = $rest;
	$pid{$n} = $p;
	$alive{$n} = 1;
	$slot{$p} = $n;
	push @everpid, $p;
	die "hello from $n, not from $want\n" unless $n eq $want;
}

# A process whose parent is init, as the model's first processes are.
sub spawn {
	my ($n) = @_;
	doing("starting a process for $n");
	my $k = fork;
	die "fork: $!\n" unless defined $k;
	if (!$k) {
		my $g = fork;
		POSIX::_exit(9) unless defined $g;
		POSIX::_exit(0) if $g;
		{ no warnings 'exec'; exec { $agent } $agent, 'agent', $sock, $n; }
		POSIX::_exit(127);
	}
	waitpid($k, 0);
	die "starting a process for $n: the second fork failed (status $?)\n" if $?;
	accept_hello($n);
}

sub there {
	my ($p) = @_;
	return 1 if kill(0, $p);
	return !$!{ESRCH};
}

# The process of slot $n has ended: nothing of it may stay.
sub gone {
	my ($n) = @_;
	$alive{$n} = 0;
	close $fh{$n} if $fh{$n};
	delete $fh{$n};
	for my $q (keys %tracer) {
		delete $tracer{$q} if defined $tracer{$q} && $tracer{$q} eq $n;
	}
	my $end = time + 10;
	while (time < $end) {
		doing("waiting for process $pid{$n} of $n to be gone");
		for my $a (grep { $alive{$_} } sort keys %alive) {
			cmd($a, 'reap');
		}
		return unless there($pid{$n});
		select(undef, undef, undef, 0.02);
	}
	differ("$n after its end", 'nothing left', "process $pid{$n} is still there after 10 s");
}

sub wait_eof {
	my ($n) = @_;
	doing("waiting for $n to end");
	my $r = await($n, 40);
	return undef if $r eq 'eof';
	return $r eq 'timeout' ? 'it is still there after 10 s' : "it answers ($r)";
}

# exec: the same program again. The process comes back, or it is refused,
# or it dies in the exec (the model then has it die in its next step).
sub exec_now {
	my ($n) = @_;
	doing("exec of $n");
	differ("$n exec", 'done', 'the process is gone') unless $fh{$n} && defined syswrite($fh{$n}, "exec\n");
	my $r = await($n, 80);
	if ($r eq 'eof') {
		$died{$n} = 1;
		return 'died';
	}
	return $r eq "hello $n $pid{$n}" ? 'ok' : $r;
}

sub must {
	my ($what, $got) = @_;
	differ($what, 'done', $got) unless $got =~ /^ok\b/;
	return $got;
}

sub newcell {
	my ($n, $c) = @_;
	my $r = must("$n asks for a cell", cmd($n, 'sysctlget 1 92 9'));
	my ($v) = $r =~ /^ok (\d+)$/;
	$cellmap[$c] = $v;
	$maxcell = $v if $v > $maxcell;
}

sub init {
	my ($o) = @_;
	if (!$capset) {
		# The kernel's cap, once: it only ever goes down.
		spawn('ctl');
		my ($have) = cmd('ctl', 'sysctlget 1 92 4') =~ /^ok (\d+)$/;
		$hostsid = (split ' ', cmd('ctl', 'ids'))[7];
		# Where the kernel's counter of cells stands: numbers above it
		# are the cells that do not exist yet.
		($maxcell) = cmd('ctl', 'sysctlget 1 92 9') =~ /^ok (\d+)$/;
		die "no cell number from kern.pukara.cellnew\n" unless defined $maxcell;
		die "kern.pukara.cellmaxproc cannot be read\n" unless defined $have;
		cmd('ctl', "sysctlset $o->[2] 1 92 4") if $have > $o->[2];
		my $now = cmd('ctl', 'sysctlget 1 92 4');
		die "kern.pukara.cellmaxproc: $now; the runs need $o->[2]\n" unless $now eq "ok $o->[2]";
		print "kern.pukara.cellmaxproc: was $have, is $o->[2]\n";
		$capset = 1;
		my $p = $pid{ctl};
		syswrite($fh{ctl}, "exit\n");
		close $fh{ctl};
		doing('waiting for the first helper process to end');
		select(undef, undef, undef, 0.05) while there($p);
		reset_run();
	}
	# First every process, from init or from the parent the model gives
	# it, while all are still root in the host; then what each one is.
	my @names = map { $_->[0] } @{ $o->[3] };
	for my $i (0 .. $#names) {
		my $P = $o->[3][$i];
		next unless $P->[1] eq 'alive';
		my $n = $P->[0];
		my $parent = $P->[16][$i];
		if ($parent eq 'init') {
			spawn($n);
		} else {
			die "first state: $n is a child of $parent, which is not there yet\n" unless $alive{$parent};
			must("first state: $parent forks $n", cmd($parent, "fork $n"));
			accept_hello($n);
		}
	}
	for my $P (@{ $o->[3] }) {
		next unless $P->[1] eq 'alive';
		my $n = $P->[0];
		must("first state: $n setresgid", cmd($n, "setresgid @{$P->[4]}"));
		must("first state: $n setgroups", cmd($n, "setgroups @{$P->[5]}"));
		must("first state: $n setsid", cmd($n, 'setsid')) if $P->[6] eq $n && $P->[2] == 0;
		if ($P->[2] != 0) {
			# In a cell: asked for, IDs given up, entered by exec.
			newcell($n, $P->[2]);
			must("first state: $n setresuid", cmd($n, "setresuid @{$P->[3]}"));
			must("first state: $n enters its cell", exec_now($n));
		} elsif (($P->[17] // 0) != 0) {
			# One exec away from its cell: asked for, IDs given up.
			newcell($n, $P->[17]);
			must("first state: $n setresuid", cmd($n, "setresuid @{$P->[3]}"));
		} else {
			must("first state: $n setresuid", cmd($n, "setresuid @{$P->[3]}"));
			# An exec, so that the kernel forgets that IDs were set
			# (PS_SUGID): the model's first processes never set any.
			must("first state: $n exec", exec_now($n));
		}
	}
}

# One step of the model, made to happen.
sub act {
	my ($a, $o) = @_;
	my ($k, $p, @r) = @$a;
	return init($o) if $k eq 'Init';
	return if $k =~ /Check$/;
	differ("$k by $p", 'the process is there', 'it is gone') unless $alive{$p};
	if ($k eq 'ForkCommit') {
		must("$p fork", cmd($p, "fork $r[0]"));
		$fdpos{ $r[0] } = $fdpos{$p};
		if (defined $file{$p}) {
			$file{ $r[0] } = $file{$p};
			$holders{ $file{$p} }++;
		}
		accept_hello($r[0]);
	} elsif ($k eq 'ThreadCommit') {
		must("$p new thread", cmd($p, 'thread'));
	} elsif ($k eq 'ExecCommit') {
		my $got = exec_now($p);
		differ("$p exec", 'done', $got) unless $got eq 'ok' || $got eq 'died';
	} elsif ($k eq 'NewCell') {
		newcell($p, $r[0]);
	} elsif ($k eq 'SetUid') {
		must("$p setresuid @r", cmd($p, "setresuid @r"));
	} elsif ($k eq 'SetGid') {
		must("$p setresgid @r", cmd($p, "setresgid @r"));
	} elsif ($k eq 'SetGroups') {
		must("$p setgroups", cmd($p, "setgroups @{$r[0]}"));
	} elsif ($k eq 'Kill') {
		must("$p kills cell $r[0]", cmd($p, "sysctlset $cellmap[$r[0]] 1 92 3"));
	} elsif ($k eq 'Exit') {
		syswrite($fh{$p}, "exit\n");
		my $e = wait_eof($p);
		differ("$p exit", 'gone', $e) if $e;
		gone($p);
	} elsif ($k eq 'Die') {
		if (!$died{$p}) {
			my $e = wait_eof($p);
			differ("$p, which the model has die of a SIGKILL", 'dies', $e) if $e;
		}
		delete $died{$p};
		gone($p);
	} elsif ($k eq 'TraceAttach') {
		my $q = $r[0];
		delete $stopped{ $pid{$q} };
		must("$p ptrace attach $q", cmd($p, "ptrace attach $pid{$q} 0"));
		$tracer{$q} = $p;
		my $end = time + 20;
		while (!$stopped{ $pid{$q} } && time < $end) {
			cmd($p, 'reap');
			select(undef, undef, undef, 0.02) unless $stopped{ $pid{$q} };
		}
		differ("$p ptrace attach $q", 'the traced process stops', 'no stop in 20 s') unless $stopped{ $pid{$q} };
	} elsif ($k eq 'SetSid') {
		must("$p setsid", cmd($p, 'setsid'));
	} elsif ($k eq 'OpenFd') {
		$fdpos{$p} = $r[1] ? 2 : 5;
		must("$p opens a $r[0]", cmd($p, "open $r[0] $fdpos{$p}"));
		delete $file{$p};
		if ($r[0] eq 'sock') {
			$file{$p} = ++$nfile;
			$holders{$nfile} = 1;
		}
	} elsif ($k eq 'SetOwn') {
		must("$p F_SETOWN $r[0]", cmd($p, "setown $fdpos{$p} $pid{$r[0]}"));
	} else {
		die "a step this test does not know: $k\n";
	}
}

sub same {
	my ($what, $model, $kernel) = @_;
	$nchecks++;
	differ($what, $model, $kernel) unless $model eq $kernel;
}

sub ans { $_[0] eq 'OK' ? 'ok' : "err $_[0]" }

# Everything the model answers in this state, asked of the kernel.
sub check {
	my ($o) = @_;
	my (undef, $last, $cap, $Ps) = @$o;
	my @names = map { $_->[0] } @$Ps;
	for my $P (@$Ps) {
		my $n = $P->[0];
		if ($P->[1] ne 'alive') {
			same("$n is", $P->[1], $alive{$n} ? 'alive' : $P->[1]);
			next;
		}
		same("$n is", 'alive', $alive{$n} ? 'alive' : 'gone');
		my ($cell, $uid, $gid, $groups, $sess, $nthr, $ref, $kills, $fd, $tr,
		    $sig, $att, $ktr, $own, $ppid) = @$P[2 .. 16];
		if ($tr eq 'none') { delete $tracer{$n} } else { $tracer{$n} = $tr }

		my $r = cmd($n, 'ids');
		my @i = split ' ', $r;
		differ("$n getresuid", 'an answer', $r) unless $i[0] eq 'ok';
		same("$n user IDs", "@$uid", "@i[1 .. 3]");
		same("$n group IDs", "@$gid", "@i[4 .. 6]");
		same("$n groups", join(' ', sort { $a <=> $b } @$groups),
		    join(' ', sort { $a <=> $b } @i[11 .. $#i]));
		my $sid = $i[7];
		# getsid() has no answer once the session's leader has ended.
		same("$n session", $sess ne 'hs' && !$alive{$sess} ? 'one whose leader has ended' : $sess,
		    $sid == $pid{$n} ? $n : $sid == -1 ? 'one whose leader has ended'
		    : defined $slot{$sid} ? $slot{$sid} : $sid == $hostsid ? 'hs' : "session $sid");
		same("$n cell", $cell ? "ok $cellmap[$cell]" : 'ok 0', cmd($n, 'sysctlget 1 92 1'));

		# What the model refuses must be refused, with the model's error.
		my ($fork, $thread, $exec, $newcell, $setsid, $setgroups, $baduid, $badgid) = @$ref;
		if ($fork eq 'EAGAIN') {
			my $r = cmd($n, 'fork stray');
			accept_hello('stray') if $r =~ /^ok/;
			same("$n fork", 'err EAGAIN', $r);
		}
		same("$n new thread", 'err EAGAIN', cmd($n, 'thread')) if $thread eq 'EAGAIN';
		same("$n exec", 'err EPERM', exec_now($n)) if $exec eq 'EPERM';
		same("$n asks for a cell", "err $newcell", cmd($n, 'sysctlget 1 92 9'))
		    unless $newcell eq 'OK' || $newcell eq 'skip';
		same("$n setsid", 'err EPERM', cmd($n, 'setsid')) if $setsid eq 'EPERM';
		same("$n setgroups", 'err EPERM', cmd($n, "setgroups @$groups")) if $setgroups eq 'EPERM';
		same("$n setresuid to $baduid", 'err EPERM', cmd($n, "setresuid $baduid $baduid $baduid"))
		    if $baduid ne 'none';
		same("$n setresgid to $badgid", 'err EPERM', cmd($n, "setresgid $badgid $badgid $badgid"))
		    if $badgid ne 'none';
		for my $c (1 .. @$kills) {
			my $a = $kills->[ $c - 1 ];
			next if $a eq 'OK';
			my $real = $c <= $last ? $cellmap[$c] : $maxcell + 50 + $c;
			same("$n kills cell $c", "err $a", cmd($n, "sysctlset $real 1 92 3"));
		}

		# Its one descriptor.
		my ($kind, $low, $owner) = @$fd;
		my $pos = $low ? 2 : 5;
		for my $f (2, 5) {
			my $r = cmd($n, "fdinfo $f");
			my ($got, $who) = $r =~ /^ok (\S+)(?: (-?\d+))?/;
			my $want = $kind ne 'none' && $f == $pos ? $kind : 'none';
			same("$n descriptor $f", $want, defined $got ? $got : $r);
			next unless $want eq 'sock';
			my $have = !$who ? 'none' : defined $slot{$who} ? $slot{$who} : "process $who";
			if (defined $file{$n} && $holders{ $file{$n} } > 1) {
				$allowed{'SIGIO owner of a socket that a fork shared: not compared (the model gives each process its own)'}++;
				next;
			}
			if ($owner ne 'none' && !$alive{$owner} && $have eq 'none') {
				# The model keeps the name of an owner that has ended;
				# the kernel forgets it (replay/README.md).
				$allowed{'SIGIO owner that has ended: the model keeps its name, the kernel has none'}++;
				next;
			}
			same("$n SIGIO owner", $owner, $have);
		}

		# Its answers about every process.
		for my $i (0 .. $#names) {
			my $q = $names[$i];
			my $qp = $pid{$q};
			next unless defined $qp;
			same("$n kill($q, 0)", ans($sig->[$i]), cmd($n, "kill $qp 0"));
			same("$n ptrace attach $q", "err $att->[$i]", cmd($n, "ptrace attach $qp 0"))
			    if $att->[$i] ne 'OK';
			same("$n ktrace $q", "err $ktr->[$i]", cmd($n, "ktrace set $qp $ktfile"))
			    if $ktr->[$i] ne 'OK';
			same("$n F_SETOWN $q", ans($own->[$i]), cmd($n, "tryown $qp"));
			my $r = cmd($n, "procinfo $qp");
			my $got = $r =~ /^ok (\d+) / ? ($1 == 1 ? 'init' : $1 == 0 ? 'zero'
			    : defined $slot{$1} ? $slot{$1} : "process $1")
			    : $r eq 'err ESRCH' ? 'hidden' : $r;
			same("$n sees as parent of $q", $ppid->[$i], $got);
		}
	}
}

sub reset_run {
	%pid = %fh = %buf = %alive = %tracer = %fdpos = %slot = %died = %file = %holders = ();
	%pending = %stopped = ();
	@cellmap = @everpid = @hist = ();
}

sub finish {
	doing('ending the processes of a run');
	kill 'KILL', $_ for @everpid;
	close $_ for values %fh;
	my $end = time + 20;
	my @left = @everpid;
	while (@left && time < $end) {
		@left = grep { there($_) } @left;
		select(undef, undef, undef, 0.02) if @left;
	}
	die "processes of a run are still there after 20 s: @left\n" if @left;
	reset_run();
}

open(my $R, '<', $runs) or die "$runs: $!\n";
my ($run, $skip, $step);
my $json = JSON::PP->new;
my $t0 = time;
while (my $line = <$R>) {
	my $j = $json->decode($line);
	if (exists $j->{run}) {
		if (defined $run) {
			$okruns++ unless $skip;
			finish();
			printf "%d runs, %d as the model says, %d s\n", $nruns, $okruns, time - $t0
			    if $nruns % 100 == 0;
		}
		($run, $skip, $step) = ($j->{run}, 0, 0);
		$nowrun = "run $run";
		$nruns++;
		next;
	}
	next if $skip;
	$step++;
	push @hist, join(' ', map { ref $_ eq 'ARRAY' ? '{' . join(',', @$_) . '}' : ref $_ ? ($_ ? 'TRUE' : 'FALSE') : "$_" } @{ $j->{a} });
	my $ok = eval {
		act($j->{a}, $j->{o});
		check($j->{o}) if $j->{o};
		1;
	};
	if ($ok) {
		$nsteps++;
		next;
	}
	my $m = $@;
	die $m unless ref $m;
	my $where = $j->{a}[0] eq 'Init' ? 'in the first state' : "after $j->{a}[0]";
	(my $what = $m->[0]) =~ s/\bprocess \d+/process N/g;
	my $key = "$where: $what: the model: $m->[1]; the kernel: $m->[2]";
	$key =~ s/\bprocess \d+/process N/g;
	$key =~ s/\bok \d+/ok N/g;
	$first{$key} = "run $run, step $step: " . join('; ', @hist) unless $count{$key}++;
	$skip = 1;
}
if (defined $run) {
	$okruns++ unless $skip;
	finish();
}
alarm(0);
unlink $sock, $ktfile;
rmdir $dir;

for my $k (sort { $count{$b} <=> $count{$a} || $a cmp $b } keys %count) {
	print "DIFFERENCE, $count{$k} run(s): $k\n    first: $first{$k}\n";
}
print "ALLOWED, $allowed{$_} time(s): $_\n" for sort keys %allowed;
printf "RESULT replay: runs=%d, as the model says=%d, differ=%d, steps played=%d, answers compared=%d, seconds=%d\n",
    $nruns, $okruns, $nruns - $okruns, $nsteps, $nchecks, time - $t0;
exit($nruns == $okruns ? 0 : 1);
