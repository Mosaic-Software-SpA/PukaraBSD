#!/usr/bin/perl
# Installer trials, test T6: write and read a UEFI variable through OpenBSD's
# /dev/efi, the way an action that works only at securelevel 0 is shown.
# sys/dev/efi/efi.c, efiioc_var_set: "if (securelevel > 0) { error = EPERM; }".
# The image has no compiler, so the ioctl is made from Perl (base system).
#
#   perl efivar.pl set NAME VALUE   prints "efivar: set NAME: ok" or the errno
#   perl efivar.pl get NAME         prints "efivar: get NAME: VALUE" or the errno
#
# The variable lives under a vendor GUID of our own, made for these trials
# only (9ac376ae-9d60-4b10-bf63-7195f2c4e7ad); it is non-volatile, so the
# host can find its name (UCS-2) in the guest's variable store afterwards.
#
# struct efi_var_ioc (sys/dev/efi/efiio.h) on amd64, 56 bytes:
#   uint16_t *name; size_t namesize; struct uuid vendor (16 bytes);
#   uint32_t attrib; (4 bytes padding) void *data; size_t datasize;
# EFIIOC_VAR_GET = _IOWR('E', 2, struct efi_var_ioc) = 0xC0384502
# EFIIOC_VAR_SET = _IOWR('E', 4, struct efi_var_ioc) = 0xC0384504
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

use strict;
use warnings;
use Errno;

my ($op, $name, $value) = @ARGV;
die "usage: efivar.pl set NAME VALUE | get NAME\n"
    unless defined $name && ($op eq 'get' || ($op eq 'set' && defined $value));

my $VAR_GET = 0xC0384502;
my $VAR_SET = 0xC0384504;
# EFI_VARIABLE_NON_VOLATILE | BOOTSERVICE_ACCESS | RUNTIME_ACCESS
my $ATTRS = 7;
# 9ac376ae-9d60-4b10-bf63-7195f2c4e7ad as an EFI_GUID in memory: Data1 to
# Data3 little-endian, Data4 as written.
my $vendor = pack("V v v", 0x9ac376ae, 0x9d60, 0x4b10) . pack("H16", "bf637195f2c4e7ad");

my $ucs2 = join('', map { pack("v", ord($_)) } split(//, $name)) . "\0\0";

sub errtext {
	my $n = $! + 0;
	my ($sym) = grep { $!{$_} } keys %!;
	return "error " . ($sym // "errno $n") . " ($!)";
}

open(my $fh, '<', '/dev/efi') or do {
	print "efivar: $op $name: cannot open /dev/efi: ", errtext(), "\n";
	exit 2;
};

if ($op eq 'set') {
	my $data = $value;
	my $ioc = pack("p Q a16 L x4 p Q", $ucs2, length($ucs2), $vendor, $ATTRS,
	    $data, length($data));
	if (ioctl($fh, $VAR_SET, $ioc)) {
		print "efivar: set $name: ok\n";
		exit 0;
	}
	print "efivar: set $name: ", errtext(), "\n";
	exit 1;
}

my $buf = "\0" x 1024;
my $ioc = pack("p Q a16 L x4 p Q", $ucs2, length($ucs2), $vendor, 0, $buf, length($buf));
if (!ioctl($fh, $VAR_GET, $ioc)) {
	print "efivar: get $name: ", errtext(), "\n";
	exit 1;
}
my $size = unpack("Q", substr($ioc, 48, 8));
my $attrib = unpack("L", substr($ioc, 32, 4));
printf "efivar: get %s: %s (%d bytes, attributes 0x%x)\n", $name, substr($buf, 0, $size), $size, $attrib;
exit 0;
