use strict;
use warnings;
use Test::More;

BEGIN { $INC{'HttpUtils.pm'} = 1; }

our (%attr, %defs, $readingFnAttributes, $timer_calls, $timer_removals, $last_http_param);

sub AttrVal {
    my ($name, $attribute, $default) = @_;
    return exists $attr{$name}{$attribute} ? $attr{$name}{$attribute} : $default;
}

sub HttpUtils_NonblockingGet { $last_http_param = $_[0]; }
sub InternalTimer { $timer_calls++; }
sub RemoveInternalTimer { $timer_removals++; }
sub readingsBeginUpdate { }
sub readingsBulkUpdate {
    my ($hash, $reading, $value) = @_;
    $hash->{READINGS}{$reading}{VAL} = $value;
}
sub readingsEndUpdate { }
sub readingsSingleUpdate {
    my ($hash, $reading, $value) = @_;
    $hash->{READINGS}{$reading}{VAL} = $value;
}
sub Log3 { }

do './FHEM/74_SolaxDirect.pm' or die $@ || $!;

ok(SolaxDirect_ValidHost('inverter.local'), 'accepts a DNS hostname');
ok(SolaxDirect_ValidHost('192.168.1.40'), 'accepts an IPv4 address');
ok(!SolaxDirect_ValidHost('http://inverter.local'), 'rejects URL syntax');
ok(!SolaxDirect_ValidHost('192.168.1.999'), 'rejects an invalid IPv4 address');
ok(SolaxDirect_ValidPort(80), 'accepts a valid port');
ok(!SolaxDirect_ValidPort(65536), 'rejects an out-of-range port');
ok(SolaxDirect_ValidInterval(60), 'accepts a valid interval');
ok(!SolaxDirect_ValidInterval(4), 'rejects an interval below the minimum');

my @data = (0) x 51;
@data[6, 10, 11, 12, 15] = (1000, 100, 200, 250, -50);
$data[7] = '';
$data[8] = '';
$data[50] = '';
my $response = '{"Data":[' . join(',', @data) . '],"Status":"2"}';
my $values = SolaxDirect_ParseResponse($response);
ok(defined $values, 'parses inverter JSON with an empty numeric field');
is($values->{pv_total_power}, 450, 'sums the two PV string powers');
is($values->{home_power}, 900, 'derives house power');
is($values->{battery_power}, -50, 'preserves signed battery power');
is($values->{grid_frequency}, 0, 'normalizes a trailing empty field');

my @invalid_data = @data;
$invalid_data[11] = 'invalid';
ok(!defined SolaxDirect_ParseResponse(
    '{"Data":[' . join(',', @invalid_data) . '],"Status":"2"}'
), 'rejects a non-numeric measurement');

my $hash = {NAME => 'direct'};
$defs{direct} = $hash;
$timer_calls = 0;
is(SolaxDirect_Define($hash, 'direct SolaxDirect inverter.local'), undef,
    'defines a device with a validated host');
is($hash->{VERSION}, '1.0.1-dev', 'sets the development version');
is($attr{direct}{port}, 80, 'uses the default HTTP port');
is($attr{direct}{interval}, 60, 'uses the default polling interval');
is($timer_calls, 1, 'schedules the initial poll');

$attr{direct}{disable} = 1;
SolaxDirect_Attr('set', 'direct', 'disable', 0);
is($timer_calls, 2, 'schedules polling when re-enabled');
$attr{direct}{disable} = 0;
my $removals_before_unrelated_attribute = $timer_removals;
SolaxDirect_Attr('set', 'direct', 'room', 'Energie');
is($timer_removals, $removals_before_unrelated_attribute,
    'does not remove polling timers for unrelated attributes');

SolaxDirect_FetchDataFromInverter($hash);
is($last_http_param->{url}, 'http://inverter.local:80/api/realTimeData.htm',
    'uses the validated host and port in the local endpoint');
ok($hash->{helper}{requestInFlight}, 'tracks the outstanding request');
$last_http_param->{code} = 200;
SolaxDirect_FetchDataFromInverterResponse($last_http_param, '', $response);
is($hash->{READINGS}{pv_total_power}{VAL}, 450,
    'stores parsed values as FHEM readings');
is($hash->{READINGS}{state}{VAL}, 'OK', 'marks a valid response as OK');
ok(!$hash->{helper}{requestInFlight}, 'clears the outstanding request');

my $json = SolaxDirect_Get($hash, 'direct', 'json');
like($json, qr/"powerSolar":450/, 'keeps the JSON get output available');

done_testing();
