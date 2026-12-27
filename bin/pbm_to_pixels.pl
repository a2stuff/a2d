#!/usr/bin/env perl

use strict;
use warnings;

my ($format, $width, $height);
my $bits = '';
while (<STDIN>) {
  chomp;
  next if m/^#/;
  if (!defined $format) {
    $format = $_;
    die "unknown format\n" unless $format eq "P1";
    next;
  }
  if (!defined $width) {
    die "expected dimensions\n" unless m/^(\d+)\s+(\d+)$/;
    ($width, $height) = ($1, $2);
    next;
  }
  $bits .= $_;
}
for (my $line = 0; $line < $height; ++$line) {
  my $row = substr($bits, 0, $width);
  substr($bits, 0, $width) = '';
  $row =~ tr/01/#./;
  print '        PIXELS  "'.$row.'"'."\n";
}
