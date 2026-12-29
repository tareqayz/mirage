#!/usr/bin/perl
# Loads the library given as the first argument and runs it. See NowPlaying.m.
use strict;
use warnings;
use DynaLoader;

my $library = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
my $symbol = DynaLoader::dl_find_symbol($library, "mirage_now_playing") or die DynaLoader::dl_error();
DynaLoader::dl_install_xsub("main::run", $symbol);
main::run();
